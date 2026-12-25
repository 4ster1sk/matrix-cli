// 添付画像のライトボックス表示。

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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

typedef AttachmentSaveCallback = Future<void> Function(
  AppLocalizations l10n, {
  bool Function()? isCancelled,
});

/// タイムラインの添付画像プレビューを開く。
Future<void> showAttachmentLightbox(
  BuildContext context, {
  required Event event,
  required AttachmentSaveCallback onSave,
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
  final AttachmentSaveCallback onSave;
  final AttachmentFileLoader fileLoader;

  @override
  State<AttachmentLightbox> createState() => _AttachmentLightboxState();
}

class _AttachmentLightboxState extends State<AttachmentLightbox> {
  late Future<File> _future;
  final _zoomKey = GlobalKey<ZoomableImageViewportState>();
  bool _closing = false;
  bool _saving = false;
  bool _chromeVisible = true;
  int _saveGeneration = 0;
  VoidCallback? _cancelSave;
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
      _cancelCurrentSave(updateUi: false);
      _saving = false;
      _future = widget.fileLoader(widget.event, thumbnail: false);
      _currentScale = kPreviewMinScale;
      _isDoubleTap = false;
      _pointersCount = 0;
      _chromeVisible = true;
    }
  }

  @override
  void dispose() {
    _cancelCurrentSave(updateUi: false);
    super.dispose();
  }

  void _close() {
    if (_closing || !mounted) return;
    _cancelCurrentSave(updateUi: false);
    _closing = true;
    Navigator.of(context).pop();
  }

  void _cancelCurrentSave({bool updateUi = true}) {
    final cancel = _cancelSave;
    _cancelSave = null;
    if (cancel != null) {
      cancel();
    }
    if (updateUi && _saving && mounted) {
      setState(() => _saving = false);
    }
  }

  Future<void> _startSave(AppLocalizations l10n) async {
    if (_saving || !mounted) return;
    final gen = ++_saveGeneration;
    var cancelled = false;
    _cancelSave = () {
      cancelled = true;
    };
    setState(() => _saving = true);
    try {
      await widget.onSave(l10n, isCancelled: () => cancelled || !mounted);
    } finally {
      if (mounted && _saveGeneration == gen) {
        setState(() {
          _saving = false;
          _cancelSave = null;
        });
      }
    }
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

  void _handleImageTap() {
    if (!mounted || _saving || isPreviewZoomed(_currentScale)) return;
    setState(() => _chromeVisible = !_chromeVisible);
  }

  void _retry() {
    _zoomKey.currentState?.resetZoom();
    setState(() {
      _currentScale = kPreviewMinScale;
      _isDoubleTap = false;
      _pointersCount = 0;
      _chromeVisible = true;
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
      enabled: !_saving,
      color: colors.cardRaised,
      icon: Icon(Icons.more_vert, size: 20, color: colors.textStrong),
      onSelected: (action) {
        if (action == _LightboxMenuAction.save) {
          unawaited(_startSave(l10n));
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<_LightboxMenuAction>(
          value: _LightboxMenuAction.save,
          enabled: !_saving,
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
      showTopBar: nextTopBarVisibility(
        isZoomed: isPreviewZoomed(_currentScale),
        chromeVisible: _chromeVisible,
      ),
      canVerticalDismiss:
          !_saving &&
          canSwipePreviewPage(
            isDoubleTap: _isDoubleTap,
            scale: _currentScale,
            pointersCount: _pointersCount,
          ),
      extraShortcuts: {
        if (_saving)
          const SingleActivator(LogicalKeyboardKey.escape): _cancelCurrentSave,
      },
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
              onTap: _handleImageTap,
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
      overlays: [
        if (_saving)
          Positioned.fill(
            child: _LightboxSavingOverlay(onCancel: _cancelCurrentSave),
          ),
      ],
    );
  }
}

class _LightboxSavingOverlay extends StatelessWidget {
  const _LightboxSavingOverlay({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    return GestureDetector(
      key: const Key('attachmentLightbox.savingOverlay'),
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: ColoredBox(
        color: colors.background.withValues(alpha: 0.65),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 36,
                  vertical: 34,
                ),
                decoration: BoxDecoration(
                  color: colors.cardRaised,
                  borderRadius: MvRadius.brCard,
                  border: Border.all(color: colors.border),
                  boxShadow: [
                    BoxShadow(
                      color: colors.shadow,
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox.square(
                      dimension: 38,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      l10n.chatSavingFile,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colors.textStrong,
                      ),
                    ),
                    const SizedBox(height: 28),
                    OutlinedButton(
                      key: const Key('attachmentLightbox.cancelSave'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(148, 42),
                      ),
                      onPressed: onCancel,
                      child: Text(l10n.commonCancel),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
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
