// メッセージ 1 件の表示（Discord 風 + Misskey 風のリアクションピル）。

import 'dart:async';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import '../../app/ui_action.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';
import '../spaces/space_tree.dart';
import 'attachments.dart';
import 'call_presence.dart';
import 'custom_emoji_view.dart';
import 'emoji_only.dart';
import 'emoji_packs.dart';
import 'emoji_packs_provider.dart';
import 'message_actions.dart';
import 'message_grouping.dart';
import 'reactions.dart';

const _locale = MatrixDefaultLocalizations();

/// 本文（返信のフォールバックと編集の「* 」を取り除いたもの）。
String messageBodyOf(Event display) =>
    display.calcLocalizedBody(_locale, hideReply: true, hideEdit: true);

/// 権限レベルのタグ。
String? powerTagOf(Room room, String userId) {
  final level = room.getPowerLevelByUserId(UserId(userId)).level;
  if (level >= 100) return 'Admin';
  if (level >= 50) return 'Mod';
  return null;
}

class MessageTile extends ConsumerStatefulWidget {
  const MessageTile({
    super.key,
    required this.event,
    required this.timeline,
    required this.isGroupStart,
    this.threadReplies = const [],
    this.threadRootId,
    this.onOpenThread,
  });

  final Event event;
  final Timeline timeline;
  final bool isGroupStart;

  /// メインタイムラインで見えているスレッドの返信（スレッドの概要に使う）。
  final List<Event> threadReplies;

  /// スレッドパネル内のメッセージなら root の ID。
  final String? threadRootId;
  final VoidCallback? onOpenThread;

