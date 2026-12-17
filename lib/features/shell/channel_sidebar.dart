// チャンネルサイドバー（スペースのカテゴリ・チャンネル・ボイス参加者 / ホームの DM 一覧）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../app/ui_action.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/client_manager.dart';
import '../chat/unread_badges.dart';
import '../spaces/space_actions.dart';
import '../spaces/space_tree.dart';
import '../voice/voice_models.dart';
import '../voice/voice_providers.dart';
import 'voice_status_bar.dart';

class ChannelSidebar extends ConsumerWidget {
  const ChannelSidebar({super.key, this.onNavigate});

  /// チャンネルを選んだあと（モバイルでドロワーを閉じる）。
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    final call =
        ref.watch(voiceCallStateProvider).value ?? const VoiceCallState();
    return SizedBox(
      width: MvSize.channelSidebar,
      child: Column(
        children: [
          Expanded(
            child: MvCard(
              shadow: false,
              child: nav.spaceId == null
                  ? _HomeList(onNavigate: onNavigate)
                  : _SpaceList(
                      key: ValueKey(nav.spaceId!),
                      spaceId: nav.spaceId!,
                      onNavigate: onNavigate,
                    ),
            ),
          ),
          if (call.isActive || call.status == VoiceConnectionStatus.failed) ...[
            const SizedBox(height: MvSize.gap),
            const VoiceStatusBar(),
          ],
        ],
      ),
    );
  }
}

// ---- スペース ----

class _SpaceList extends ConsumerWidget {
  const _SpaceList({super.key, required this.spaceId, this.onNavigate});
  final String spaceId;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(clientProvider);
    ref.watch(syncTickProvider);
    final space = client.getRoomById(RoomId(spaceId));
    if (space == null) {
      return Center(
        child: Text(context.l10n.shellSpaceNotFound, style: context.mvText.dim),
      );
    }
    final hierarchy =
        ref.watch(spaceHierarchyProvider(spaceId)).value ?? const {};
    final tree = buildSpaceTree(
      space,
      client,
      l10n: context.l10n,
      hierarchy: hierarchy,
    );
    final canManage = space.canChangeStateEvent(EventTypes.SpaceChild);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SpaceHeader(space: space),
        const Divider(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            children: [
              for (final cat in tree)
                if (cat.channels.isNotEmpty || (cat.isDefault && canManage))
                  _CategorySection(
                    key: ValueKey((spaceId, cat.id)),
                    category: cat,
                    space: space,
                    canManage: canManage,
                    onNavigate: onNavigate,
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SpaceHeader extends ConsumerWidget {
  const _SpaceHeader({required this.space});
  final Room space;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return PopupMenuButton<String>(
      tooltip: l10n.shellSpaceMenu,
      offset: const Offset(0, 52),
      onSelected: (v) async {
        switch (v) {
          case 'text':
            await showCreateChannelDialog(context, ref, parent: space);
          case 'voice':
            await showCreateChannelDialog(
              context,
              ref,
              parent: space,
              kind: ChannelKind.voice,
            );
          case 'invite':
            final link = await space.matrixToInviteLink();
            if (context.mounted) {
              await showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(l10n.shellInviteLink),
                  content: SelectableText(link.toString()),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(l10n.shellClose),
                    ),
                  ],
                ),
              );
            }
          case 'leave':
            // 退出するとこのヘッダーは破棄されるので、ref は await の前に読んでおく。
            final nav = ref.read(navProvider.notifier);
            await runUiAction(context, () async {
              await space.leave();
              nav.selectSpace(null);
            }, errorMessage: l10n.shellLeaveSpaceFailed);
        }
      },
      itemBuilder: (_) => [
        if (space.canChangeStateEvent(EventTypes.SpaceChild)) ...[
          PopupMenuItem(
            value: 'text',
            child: Text(l10n.shellCreateTextChannel),
          ),
          PopupMenuItem(
            value: 'voice',
            child: Text(l10n.shellCreateVoiceChannel),
          ),
        ],
        PopupMenuItem(value: 'invite', child: Text(l10n.shellInviteLink)),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'leave',
          child: Text(
            l10n.shellLeaveSpace,
            style: TextStyle(color: context.mvColors.danger),
          ),
        ),
      ],
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        space.getLocalizedDisplayname(),
                        overflow: TextOverflow.ellipsis,
                        style: context.mvText.header.copyWith(fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const MvTag('m.space', mono: true),
                  ],
                ),
              ),
              Icon(
                Icons.expand_more,
                size: 18,
                color: context.mvColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategorySection extends ConsumerStatefulWidget {
  const _CategorySection({
    super.key,
    required this.category,
    required this.space,
    required this.canManage,
    this.onNavigate,
  });

  final ChannelCategory category;
  final Room space;
  final bool canManage;
  final VoidCallback? onNavigate;

  @override
  ConsumerState<_CategorySection> createState() => _CategorySectionState();
}

class _CategorySectionState extends ConsumerState<_CategorySection> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final cat = widget.category;
    final nav = ref.watch(navProvider);
    final client = ref.watch(clientProvider);
    final parent = cat.isDefault
        ? widget.space
        : client.getRoomById(RoomId(cat.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _collapsed = !_collapsed),
                  child: Text(
                    '${_collapsed ? '▶' : '▼'} ${cat.name}',
                    style: context.mvText.category,
                  ),
                ),
              ),
              if (widget.canManage && parent != null)
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => unawaited(
                    showCreateChannelDialog(
                      context,
                      ref,
                      parent: parent,
                      kind: cat.kind ?? ChannelKind.text,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.add,
                      size: 16,
                      color: context.mvColors.textDim,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (!_collapsed)
          for (final ch in cat.channels)
            ch.kind == ChannelKind.voice
                ? VoiceChannelTile(
                    entry: ch,
                    selected: nav.roomId == ch.roomId,
                    onNavigate: widget.onNavigate,
                  )
                : _TextChannelTile(
                    entry: ch,
                    selected: nav.roomId == ch.roomId,
                    onNavigate: widget.onNavigate,
                  ),
      ],
    );
  }
}

