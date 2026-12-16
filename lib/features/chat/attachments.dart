// 添付ファイル（画像のプレビュー・ライトボックス、ファイルのダウンロード）。
// 暗号化メディアは SDK の downloadAndDecryptAttachment で復号する。

import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/app.dart';
import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';

final _memCache = <String, Future<Uint8List>>{};

Future<Uint8List> _loadBytes(Event event, {required bool thumbnail}) =>
    _memCache.putIfAbsent('${event.eventId}:$thumbnail', () async {
      final file = await event.downloadAndDecryptAttachment(
        getThumbnail: thumbnail && event.hasThumbnail,
      );
      return file.bytes;
    });

String formatBytes(int? bytes) {
  if (bytes == null) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

class AttachmentView extends StatelessWidget {
  const AttachmentView({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context) {
    final type = event.messageType;
    if (type == MessageTypes.Image || type == MessageTypes.Sticker) {
      return _ImageAttachment(event: event);
    }
    return FileAttachmentCard(event: event);
  }
}

class _ImageAttachment extends StatelessWidget {
  const _ImageAttachment({required this.event});
  final Event event;

  @override
  Widget build(BuildContext context) {
    final info = event.infoMap;
    final w = (info['w'] as num?)?.toDouble();
    final h = (info['h'] as num?)?.toDouble();
    const maxW = 360.0, maxH = 280.0;
    var dw = maxW, dh = 200.0;
    if (w != null && h != null && w > 0 && h > 0) {
      final scale = [maxW / w, maxH / h, 1.0].reduce((a, b) => a < b ? a : b);
      dw = w * scale;
      dh = h * scale;
    }
    return GestureDetector(
      onTap: () => _openLightbox(context, event),
      child: MouseRegion(
        cursor: SystemMouseCursors.zoomIn,
        child: ClipRRect(
          borderRadius: MvRadius.brLg,
          child: Container(
            width: dw,
            height: dh,
            color: context.mvColors.input,
            child: FutureBuilder<Uint8List>(
              future: _loadBytes(event, thumbnail: true),
              builder: (context, snap) {
                if (snap.hasData) {
                  return Image.memory(
                    snap.data!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  );
                }
                if (snap.hasError) {
                  return FileAttachmentCard(event: event, compact: true);
                }
                return const Center(
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

void _openLightbox(BuildContext context, Event event) {
  unawaited(
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xE6000000),
      builder: (context) {
        final l10n = context.l10n;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Center(
                    child: FutureBuilder<Uint8List>(
                      future: _loadBytes(event, thumbnail: false),
                      builder: (context, snap) => snap.hasData
                          ? Image.memory(snap.data!)
                          : const CircularProgressIndicator(),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: l10n.commonSave,
                    onPressed: () => unawaited(saveAttachment(event, l10n)),
                    icon: const Icon(Icons.download),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: l10n.commonClose,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// 添付を保存する（保存先はダイアログで選ぶ）。
Future<void> saveAttachment(Event event, AppLocalizations l10n) async {
  try {
    final file = await event.downloadAndDecryptAttachment();
    final saved = await FilePicker.saveFile(
      dialogTitle: l10n.chatChooseSaveLocation,
      fileName: file.name,
      bytes: file.bytes,
      mimeType: file.mimeType,
    );
    if (saved == null) return;
    rootMessengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(l10n.chatSavedFile(file.name))),
    );
  } catch (e, s) {
    log('chat').warning('添付を保存できません', e, s);
    rootMessengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(l10n.chatSaveFileFailed('$e'))),
    );
  }
}

class FileAttachmentCard extends StatelessWidget {
  const FileAttachmentCard({
    super.key,
    required this.event,
    this.compact = false,
  });
  final Event event;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = event.content.tryGet<String>('filename') ?? event.body;
    final size = formatBytes(event.infoMap['size'] as int?);
    final dims = (event.infoMap['w'] != null && event.infoMap['h'] != null)
        ? '${event.infoMap['w']}×${event.infoMap['h']}'
        : null;
    final meta = [
      ?dims,
      if (size.isNotEmpty) size,
      if (event.isAttachmentEncrypted) l10n.chatEncrypted,
    ].join(' ・ ');
    final icon = switch (event.messageType) {
      MessageTypes.Image => Icons.image_outlined,
      MessageTypes.Audio => Icons.audiotrack,
      MessageTypes.Video => Icons.movie_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.mvColors.cardRaised,
        borderRadius: MvRadius.brLg,
        border: Border.all(
          color: context.mvColors.accent.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: context.mvColors.accentSurface,
              borderRadius: MvRadius.brMd,
            ),
            child: Icon(icon, color: context.mvColors.accentBright, size: 22),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.mvColors.textStrong,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(meta, style: context.mvText.handle),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: l10n.chatDownload,
            onPressed: () => unawaited(saveAttachment(event, l10n)),
            icon: const Icon(Icons.download, size: 18),
          ),
        ],
      ),
    );
  }
}
