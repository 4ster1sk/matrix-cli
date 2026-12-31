// メンバー一覧から開くユーザー情報ダイアログ。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/logging.dart';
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
class UserInfoDialog extends StatefulWidget {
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
  State<UserInfoDialog> createState() => _UserInfoDialogState();
}

class _UserInfoDialogState extends State<UserInfoDialog> {
  static const _copiedFeedbackDuration = Duration(seconds: 2);

  Timer? _revertTimer;
  bool _copied = false;

  @override
  void dispose() {
    _revertTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyUserId() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.user.id));
    } catch (e, s) {
      log('shell').warning('ユーザー ID をコピーできませんでした', e, s);
      return;
    }
    if (!mounted) return;
    _revertTimer?.cancel();
    setState(() => _copied = true);
    _revertTimer = Timer(_copiedFeedbackDuration, () {
      if (!mounted) return;
      setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = context.appText;
    final colors = context.appColors;
    final name = widget.user.calcDisplayname();
    final displayName = widget.isSelf ? l10n.shellSelf(name) : name;
    final copyTooltip = _copied
        ? l10n.shellUserInfoUserIdCopied
        : l10n.shellUserInfoCopyUserId;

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
                    seed: widget.user.id,
                    mxc: widget.user.avatarUrl,
                    size: 64,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(displayName, style: text.user),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(widget.user.id, style: text.code),
                            ),
                            IconButton(
                              key: const ValueKey('user-info-copy-id'),
                              icon: Icon(_copied ? Icons.check : Icons.copy),
                              iconSize: 16,
                              color: _copied
                                  ? colors.accentText
                                  : colors.textMuted,
                              tooltip: copyTooltip,
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: _copyUserId,
                            ),
                          ],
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
                    memberRoleLabel(l10n, widget.role),
                    color: switch (widget.role) {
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
