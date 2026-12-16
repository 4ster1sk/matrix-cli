// LiveKit の参加者 ID・配信 ID の解決と移行。

import '../rtc/call_membership.dart';

/// LiveKit の参加者 ID をメンバーシップ一覧から VoiceParticipant.key に解決する。
/// ハッシュ化 ID の場合はメンバーシップの [RtcCallMembership.backendIdentities] と照合し、
/// 見つからなければレガシー形式（`@user:server:DEVICE`）を分解する。
String resolveIdentityKey(
  String identity,
  Iterable<RtcCallMembership> memberships,
) {
  for (final m in memberships) {
    if (m.backendIdentities.contains(identity)) return m.key;
  }
  final parsed = parseLegacyIdentity(identity);
  return parsed == null ? identity : '${parsed.userId}|${parsed.deviceId}';
}

/// `@user:server:DEVICE` を分解する（デバイス ID は最後の `:` 以降）。
({String userId, String deviceId})? parseLegacyIdentity(String identity) {
  if (!identity.startsWith('@')) return null;
  final i = identity.lastIndexOf(':');
  final first = identity.indexOf(':');
  if (i <= first) return null;
  return (
    userId: identity.substring(0, i),
    deviceId: identity.substring(i + 1),
  );
}

/// メンバーシップ一覧から backend identity → VoiceParticipant.key の対応表を作る。
Map<String, String> buildIdentityKeyMap(
  Iterable<RtcCallMembership> memberships,
) {
  final map = <String, String>{};
  for (final m in memberships) {
    for (final id in m.backendIdentities) {
      map[id] = m.key;
    }
  }
  return map;
}

/// 対応表を使って LiveKit の参加者 ID を VoiceParticipant.key に変換する。
String lookupIdentityKey(String identity, Map<String, String> identityMap) {
  final mapped = identityMap[identity];
  if (mapped != null) return mapped;
  final parsed = parseLegacyIdentity(identity);
  return parsed == null ? identity : '${parsed.userId}|${parsed.deviceId}';
}

/// ハッシュ化 ID ベースだった配信 ID を、メンバーシップ解決後の正規 ID へ移行する。
String migrateStreamId(String streamId, Map<String, String> identityMap) {
  final sep = streamId.lastIndexOf('|');
  if (sep <= 0) return streamId;
  final rawKey = streamId.substring(0, sep);
  final suffix = streamId.substring(sep);
  final resolved = identityMap[rawKey];
  return resolved == null ? streamId : '$resolved$suffix';
}

/// 参加者キー（`<user_id>|<device_id>`）からユーザー ID を取り出す。
String userIdFromParticipantKey(String participantKey) {
  final sep = participantKey.indexOf('|');
  return sep > 0 ? participantKey.substring(0, sep) : participantKey;
}
