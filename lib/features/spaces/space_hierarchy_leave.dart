// ルーム退出時にキャッシュを破棄・再取得するスペースの判定。

import 'package:matrix/matrix.dart';

import 'space_tree.dart';

/// 対象の [roomId] を子または孫として含むスペース ID 一覧を返す。
///
/// 参加中トップレベルスペースに加え、[currentSpaceId] と、未参加ルームを
/// 補完する [cachedHierarchies] の各スペースも参照する。重複と [roomId]
/// 自身は除外する。
List<String> findContainingSpaceIds(
  Client client,
  String roomId, {
  Map<String, Map<String, SpaceRoomInfo>> cachedHierarchies = const {},
  String? currentSpaceId,
}) {
  bool cacheContains(Map<String, SpaceRoomInfo>? hierarchy) {
    if (hierarchy == null) return false;
    if (hierarchy.containsKey(roomId)) return true;
    return hierarchy.values.any(
      (info) => info.isSpace && info.children.any((c) => c.roomId == roomId),
    );
  }

  bool spaceContainsRoom(String spaceId) {
    if (spaceId == roomId) return false;
    final space = client.getRoomById(RoomId(spaceId));
    if (space != null) {
      for (final child in space.spaceChildren) {
        final childId = child.roomId;
        if (childId == null || childId.isEmpty || childId == spaceId) continue;
        if (childId == roomId) return true;
        final childRoom = client.getRoomById(RoomId(childId));
        if (childRoom != null &&
            childRoom.spaceChildren.any((g) => g.roomId == roomId)) {
          return true;
        }
        if (cacheContains(cachedHierarchies[childId])) return true;
      }
    }
    return cacheContains(cachedHierarchies[spaceId]);
  }

  final result = <String>[];
  void add(String spaceId) {
    if (spaceId == roomId || result.contains(spaceId)) return;
    result.add(spaceId);
  }

  for (final space in topLevelSpaces(client)) {
    if (spaceContainsRoom(space.id)) add(space.id);
  }
  if (currentSpaceId != null && spaceContainsRoom(currentSpaceId)) {
    add(currentSpaceId);
  }
  for (final entry in cachedHierarchies.entries) {
    if (cacheContains(entry.value)) add(entry.key);
  }
  return result;
}
