// 拡大倍率に応じてスケールジェスチャーを有効／無効に切り替える軽量ビューア。
//
// - デスクトップ等倍時はスケールジェスチャーを無効化し、ホイール／トラックパッド
//   ピンチ（PointerSignal）だけで拡大を開始できるようにする。
// - ダブルタップスワイプ中は呼び出し側が [canChangeScale] を false にすることで
//   内部の ScaleGestureRecognizer を即座に離脱させる。

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'image_preview_logic.dart';

/// マウスホイール 1 ノッチあたりのズーム倍率。
const double _kWheelZoomStep = 1.18;

/// 慣性スクロールの摩擦係数。
const double _kFrictionDrag = 0.0000135;

class ScaleGatedInteractiveViewer extends StatefulWidget {
  const ScaleGatedInteractiveViewer({
    super.key,
    required this.controller,
    required this.child,
    this.minScale = kPreviewMinScale,
    this.maxScale = kPreviewMaxScale,
    this.canChangeScale = true,
    this.disableScaleGesturesAtMinScale = false,
    this.onScaleChanged,
  });

  final TransformationController controller;
  final Widget child;
  final double minScale;
  final double maxScale;
  final bool canChangeScale;
  final bool disableScaleGesturesAtMinScale;
  final ValueChanged<double>? onScaleChanged;

  @override
  State<ScaleGatedInteractiveViewer> createState() =>
      _ScaleGatedInteractiveViewerState();
}

