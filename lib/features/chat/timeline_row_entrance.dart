// タイムライン新規行の出現アニメーション。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 新規タイムライン行の出現アニメーション時間。
const kTimelineEntranceDuration = Duration(milliseconds: 220);

/// 新規到着したタイムライン行を下から滑らかにせり上げて表示するラッパー。
///
/// - アニメーション対象外（[animate] が `false`）または OS のアニメーション無効化時は
///   [child] をそのまま返し、余分なラッパーを積まない。
/// - アニメーションを開始した行は完了後も同一のウィジェットツリー構造を維持しつつ
///   `ClipRect.clipBehavior` を [Clip.none]、`Align.heightFactor` を `null` に
///   切り替える。これにより完了時に `MessageTile` / `MarkdownBody` / 画像添付の
///   [State] が破棄・再生成されるのを防ぎつつ、`HoverToolbar` が上にはみ出しても
///   クリップされない状態を保つ。
class TimelineRowEntrance extends StatefulWidget {
  const TimelineRowEntrance({
    super.key,
    required this.animate,
    required this.child,
    this.onCompleted,
  });

  final bool animate;
  final Widget child;
  final VoidCallback? onCompleted;

  @override
  State<TimelineRowEntrance> createState() => _TimelineRowEntranceState();
}

class _TimelineRowEntranceState extends State<TimelineRowEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  CurvedAnimation? _size;
  CurvedAnimation? _opacity;
  Animation<Offset>? _slide;
  bool _animating = false;
  bool _completedNotified = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      if (_animating) {
        _finishImmediately();
      } else if (widget.animate) {
        _notifyCompleted();
      }
      return;
    }
    if (widget.animate && !_completedNotified && _controller == null) {
      _startAnimation();
    }
  }

  @override
  void didUpdateWidget(TimelineRowEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate && _animating) {
      _finishImmediately();
    }
  }

  void _startAnimation() {
    final controller = AnimationController(
      vsync: this,
      duration: kTimelineEntranceDuration,
    );
    final size = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );
    final opacity = CurvedAnimation(
      parent: controller,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );
    final slide = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(size);

    _controller = controller;
    _size = size;
    _opacity = opacity;
    _slide = slide;
    _animating = true;

    controller.addStatusListener(_onStatusChanged);
    controller.forward();
  }

  void _finishImmediately() {
    final controller = _controller;
    if (controller != null && controller.value < 1.0) {
      controller.value = 1.0;
    }
    _animating = false;
    _notifyCompleted();
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _notifyCompleted();
    if (mounted && _animating) {
      setState(() => _animating = false);
    }
  }

  void _notifyCompleted() {
    if (_completedNotified) return;
    _completedNotified = true;
    widget.onCompleted?.call();
  }

  @override
  void dispose() {
    _size?.dispose();
    _opacity?.dispose();
    _controller?.removeStatusListener(_onStatusChanged);
    _controller?.dispose();
    if (widget.animate || _animating) {
      _notifyCompleted();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller == null) {
      return widget.child;
    }
    // 完了後もツリー構造を変えずに Clip.none / heightFactor: null へ切り替えることで、
    // child 側の State 破棄（Markdown 再パースや画像スピナーのチラつき）を防ぎつつ
    // HoverToolbar の上はみ出しクリップも解消する。
    return ClipRect(
      clipBehavior: _animating ? Clip.hardEdge : Clip.none,
      child: AnimatedBuilder(
        animation: _size!,
        builder: (context, child) => Align(
          alignment: Alignment.topCenter,
          heightFactor: _animating ? math.max(_size!.value, 0.0) : null,
          child: child,
        ),
        child: FadeTransition(
          opacity: _opacity!,
          child: SlideTransition(
            position: _slide!,
            child: RepaintBoundary(child: widget.child),
          ),
        ),
      ),
    );
  }
}
