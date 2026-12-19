// リアクション（m.annotation）の集計と表示。

import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/ui_action.dart';
import '../../app/widgets/mxc_image.dart';
import 'custom_emoji_cache.dart';
import 'custom_emoji_view.dart';
import 'emoji_packs.dart';

class ReactionGroup {
  ReactionGroup(this.key);
  final String key;
  final List<Event> events = [];
  Event? mine;

  int get count => events.length;
}

/// イベントに付いたリアクションをキーごとに集計する（最初に付いた順）。
List<ReactionGroup> collectReactions(
  Event event,
  Timeline timeline,
  String? myUserId,
) {
  final groups = <String, ReactionGroup>{};
  final reactions =
      event.aggregatedEvents(timeline, RelationshipTypes.reaction).toList()
        ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
  for (final r in reactions) {
    if (r.redacted) continue;
    final key = r.content.tryGetMap<String, Object?>('m.relates_to')?['key'];
    if (key is! String) continue;
    final g = groups.putIfAbsent(key, () => ReactionGroup(key));
    // 同じ人が同じキーで複数回付けていたら 1 回として数える。
    if (g.events.any((e) => e.senderId == r.senderId)) continue;
    g.events.add(r);
    if (r.senderId == myUserId) g.mine = r;
  }
  return groups.values.toList();
}

/// リアクションを付ける・外す（自分が付けていれば外す）。
Future<void> toggleReaction(Event event, Timeline timeline, String key) async {
  final client = event.room.client;
  final mine = collectReactions(
    event,
    timeline,
    client.userID,
  ).where((g) => g.key == key).firstOrNull?.mine;
  if (mine != null) {
    await mine.redactEvent();
  } else {
    await event.room.sendReaction(event.eventId, key);
  }
}

class ReactionChips extends StatelessWidget {
  const ReactionChips({
    super.key,
    required this.event,
    required this.timeline,
    required this.groups,
    required this.onPickMore,
    this.catalog,
  });

  final Event event;
  final Timeline timeline;
  final List<ReactionGroup> groups;
  final VoidCallback onPickMore;
  final EmojiCatalog? catalog;

  @override
  Widget build(BuildContext context) {
    final client = event.room.client;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final g in groups)
          Tooltip(
            message: g.events
                .map((e) => e.senderFromMemoryOrFallback.calcDisplayname())
                .join('、'),
            child: _ReactionPill(
              label: g.key,
              catalog: catalog,
              count: g.count,
              mine: g.mine != null,
              onTap: () => unawaited(
                runUiAction(
                  context,
                  () => toggleReaction(event, timeline, g.key),
                  errorMessage: context.l10n.chatReactionFailed,
                ),
              ),
            ),
          ),
        if (groups.isNotEmpty && event.room.canSendEvent(EventTypes.Reaction))
          _AddReactionPill(onTap: onPickMore),
        if (client.userID == null) const SizedBox.shrink(),
      ],
    );
  }
}

class _ReactionPill extends StatelessWidget {
  const _ReactionPill({
    required this.label,
    required this.count,
    required this.mine,
    required this.onTap,
    this.catalog,
  });

  final String label;
  final int count;
  final bool mine;
  final VoidCallback onTap;
  final EmojiCatalog? catalog;

  @override
  Widget build(BuildContext context) {
    final mxc = label.startsWith('mxc://') ? Uri.tryParse(label) : null;
    final Widget leading;
    if (mxc != null && mxc.scheme == 'mxc') {
      final known = catalog?.resolveByMxc(mxc);
      leading = known != null
          ? CustomEmoteImage.of(known, size: 18, tooltip: false)
          : SizedBox(
              width: 18,
              height: 18,
              child: MxcImage(
                uri: mxc,
                size: 18,
                fit: BoxFit.contain,
                thumbnailMethod: ThumbnailMethod.scale,
                cacheManager: CustomEmojiCache.instance.manager,
                placeholder: const Icon(
                  Icons.image_outlined,
                  size: 15,
                  color: MvColors.textMuted,
                ),
              ),
            );
    } else {
      leading = Text(label, style: const TextStyle(fontSize: 14));
    }
    return Material(
      color: mine ? MvColors.accentSurface : MvColors.input,
      shape: StadiumBorder(
        side: BorderSide(
          color: mine ? MvColors.accentBright : MvColors.border,
          width: 1.2,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading,
              const SizedBox(width: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: mine ? MvColors.accentText : MvColors.textSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddReactionPill extends StatelessWidget {
  const _AddReactionPill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MvColors.input,
    shape: const StadiumBorder(side: BorderSide(color: MvColors.border)),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Icon(
          Icons.add_reaction_outlined,
          size: 15,
          color: MvColors.textMuted,
        ),
      ),
    ),
  );
}

/// 絵文字を選ぶポップアップ。選ばれた絵文字を返す。
Future<String?> pickEmoji(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: MvColors.card,
      child: SizedBox(
        width: 360,
        height: 400,
        child: ClipRRect(
          borderRadius: MvRadius.brCard,
          child: EmojiPicker(
            onEmojiSelected: (_, emoji) => Navigator.pop(context, emoji.emoji),
            config: const Config(
              height: 400,
              emojiViewConfig: EmojiViewConfig(
                backgroundColor: MvColors.card,
                columns: 8,
                emojiSizeMax: 26,
              ),
              categoryViewConfig: CategoryViewConfig(
                backgroundColor: MvColors.cardRaised,
                indicatorColor: MvColors.accentBright,
                iconColorSelected: MvColors.accentBright,
                iconColor: MvColors.textDim,
              ),
              bottomActionBarConfig: BottomActionBarConfig(enabled: false),
              searchViewConfig: SearchViewConfig(
                backgroundColor: MvColors.cardRaised,
              ),
              skinToneConfig: SkinToneConfig(enabled: false),
            ),
          ),
        ),
      ),
    ),
  );
}

/// よく使うリアクション（ホバー時のクイックリアクション）。
const quickReactions = ['👍', '❤️', '😂', '🎉', '👀', '✨'];