  @override
  ConsumerState<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends ConsumerState<MessageTile> {
  bool _hover = false;

  Event get event => widget.event;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final display = event.getDisplayEvent(widget.timeline);
    final actions = MessageActionsHandler(
      ref,
      event,
      widget.timeline,
      threadRootId: widget.threadRootId,
    );
    final compact = isCompactLayout(context);
    final sender = event.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    final reactions = collectReactions(
      event,
      widget.timeline,
      event.room.client.userID,
    );
    final edited = event.hasAggregatedEvents(
      widget.timeline,
      RelationshipTypes.edit,
    );
    final emojiCatalog = ref.watch(emojiCatalogProvider(event.room.id));
    // 送信者が formatted_body の img[data-mx-emoticon] で指定した画像を優先する。
    final senderEmotes = parseSenderEmotes(display.formattedText);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.isGroupStart)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(name, style: MvText.user.copyWith(fontSize: 14)),
                if (!compact) Text(event.senderId, style: MvText.handle),
                if (powerTagOf(event.room, event.senderId) case final tag?)
                  MvTag(tag),
                Text(
                  formatRelativeTime(event.originServerTs, l10n) +
                      (edited ? ' ${l10n.chatEditedSuffix}' : ''),
                  style: MvText.time,
                ),
              ],
            ),
          ),
        if (event.inReplyToEventId() case final replyId?)
          _ReplyPreview(
            room: event.room,
            timeline: widget.timeline,
            eventId: replyId,
          ),
        _Body(
          event: event,
          display: display,
          catalog: emojiCatalog,
          senderEmotes: senderEmotes,
        ),
        if (!widget.isGroupStart && edited)
          Text(l10n.chatEditedMarker, style: MvText.time),
        if (reactions.isNotEmpty) ...[
          const SizedBox(height: 6),
          ReactionChips(
            event: event,
            timeline: widget.timeline,
            groups: reactions,
            catalog: emojiCatalog,
            onPickMore: () => unawaited(actions.react(context)),
          ),
        ],
        if (widget.threadRootId == null) _threadSummary(),
        if (event.status.isError) _SendError(event: event),
      ],
    );

    final row = Padding(
      padding: EdgeInsets.fromLTRB(16, widget.isGroupStart ? 10 : 1, 16, 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 40,
            child: widget.isGroupStart
                ? MvAvatar(
                    name: name,
                    seed: event.senderId,
                    mxc: sender.avatarUrl,
                    size: 40,
                  )
                : _hover
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _hm(event.originServerTs),
                      style: MvText.time.copyWith(fontSize: 9.5),
                      textAlign: TextAlign.center,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(child: content),
        ],
      ),
    );

    final highlighted = _hover && !compact;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onLongPress: compact
            ? () => unawaited(showMessageActionSheet(context, actions))
            : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 80),
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: highlighted ? MvColors.cardRaised : Colors.transparent,
                borderRadius: MvRadius.brLg,
              ),
              child: Opacity(
                opacity: event.status.isSending ? 0.55 : 1,
                child: row,
              ),
            ),
            if (highlighted && !event.redacted && event.status.isSent)
              Positioned(
                right: 20,
                top: widget.isGroupStart ? -8 : -14,
                child: HoverToolbar(actions: actions),
              ),
          ],
        ),
      ),
    );
  }

  Widget _threadSummary() {
    final l10n = context.l10n;
    final replies = widget.threadReplies;
    final serverCount = event.unsigned
        ?.tryGetMap<String, Object?>('m.relations')
        ?.tryGetMap<String, Object?>(RelationshipTypes.thread)
        ?.tryGet<int>('count');
    final count = [
      replies.length,
      serverCount ?? 0,
    ].reduce((a, b) => a > b ? a : b);
    if (count == 0) return const SizedBox.shrink();
    final last = replies.isNotEmpty ? replies.last.originServerTs : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: MvColors.cardRaised,
        shape: RoundedRectangleBorder(
          borderRadius: MvRadius.brLg,
          side: BorderSide(color: MvColors.accent.withValues(alpha: 0.35)),
        ),
        child: InkWell(
          borderRadius: MvRadius.brLg,
          onTap: widget.onOpenThread,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.forum_outlined,
                  size: 16,
                  color: MvColors.info,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.chatThreadReplyCount(count),
                  style: const TextStyle(
                    color: MvColors.info,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
                if (last != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    l10n.chatThreadLastUpdated(
                      formatRelativeTime(last, l10n),
                    ),
                    style: MvText.time,
                  ),
                ],
                const SizedBox(width: 24),
                const Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: MvColors.textDim,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _hm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

class _Body extends StatelessWidget {
  const _Body({
    required this.event,
    required this.display,
    required this.catalog,
    required this.senderEmotes,
  });

  final Event event;
  final Event display;
  final EmojiCatalog catalog;
  final SenderEmoteSet senderEmotes;

  @override
  Widget build(BuildContext context) {
    if (event.redacted) {
      return _Italic(
        context.l10n.chatMessageRedacted,
        icon: Icons.delete_outline,
      );
    }
    if (event.type == EventTypes.Encrypted || display.isUnableToDecrypt) {
      return _Italic(
        context.l10n.chatMessageUndecryptable,
        icon: Icons.lock_clock_outlined,
      );
    }
    if (display.hasAttachment) {
      final caption =
          display.content.tryGet<String>('filename') != null &&
              display.content.tryGet<String>('filename') != display.body
          ? display.body
          : null;
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (caption != null)
              _MarkdownText(
                caption,
                catalog: catalog,
                senderEmotes: senderEmotes,
              ),
            AttachmentView(event: display),
          ],
        ),
      );
    }
    final body = messageBodyOf(display);
    if (display.messageType == MessageTypes.Emote) {
      return _MarkdownText(
        '*${display.senderFromMemoryOrFallback.calcDisplayname()}* $body',
        catalog: catalog,
        senderEmotes: senderEmotes,
      );
    }
    if (display.messageType == MessageTypes.Notice) {
      return Opacity(
        opacity: 0.75,
        child: _MarkdownText(
          body,
          catalog: catalog,
          senderEmotes: senderEmotes,
        ),
      );
    }
    if (isJumboEmoji(body, catalog: catalog, senderEmotes: senderEmotes)) {
      return JumboEmoteText(
        body: body,
        catalog: catalog,
        senderEmotes: senderEmotes,
      );
    }
    return _MarkdownText(
      body,
      catalog: catalog,
      senderEmotes: senderEmotes,
    );
  }
}

class _MarkdownText extends StatelessWidget {
  const _MarkdownText(this.data, {this.catalog, this.senderEmotes});
  final String data;
  final EmojiCatalog? catalog;
  final SenderEmoteSet? senderEmotes;

