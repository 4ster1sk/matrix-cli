// スペース・ルームへのユーザー招待ダイアログ。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/client_manager.dart';
import 'invite_actions.dart';
import 'invite_candidate_tile.dart';
import 'invite_dialog_controller.dart';

/// ユーザー招待ダイアログを表示する。
Future<void> showInviteUserDialog(BuildContext context, {required Room room}) {
  return showDialog<void>(
    context: context,
    builder: (context) => InviteUserDialog(
      roomId: room.id,
      roomName: room.getLocalizedDisplayname(),
    ),
  );
}

class InviteUserDialog extends ConsumerStatefulWidget {
  const InviteUserDialog({
    super.key,
    required this.roomId,
    required this.roomName,
  });

  final String roomId;
  final String roomName;

  @override
  ConsumerState<InviteUserDialog> createState() => _InviteUserDialogState();
}

class _InviteUserDialogState extends ConsumerState<InviteUserDialog> {
  final _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _submit(String value) {
    unawaited(
      ref
          .read(inviteDialogControllerProvider(widget.roomId).notifier)
          .invite(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final text = context.appText;
    final provider = inviteDialogControllerProvider(widget.roomId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final client = ref.watch(clientProvider);
    final room = client.getRoomById(RoomId(widget.roomId));

    final typedId = parseInviteUserId(state.query);
    final typedIdString = typedId?.toString();
    final typedInviting =
        typedIdString != null && state.inviting.contains(typedIdString);
    final typedInvited =
        typedIdString != null && state.invited.contains(typedIdString);
    final typedTargetState = typedId != null && room != null
        ? inviteTargetState(room, typedId)
        : InviteTargetState.none;
    final failure = state.failure;

    return AlertDialog(
      title: Text(l10n.inviteUserDialogTitle(widget.roomName)),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _textController,
              autofocus: true,
              decoration: InputDecoration(hintText: l10n.inviteUserSearchHint),
              onChanged: controller.setQuery,
              onSubmitted: _submit,
            ),
            if (failure != null) ...[
              const SizedBox(height: MvSize.gap),
              Text(
                formatInviteFailure(l10n, failure, detail: state.failureDetail),
                style: text.dim.copyWith(color: colors.danger),
              ),
            ],
            const SizedBox(height: 12),
            _buildSearchBody(context, state, room, controller),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.commonClose),
        ),
        _buildManualInviteButton(
          context,
          state: state,
          inviting: typedInviting,
          invited: typedInvited,
          targetState: typedTargetState,
        ),
      ],
    );
  }

  Widget _buildSearchBody(
    BuildContext context,
    InviteDialogState state,
    Room? room,
    InviteDialogController controller,
  ) {
    final l10n = context.l10n;
    final text = context.appText;
    return switch (state.search) {
      InviteSearchIdle() => const SizedBox.shrink(),
      InviteSearchLoading() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      ),
      InviteSearchUnavailable() => Text(
        l10n.inviteUserSearchUnavailable,
        style: text.dim,
      ),
      InviteSearchFailed(:final failure) => Text(
        failure == InviteFailure.unknown
            ? l10n.inviteUserSearchFailed
            : formatInviteFailure(l10n, failure),
        style: text.dim.copyWith(color: context.appColors.danger),
      ),
      InviteSearchResults(:final results, :final limited) => _buildResults(
        context,
        state,
        room,
        controller,
        results,
        limited,
      ),
    };
  }

  Widget _buildResults(
    BuildContext context,
    InviteDialogState state,
    Room? room,
    InviteDialogController controller,
    List<Profile> results,
    bool limited,
  ) {
    final l10n = context.l10n;
    final text = context.appText;
    if (results.isEmpty) {
      return Text(l10n.inviteUserSearchEmpty, style: text.dim);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: results.length,
            itemBuilder: (context, index) {
              final profile = results[index];
              final userId = profile.userId;
              final targetState = room == null
                  ? InviteTargetState.none
                  : inviteTargetState(room, userId);
              return InviteCandidateTile(
                profile: profile,
                targetState: targetState,
                inviting: state.inviting.contains(userId),
                invited: state.invited.contains(userId),
                failure: state.failuresByUserId[userId],
                failureDetail: state.failureDetailsByUserId[userId],
                onInvite: () =>
                    unawaited(controller.invite(userId, fromCandidate: true)),
              );
            },
          ),
        ),
        if (limited) ...[
          const SizedBox(height: 4),
          Text(l10n.inviteUserSearchLimited, style: text.dim),
        ],
      ],
    );
  }

  Widget _buildManualInviteButton(
    BuildContext context, {
    required InviteDialogState state,
    required bool inviting,
    required bool invited,
    required InviteTargetState targetState,
  }) {
    final l10n = context.l10n;
    if (inviting) {
      return const FilledButton(
        onPressed: null,
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (invited || targetState == InviteTargetState.invited) {
      return FilledButton(onPressed: null, child: Text(l10n.inviteUserInvited));
    }
    if (targetState == InviteTargetState.joined) {
      return FilledButton(onPressed: null, child: Text(l10n.inviteUserJoined));
    }
    if (targetState == InviteTargetState.banned) {
      return FilledButton(onPressed: null, child: Text(l10n.inviteUserBanned));
    }
    return FilledButton(
      onPressed: state.query.trim().isEmpty ? null : () => _submit(state.query),
      child: Text(l10n.inviteUserAction),
    );
  }
}
