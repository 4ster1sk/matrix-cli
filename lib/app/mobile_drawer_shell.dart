// モバイル向けの左右ドロワーシェル。
//
// body の外側（親）で横ドラッグを受け取ることで、body 内の横スクロール可能な
// リストが GestureArena で先に登録されて勝利し、ドロワースワイプと競合しない
// ようにする。横スクロールできない領域では親が勝ってドロワーを開く。

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';

const double _kMinFlingVelocity = 365.0;
const Duration _kBaseSettleDuration = Duration(milliseconds: 246);
const double _kDefaultDrawerWidth = 304.0;
const double _kScrimOpacity = 0.32;

enum _DrawerSide { start, end }

/// 指追従アニメーション付きの左右ドロワーシェル。
///
/// モバイルプラットフォームでは画面の横スクロール領域以外のどこからでも
/// 横ドラッグで左右のドロワーを開閉できる。デスクトップではボタン操作のみ。
class MobileDrawerShell extends StatefulWidget {
  const MobileDrawerShell({
    super.key,
    required this.body,
    this.drawer,
    this.endDrawer,
    this.drawerWidth,
    this.endDrawerWidth,
    this.scrimColor,
    this.onEndDrawerDismissed,
  });

  final Widget body;
  final Widget? drawer;
  final Widget? endDrawer;
  final double? drawerWidth;
  final double? endDrawerWidth;
  final Color? scrimColor;

  /// 右ドロワーが完全に閉じ切ったときだけ呼ばれる。
  final VoidCallback? onEndDrawerDismissed;

  @override
  MobileDrawerShellState createState() => MobileDrawerShellState();
}

