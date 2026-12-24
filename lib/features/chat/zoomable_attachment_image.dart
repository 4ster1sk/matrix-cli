// 送信待ち添付画像 1 ページ分のズーム操作（ダブルタップ・ダブルタップ上下スワイプ）。

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import 'pending_attachment_preview_logic.dart';
import 'pending_file.dart';
import 'scale_gated_interactive_viewer.dart';

/// ダブルタップ後の上下ドラッグをスワイプズームとみなす最小移動量（px）。
const double _kDoubleTapSwipeSlop = 4.0;

typedef PreviewInteractionStateChanged = void Function({
  required double scale,
  required bool isDoubleTap,
  required int pointersCount,
});

/// 1 枚の添付画像をフルスクリーンで表示し、ズーム操作を扱う。
class ZoomableAttachmentImage extends ConsumerStatefulWidget {
  const ZoomableAttachmentImage({
    super.key,
    required this.file,
    this.onInteractionStateChanged,
  });

  final PendingFile file;
  final PreviewInteractionStateChanged? onInteractionStateChanged;

  @override
  ConsumerState<ZoomableAttachmentImage> createState() =>
      ZoomableAttachmentImageState();
}

class ZoomableAttachmentImageState
    extends ConsumerState<ZoomableAttachmentImage> {
  final _controller = TransformationController();
  double _scale = kPreviewMinScale;
  bool _isDoubleTap = false;
  int _pointersCount = 0;
  double? _lastScale;
  Offset? _lastTapLocalPosition;
  bool _didSwipeZoom = false;
  Matrix4? _doubleTapStartMatrix;
  Size _viewportSize = Size.zero;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// ズームを等倍に戻す（ページ切替時に親から呼ぶ）。
  void resetZoom() {
    _clearDoubleTapFields();
    _pointersCount = 0;
    if (_isDoubleTap) {
      setState(() => _isDoubleTap = false);
    }
    if (!_controller.value.isIdentity()) {
      _controller.value = Matrix4.identity();
    }
    _scale = kPreviewMinScale;
    _notifyInteraction();
  }

  void _notifyInteraction() {
    widget.onInteractionStateChanged?.call(
      scale: _scale,
      isDoubleTap: _isDoubleTap,
      pointersCount: _pointersCount,
    );
  }

  void _clearDoubleTapFields() {
    _lastScale = null;
    _lastTapLocalPosition = null;
    _didSwipeZoom = false;
    _doubleTapStartMatrix = null;
  }

  void _finishDoubleTapState() {
    _clearDoubleTapFields();
    if (_isDoubleTap) {
      setState(() => _isDoubleTap = false);
    }
    _notifyInteraction();
  }

  void _onScaleChanged(double scale) {
    _scale = scale;
    _notifyInteraction();
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointersCount++;
    // 2 本目の指が触れたらダブルタップ状態を終了し、ピンチ操作や
    // ページスワイプをブロックし続けないようにする。
    if (_pointersCount > 1 && _isDoubleTap) {
      _clearDoubleTapFields();
      setState(() => _isDoubleTap = false);
    }
    _notifyInteraction();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_isDoubleTap || _pointersCount != 1 || _lastTapLocalPosition == null) {
      return;
    }
    final deltaDy = event.localPosition.dy - _lastTapLocalPosition!.dy;
    if (!_didSwipeZoom && deltaDy.abs() <= _kDoubleTapSwipeSlop) return;
    _didSwipeZoom = true;
    final startScale = _lastScale ?? _scale;
    final nextScale = computeDoubleTapSwipeScale(
      startScale: startScale,
      deltaDy: deltaDy,
    );
    final startMatrix = _doubleTapStartMatrix ?? _controller.value;
    _controller.value = computeClampedZoomMatrix(
      current: startMatrix,
      focalPoint: _lastTapLocalPosition!,
      viewportSize: _viewportSize,
      targetScale: nextScale,
    );
  }

  void _endPointerInteraction({required bool decrementPointers}) {
    _pointersCount = decrementPointers ? math.max(0, _pointersCount - 1) : 0;
    if (_isDoubleTap) {
      setState(() => _isDoubleTap = false);
    }
    if (!isPreviewZoomed(_scale) && !_controller.value.isIdentity()) {
      _controller.value = Matrix4.identity();
    }
    _notifyInteraction();
  }

  void _onPointerUp(PointerUpEvent event) {
    _endPointerInteraction(decrementPointers: true);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _endPointerInteraction(decrementPointers: true);
  }

  void _onDoubleTapDown(TapDownDetails details) {
    _lastScale = _scale;
    _lastTapLocalPosition = details.localPosition;
    _didSwipeZoom = false;
    _doubleTapStartMatrix = _controller.value.clone();
    if (!_isDoubleTap) {
      setState(() => _isDoubleTap = true);
    }
    _notifyInteraction();
  }

  void _onDoubleTap() {
    if (_didSwipeZoom) {
      _finishDoubleTapState();
      return;
    }
    final focal =
        _lastTapLocalPosition ??
        Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    if (!isPreviewZoomed(_scale)) {
      _controller.value = computeClampedZoomMatrix(
        current: _controller.value,
        focalPoint: focal,
        viewportSize: _viewportSize,
        targetScale: kPreviewDoubleTapScale,
      );
      _finishDoubleTapState();
    } else {
      resetZoom();
    }
  }

  void _onDoubleTapCancel() {
    // ダブルタップ→上下スワイプ中は DoubleTapGestureRecognizer が移動量で
    // キャンセルされるが、ポインタが離れるまでスワイプズームを継続する。
    if (_isDoubleTap && _pointersCount > 0 && _didSwipeZoom) return;
    // キャンセルはポインタの up/cancel ではないためポインタ数は減らさない。
    _finishDoubleTapState();
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = ref.watch(isDesktopPlatformProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTapDown: _onDoubleTapDown,
            onDoubleTap: _onDoubleTap,
            onDoubleTapCancel: _onDoubleTapCancel,
            child: ScaleGatedInteractiveViewer(
              controller: _controller,
              minScale: kPreviewMinScale,
              maxScale: kPreviewMaxScale,
              canChangeScale: !_isDoubleTap,
              disableScaleGesturesAtMinScale: isDesktop,
              onScaleChanged: _onScaleChanged,
              child: _AttachmentImageContent(file: widget.file),
            ),
          ),
        );
      },
    );
  }
}

class _AttachmentImageContent extends StatelessWidget {
  const _AttachmentImageContent({required this.file});

  final PendingFile file;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Image.memory(
      file.bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_outlined,
              color: colors.textMuted,
              size: 40,
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.chatAttachmentLoadFailed,
              style: TextStyle(fontSize: 13, color: colors.text),
            ),
          ],
        ),
      ),
    );
  }
}