  @override
  Widget build(BuildContext context) {
    final mono = MvFonts.monoStyle.copyWith(
      fontSize: 12.5,
      color: MvColors.accentCode,
    );
    final catalog = this.catalog ?? EmojiCatalog.empty;
    final hasEmotes = !catalog.isEmpty || (senderEmotes?.isNotEmpty ?? false);
    return SelectionArea(
      child: MarkdownBody(
        key: ValueKey(
          '${catalog.signature}|${senderEmotes?.signature ?? ''}',
        ),
        data: data,
        softLineBreak: true,
        inlineSyntaxes: [
          if (hasEmotes)
            CustomEmoteSyntax(catalog, senderEmotes: senderEmotes),
        ],
        builders: {
          if (hasEmotes) kCustomEmoteTag: CustomEmoteBuilder(catalog: catalog),
        },
        onTapLink: (text, href, title) {
          final uri = href == null ? null : Uri.tryParse(href);
          if (uri != null) {
            unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
          }
        },
        styleSheet: MarkdownStyleSheet(
          p: MvText.message,
          a: MvText.message.copyWith(color: MvColors.info),
          code: mono.copyWith(backgroundColor: MvColors.input),
          codeblockDecoration: const BoxDecoration(
            color: MvColors.background,
            borderRadius: MvRadius.brMd,
          ),
          codeblockPadding: const EdgeInsets.all(10),
          blockquoteDecoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: MvColors.borderStrong, width: 3),
            ),
          ),
          blockquotePadding: const EdgeInsets.only(left: 10),
          listBullet: MvText.message,
          h1: MvText.message.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
          h2: MvText.message.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
          h3: MvText.message.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          strong: const TextStyle(
            fontWeight: FontWeight.w700,
            color: MvColors.textStrong,
          ),
          del: const TextStyle(decoration: TextDecoration.lineThrough),
        ),
      ),
    );
  }
}

class _Italic extends StatelessWidget {
  const _Italic(this.text, {required this.icon});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: MvColors.textDim),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          text,
          style: const TextStyle(
            fontStyle: FontStyle.italic,
            color: MvColors.textDim,
            fontSize: 13,
          ),
        ),
      ),
    ],
  );
}

/// 返信先の 1 行プレビュー（「↩ Alice: ...」）。
class _ReplyPreview extends StatelessWidget {
  const _ReplyPreview({
    required this.room,
    required this.timeline,
    required this.eventId,
  });
  final Room room;
  final Timeline timeline;
  final EventId eventId;

  @override
  Widget build(BuildContext context) {
    return TimelineEventBuilder(
      timeline: timeline,
      eventId: eventId,
      builder: (context, e) {
        final text = e == null
            ? '…'
            : '${e.senderFromMemoryOrFallback.calcDisplayname()}: ${messageBodyOf(e.getDisplayEvent(timeline)).replaceAll('\n', ' ')}';
        return Container(
          margin: const EdgeInsets.only(bottom: 4, top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: const BoxDecoration(
            color: MvColors.cardRaised,
            borderRadius: BorderRadius.horizontal(right: MvRadius.sm),
            border: Border(
              left: BorderSide(color: MvColors.accentBright, width: 3),
            ),
          ),
          child: Text(
            '↩ $text',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: MvColors.textMuted),
          ),
        );
      },
    );
  }
}

/// タイムラインのイベントを ID で引いて表示する。
///
/// 読み込み済みのイベントは [Timeline.events] から同期的に引く（復号・更新後の最新版になる）。
/// 見つからないときだけ [Timeline.getEventById] で取得し、その Future は
/// [timeline] か [eventId] が変わるまで使い回す（再描画のたびに DB やサーバーへ問い合わせない）。
class TimelineEventBuilder extends StatefulWidget {
  const TimelineEventBuilder({
    super.key,
    required this.timeline,
    required this.eventId,
    required this.builder,
  });
  final Timeline timeline;
  final EventId eventId;

  /// イベントが見つからない（取得中・取得失敗）ときは null で呼ばれる。
  final Widget Function(BuildContext context, Event? event) builder;

  @override
  State<TimelineEventBuilder> createState() => _TimelineEventBuilderState();
}

class _TimelineEventBuilderState extends State<TimelineEventBuilder> {
  Future<Event?>? _future;

  /// 取得に失敗したら Future を捨て、次の再描画（タイムライン更新など）で取り直す。
  /// 見つからなかった（null）ときは取り直さない。
  Future<Event?> _load() {
    late final Future<Event?> future;
    future = widget.timeline.getEventById(widget.eventId).catchError((Object e, StackTrace s) {
      log('chat').fine('イベントを取得できません: ${widget.eventId}', e, s);
      if (identical(_future, future)) _future = null;
      return null;
    });
    return future;
  }