/// 参加処理中のルーム ID（同一チャンネルの二重タップで重複リクエストしない）。
final Set<String> _joiningRoomIds = {};

/// 未参加なら参加してから開く。参加できなければスナックバーで知らせて false を返す。
Future<bool> _openOrJoin(
  BuildContext context,
  WidgetRef ref,
  ChannelEntry ch, {
  MainView view = MainView.chat,
}) async {
  if (!_joiningRoomIds.add(ch.roomId)) return false;
  var ok = false;
  try {
    final client = ref.read(clientProvider);
    final nav = ref.read(navProvider.notifier);
    final spaceId = ref.read(navProvider).spaceId;
    await runUiAction(context, () async {
      if (!ch.joined) {
        await joinChannel(client, ch);
        // 未参加の子スペースに参加した場合だけ階層を取り直す。
        if (spaceId != null && !ch.parentSpaceJoined && context.mounted) {
          ref.invalidate(spaceHierarchyProvider(spaceId));
        }
      }
      nav.openRoom(ch.roomId, view: view);
      ok = true;
    }, errorMessage: context.l10n.shellJoinChannelFailed);
  } finally {
    _joiningRoomIds.remove(ch.roomId);
  }
  return ok;
}

class _TextChannelTile extends ConsumerWidget {
  const _TextChannelTile({
    required this.entry,
    required this.selected,
    this.onNavigate,
  });
  final ChannelEntry entry;
  final bool selected;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = entry.unread > 0 || entry.highlight > 0;
    final style = selected
        ? context.mvText.channel.copyWith(
            color: context.mvColors.accentText,
            fontWeight: FontWeight.w700,
          )
        : unread
        ? context.mvText.channel.copyWith(
            color: context.mvColors.textStrong,
            fontWeight: FontWeight.w700,
          )
        : entry.joined
        ? context.mvText.channel
        : context.mvText.channel.copyWith(color: context.mvColors.textDim);
    return _SidebarTile(
      selected: selected,
      onTap: () async {
        if (!await _openOrJoin(context, ref, entry)) return;
        onNavigate?.call();
      },
      leading: Text(
        '#',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: selected
              ? context.mvColors.accentBright
              : context.mvColors.textDim,
        ),
      ),
      unreadDot: unread && !selected,
      title: Text(entry.name, overflow: TextOverflow.ellipsis, style: style),
      trailing: [
        if (entry.highlight > 0) MvCountBadge(entry.highlight),
        if (selected && entry.encrypted)
          Icon(
            Icons.lock_outline,
            size: 14,
            color: context.mvColors.accentBright,
          ),
        if (!entry.joined)
          Text(
            context.l10n.shellJoin,
            style: TextStyle(fontSize: 10.5, color: context.mvColors.textDim),
          ),
      ],
    );
  }
}

