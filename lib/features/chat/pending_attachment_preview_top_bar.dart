// 送信待ち添付画像プレビューの上部固定バー。

import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import 'attachments.dart' show formatBytes;
import 'pending_file.dart';

enum _PreviewMenuAction { remove }

/// プレビュー上部の固定バー（閉じる・ファイル情報・将来のアクション・メニュー）。
class PendingAttachmentPreviewTopBar extends StatelessWidget {
  const PendingAttachmentPreviewTopBar({
    super.key,
    required this.file,
    required this.index,
    required this.total,
    required this.onClose,
    required this.onRemove,
    this.extraActions = const [],
  });

  final PendingFile file;
  final int index;
  final int total;
  final VoidCallback onClose;
  final VoidCallback onRemove;
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final compact = isCompactLayout(context);
    final l10n = context.l10n;
    final sizeText = formatBytes(file.bytes.length);

    final closeButton = IconButton(
      key: const Key('pendingAttachmentPreview.close'),
      tooltip: l10n.commonClose,
      onPressed: onClose,
      visualDensity: VisualDensity.compact,
      icon: Icon(Icons.close, size: 20, color: colors.textStrong),
    );

    final menuButton = PopupMenuButton<_PreviewMenuAction>(
      key: const Key('pendingAttachmentPreview.menu'),
      tooltip: l10n.chatPendingPreviewMenu,
      color: colors.cardRaised,
      icon: Icon(Icons.more_vert, size: 20, color: colors.textStrong),
      onSelected: (action) {
        if (action == _PreviewMenuAction.remove) onRemove();
      },
      itemBuilder: (context) => [
        PopupMenuItem<_PreviewMenuAction>(
          value: _PreviewMenuAction.remove,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline, size: 18, color: colors.danger),
              const SizedBox(width: 8),
              Text(
                l10n.chatPendingPreviewRemove,
                style: TextStyle(fontSize: 13, color: colors.danger),
              ),
            ],
          ),
        ),
      ],
    );

    final children = <Widget>[
      closeButton,
      if (compact)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  total > 1 ? '${index + 1} / $total ・ $sizeText' : sizeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                ),
              ],
            ),
          ),
        )
      else ...[
        if (total > 1) ...[
          const SizedBox(width: 4),
          _TopBarPill(text: '${index + 1} / $total'),
        ],
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            file.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.textStrong,
            ),
          ),
        ),
        const SizedBox(width: 8),
        _TopBarPill(text: sizeText),
      ],
      ...extraActions,
      menuButton,
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background.withValues(alpha: 0.94),
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: children),
          ),
        ),
      ),
    );
  }
}

class _TopBarPill extends StatelessWidget {
  const _TopBarPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.cardRaised,
        borderRadius: MvRadius.brPill,
        border: Border.all(color: colors.border),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: colors.textSoft)),
    );
  }
}
