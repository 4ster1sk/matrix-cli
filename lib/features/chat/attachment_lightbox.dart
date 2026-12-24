// 添付画像のライトボックス表示。

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../l10n/generated/app_localizations.dart';
import 'attachment_cache.dart';
import 'attachments.dart' show formatBytes, imageAttachmentByteSize;
import 'image_preview_logic.dart';
import 'image_preview_scaffold.dart';
import 'image_preview_top_bar.dart';
import 'zoomable_image_viewport.dart';

typedef AttachmentFileLoader = Future<File> Function(
  Event event, {
  required bool thumbnail,
  bool forceRefresh,
});

/// タイムラインの添付画像プレビューを開く。
Future<void> showAttachmentLightbox(
  BuildContext context, {
  required Event event,
  required void Function(AppLocalizations l10n) onSave,
  AttachmentFileLoader fileLoader = loadAttachmentFile,
}) => pushImagePreviewRoute(
  context,
  routeName: 'attachment-lightbox',
  builder: (_) =>
      AttachmentLightbox(event: event, onSave: onSave, fileLoader: fileLoader),
);

enum _LightboxMenuAction { save }

class AttachmentLightbox extends StatefulWidget {
  const AttachmentLightbox({
    super.key,
    required this.event,
    required this.onSave,
    this.fileLoader = loadAttachmentFile,
  });

  final Event event;
  final void Function(AppLocalizations l10n) onSave;
  final AttachmentFileLoader fileLoader;

  @override
  State<AttachmentLightbox> createState() => _AttachmentLightboxState();
}

class _AttachmentLightboxState extends State<AttachmentLightbox> {
  late Future<File> _future;
  final _zoomKey = GlobalKey<ZoomableImageViewportState>();
  bool _closing = false;
  double _currentScale = kPreviewMinScale;
  bool _isDoubleTap = false;
  int _pointersCount = 0;

  @override
  void initState() {
    super.initState();
    _future = widget.fileLoader(widget.event, thumbnail: false);
  }

  @override
  void didUpdateWidget(covariant AttachmentLightbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.event.eventId != oldWidget.event.eventId) {
      _future = widget.fileLoader(widget.event, thumbnail: false);
      _currentScale = kPreviewMinScale;
      _isDoubleTap = false;
      _pointersCount = 0;
    }
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  void _onInteractionStateChanged({
    required double scale,
    required bool isDoubleTap,
    required int pointersCount,
  }) {
    if (!mounted) return;
    if (_currentScale == scale &&
        _isDoubleTap == isDoubleTap &&
        _pointersCount == pointersCount) {
      return;
    }
    setState(() {
      _currentScale = scale;
      _isDoubleTap = isDoubleTap;
      _pointersCount = pointersCount;
    });
  }

  void _retry() {
    _zoomKey.currentState?.resetZoom();
    setState(() {
      _currentScale = kPreviewMinScale;
      _isDoubleTap = false;
      _pointersCount = 0;
      _future = widget.fileLoader(
        widget.event,
        thumbnail: false,
        forceRefresh: true,
      );
    });
  }

  Widget _buildMenuButton(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    return PopupMenuButton<_LightboxMenuAction>(
      key: const Key('imagePreview.menu'),
      tooltip: l10n.chatImagePreviewMenu,
      color: colors.cardRaised,
      icon: Icon(Icons.more_vert, size: 20, color: colors.textStrong),
      onSelected: (action) {
        if (action == _LightboxMenuAction.save) widget.onSave(l10n);
      },
      itemBuilder: (context) => [
        PopupMenuItem<_LightboxMenuAction>(
          value: _LightboxMenuAction.save,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.download, size: 18, color: colors.text),
              const SizedBox(width: 8),
              Text(
                l10n.commonSave,
                style: TextStyle(fontSize: 13, color: colors.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final filename = event.content.tryGet<String>('filename');
    final title = filename == null || filename.isEmpty ? event.body : filename;
    final sizeText = formatBytes(
      imageAttachmentByteSize(event, thumbnail: false),
    );

    return ImagePreviewScaffold(
      onClose: _close,
      canVerticalDismiss: canSwipePreviewPage(
        isDoubleTap: _isDoubleTap,
        scale: _currentScale,
        pointersCount: _pointersCount,
      ),
      topBarBuilder: (context, close) => ImagePreviewTopBar(
        title: title,
        sizeText: sizeText,
        onClose: close,
        menuButton: _buildMenuButton(context),
      ),
      body: FutureBuilder<File>(
        key: ValueKey<Object>((widget.event.eventId, _future)),
        future: _future,
        builder: (context, snap) {
          if (snap.hasData) {
            return ZoomableImageViewport(
              key: _zoomKey,
              onInteractionStateChanged: _onInteractionStateChanged,
              child: Image.file(
                snap.data!,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    Center(child: _LightboxLoadError(onRetry: _retry)),
              ),
            );
          }
          if (snap.hasError) {
            return Center(child: _LightboxLoadError(onRetry: _retry));
          }
          return const Center(child: CircularProgressIndicator());
        },
      ),
    );
  }
}

class _LightboxLoadError extends StatelessWidget {
  const _LightboxLoadError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.cardRaised,
        borderRadius: MvRadius.brLg,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: colors.textMuted, size: 32),
          const SizedBox(height: 12),
          Text(
            l10n.chatAttachmentLoadFailed,
            style: TextStyle(fontSize: 13, color: colors.text),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(l10n.chatAttachmentRetry),
          ),
        ],
      ),
    );
  }
}