/// ボイスチャンネルと、その下の参加者（自分が参加していなくても表示する）。
class VoiceChannelTile extends ConsumerWidget {
  const VoiceChannelTile({
    super.key,
    required this.entry,
    required this.selected,
    this.onNavigate,
  });
  final ChannelEntry entry;
  final bool selected;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final participants =
        ref.watch(roomVoiceParticipantsProvider(entry.roomId)).value ??
        const [];
    final call =
        ref.watch(voiceCallStateProvider).value ?? const VoiceCallState();
    final inThis = call.roomId == entry.roomId && call.isActive;
    final streamingKeys = inThis
        ? {for (final s in call.videoStreams) s.participantKey}
        : const <String>{};
    final active = participants.isNotEmpty;

    final header = _SidebarTile(
      selected: selected && !active,
      onTap: () async {
        if (!await _openOrJoin(context, ref, entry, view: MainView.voice)) {
          return;
        }
        onNavigate?.call();
      },
      leading: Icon(
        Icons.volume_up_outlined,
        size: 17,
        color: inThis || selected
            ? context.mvColors.accentBright
            : context.mvColors.textDim,
      ),
      title: Text(
        entry.name,
        overflow: TextOverflow.ellipsis,
        style: inThis || selected
            ? context.mvText.channel.copyWith(
                color: context.mvColors.accentText,
                fontWeight: FontWeight.w700,
              )
            : entry.joined
            ? context.mvText.channel
            : context.mvText.channel.copyWith(color: context.mvColors.textDim),
      ),
      trailing: [
        if (!entry.joined && !inThis)
          Text(
            context.l10n.shellJoin,
            style: TextStyle(fontSize: 10.5, color: context.mvColors.textDim),
          ),
        if (active)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: inThis
                  ? context.mvColors.accentSurface
                  : context.mvColors.input,
              borderRadius: MvRadius.brPill,
            ),
            child: Text(
              context.l10n.shellParticipantCount(participants.length),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: inThis
                    ? context.mvColors.accentText
                    : context.mvColors.textMuted,
              ),
            ),
          ),
      ],
    );

    final list = [
      for (final p in participants)
        _VoiceParticipantRow(
          participant: p,
          roomId: entry.roomId,
          isStreaming: streamingKeys.contains(p.key),
        ),
    ];

    if (!active) return header;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: inThis
            ? context.mvColors.accentSurface.withValues(alpha: 0.35)
            : selected
            ? context.mvColors.accentSurface.withValues(alpha: 0.2)
            : context.mvColors.cardRaised,
        borderRadius: MvRadius.brLg,
        border: Border.all(
          color: inThis
              ? context.mvColors.accent
              : selected
              ? context.mvColors.accent.withValues(alpha: 0.6)
              : context.mvColors.border,
          width: inThis
              ? 1.5
              : selected
              ? 1.2
              : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, ...list],
      ),
    );
  }
}

class _VoiceParticipantRow extends StatelessWidget {
  const _VoiceParticipantRow({
    required this.participant,
    required this.roomId,
    required this.isStreaming,
  });
  final VoiceParticipant participant;
  final String roomId;
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    final p = participant;
    final locallyMuted = !p.isLocal && p.volume == 0;
    final hasMuteIndicator = locallyMuted || p.isDeafened || p.isMuted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 3, 8, 3),
      child: Row(
        children: [
          MvAvatar(
            name: p.displayName,
            seed: p.userId,
            mxc: p.avatarUrl,
            size: 22,
            speaking: p.isSpeaking,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              p.displayName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: p.isSpeaking
                    ? context.mvColors.textStrong
                    : context.mvColors.textSoft,
                fontWeight: p.isSpeaking ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
          // 配信中の相手には赤い LIVE バッジを出す。
          if (isStreaming)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: context.mvColors.danger,
                borderRadius: MvRadius.brPill,
              ),
              child: const Text(
                'LIVE',
                style: TextStyle(
                  fontSize: 9,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          if (isStreaming && hasMuteIndicator) const SizedBox(width: 4),
          // 自分がローカルミュート（音量 0）にしている相手（#119）。
          // 発話中でも隠さず、誰をミュートしているかが分かるようにする。
          if (locallyMuted)
            Tooltip(
              message: context.l10n.voiceLocalMute,
              child: Icon(
                Icons.volume_off,
                size: 14,
                color: context.mvColors.danger,
              ),
            ),
          if (locallyMuted && (p.isDeafened || p.isMuted))
            const SizedBox(width: 4),
          // 発話中はアバターの縁取りと太字で分かるため、タグは出さない。
          if (p.isDeafened)
            Icon(Icons.headset_off, size: 14, color: context.mvColors.textSoft)
          else if (p.isMuted)
            Icon(Icons.mic_off, size: 14, color: context.mvColors.textSoft),
        ],
      ),
    );
  }
}