  @override
  void didUpdateWidget(TimelineEventBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.timeline, widget.timeline) ||
        oldWidget.eventId != widget.eventId) {
      _future = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    for (final e in widget.timeline.events) {
      if (e.eventId == widget.eventId) return widget.builder(context, e);
    }
    final future = _future ??= _load();
    return FutureBuilder<Event?>(
      // Future が変わったら前のイベントを引き継がない。
      key: ObjectKey(future),
      future: future,
      builder: (context, snap) => widget.builder(context, snap.data),
    );
  }
}

class _SendError extends StatelessWidget {
  const _SendError({required this.event});
  final Event event;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 14, color: MvColors.danger),
          const SizedBox(width: 6),
          Text(
            l10n.chatSendFailed,
            style: const TextStyle(color: MvColors.danger, fontSize: 12),
          ),
          TextButton(
            onPressed: () => unawaited(runUiAction(context, () => event.sendAgain(),
                errorMessage: l10n.chatResendFailed)),
            child: Text(l10n.chatResend),
          ),
          TextButton(
            onPressed: () => unawaited(runUiAction(context, () => event.cancelSend(),
                errorMessage: l10n.chatDiscardFailed)),
            child: Text(l10n.chatDiscard),
          ),
        ],
      ),
    );
  }
}

/// 入退室などのシステム表示。
class SystemEventTile extends StatelessWidget {
  const SystemEventTile({super.key, required this.event, this.callPresence});
  final Event event;

  /// 通話メンバーシップのイベントなら、その入退室（TimelineData.callPresence）。
  final CallPresenceChange? callPresence;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final who = event.senderFromMemoryOrFallback.calcDisplayname();
    final call = callPresence;
    final (icon, text) = call != null ? _call(who, call, l10n) : _other(who, l10n);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 6, 16, 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: MvColors.textDim),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: MvText.dim)),
          Text(
            formatRelativeTime(event.originServerTs, l10n),
            style: MvText.time,
          ),
        ],
      ),
    );
  }

  (IconData, String) _other(String who, AppLocalizations l10n) {
    return switch (event.type) {
      EventTypes.RoomCreate => (
        Icons.flag_outlined,
        l10n.chatSystemRoomCreated(who),
      ),
      EventTypes.RoomName => (
        Icons.edit_outlined,
        l10n.chatSystemRoomNameChanged(
          who,
          event.content.tryGet<String>('name') ?? '',
        ),
      ),
      EventTypes.RoomTopic => (
        Icons.edit_outlined,
        l10n.chatSystemRoomTopicChanged(who),
      ),
      EventTypes.Encryption => (
        Icons.lock_outline,
        l10n.chatSystemEncryptionEnabled(who),
      ),
      EventTypes.RoomMember => _member(who, l10n),
      _ => (Icons.info_outline, event.type),
    };
  }

  (IconData, String) _call(
    String who,
    CallPresenceChange change,
    AppLocalizations l10n,
  ) {
    // ボイスチャンネルでは「ボイスチャット」、DM などの通話では「通話」と呼ぶ。
    final voiceRoom = isVoiceRoom(event.room);
    return switch (change) {
      CallPresenceChange.joined => (
        Icons.headset_mic_outlined,
        voiceRoom ? l10n.chatVoiceChatJoined(who) : l10n.chatCallJoined(who),
      ),
      CallPresenceChange.left => (
        Icons.headset_off_outlined,
        voiceRoom ? l10n.chatVoiceChatLeft(who) : l10n.chatCallLeft(who),
      ),
    };
  }

  (IconData, String) _member(String who, AppLocalizations l10n) {
    final target =
        event.stateKeyUser?.calcDisplayname() ?? event.stateKey ?? '';
    final m = event.content.tryGet<String>('membership');
    final prev = event.prevContent?['membership'];
    return switch (m) {
      'join' => (Icons.login, l10n.chatSystemJoined(target)),
      'leave' when prev == 'invite' && event.senderId == event.stateKey => (
        Icons.block,
        l10n.chatSystemDeclinedInvite(target),
      ),
      'leave' when event.senderId != event.stateKey => (
        Icons.logout,
        l10n.chatSystemKicked(who, target),
      ),
      'leave' => (Icons.logout, l10n.chatSystemLeft(target)),
      'invite' => (
        Icons.person_add_alt,
        l10n.chatSystemInvited(who, target),
      ),
      'ban' => (Icons.gavel, l10n.chatSystemBanned(who, target)),
      _ => (
        Icons.person_outline,
        l10n.chatSystemMembershipChanged(target),
      ),
    };
  }
}
