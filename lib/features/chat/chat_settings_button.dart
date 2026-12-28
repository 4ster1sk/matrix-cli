// チャットの表示設定メニュー。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import 'chat_settings.dart';

class ChatSettingsButton extends ConsumerWidget {
  const ChatSettingsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final l10n = context.l10n;
    final settings =
        ref.watch(chatSettingsProvider).value ?? const ChatSettings();
    return PopupMenuButton<String>(
      tooltip: l10n.chatDisplaySettings,
      offset: const Offset(0, 40),
      onSelected: (value) {
        final notifier = ref.read(chatSettingsProvider.notifier);
        switch (value) {
          case 'toggle-threads':
            unawaited(
              notifier.change(
                (cur) => cur.copyWith(
                  showThreadsInTimeline: !cur.showThreadsInTimeline,
                ),
              ),
            );
          case 'toggle-thread-replies':
            unawaited(
              notifier.change(
                (cur) => cur.copyWith(
                  showThreadRepliesInTimeline: !cur.showThreadRepliesInTimeline,
                ),
              ),
            );
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem<String>(
          value: 'toggle-threads',
          checked: settings.showThreadsInTimeline,
          child: Text(l10n.chatThreadsShowInTimeline),
        ),
        CheckedPopupMenuItem<String>(
          value: 'toggle-thread-replies',
          checked: settings.showThreadRepliesInTimeline,
          child: Text(l10n.chatThreadRepliesShowInTimeline),
        ),
      ],
      child: Material(
        color: colors.input,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: SizedBox.square(
          dimension: 34,
          child: Icon(Icons.settings_outlined, size: 18, color: colors.text),
        ),
      ),
    );
  }
}
