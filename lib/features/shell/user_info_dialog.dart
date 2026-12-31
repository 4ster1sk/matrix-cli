// メンバー一覧から開くユーザー情報ダイアログ。

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../app/widgets/mv_card.dart';
import 'member_role.dart';

/// ユーザー情報ダイアログを表示する。
Future<void> showUserInfoDialog(
  BuildContext context, {
  required User user,
  required MemberRoleGroup role,
  required bool isSelf,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) =>
        UserInfoDialog(user: user, role: role, isSelf: isSelf),
  );
}

/// ユーザーの基本情報（アバター・表示名・ユーザー ID・ルーム内ロール）を表示する。
class UserInfoDialog extends StatelessWidget {
  const UserInfoDialog({
    super.key,
    required this.user,
    required this.role,
    required this.isSelf,
  });

  final User user;
  final MemberRoleGroup role;
  final bool isSelf;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = context.appText;
    final colors = context.appColors;
    final name = user.calcDisplayname();
    final displayName = isSelf ? l10n.shellSelf(name) : name;

    return AlertDialog(
      title: Text(l10n.shellUserInfoTitle),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  MvAvatar(
                    name: name,
                    seed: user.id,
                    mxc: user.avatarUrl,
                    size: 64,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.user,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user.id,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.code,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MvSize.gap,
                runSpacing: 4,
                children: [
                  Text(l10n.shellUserInfoRole, style: text.dim),
                  MvTag(
                    memberRoleLabel(l10n, role),
                    color: switch (role) {
                      MemberRoleGroup.admin => colors.accentText,
                      MemberRoleGroup.moderator => colors.accentBright,
                      MemberRoleGroup.member => colors.textMuted,
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonClose),
        ),
      ],
    );
  }
}
