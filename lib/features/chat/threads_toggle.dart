// スレッド一覧の表示トグル。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';

class ThreadsToggle extends ConsumerWidget {
  const ThreadsToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final on = ref.watch(navProvider.select((s) => s.showThreadList));
    return Material(
      color: on ? colors.accentSurface : colors.input,
      shape: CircleBorder(
        side: BorderSide(
          color: on
              ? colors.accentBright
              : colors.accentBright.withValues(alpha: 0),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => ref.read(navProvider.notifier).toggleThreadList(),
        child: Tooltip(
          message: context.l10n.chatThreads,
          child: SizedBox.square(
            dimension: 34,
            child: Icon(
              Icons.forum_outlined,
              size: 18,
              color: on ? colors.accentBright : colors.text,
            ),
          ),
        ),
      ),
    );
  }
}
