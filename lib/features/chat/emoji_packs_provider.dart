// ルームごとのカスタム絵文字カタログを組み立てる。
//
// - stable: m.room.image_pack（複数 state_key）、m.image_pack.rooms（account data）
// - legacy: im.ponies.room_emotes、im.ponies.emote_rooms、im.ponies.user_emotes
// - canonical space の画像パック（深さ上限 5、循環防止）
//
// パックの優先順位は、重複する shortcode を先勝ちにするため収集順で決まる。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';

import '../../core/app_config.dart';
import '../../core/client_manager.dart';
import 'emoji_packs.dart';

/// ルーム ID ごとのカスタム絵文字カタログ。sync のたびに作り直す。
final emojiCatalogProvider = Provider.family<EmojiCatalog, String>((
  ref,
  roomId,
) {
  final client = ref.watch(clientProvider);
  // sync で state / account data が変わったら読み直す。
  ref.watch(syncTickProvider);
  final room = client.getRoomById(RoomId(roomId));
  if (room == null || room.membership != Membership.join) {
    return EmojiCatalog.empty;
  }
  return _collectCatalog(client, room, ref.watch(_spaceParentIndexProvider));
});

/// 子ルーム ID -> 親スペース ID の索引。sync ごとに 1 回だけ構築する。
final _spaceParentIndexProvider = Provider<Map<String, List<String>>>((ref) {
  final client = ref.watch(clientProvider);
  ref.watch(syncTickProvider);
  return _buildSpaceParentIndex(client);
});

EmojiCatalog _collectCatalog(
  Client client,
  Room room,
  Map<String, List<String>> spaceParentIndex,
) {
  final packs = <EmojiPack>[];
  final seen = <String>{};

  void addPack(
    String id,
    String slug,
    Object? json, {
    String? fallbackDisplayName,
    Uri? fallbackAvatar,
  }) {
    if (json is! Map) return;
    if (!seen.add(id)) return;
    final pack = parseEmojiPack(
      json,
      id: id,
      slug: slug,
      fallbackDisplayName: fallbackDisplayName,
      fallbackAvatar: fallbackAvatar,
    );
    if (pack != null && pack.images.isNotEmpty) packs.add(pack);
  }

  void addAccountDataPack(
    String type, {
    required String slug,
    String? fallbackDisplayName,
  }) {
    final event = client.accountData[type];
    if (event == null) return;
    addPack(
      'account:$type',
      slug,
      event.content,
      fallbackDisplayName: fallbackDisplayName,
    );
  }

  void addRoomPacks(Room target, String type) {
    final states = target.states[type];
    if (states == null) return;
    for (final entry in states.entries) {
      final stateKey = entry.key;
      final packSlug = stateKey.isEmpty ? 'room' : stateKey;
      addPack(
        '${target.id}|$type|$stateKey',
        packSlug,
        entry.value.content,
        fallbackDisplayName: target.getLocalizedDisplayname(),
        fallbackAvatar: target.avatar,
      );
    }
  }

  void addReferencedPacks(String accountDataType, String eventType) {
    final event = client.accountData[accountDataType];
    final rooms = event?.content.tryGetMap<String, Object?>('rooms');
    if (rooms == null) return;
    for (final roomEntry in rooms.entries) {
      final target = client.getRoomById(RoomId(roomEntry.key));
      // 参照先のルームが無い、または未参加ならスキップする。
      if (target == null || target.membership != Membership.join) continue;
      for (final stateKey in _stateKeysOf(roomEntry.value)) {
        final event = target.getState(eventType, stateKey);
        if (event == null) continue;
        addPack(
          '${target.id}|$eventType|$stateKey',
          stateKey.isEmpty ? 'room' : stateKey,
          event.content,
          fallbackDisplayName: target.getLocalizedDisplayname(),
          fallbackAvatar: target.avatar,
        );
      }
    }
  }

  // 1. 個人のパック
  addAccountDataPack(
    AppConfig.legacyUserEmotesAccountDataType,
    slug: 'user',
    fallbackDisplayName: 'user',
  );
  // 2. stable の参照パック
  addReferencedPacks(
    AppConfig.imagePackRoomsAccountDataType,
    AppConfig.imagePackEventType,
  );
  // 3. legacy の参照パック
  addReferencedPacks(
    AppConfig.legacyEmoteRoomsAccountDataType,
    AppConfig.legacyRoomEmotesEventType,
  );
  // 4. 現在のルームのパック
  addRoomPacks(room, AppConfig.imagePackEventType);
  addRoomPacks(room, AppConfig.legacyRoomEmotesEventType);
  // 5. canonical space のパック（近い順）
  for (final space in _canonicalSpaceChain(client, room, spaceParentIndex)) {
    addRoomPacks(space, AppConfig.imagePackEventType);
    addRoomPacks(space, AppConfig.legacyRoomEmotesEventType);
  }

  return EmojiCatalog(packs);
}

/// `m.image_pack.rooms` / `im.ponies.emote_rooms` の state_key 一覧を取り出す。
///
/// 仕様では `{state_key: {}}`。実装によっては state_key の配列もあり得るため両方受ける。
Iterable<String> _stateKeysOf(Object? value) sync* {
  if (value is Map) {
    for (final key in value.keys) {
      if (key is String) yield key;
    }
  } else if (value is List) {
    for (final key in value) {
      if (key is String) yield key;
    }
  }
}

Map<String, List<String>> _buildSpaceParentIndex(Client client) {
  final index = <String, List<String>>{};
  for (final space in client.rooms) {
    if (!space.isSpace || space.membership != Membership.join) continue;
    for (final child in space.spaceChildren) {
      final childId = child.roomId;
      if (childId == null || childId.isEmpty) continue;
      (index[childId] ??= []).add(space.id);
    }
  }
  return index;
}

const _maxSpaceDepth = 5;

/// 現在のルームから canonical space を近い順にたどる（循環防止・深さ上限あり）。
List<Room> _canonicalSpaceChain(
  Client client,
  Room room,
  Map<String, List<String>> parentIndex,
) {
  final result = <Room>[];
  final visited = <String>{room.id};
  var frontier = _parentSpaceIds(room, parentIndex);
  var depth = 0;
  while (frontier.isNotEmpty && depth < _maxSpaceDepth) {
    final next = <String>[];
    for (final id in frontier) {
      if (!visited.add(id)) continue;
      final space = client.getRoomById(RoomId(id));
      if (space == null ||
          !space.isSpace ||
          space.membership != Membership.join) {
        continue;
      }
      result.add(space);
      next.addAll(_parentSpaceIds(space, parentIndex));
    }
    frontier = next;
    depth++;
  }
  return result;
}

/// ルームの親スペース。`m.space.parent` の canonical を優先し、
/// 無ければ joined space の `m.space.child` から作った索引にフォールバックする。
List<String> _parentSpaceIds(Room room, Map<String, List<String>> parentIndex) {
  final canonical = <String>[
    for (final parent in room.spaceParents)
      if (parent.canonical == true && parent.roomId != null) parent.roomId!,
  ];
  if (canonical.isNotEmpty) return canonical;
  return parentIndex[room.id] ?? const [];
}