class _ScaleGatedInteractiveViewerState
    extends State<ScaleGatedInteractiveViewer>
    with TickerProviderStateMixin {
  late final AnimationController _inertiaX;
  late final AnimationController _inertiaY;
  double _lastInertiaX = 0;
  double _lastInertiaY = 0;
  bool _suppressInertia = false;
  bool _applyingInternalUpdate = false;

  Matrix4? _gestureStartMatrix;
  Offset? _gestureStartFocal;
  double _gestureStartScale = kPreviewMinScale;

  Size _viewportSize = Size.zero;
  double _lastNotifiedScale = kPreviewMinScale;
  bool _normalizing = false;

  double get _scale => widget.controller.value.getMaxScaleOnAxis();

  bool get _enableScaleGesture =>
      widget.canChangeScale &&
      !(widget.disableScaleGesturesAtMinScale &&
          _scale <= widget.minScale + 1e-3);

  @override
  void initState() {
    super.initState();
    _lastNotifiedScale = _scale;
    widget.controller.addListener(_onControllerChanged);
    _inertiaX = AnimationController.unbounded(vsync: this)
      ..addListener(_onInertiaXTick);
    _inertiaY = AnimationController.unbounded(vsync: this)
      ..addListener(_onInertiaYTick);
  }

  @override
  void didUpdateWidget(covariant ScaleGatedInteractiveViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _stopInertia();
      _gestureStartMatrix = null;
      _gestureStartFocal = null;
      _lastNotifiedScale = _scale;
    }
    if (oldWidget.canChangeScale && !widget.canChangeScale) {
      _stopInertia();
      _gestureStartMatrix = null;
      _gestureStartFocal = null;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _inertiaX.dispose();
    _inertiaY.dispose();
    super.dispose();
  }

  /// 内部更新による controller 変更かどうかを区別して値を設定する。
  void _setControllerValue(Matrix4 value) {
    _applyingInternalUpdate = true;
    try {
      widget.controller.value = value;
    } finally {
      _applyingInternalUpdate = false;
    }
  }

  void _scheduleUpdate(VoidCallback action) {
    final binding = WidgetsBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => action());
    } else {
      action();
    }
  }

  void _onControllerChanged() {
    if (_normalizing) return;
    // 外部からの controller リセット／変更では進行中の慣性を止める。
    if (!_applyingInternalUpdate) {
      _stopInertia();
    }
    var scale = _scale;
    if (scale <= widget.minScale + 1e-3) {
      if (!widget.controller.value.isIdentity()) {
        _normalizing = true;
        _setControllerValue(Matrix4.identity());
        _normalizing = false;
      }
      scale = widget.minScale;
    }
    var notifyScale = false;
    if ((scale - _lastNotifiedScale).abs() > 1e-6 ||
        (scale == widget.minScale && _lastNotifiedScale != widget.minScale)) {
      _lastNotifiedScale = scale;
      notifyScale = true;
    }
    _scheduleUpdate(() {
      if (!mounted) return;
      if (notifyScale) widget.onScaleChanged?.call(scale);
      setState(() {});
    });
  }

  void _stopInertia() {
    if (_inertiaX.isAnimating || _inertiaY.isAnimating) {
      _suppressInertia = true;
      _inertiaX.stop();
      _inertiaY.stop();
      _inertiaX.value = 0;
      _inertiaY.value = 0;
      _suppressInertia = false;
    }
    _lastInertiaX = 0;
    _lastInertiaY = 0;
  }

  void _startInertia(Offset velocity) {
    if (velocity.dx.abs() < 1 && velocity.dy.abs() < 1) return;
    if (_scale <= widget.minScale + 1e-3) return;
    _stopInertia();
    _lastInertiaX = 0;
    _lastInertiaY = 0;
    _inertiaX.animateWith(FrictionSimulation(_kFrictionDrag, 0, velocity.dx));
    _inertiaY.animateWith(FrictionSimulation(_kFrictionDrag, 0, velocity.dy));
  }

  void _onInertiaXTick() {
    if (_suppressInertia) return;
    final dx = _inertiaX.value - _lastInertiaX;
    _lastInertiaX = _inertiaX.value;
    if (dx != 0) _applyTranslation(Offset(dx, 0));
  }

  void _onInertiaYTick() {
    if (_suppressInertia) return;
    final dy = _inertiaY.value - _lastInertiaY;
    _lastInertiaY = _inertiaY.value;
    if (dy != 0) _applyTranslation(Offset(0, dy));
  }

  void _applyTranslation(Offset delta) {
    _setControllerValue(
      computeClampedTranslateMatrix(
        current: widget.controller.value,
        delta: delta,
        viewportSize: _viewportSize,
        minScale: widget.minScale,
      ),
    );
  }

  void _handlePointerSignal(PointerSignalEvent event, Size viewportSize) {
    final double factor;
    if (event is PointerScrollEvent) {
      final dy = event.scrollDelta.dy;
      if (dy == 0) return;
      final steps = (dy.abs() / 100.0).clamp(0.25, 3.0);
      factor = dy < 0
          ? math.pow(_kWheelZoomStep, steps).toDouble()
          : math.pow(1.0 / _kWheelZoomStep, steps).toDouble();
    } else if (event is PointerScaleEvent) {
      if (event.scale <= 0 || event.scale == 1.0) return;
      factor = event.scale;
    } else {
      return;
    }
    final focalPoint = event.localPosition;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted) return;
      _stopInertia();
      final current = widget.controller.value;
      final currentScale = current.getMaxScaleOnAxis();
      final safeScale = currentScale <= 0 ? widget.minScale : currentScale;
      _setControllerValue(
        computeClampedZoomMatrix(
          current: current,
          focalPoint: focalPoint,
          viewportSize: viewportSize,
          targetScale: safeScale * factor,
          minScale: widget.minScale,
          maxScale: widget.maxScale,
        ),
      );
    });
  }

  void _onScaleStart(ScaleStartDetails details) {
    _stopInertia();
    _gestureStartMatrix = widget.controller.value.clone();
    _gestureStartFocal = details.localFocalPoint;
    final scale = _scale;
    _gestureStartScale = scale <= 0 ? widget.minScale : scale;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final startMatrix = _gestureStartMatrix;
    final startFocal = _gestureStartFocal;
    if (startMatrix == null || startFocal == null) return;
    final startScale = _gestureStartScale <= 0
        ? widget.minScale
        : _gestureStartScale;
    final targetScale = (startScale * details.scale).clamp(
      widget.minScale,
      widget.maxScale,
    );
    if (targetScale <= widget.minScale + 1e-3) {
      if (!widget.controller.value.isIdentity()) {
        _setControllerValue(Matrix4.identity());
      }
      return;
    }
    final startTx = startMatrix.storage[12];
    final startTy = startMatrix.storage[13];
    final sceneX = (startFocal.dx - startTx) / startScale;
    final sceneY = (startFocal.dy - startTy) / startScale;
    var tx = details.localFocalPoint.dx - sceneX * targetScale;
    var ty = details.localFocalPoint.dy - sceneY * targetScale;
    if (_viewportSize.width > 0) {
      final minTx = _viewportSize.width * (1.0 - targetScale);
      tx = tx.clamp(math.min(minTx, 0.0), 0.0);
    }
    if (_viewportSize.height > 0) {
      final minTy = _viewportSize.height * (1.0 - targetScale);
      ty = ty.clamp(math.min(minTy, 0.0), 0.0);
    }
    _setControllerValue(
      Matrix4.diagonal3Values(targetScale, targetScale, 1.0)
        ..setTranslationRaw(tx, ty, 0.0),
    );
  }

  void _onScaleEnd(ScaleEndDetails details) {
    _gestureStartMatrix = null;
    _gestureStartFocal = null;
    _startInertia(details.velocity.pixelsPerSecond);
  }

  void _reclampOnResize(Size newSize) {
    final previous = _viewportSize;
    _viewportSize = newSize;
    if (previous == Size.zero || previous == newSize) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = widget.controller.value;
      final scale = current.getMaxScaleOnAxis();
      if (scale <= widget.minScale + 1e-3) return;
      _setControllerValue(
        computeClampedZoomMatrix(
          current: current,
          focalPoint: Offset(newSize.width / 2, newSize.height / 2),
          viewportSize: newSize,
          targetScale: scale,
          minScale: widget.minScale,
          maxScale: widget.maxScale,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final enableScaleGesture = _enableScaleGesture;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _reclampOnResize(size);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: (event) => _handlePointerSignal(event, size),
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: enableScaleGesture
                ? <Type, GestureRecognizerFactory>{
                    _PinchOrZoomedScaleGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          _PinchOrZoomedScaleGestureRecognizer
                        >(
                          () => _PinchOrZoomedScaleGestureRecognizer(
                            allowSinglePointerPan: () =>
                                _scale > widget.minScale + 1e-3,
                            debugOwner: this,
                          ),
                          (_PinchOrZoomedScaleGestureRecognizer instance) {
                            instance.allowSinglePointerPan = () =>
                                _scale > widget.minScale + 1e-3;
                            instance.onStart = _onScaleStart;
                            instance.onUpdate = _onScaleUpdate;
                            instance.onEnd = _onScaleEnd;
                          },
                        ),
                  }
                : const <Type, GestureRecognizerFactory>{},
            child: ClipRect(
              child: Transform(
                transform: widget.controller.value,
                alignment: Alignment.topLeft,
                child: SizedBox.expand(child: widget.child),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 等倍時は 2 本指以上（ピンチ）のときだけアリーナを受け入れる ScaleGestureRecognizer。
///
/// モバイル等倍時に 1 回の移動量が pan slop を超える速いフリック／上下スワイプが
/// 来ても自ら辞退することで、親の PageView や Dismissible に確実に譲る。
class _PinchOrZoomedScaleGestureRecognizer extends ScaleGestureRecognizer {
  _PinchOrZoomedScaleGestureRecognizer({
    required this.allowSinglePointerPan,
    super.debugOwner,
  });

  bool Function() allowSinglePointerPan;

  @override
  void resolve(GestureDisposition disposition) {
    if (disposition == GestureDisposition.accepted &&
        !allowSinglePointerPan() &&
        pointerCount < 2) {
      super.resolve(GestureDisposition.rejected);
      return;
    }
    super.resolve(disposition);
  }
}
