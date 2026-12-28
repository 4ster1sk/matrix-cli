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
    final showThreads = ref.watch(
      chatSettingsProvider.select(
        (s) => s.value?.showThreadsInTimeline ?? true,
      ),
    );
    return PopupMenuButton<String>(
      tooltip: l10n.chatDisplaySettings,
      offset: const Offset(0, 40),
      onSelected: (value) {
        if (value == 'toggle-threads') {
          unawaited(
            ref
                .read(chatSettingsProvider.notifier)
                .change(
                  (cur) => cur.copyWith(
                    showThreadsInTimeline: !cur.showThreadsInTimeline,
                  ),
                ),
          );
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem<String>(
          value: 'toggle-threads',
          checked: showThreads,
          child: Text(l10n.chatThreadsShowInTimeline),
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
