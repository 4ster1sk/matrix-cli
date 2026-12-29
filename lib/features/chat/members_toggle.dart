// メンバー一覧パネルの開閉トグル。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';

class MembersToggle extends ConsumerWidget {
  const MembersToggle({super.key, this.onOpenMembers});
  final VoidCallback? onOpenMembers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;

    final nav = ref.watch(navProvider);
    // ボイス画面でチャットサイドペインが開いている間はメンバー一覧が隠れている。
    final on = onOpenMembers == null && nav.isMembersPanelVisible;
    return Material(
      color: on ? colors.accentSurface : colors.input,
      shape: CircleBorder(
        side: BorderSide(
          color: on
              ? colors.accentBright
              : colors.accentBright.withValues(alpha: 0),
        ),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap:
            onOpenMembers ??
            () {
              final n = ref.read(navProvider.notifier);
              if (on) {
                n.toggleRightPanel();
              } else {
                // スレッド表示中や、ボイス画面でペインが開いている場合も
                // ここに来る。setRightPanel はボイス画面ではペインを閉じる。
                n.setRightPanel(RightPanel.members);
              }
            },
        child: Tooltip(
          message: context.l10n.chatMembers,
          child: SizedBox.square(
            dimension: 34,
            child: Icon(
              Icons.group_outlined,
              size: 18,
              color: on ? colors.accentBright : colors.text,
            ),
          ),
        ),
      ),
    );
  }
}