class MobileDrawerShellState extends State<MobileDrawerShell>
    with TickerProviderStateMixin {
  late final AnimationController _drawerController;
  late final AnimationController _endDrawerController;
  final FocusScopeNode _drawerFocusScopeNode = FocusScopeNode();
  final FocusScopeNode _endFocusScopeNode = FocusScopeNode();
  final GlobalKey _drawerKey = GlobalKey();
  final GlobalKey _endDrawerKey = GlobalKey();

  LocalHistoryEntry? _historyEntry;
  _DrawerSide? _historyEntrySide;
  bool _removingHistoryEntry = false;

  _DrawerSide? _dragSide;
  bool _dragDecided = false;
  bool _endDrawerWasOpen = false;
  bool _suppressAnimationTick = false;

  @override
  void initState() {
    super.initState();
    _drawerController =
        AnimationController(duration: _kBaseSettleDuration, vsync: this)
          ..addListener(_handleAnimationTick)
          ..addStatusListener(_handleDrawerStatus);
    _endDrawerController =
        AnimationController(duration: _kBaseSettleDuration, vsync: this)
          ..addListener(_handleAnimationTick)
          ..addStatusListener(_handleEndDrawerStatus);
  }

  @override
  void didUpdateWidget(covariant MobileDrawerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drawer == null && oldWidget.drawer != null) {
      if (_dragSide == _DrawerSide.start) {
        _dragSide = null;
        _dragDecided = true;
      }
      _removeHistoryEntry(side: _DrawerSide.start);
      _resetController(_drawerController);
    }
    if (widget.endDrawer == null && oldWidget.endDrawer != null) {
      if (_dragSide == _DrawerSide.end) {
        _dragSide = null;
        _dragDecided = true;
      }
      _removeHistoryEntry(side: _DrawerSide.end);
      _resetController(_endDrawerController);
      _maybeNotifyEndDrawerDismissed();
    }
  }

  @override
  void dispose() {
    _removeHistoryEntry();
    _drawerController.dispose();
    _endDrawerController.dispose();
    _drawerFocusScopeNode.dispose();
    _endFocusScopeNode.dispose();
    super.dispose();
  }

  /// 左ドロワーが開いている（またはアニメーション中）か。
  bool get isDrawerOpen => !_drawerController.isDismissed;

  /// 右ドロワーが開いている（またはアニメーション中）か。
  bool get isEndDrawerOpen => !_endDrawerController.isDismissed;

  void openDrawer() {
    if (widget.drawer == null) return;
    if (!_endDrawerController.isDismissed) {
      _closeSide(_DrawerSide.end);
    }
    _openSide(_DrawerSide.start);
  }

  void closeDrawer() {
    if (_drawerController.isDismissed) return;
    _closeSide(_DrawerSide.start);
  }

  void openEndDrawer() {
    if (widget.endDrawer == null) return;
    if (!_drawerController.isDismissed) {
      _closeSide(_DrawerSide.start);
    }
    _openSide(_DrawerSide.end);
  }

  void closeEndDrawer() {
    if (_endDrawerController.isDismissed) return;
    _closeSide(_DrawerSide.end);
  }

  AnimationController _controllerFor(_DrawerSide side) =>
      side == _DrawerSide.start ? _drawerController : _endDrawerController;

  double _widthFor(_DrawerSide side) {
    final key = side == _DrawerSide.start ? _drawerKey : _endDrawerKey;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size.width > 0) {
      return box.size.width;
    }
    return (side == _DrawerSide.start
            ? widget.drawerWidth
            : widget.endDrawerWidth) ??
        _kDefaultDrawerWidth;
  }

  double _directionFactorFor(_DrawerSide side) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    return switch ((side, ltr)) {
      (_DrawerSide.start, true) => 1.0,
      (_DrawerSide.start, false) => -1.0,
      (_DrawerSide.end, true) => -1.0,
      (_DrawerSide.end, false) => 1.0,
    };
  }

  void _resetController(AnimationController controller) {
    if (controller.isDismissed) return;
    _suppressAnimationTick = true;
    try {
      controller.reset();
    } finally {
      _suppressAnimationTick = false;
    }
  }

  void _handleAnimationTick() {
    if (mounted && !_suppressAnimationTick) setState(() {});
  }

  void _handleDrawerStatus(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.forward:
        _ensureHistoryEntry(_DrawerSide.start);
      case AnimationStatus.dismissed:
        _removeHistoryEntry(side: _DrawerSide.start);
      case AnimationStatus.reverse:
      case AnimationStatus.completed:
        break;
    }
  }

  void _handleEndDrawerStatus(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.forward:
        _endDrawerWasOpen = true;
        _ensureHistoryEntry(_DrawerSide.end);
      case AnimationStatus.dismissed:
        _removeHistoryEntry(side: _DrawerSide.end);
        if (_dragSide == null) _maybeNotifyEndDrawerDismissed();
      case AnimationStatus.reverse:
      case AnimationStatus.completed:
        break;
    }
  }

  void _maybeNotifyEndDrawerDismissed() {
    if (!_endDrawerWasOpen) return;
    if (_endDrawerController.isAnimating || !_endDrawerController.isDismissed) {
      return;
    }
    _endDrawerWasOpen = false;
    final callback = widget.onEndDrawerDismissed;
    if (callback == null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_endDrawerController.isDismissed || _endDrawerWasOpen) return;
        widget.onEndDrawerDismissed?.call();
      });
    } else {
      callback();
    }
  }

  void _ensureHistoryEntry(_DrawerSide side) {
    if (_historyEntry != null) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    final entry = LocalHistoryEntry(
      onRemove: _handleHistoryEntryRemoved,
      impliesAppBarDismissal: false,
    );
    _historyEntry = entry;
    _historyEntrySide = side;
    route.addLocalHistoryEntry(entry);
    final focusNode = side == _DrawerSide.start
        ? _drawerFocusScopeNode
        : _endFocusScopeNode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_controllerFor(side).isDismissed || focusNode.context == null) return;
      FocusScope.of(context).setFirstFocus(focusNode);
    });
  }

  void _removeHistoryEntry({_DrawerSide? side}) {
    final entry = _historyEntry;
    if (entry == null) return;
    if (side != null && _historyEntrySide != side) return;
    _historyEntry = null;
    _historyEntrySide = null;
    _removingHistoryEntry = true;
    try {
      entry.remove();
    } finally {
      _removingHistoryEntry = false;
    }
  }

  void _handleHistoryEntryRemoved() {
    final side = _historyEntrySide;
    _historyEntry = null;
    _historyEntrySide = null;
    if (_removingHistoryEntry || !mounted) return;
    if (side == _DrawerSide.end) {
      closeEndDrawer();
    } else if (side == _DrawerSide.start) {
      closeDrawer();
    }
  }

  void _openSide(_DrawerSide side, {double velocity = 1.0}) {
    if (side == _DrawerSide.end) _endDrawerWasOpen = true;
    _ensureHistoryEntry(side);
    _controllerFor(side).fling(velocity: velocity);
  }

  void _closeSide(_DrawerSide side, {double velocity = -1.0}) {
    final controller = _controllerFor(side);
    if (controller.isDismissed) return;
    _removeHistoryEntry(side: side);
    controller.fling(velocity: velocity);
  }

  _DrawerSide? get _visibleSide {
    final startVisible = !_drawerController.isDismissed;
    final endVisible = !_endDrawerController.isDismissed;
    if (startVisible && endVisible) {
      if (_historyEntrySide != null) return _historyEntrySide;
      return _drawerController.value >= _endDrawerController.value
          ? _DrawerSide.start
          : _DrawerSide.end;
    }
    if (startVisible) return _DrawerSide.start;
    if (endVisible) return _DrawerSide.end;
    return null;
  }

  void _handleDragStart(DragStartDetails details) {
    _dragDecided = false;
    _dragSide = null;
    final active = _visibleSide;
    if (active == null) return;
    _dragSide = active;
    _dragDecided = true;
    _controllerFor(active).stop();
    _ensureHistoryEntry(active);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta;
    if (delta == null || delta == 0) return;
    if (!_dragDecided) {
      _dragDecided = true;
      final active = _visibleSide;
      if (active != null) {
        _dragSide = active;
        _controllerFor(active).stop();
        _ensureHistoryEntry(active);
      } else {
        final ltr = Directionality.of(context) == TextDirection.ltr;
        final opensStart = ltr ? delta > 0 : delta < 0;
        final side = opensStart ? _DrawerSide.start : _DrawerSide.end;
        final hasDrawer = side == _DrawerSide.start
            ? widget.drawer != null
            : widget.endDrawer != null;
        if (!hasDrawer) return;
        _dragSide = side;
        _ensureHistoryEntry(side);
        if (side == _DrawerSide.end) _endDrawerWasOpen = true;
      }
    }
    final side = _dragSide;
    if (side == null) return;
    final controller = _controllerFor(side);
    final width = _widthFor(side);
    if (width <= 0) return;
    controller.value += delta / width * _directionFactorFor(side);
    if (controller.value > 0) {
      _ensureHistoryEntry(side);
    } else {
      _removeHistoryEntry(side: side);
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    final side = _dragSide;
    _dragSide = null;
    _dragDecided = false;
    if (side == null) return;
    final controller = _controllerFor(side);
    if (!controller.isDismissed) {
      final width = _widthFor(side);
      final xVelocity = details.velocity.pixelsPerSecond.dx;
      if (width > 0 && xVelocity.abs() >= _kMinFlingVelocity) {
        final visualVelocity = xVelocity / width * _directionFactorFor(side);
        if (visualVelocity > 0) {
          _openSide(side, velocity: visualVelocity);
        } else {
          _closeSide(side, velocity: visualVelocity);
        }
      } else if (controller.value < 0.5) {
        _closeSide(side);
      } else {
        _openSide(side);
      }
    }
    if (side == _DrawerSide.end) _maybeNotifyEndDrawerDismissed();
  }

  void _handleDragCancel() {
    final side = _dragSide;
    _dragSide = null;
    _dragDecided = false;
    if (side == null) return;
    final controller = _controllerFor(side);
    if (!controller.isDismissed && !controller.isAnimating) {
      if (controller.value < 0.5) {
        _closeSide(side);
      } else {
        _openSide(side);
      }
    }
    if (side == _DrawerSide.end) _maybeNotifyEndDrawerDismissed();
  }

  Map<Type, GestureRecognizerFactory> _buildGestures(BuildContext context) {
    final platform = Theme.of(context).platform;
    final dragEnabled =
        platform == TargetPlatform.android ||
        platform == TargetPlatform.iOS ||
        platform == TargetPlatform.fuchsia;
    if (!dragEnabled) return const <Type, GestureRecognizerFactory>{};
    return <Type, GestureRecognizerFactory>{
      HorizontalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            () => HorizontalDragGestureRecognizer(debugOwner: this),
            (recognizer) {
              recognizer
                ..dragStartBehavior = DragStartBehavior.start
                ..onStart = _handleDragStart
                ..onUpdate = _handleDragUpdate
                ..onEnd = _handleDragEnd
                ..onCancel = _handleDragCancel;
            },
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final showStart = !_drawerController.isDismissed && widget.drawer != null;
    final showEnd =
        !_endDrawerController.isDismissed && widget.endDrawer != null;
    final endOnTop = _historyEntrySide == _DrawerSide.end;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: _buildGestures(context),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.body,
          if (!endOnTop && showEnd) _buildOverlay(context, _DrawerSide.end),
          if (showStart) _buildOverlay(context, _DrawerSide.start),
          if (endOnTop && showEnd) _buildOverlay(context, _DrawerSide.end),
        ],
      ),
    );
  }

  Widget _buildOverlay(BuildContext context, _DrawerSide side) {
    final controller = _controllerFor(side);
    final isStart = side == _DrawerSide.start;
    final drawer = isStart ? widget.drawer! : widget.endDrawer!;
    final width = isStart ? widget.drawerWidth : widget.endDrawerWidth;
    final l10n = MaterialLocalizations.of(context);
    final baseScrim =
        widget.scrimColor ??
        DrawerTheme.of(context).scrimColor ??
        Theme.of(context).colorScheme.scrim.withValues(alpha: _kScrimOpacity);
    final effectiveScrimColor = baseScrim.withValues(
      alpha: baseScrim.a * controller.value,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        BlockSemantics(
          child: ExcludeSemantics(
            excluding: Theme.of(context).platform == TargetPlatform.android,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isStart ? closeDrawer : closeEndDrawer,
              child: Semantics(
                label: l10n.modalBarrierDismissLabel,
                child: ColoredBox(color: effectiveScrimColor),
              ),
            ),
          ),
        ),
        Align(
          alignment: isStart
              ? AlignmentDirectional.centerStart
              : AlignmentDirectional.centerEnd,
          child: Align(
            alignment: isStart
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            widthFactor: controller.value,
            child: RepaintBoundary(
              child: Semantics(
                explicitChildNodes: true,
                role: SemanticsRole.dialog,
                child: FocusScope(
                  key: isStart ? _drawerKey : _endDrawerKey,
                  node: isStart ? _drawerFocusScopeNode : _endFocusScopeNode,
                  child: SizedBox(width: width, child: drawer),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
