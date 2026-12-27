// 詳細入力画面のヘッダー。

import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import 'chat_settings.dart';

/// 閉じる・宛先・送信（保存）ボタンを並べた詳細入力画面のヘッダー。
class DetailedComposerHeader extends StatelessWidget {
  const DetailedComposerHeader({
    super.key,
    required this.destination,
    required this.editing,
    required this.canEdit,
    required this.isMobile,
    required this.sendKeyMode,
    required this.onClose,
    required this.onSend,
  });

  final String destination;
  final bool editing;
  final bool canEdit;
  final bool isMobile;
  final SendKeyMode sendKeyMode;
  final VoidCallback onClose;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final text = context.appText;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 6),
      child: Row(
        children: [
          IconButton(
            key: const Key('detailedComposer.close'),
            tooltip: l10n.chatDetailedComposerClose,
            onPressed: canEdit ? onClose : null,
            icon: const Icon(Icons.close, size: 20),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              destination,
              style: text.section,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: editing
                ? isMobile
                      ? l10n.commonSave
                      : l10n.chatSaveWithShortcut(sendKeyMode.shortcutLabel)
                : isMobile
                ? l10n.chatSend
                : l10n.chatSendWithShortcut(sendKeyMode.shortcutLabel),
            child: FilledButton.icon(
              key: const Key('detailedComposer.send'),
              onPressed: canEdit ? onSend : null,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.send, size: 16),
              label: Text(editing ? l10n.commonSave : l10n.chatSend),
            ),
          ),
        ],
      ),
    );
  }
}
