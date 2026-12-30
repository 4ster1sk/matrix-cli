// ユーザー検索結果の候補行。

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_avatar.dart';
import 'invite_actions.dart';

class InviteCandidateTile extends StatelessWidget {
  const InviteCandidateTile({
    super.key,
    required this.profile,
    required this.targetState,
    required this.inviting,
    required this.invited,
    required this.onInvite,
    this.failure,
    this.failureDetail,
  });

  final Profile profile;
  final InviteTargetState targetState;
  final bool inviting;
  final bool invited;
  final VoidCallback? onInvite;
  final InviteFailure? failure;
  final String? failureDetail;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final text = context.appText;
    final userId = profile.userId;
    final displayName = profile.displayName?.trim();
    final name = (displayName == null || displayName.isEmpty)
        ? userId
        : displayName;
    final showUserId = name != userId;
    final error = failure;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: MvAvatar(
            name: name,
            seed: userId,
            mxc: profile.avatarUrl,
            size: 32,
          ),
          title: Text(name, style: text.user, overflow: TextOverflow.ellipsis),
          subtitle: showUserId
              ? Text(
                  userId,
                  style: text.handle,
                  overflow: TextOverflow.ellipsis,
                )
              : null,
          trailing: _buildTrailing(context),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(MvSize.gap, 0, MvSize.gap, 6),
            child: Text(
              formatInviteFailure(l10n, error, detail: failureDetail),
              style: text.dim.copyWith(color: colors.danger),
            ),
          ),
      ],
    );
  }

  Widget _buildTrailing(BuildContext context) {
    final l10n = context.l10n;
    final text = context.appText;
    if (inviting) {
      return const SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (invited || targetState == InviteTargetState.invited) {
      return Text(l10n.inviteUserInvited, style: text.dim);
    }
    if (targetState == InviteTargetState.joined) {
      return Text(l10n.inviteUserJoined, style: text.dim);
    }
    if (targetState == InviteTargetState.banned) {
      return Text(l10n.inviteUserBanned, style: text.dim);
    }
    return FilledButton(
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      onPressed: onInvite,
      child: Text(l10n.inviteUserAction),
    );
  }
}
