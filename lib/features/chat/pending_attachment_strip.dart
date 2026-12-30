// 送信待ち添付ファイルの横スクロール 1 行タイル表示。

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../settings/general_settings.dart';
import 'pending_attachment_randomize_button.dart';
import 'pending_file.dart';
import 'random_file_name.dart';

const _previewableImageExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
};

const _videoExtensions = {'.mp4', '.mov', '.webm', '.mkv', '.avi', '.m4v'};

const _audioExtensions = {
  '.mp3',
  '.wav',
  '.ogg',
  '.flac',
  '.m4a',
  '.opus',
  '.aac',
};

const _documentExtensions = {
  '.pdf',
  '.txt',
  '.md',
  '.csv',
  '.json',
  '.doc',
  '.docx',
};

/// `name` の拡張子が `Image.memory` で表示を試みる画像形式か。
bool isPreviewableImageName(String name) =>
    _previewableImageExtensions.contains(p.extension(name).toLowerCase());

/// 拡張子に応じた非対応ファイル用のアイコン。
IconData pendingFileIcon(String name) {
  final ext = p.extension(name).toLowerCase();
  if (_videoExtensions.contains(ext)) return Icons.movie_outlined;
  if (_audioExtensions.contains(ext)) return Icons.audiotrack;
  if (_documentExtensions.contains(ext)) return Icons.description_outlined;
  return Icons.insert_drive_file_outlined;
}

/// 送信待ち添付ファイルを横スクロール 1 行のタイルで並べる。
class PendingAttachmentStrip extends StatelessWidget {
  const PendingAttachmentStrip({
    super.key,
    required this.files,
    required this.onRemove,
    this.onTapImage,
    this.randomFileNameMode = RandomFileNameMode.none,
    this.onToggleRandomFileName,
    this.enabled = true,
  });

  final List<PendingFile> files;
  final ValueChanged<PendingFile> onRemove;
  final ValueChanged<PendingFile>? onTapImage;

  /// ファイル名をランダム化するグローバル設定。
  final RandomFileNameMode randomFileNameMode;

  /// 添付ごとのランダム名トグルが押されたときに呼ばれる。null なら表示しない。
  final ValueChanged<PendingFile>? onToggleRandomFileName;

  /// ランダム名トグルを操作可能にするか。送信中は無効化する。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < files.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              PendingAttachmentTile(
                key: ObjectKey(files[i]),
                index: i,
                file: files[i],
                onRemove: () => onRemove(files[i]),
                onTap: onTapImage == null ? null : () => onTapImage!(files[i]),
                randomFileNameMode: randomFileNameMode,
                onToggleRandomFileName: onToggleRandomFileName == null
                    ? null
                    : () => onToggleRandomFileName!(files[i]),
                randomNameEnabled: enabled,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 72×72 px の添付ファイルタイル。
///
/// 画像はサムネイルをカバー表示し、それ以外やデコード失敗時は
/// 種類別のアイコンのみを中央に表示する（ファイル名・容量は表示しない）。
class PendingAttachmentTile extends StatelessWidget {
  const PendingAttachmentTile({
    super.key,
    required this.file,
    required this.onRemove,
    this.index,
    this.onTap,
    this.randomFileNameMode = RandomFileNameMode.none,
    this.onToggleRandomFileName,
    this.randomNameEnabled = true,
  });

  final PendingFile file;
  final VoidCallback onRemove;
  final int? index;
  final VoidCallback? onTap;

  /// ファイル名をランダム化するグローバル設定。
  final RandomFileNameMode randomFileNameMode;

  /// 添付ごとのランダム名トグルが押されたときに呼ばれる。null なら表示しない。
  final VoidCallback? onToggleRandomFileName;

  /// ランダム名トグルを操作可能にするか。
  final bool randomNameEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final randomizeActive = shouldRandomizeFileName(
      mode: randomFileNameMode,
      name: file.name,
      bytes: file.bytes,
      override: file.randomizeFileNameOverride,
    );

    final fallback = Center(
      child: Icon(
        pendingFileIcon(file.name),
        size: 28,
        color: colors.textMuted,
      ),
    );
    return SizedBox.square(
      dimension: 72,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _wrapPreviewTap(
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.cardRaised,
                borderRadius: MvRadius.brMd,
              ),
              child: isPreviewableImageName(file.name)
                  ? ClipRRect(
                      borderRadius: MvRadius.brMd,
                      child: Image.memory(
                        file.bytes,
                        fit: BoxFit.cover,
                        width: 72,
                        height: 72,
                        cacheWidth: 144,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => fallback,
                      ),
                    )
                  : fallback,
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: MvRadius.brMd,
                border: Border.all(color: colors.borderStrong),
              ),
            ),
          ),
          if (onToggleRandomFileName != null)
            Positioned(
              top: 0,
              left: 0,
              child: PendingAttachmentRandomizeButton(
                buttonKey: index != null
                    ? Key('composer.pendingAttachment.randomName.$index')
                    : null,
                semanticsKey: index != null
                    ? Key(
                        'composer.pendingAttachment.randomName.semantics.$index',
                      )
                    : null,
                active: randomizeActive,
                enabled: randomNameEnabled,
                tooltip: randomizeActive
                    ? context.l10n.chatRandomFileNameOn
                    : context.l10n.chatRandomFileNameOff,
                onTap: onToggleRandomFileName!,
              ),
            ),
          Positioned(
            top: 4,
            right: 4,
            child: _RemoveAttachmentButton(
              buttonKey: index != null
                  ? Key('composer.pendingAttachment.remove.$index')
                  : null,
              onTap: onRemove,
            ),
          ),
        ],
      ),
    );
  }

  Widget _wrapPreviewTap(Widget child) {
    final onTap = this.onTap;
    if (!isPreviewableImageName(file.name) || onTap == null) {
      return Semantics(label: file.name, child: child);
    }
    return Semantics(
      key: index != null ? Key('composer.pendingAttachment.tile.$index') : null,
      button: true,
      label: file.name,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class _RemoveAttachmentButton extends StatelessWidget {
  const _RemoveAttachmentButton({required this.onTap, this.buttonKey});

  final VoidCallback onTap;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Tooltip(
      message: MaterialLocalizations.of(context).deleteButtonTooltip,
      child: Material(
        color: colors.background.withValues(alpha: 0.82),
        shape: CircleBorder(side: BorderSide(color: colors.borderStrong)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: buttonKey,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 20,
            child: Icon(Icons.close, size: 12, color: colors.textStrong),
          ),
        ),
      ),
    );
  }
}
