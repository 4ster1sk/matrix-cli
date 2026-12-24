// 送信待ち添付画像のフルスクリーンプレビュー。

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import 'pending_attachment_preview_logic.dart';
import 'pending_attachment_preview_thumbnails.dart';
import 'pending_attachment_preview_top_bar.dart';
import 'pending_attachment_strip.dart' show isPreviewableImageName;
import 'pending_file.dart';
import 'zoomable_attachment_image.dart';

/// 送信待ち添付画像のフルスクリーンプレビューを開く。
Future<void> showPendingAttachmentPreview(
  BuildContext context, {
  required List<PendingFile> files,
  required PendingFile initialFile,
  required ValueChanged<PendingFile> onRemove,
  PreviewThumbnailZoomBehavior thumbnailZoomBehavior =
      kDefaultPreviewThumbnailZoomBehavior,
  List<Widget> Function(BuildContext, PendingFile)? extraTopActionsBuilder,
}) {
  final images = extractPreviewableImages(files);
  if (images.isEmpty) return Future<void>.value();
  if (!isPreviewableImageName(initialFile.name)) return Future<void>.value();
  final route = ModalRoute.of(context);
  if (route == null || !route.isCurrent) return Future<void>.value();
  final initialIndex = indexOfPendingFile(images, initialFile);
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'pending-attachment-preview'),
      opaque: true,
      transitionDuration: const Duration(milliseconds: 150),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => PendingAttachmentPreview(
        initialFiles: images,
        initialIndex: initialIndex,
        onRemove: onRemove,
        thumbnailZoomBehavior: thumbnailZoomBehavior,
        extraTopActionsBuilder: extraTopActionsBuilder,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class PendingAttachmentPreview extends StatefulWidget {
  const PendingAttachmentPreview({
    super.key,
    required this.initialFiles,
    required this.initialIndex,
    required this.onRemove,
    this.thumbnailZoomBehavior = kDefaultPreviewThumbnailZoomBehavior,
    this.extraTopActionsBuilder,
  });

  final List<PendingFile> initialFiles;
  final int initialIndex;
  final ValueChanged<PendingFile> onRemove;
  final PreviewThumbnailZoomBehavior thumbnailZoomBehavior;
  final List<Widget> Function(BuildContext, PendingFile)?
  extraTopActionsBuilder;

  @override
  State<PendingAttachmentPreview> createState() =>
      _PendingAttachmentPreviewState();
}

class _PendingAttachmentPreviewState extends State<PendingAttachmentPreview> {
  late List<PendingFile> _files;
  late int _index;
  late final PageController _pageController;
  final _imageKeys = <PendingFile, GlobalKey<ZoomableAttachmentImageState>>{};
  bool _thumbnailsVisible = true;
  double _currentScale = kPreviewMinScale;
  bool _isDoubleTap = false;
  int _pointersCount = 0;

  @override
  void initState() {
    super.initState();
    _files = List<PendingFile>.of(widget.initialFiles);
    _index = _files.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _files.length - 1);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  GlobalKey<ZoomableAttachmentImageState> _keyFor(PendingFile file) =>
      _imageKeys.putIfAbsent(
        file,
        () => GlobalKey<ZoomableAttachmentImageState>(),
      );

  void _close() {
    Navigator.of(context).pop();
  }

  PreviewInteractionStateChanged _interactionHandler(
    int pageIndex,
    PendingFile file,
  ) {
    return ({
      required double scale,
      required bool isDoubleTap,
      required int pointersCount,
    }) {
      _onInteractionStateChanged(
        pageIndex: pageIndex,
        file: file,
        scale: scale,
        isDoubleTap: isDoubleTap,
        pointersCount: pointersCount,
      );
    };
  }

  void _onInteractionStateChanged({
    required int pageIndex,
    required PendingFile file,
    required double scale,
    required bool isDoubleTap,
    required int pointersCount,
  }) {
    if (!mounted) return;
    // 非アクティブな旧ページからの通知で現在ページの状態を上書きしない。
    if (pageIndex != _index ||
        pageIndex < 0 ||
        pageIndex >= _files.length ||
        !identical(_files[pageIndex], file)) {
      return;
    }
    final nextVisible = nextThumbnailStripVisibility(
      currentlyVisible: _thumbnailsVisible,
      isZoomed: isPreviewZoomed(scale),
      behavior: widget.thumbnailZoomBehavior,
    );
    if (_currentScale == scale &&
        _isDoubleTap == isDoubleTap &&
        _pointersCount == pointersCount &&
        _thumbnailsVisible == nextVisible) {
      return;
    }
    setState(() {
      _currentScale = scale;
      _isDoubleTap = isDoubleTap;
      _pointersCount = pointersCount;
      _thumbnailsVisible = nextVisible;
    });
  }

  void _onPageChanged(int index) {
    if (_files.isEmpty) return;
    final nextIndex = index.clamp(0, _files.length - 1);
    if (nextIndex == _index) return;
    final oldState = _imageKeys[_files[_index]]?.currentState;
    setState(() {
      _index = nextIndex;
      _currentScale = kPreviewMinScale;
      _isDoubleTap = false;
      _pointersCount = 0;
      _thumbnailsVisible = true;
    });
    oldState?.resetZoom();
  }

  void _goToPage(int target) {
    if (_files.length <= 1) return;
    final clamped = target.clamp(0, _files.length - 1);
    if (clamped == _index) return;
    _pageController.animateToPage(
      clamped,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _removeCurrent() {
    if (_files.isEmpty) return;
    final removed = _files[_index];
    widget.onRemove(removed);
    final remaining = List<PendingFile>.of(_files)..removeAt(_index);
    final nextIndex = nextPreviewIndexAfterRemoval(
      currentIndex: _index,
      remainingCount: remaining.length,
    );
    _imageKeys.remove(removed);
    if (nextIndex == null) {
      Navigator.of(context).pop();
      return;
    }
    final nextFile = remaining[nextIndex];
    setState(() {
      _files = remaining;
      _index = nextIndex;
      _currentScale = kPreviewMinScale;
      _isDoubleTap = false;
      _pointersCount = 0;
      _thumbnailsVisible = true;
    });
    // フレーム前に PageController の位置を新しいインデックスへ同期する。
    // 末尾削除時に範囲外ページが一瞬残るのを防ぐ。
    if (_pageController.hasClients) {
      _pageController.jumpToPage(nextIndex);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(nextIndex);
      }
      _imageKeys[nextFile]?.currentState?.resetZoom();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final compact = isCompactLayout(context);
    final l10n = context.l10n;
    if (_files.isEmpty) {
      return const SizedBox.shrink();
    }
    final current = _files[_index];
    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape): _close,
      if (_files.length > 1) ...{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _goToPage(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _goToPage(_index + 1),
      },
    };

    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.background,
          body: Stack(
            children: [
              Positioned.fill(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _files.length,
                  physics:
                      canSwipePreviewPage(
                        isDoubleTap: _isDoubleTap,
                        scale: _currentScale,
                        pointersCount: _pointersCount,
                      )
                      ? const PageScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, i) {
                    final file = _files[i];
                    return ZoomableAttachmentImage(
                      key: _keyFor(file),
                      file: file,
                      onInteractionStateChanged: _interactionHandler(i, file),
                    );
                  },
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: PendingAttachmentPreviewTopBar(
                  file: current,
                  index: _index,
                  total: _files.length,
                  onClose: _close,
                  onRemove: _removeCurrent,
                  extraActions:
                      widget.extraTopActionsBuilder?.call(context, current) ??
                      const [],
                ),
              ),
              if (!compact && _files.length > 1) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: _buildNavButton(
                      key: const Key('pendingAttachmentPreview.previous'),
                      icon: Icons.chevron_left,
                      tooltip: l10n.chatPendingPreviewPrevious,
                      onPressed: _index > 0
                          ? () => _goToPage(_index - 1)
                          : null,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _buildNavButton(
                      key: const Key('pendingAttachmentPreview.next'),
                      icon: Icons.chevron_right,
                      tooltip: l10n.chatPendingPreviewNext,
                      onPressed: _index < _files.length - 1
                          ? () => _goToPage(_index + 1)
                          : null,
                    ),
                  ),
                ),
              ],
              if (_files.length > 1)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: PendingAttachmentPreviewThumbnailStrip(
                    files: _files,
                    selectedIndex: _index,
                    visible: _thumbnailsVisible,
                    onSelect: _goToPage,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    final colors = context.appColors;
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 22),
      style: IconButton.styleFrom(
        backgroundColor: colors.background.withValues(alpha: 0.72),
        foregroundColor: colors.textStrong,
        disabledForegroundColor: colors.textDim,
        side: BorderSide(color: colors.border),
      ),
    );
  }
}