/// サイドバーの 1 行。
class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.title,
    this.trailing = const [],
    this.unreadDot = false,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget leading;
  final Widget title;
  final List<Widget> trailing;
  final bool unreadDot;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected
            ? context.mvColors.accentSurface.withValues(alpha: 0.5)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: MvRadius.brMd,
          side: selected
              ? BorderSide(color: context.mvColors.accent, width: 1.3)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: MvRadius.brMd,
          hoverColor: context.mvColors.hover,
          onTap: onTap,
          child: SizedBox(
            height: 34,
            child: Row(
              children: [
                SizedBox(
                  width: 10,
                  child: unreadDot
                      ? Center(
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: context.mvColors.accentBright,
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                      : null,
                ),
                SizedBox(width: 18, child: Center(child: leading)),
                const SizedBox(width: 8),
                Expanded(child: title),
                for (final t in trailing) ...[t, const SizedBox(width: 6)],
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---- ホーム（DM とスペース外のルーム） ----

class _HomeList extends ConsumerWidget {
  const _HomeList({this.onNavigate});
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(clientProvider);
    ref.watch(syncTickProvider);
    final nav = ref.watch(navProvider);
    final l10n = context.l10n;
    final invites = client.rooms
        .where((r) => r.membership == Membership.invite)
        .toList();
    final dms = client.rooms
        .where((r) => r.membership == Membership.join && r.isDirectChat)
        .toList();
    final others = orphanRooms(client);

    void open(Room r) {
      ref
          .read(navProvider.notifier)
          .openRoom(
            r.id,
            view: isVoiceRoom(r) ? MainView.voice : MainView.chat,
          );
      onNavigate?.call();
    }

    Widget roomTile(Room r, {bool dm = false}) {
      final u = unreadOf(r);
      final selected = nav.roomId == r.id;
      final name = r.getLocalizedDisplayname();
      return _SidebarTile(
        selected: selected,
        onTap: () => open(r),
        unreadDot: u.unread && !selected,
        leading: dm
            ? MvAvatar(
                name: name,
                seed: r.directChatMatrixID ?? r.id,
                mxc: r.avatar,
                size: 22,
              )
            : isVoiceRoom(r)
            ? Icon(
                Icons.volume_up_outlined,
                size: 17,
                color: context.mvColors.textDim,
              )
            : Text(
                '#',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.mvColors.textDim,
                ),
              ),
        title: Text(
          name,
          overflow: TextOverflow.ellipsis,
          style: selected
              ? context.mvText.channel.copyWith(
                  color: context.mvColors.accentText,
                  fontWeight: FontWeight.w700,
                )
              : u.unread
              ? context.mvText.channel.copyWith(
                  color: context.mvColors.textStrong,
                  fontWeight: FontWeight.w700,
                )
              : context.mvText.channel,
        ),
        trailing: [if (u.mentions > 0) MvCountBadge(u.mentions)],
      );
    }

    Widget section(String title, {VoidCallback? onAdd}) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
      child: Row(
        children: [
          Expanded(child: Text(title, style: context.mvText.category)),
          if (onAdd != null)
            InkWell(
              customBorder: const CircleBorder(),
              onTap: onAdd,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  Icons.add,
                  size: 16,
                  color: context.mvColors.textDim,
                ),
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(l10n.shellHome, style: context.mvText.header),
            ),
          ),
        ),
        const Divider(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
            children: [
              if (invites.isNotEmpty) ...[
                section(l10n.shellInviteSection(invites.length)),
                for (final r in invites) roomTile(r, dm: r.isDirectChat),
              ],
              section(
                l10n.shellDirectMessages,
                onAdd: () => unawaited(showStartDirectChatDialog(context, ref)),
              ),
              if (dms.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(l10n.shellNoDms, style: context.mvText.dim),
                ),
              for (final r in dms) roomTile(r, dm: true),
              if (others.isNotEmpty) ...[
                section(l10n.shellOtherRooms),
                for (final r in others) roomTile(r),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
