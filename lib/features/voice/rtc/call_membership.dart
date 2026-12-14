// MatrixRTC の通話メンバーシップ（Element Call 互換）の解析・生成。
//
// 移植元（Apache-2.0）:
// - matrix-js-sdk src/matrixrtc/CallMembership.ts
// - matrix-js-sdk src/matrixrtc/membershipData/{session,rtc,common}.ts
// - matrix-js-sdk src/matrixrtc/LivekitTransport.ts
// - matrix-js-sdk src/matrixrtc/MembershipManager.ts（makeMyMembership / makeMembershipStateKey）
// - 旧形式（`memberships: [...]` 配列）は matrix-js-sdk v34.0.0 の
//   CallMembership.ts（CallMembershipDataLegacy）を参照。
//
// matrix SDK（famedly）の `CallMembership` と名前が衝突するので、
// このファイルの型には `Rtc` の接頭辞を付ける。
//
// このファイルは Flutter にも matrix SDK にも依存しない純粋な Dart。

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// 従来方式（ルームごとの state event）のメンバーシップのイベント型。
/// js-sdk の `EventType.GroupCallMemberPrefix`。
const kCallMemberEventType = 'org.matrix.msc3401.call.member';

/// sticky event 方式（MSC4143 / MSC4354）のメンバーシップのイベント型。
/// js-sdk の `EventType.RTCMembershipStable`。
const kRtcMemberEventType = 'm.rtc.member';

/// 旧い unstable 名。js-sdk では deprecated だが、受信だけは受け付ける。
const kRtcMemberUnstableEventType = 'org.matrix.msc4143.rtc.member';

/// 通話アプリケーションの識別子。
const kCallApplication = 'm.call';

/// ルーム全体の通話のスロット ID（js-sdk の INFO_SLOT_ID_LEGACY_CASE）。
/// state event では `call_id: ""` として送るが、内部では `ROOM` として扱う。
const kRoomCallId = 'ROOM';

/// `expires` が無いメンバーシップの有効期間（js-sdk の DEFAULT_EXPIRE_DURATION = 4 時間）。
const kDefaultExpireDurationMs = 1000 * 60 * 60 * 4;

/// sticky event の有効期間（js-sdk の MEMBERSHIP_STICKY_DURATION_MS = 60 分）。
const kStickyDurationMs = 60 * 60 * 1000;

/// LiveKit のトランスポート種別（js-sdk の LivekitTransport.ts）。
const kLivekitTransportType = 'm.livekit';
const kLegacyLivekitTransportType = 'livekit';

/// メンバーシップの元になったイベントの形式。
enum RtcMembershipKind {
  /// `org.matrix.msc3401.call.member` のデバイスごとの content（現行の従来方式）。
  session,

  /// `org.matrix.msc3401.call.member` の `memberships: [...]` 配列（廃止済みの旧形式）。
  legacyArray,

  /// `m.rtc.member`（sticky event 方式）。
  rtc,
}

/// MatrixRTC のトランスポート（js-sdk の `Transport`）。
///
/// 未知のキーも保持したまま往復できるように、元の JSON をそのまま持つ。
@immutable
class RtcTransport {
  RtcTransport(Map<String, Object?> json) : json = Map.unmodifiable(json);

  /// lk-jwt-service を使う従来の LiveKit トランスポート。
  factory RtcTransport.livekit({
    required String livekitServiceUrl,
    String? livekitAlias,
  }) => RtcTransport({
    'type': kLegacyLivekitTransportType,
    'livekit_service_url': livekitServiceUrl,
    'livekit_alias': ?livekitAlias,
  });

  final Map<String, Object?> json;

  String? get type => json['type'] is String ? json['type'] as String : null;

  /// lk-jwt-service のベース URL（OpenID フローで JWT を取得する）。
  String? get livekitServiceUrl => json['livekit_service_url'] is String
      ? json['livekit_service_url'] as String
      : null;

  /// SFU の WebSocket URL（MSC4195 の CS API フロー）。
  String? get url => json['url'] is String ? json['url'] as String : null;

  /// MSC4195 の `server_name`（CS API フローの `get_token` に渡す）。
  String? get serverName =>
      json['server_name'] is String ? json['server_name'] as String : null;

  /// 旧い Element Call が使っていた LiveKit ルーム名（現行は未使用）。
  String? get livekitAlias =>
      json['livekit_alias'] is String ? json['livekit_alias'] as String : null;

  /// 同じ SFU への重複接続を避けるための正規化キー。LiveKit でなければ null。
  String? get endpointKey {
    if (!isLivekit) return null;
    final svc = livekitServiceUrl;
    if (svc != null) {
      final norm = _trimTrailingSlash(svc);
      if (norm.isNotEmpty) return 'service:$norm';
    }
    final u = url;
    if (u != null) {
      final norm = _trimTrailingSlash(u);
      if (norm.isNotEmpty) return 'url:$norm';
    }
    return null;
  }

  /// このトランスポートが指し得る正規化キー集合（`service:` と `url:` の両方）。
  Set<String> get endpointKeys {
    if (!isLivekit) return const {};
    final keys = <String>{};
    final svc = livekitServiceUrl;
    if (svc != null) {
      final norm = _trimTrailingSlash(svc);
      if (norm.isNotEmpty) keys.add('service:$norm');
    }
    final u = url;
    if (u != null) {
      final norm = _trimTrailingSlash(u);
      if (norm.isNotEmpty) keys.add('url:$norm');
    }
    return keys;
  }

  /// js-sdk の isUnstableLivekitTransport と同じ判定。
  bool get isLivekit {
    final t = type;
    if (t != kLivekitTransportType && t != kLegacyLivekitTransportType) {
      return false;
    }
    if (!json.containsKey('url') && !json.containsKey('livekit_service_url')) {
      return false;
    }
    if (json.containsKey('url') && url == null) return false;
    if (json.containsKey('livekit_service_url') && livekitServiceUrl == null) {
      return false;
    }
    if (json.containsKey('server_name') &&
        (json['server_name'] is! String || !json.containsKey('url'))) {
      return false;
    }
    return true;
  }

  RtcTransport copyWithType(String newType) =>
      RtcTransport({...json, 'type': newType});

  @override
  bool operator ==(Object other) =>
      other is RtcTransport && _deepEquals(other.json, json);

  @override
  int get hashCode => Object.hashAll(json.keys);

  @override
  String toString() => 'RtcTransport($json)';
}

/// js-sdk の selectLivekitTransport: `m.livekit` を優先し、なければ `livekit`。
RtcTransport? selectLivekitTransport(Iterable<RtcTransport> transports) {
  final lk = transports.where((t) => t.isLivekit).toList();
  for (final t in lk) {
    if (t.type == kLivekitTransportType) return t;
  }
  return lk.isEmpty ? null : lk.first;
}

/// 1 人（1 デバイス）の通話メンバーシップ。
@immutable
class RtcCallMembership {
  const RtcCallMembership({
    required this.kind,
    required this.userId,
    required this.deviceId,
    required this.application,
    required this.callId,
    required this.eventTs,
    required this.content,
    this.roomId,
    this.eventId,
    this.stateKey,
    this.createdTsField,
    this.expires,
    this.expiresTs,
    this.transports = const [],
    this.membershipIdField,
    this.scope,
    this.callIntent,
  });

  final RtcMembershipKind kind;
  final String userId;
  final String deviceId;
  final String? roomId;
  final String? eventId;
  final String? stateKey;

  /// `application`（例: `m.call`）。
  final String application;

  /// state event の `call_id`。ルーム全体の通話は `""`。
  /// m.rtc.member の場合は slot_id の `#` 以降。
  final String callId;

  /// イベントの origin_server_ts（ミリ秒）。
  final int eventTs;

  /// content の `created_ts`（あれば）。
  final int? createdTsField;

  /// content の `expires`（created_ts からの相対ミリ秒）。
  final int? expires;

  /// 旧形式の `expires_ts`（絶対時刻）。
  final int? expiresTs;

  /// `foci_preferred`（session）/ `foci_active`（旧形式）/ `transports.published`（rtc）。
  final List<RtcTransport> transports;

  /// `membershipID`（session）/ `member.id`（rtc）。
  final String? membershipIdField;
  final String? scope;

  /// `m.call.intent`（`audio` / `video`）または m.rtc.member の intent。
  final String? callIntent;

  /// 元の content（旧形式の場合は配列の要素）。
  final Map<String, Object?> content;

  /// 同じ人の同じデバイスを指すキー（VoiceParticipant.key と同じ書式）。
  String get key => '$userId|$deviceId';

  /// js-sdk の CallMembership.memberId。
  /// session 形式で membershipID が無いときは `${sender}:${device_id}`。
  String get memberId => membershipIdField ?? '$userId:$deviceId';

  /// LiveKit の従来の参加者 ID（/sfu/get が割り当てる `<user_id>:<device_id>`）。
  String get legacyBackendIdentity => '$userId:$deviceId';

  /// js-sdk の slotId（`application#id`）。`m.call` の `""` は `ROOM` に読み替える。
  String get slotId {
    final id = (application == kCallApplication && callId.isEmpty)
        ? kRoomCallId
        : callId;
    return '$application#$id';
  }

  bool get isSticky => kind == RtcMembershipKind.rtc;

  /// 参加時刻。`created_ts` が無ければイベントの時刻。
  int get createdTs =>
      kind == RtcMembershipKind.rtc ? eventTs : (createdTsField ?? eventTs);

  /// 失効する絶対時刻（ミリ秒）。
  /// sticky event は送信から [kStickyDurationMs] で消える。
  int get absoluteExpiryTs {
    switch (kind) {
      case RtcMembershipKind.rtc:
        return eventTs + kStickyDurationMs;
      case RtcMembershipKind.legacyArray:
        if (expiresTs != null) return expiresTs!;
        return createdTs + (expires ?? kDefaultExpireDurationMs);
      case RtcMembershipKind.session:
        return createdTs + (expires ?? kDefaultExpireDurationMs);
    }
  }

  int msUntilExpiry(int nowMs) => absoluteExpiryTs - nowMs;

  /// js-sdk の isExpired（`getMsUntilExpiry() <= 0`）。
  bool isExpired(int nowMs) => msUntilExpiry(nowMs) <= 0;

  /// 媒体の送信に使うトランスポート（js-sdk の getTransport）。
  RtcTransport? get transport =>
      selectLivekitTransport(transports) ??
      (transports.isEmpty ? null : transports.first);

  /// この参加者が LiveKit で名乗り得る ID の一覧（js-sdk の backendIdentities）。
  ///
  /// - 従来方式（`/sfu/get`）: `<user_id>:<device_id>`
  /// - MSC4195 方式（`/get_token` / CS API）: ハッシュ化 ID
  /// 送信側がどちらのエンドポイントで接続していても復号鍵と参加者を紐付けられるよう、
  /// ハッシュ化 ID も常に候補に含める。
  List<String> get backendIdentities {
    final lk = transports.where((t) => t.isLivekit).toList();
    final ids = <String>[
      if (lk.any((t) => t.livekitServiceUrl != null) || lk.isEmpty)
        legacyBackendIdentity,
    ];
    final hashed = hashedBackendIdentity;
    if (!ids.contains(hashed)) ids.add(hashed);
    return ids;
  }

  /// MSC4195 の `/get_token` が割り当てるハッシュ化 ID。
  /// `unpaddedBase64(sha256(jsonEncode([userId, memberId])))`
  /// （js-sdk membershipData/rtc.ts の computeRtcIdentityRaw）。
  String get hashedBackendIdentity =>
      computeHashedBackendIdentity(userId, memberId);

  /// MSC4195 の `/get_token` が割り当てるハッシュ化 ID の入力。
  List<String> get hashedBackendIdentityInput => [userId, memberId];

  @override
  bool operator ==(Object other) =>
      other is RtcCallMembership &&
      other.kind == kind &&
      other.userId == userId &&
      other.stateKey == stateKey &&
      other.eventTs == eventTs &&
      _deepEquals(other.content, content);

  @override
  int get hashCode => Object.hash(kind, userId, deviceId, stateKey, eventTs);

  @override
  String toString() =>
      'RtcCallMembership($userId/$deviceId $slotId kind=${kind.name})';
}

/// 退出済み（空の content、または m.rtc.member の membership: leave）か。
/// js-sdk membershipData/common.ts の isLeftMembershipContent。
bool isLeftMembershipContent(Map<String, Object?> content) {
  final member = content['member'];
  if (member is Map && member['membership'] == 'leave') return true;
  return content.isEmpty;
}

/// メンバーシップの解析に失敗したときの例外。
class RtcMembershipParseException implements Exception {
  RtcMembershipParseException(this.type, this.errors);
  final String type;
  final List<String> errors;
  @override
  String toString() =>
      'RtcMembershipParseException($type): ${errors.join(', ')}';
}

/// 1 件のイベントからメンバーシップを取り出す。
///
/// - 退出済み・不正な content・未知の型は空リストを返す（例外は投げない）。
///   不正な理由を知りたいときは [parseRtcMembershipsStrict] を使う。
/// - 旧形式の配列は要素ごとに 1 件ずつ返す。
/// - 読み取りは state_key の書式に依存せず、content と sender で判定する。
List<RtcCallMembership> parseRtcMemberships({
  required String type,
  required Map<String, Object?> content,
  required String sender,
  required int originServerTs,
  String? stateKey,
  String? eventId,
  String? roomId,
}) {
  try {
    return parseRtcMembershipsStrict(
      type: type,
      content: content,
      sender: sender,
      originServerTs: originServerTs,
      stateKey: stateKey,
      eventId: eventId,
      roomId: roomId,
    );
  } on RtcMembershipParseException {
    return const [];
  }
}

/// [parseRtcMemberships] と同じだが、不正な content は例外にする。
/// 退出済みの content は空リスト。
List<RtcCallMembership> parseRtcMembershipsStrict({
  required String type,
  required Map<String, Object?> content,
  required String sender,
  required int originServerTs,
  String? stateKey,
  String? eventId,
  String? roomId,
}) {
  if (isLeftMembershipContent(content)) return const [];
  if (type == kCallMemberEventType) {
    final memberships = content['memberships'];
    // MatrixRTCSession.ts の quickFilterNonRelevantContents と同じく、
    // `memberships` だけを持つものを旧形式とみなす。
    if (memberships is List && !content.containsKey('application')) {
      return _parseLegacyArray(
        memberships,
        sender: sender,
        originServerTs: originServerTs,
        stateKey: stateKey,
        eventId: eventId,
        roomId: roomId,
      );
    }
    return [
      _parseSession(
        content,
        sender: sender,
        originServerTs: originServerTs,
        stateKey: stateKey,
        eventId: eventId,
        roomId: roomId,
      ),
    ];
  }
  if (type == kRtcMemberEventType || type == kRtcMemberUnstableEventType) {
    return [
      _parseRtc(
        content,
        sender: sender,
        originServerTs: originServerTs,
        stateKey: stateKey,
        eventId: eventId,
        roomId: roomId,
      ),
    ];
  }
  throw RtcMembershipParseException(type, ['unknown membership event type']);
}

List<RtcTransport> _parseTransports(
  Object? raw,
  List<String> errors,
  String n,
) {
  if (raw == null) return const [];
  if (raw is! List) {
    errors.add('$n must be an array of transport objects');
    return const [];
  }
  final out = <RtcTransport>[];
  for (final t in raw) {
    if (t is Map && t['type'] is String) {
      out.add(RtcTransport(t.cast<String, Object?>()));
    } else {
      errors.add('$n must be an array of transport objects');
      return const [];
    }
  }
  return out;
}

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : null);

/// membershipData/session.ts の checkSessionsMembershipData。
RtcCallMembership _parseSession(
  Map<String, Object?> data, {
  required String sender,
  required int originServerTs,
  String? stateKey,
  String? eventId,
  String? roomId,
}) {
  final errors = <String>[];
  if (data['device_id'] is! String) errors.add('device_id must be string');
  if (data['call_id'] is! String) errors.add('call_id must be string');
  if (data['application'] is! String) {
    errors.add('application must be a string');
  }
  final focusActive = data['focus_active'];
  if (focusActive is! Map || focusActive['type'] is! String) {
    errors.add('focus_active.type must be a string');
  }
  final transports = _parseTransports(
    data['foci_preferred'],
    errors,
    'foci_preferred',
  );
  if (data['created_ts'] != null && data['created_ts'] is! num) {
    errors.add('created_ts must be number');
  }
  if (data['scope'] != null && data['scope'] is! String) {
    errors.add('scope must be string');
  }
  if (data['expires'] != null && data['expires'] is! num) {
    errors.add('expires must be number');
  }
  if (errors.isNotEmpty) {
    throw RtcMembershipParseException('SessionMembership', errors);
  }
  return RtcCallMembership(
    kind: RtcMembershipKind.session,
    userId: sender,
    deviceId: data['device_id']! as String,
    application: data['application']! as String,
    callId: data['call_id']! as String,
    eventTs: originServerTs,
    content: Map.unmodifiable(data),
    roomId: roomId,
    eventId: eventId,
    stateKey: stateKey,
    createdTsField: _int(data['created_ts']),
    expires: _int(data['expires']),
    transports: List.unmodifiable(transports),
    membershipIdField: data['membershipID'] is String
        ? data['membershipID'] as String
        : null,
    scope: data['scope'] as String?,
    callIntent: data['m.call.intent'] is String
        ? data['m.call.intent'] as String
        : null,
  );
}

/// js-sdk v34 CallMembership.ts の checkCallMembershipDataLegacy。
List<RtcCallMembership> _parseLegacyArray(
  List<Object?> memberships, {
  required String sender,
  required int originServerTs,
  String? stateKey,
  String? eventId,
  String? roomId,
}) {
  final out = <RtcCallMembership>[];
  for (final raw in memberships) {
    if (raw is! Map) continue;
    final data = raw.cast<String, Object?>();
    final errors = <String>[];
    if (!data.containsKey('expires') && !data.containsKey('expires_ts')) {
      errors.add('expires_ts or expires must be present');
    }
    if (data.containsKey('expires') && data['expires'] is! num) {
      errors.add('expires must be numeric');
    }
    if (data.containsKey('expires_ts') && data['expires_ts'] is! num) {
      errors.add('expires_ts must be numeric');
    }
    if (data['device_id'] is! String) errors.add('device_id must be string');
    if (data['call_id'] is! String) errors.add('call_id must be string');
    if (data['application'] is! String) {
      errors.add('application must be a string');
    }
    if (data['membershipID'] is! String) {
      errors.add('membershipID must be a string');
    }
    final transports = _parseTransports(
      data['foci_active'],
      errors,
      'foci_active',
    );
    if (errors.isNotEmpty) continue; // 1 件の不正で全体を捨てない。
    out.add(
      RtcCallMembership(
        kind: RtcMembershipKind.legacyArray,
        userId: sender,
        deviceId: data['device_id']! as String,
        application: data['application']! as String,
        callId: data['call_id']! as String,
        eventTs: originServerTs,
        content: Map.unmodifiable(data),
        roomId: roomId,
        eventId: eventId,
        stateKey: stateKey,
        createdTsField: _int(data['created_ts']),
        expires: _int(data['expires']),
        expiresTs: _int(data['expires_ts']),
        transports: List.unmodifiable(transports),
        membershipIdField: data['membershipID'] as String?,
        scope: data['scope'] is String ? data['scope'] as String : null,
      ),
    );
  }
  return out;
}

final _mxidPattern = RegExp(r'^@[^:\s]+:\S+$');

/// membershipData/rtc.ts の checkRtcMembershipData。
RtcCallMembership _parseRtc(
  Map<String, Object?> data, {
  required String sender,
  required int originServerTs,
  String? stateKey,
  String? eventId,
  String? roomId,
}) {
  final errors = <String>[];
  final application = data['application'];
  final appType = application is Map ? application['type'] : null;
  final slotId = data['slot_id'];
  String? callId;
  if (slotId is! String) {
    errors.add('slot_id must be string');
  } else if (!slotId.startsWith('$appType#')) {
    errors.add('slot_id must start with $appType#');
  } else {
    final parts = slotId.split('#');
    if (parts.length != 2) {
      errors.add('slot_id was badly formed');
    } else {
      callId = parts[1];
    }
  }
  final member = data['member'];
  if (member is! Map) {
    errors.add('member must be an object');
  } else {
    final uid = member['user_id'];
    if (uid is! String) {
      errors.add('member.user_id must be string');
    } else if (!_mxidPattern.hasMatch(uid)) {
      errors.add('member.user_id must be a valid mxid');
    } else if (uid != sender) {
      errors.add('member.user_id must match the sender');
    }
    if (member['device_id'] is! String) {
      errors.add('member.device_id must be string');
    }
    if (member['id'] is! String) errors.add('member.id must be string');
    if (member['membership'] != 'join') {
      errors.add('member.membership must be join');
    }
  }
  if (application is! Map) {
    errors.add('application must be an object');
  } else if (appType is! String) {
    errors.add('application.type must be a string');
  } else if (appType.contains('#')) {
    errors.add('application.type must not include "#"');
  }
  final transportsObj = data['transports'];
  var transports = const <RtcTransport>[];
  if (transportsObj is! Map || transportsObj['published'] is! List) {
    errors.add('transports.published must be an array');
  } else {
    transports = _parseTransports(
      transportsObj['published'],
      errors,
      'transports.published',
    );
    final canSub = transportsObj['can_subscribe'];
    if (canSub is! List || !canSub.every((e) => e is String)) {
      errors.add('transports.can_subscribe must be an array of strings');
    }
  }
  final sticky = data['sticky_key'] ?? data['msc4354_sticky_key'];
  if (sticky == null) {
    errors.add('sticky_key or msc4354_sticky_key must be a defined');
  } else if (sticky is! String) {
    errors.add('sticky_key must be a string');
  }
  if (errors.isNotEmpty) {
    throw RtcMembershipParseException('RtcMembership', errors);
  }
  final m = (member! as Map).cast<String, Object?>();
  final app = (application! as Map).cast<String, Object?>();
  final intent = app['intent'] ?? app['m.call.intent'];
  return RtcCallMembership(
    kind: RtcMembershipKind.rtc,
    userId: sender,
    deviceId: m['device_id']! as String,
    application: appType! as String,
    callId: callId!,
    eventTs: originServerTs,
    content: Map.unmodifiable(data),
    roomId: roomId,
    eventId: eventId,
    stateKey: stateKey,
    transports: List.unmodifiable(transports),
    membershipIdField: m['id'] as String?,
    callIntent: intent is String ? intent : null,
  );
}

/// 自分のメンバーシップの state_key（MembershipManager.ts の makeMembershipStateKey）。
///
/// `${userId}_${deviceId}_${application}${slotId}`。`m.call#ROOM` は slotId を `""` に戻す。
/// ルームバージョンが MSC3757/MSC3779 のもの以外では先頭に `_` を付ける
/// （ユーザー ID で始まる state_key は所有者しか書けないという制約を避けるため）。
String buildCallMemberStateKey({
  required String userId,
  required String deviceId,
  String application = kCallApplication,
  String callId = '',
  String? roomVersion,
}) {
  final slot = (application == kCallApplication && callId == kRoomCallId)
      ? ''
      : callId;
  final key = '${userId}_${deviceId}_$application$slot';
  if (roomVersion != null &&
      RegExp(r'^org\.matrix\.msc(3757|3779)\b').hasMatch(roomVersion)) {
    return key;
  }
  return '_$key';
}

/// 送信用の `org.matrix.msc3401.call.member` の content
/// （MembershipManager.ts の makeMyMembership。従来方式）。
///
/// - [transports] の LiveKit トランスポートは、Ruma 系クライアントが `m.livekit` を
///   解析できないため、常に `livekit` 型で送る（js-sdk と同じ）。
/// - [createdTs] は更新時だけ指定する（最初の参加では省略し、受信側は
///   origin_server_ts を使う）。
Map<String, Object?> buildSessionMembershipContent({
  required String userId,
  required String deviceId,
  required List<RtcTransport> transports,
  required int expires,
  int? createdTs,
  String application = kCallApplication,
  String callId = '',
  String? callIntent = 'audio',
  List<String>? capabilities,
  Map<String, Object?>? applicationData,
}) {
  final slot = (application == kCallApplication && callId == kRoomCallId)
      ? ''
      : callId;
  return {
    ...?applicationData,
    'application': application,
    'call_id': slot,
    'scope': 'm.room',
    'device_id': deviceId,
    'membershipID': '$userId:$deviceId',
    'expires': expires,
    'm.call.intent': ?callIntent,
    'capabilities': ?capabilities,
    'focus_active': {'type': 'livekit', 'focus_selection': 'multi_sfu'},
    'foci_preferred': [
      for (final t in transports)
        t.isLivekit ? t.copyWithType(kLegacyLivekitTransportType).json : t.json,
    ],
    'created_ts': ?createdTs,
  };
}

/// 送信用の `m.rtc.member` の content（StickyEventMembershipManager.makeMyMembership）。
///
/// matrix.org は sticky events（MSC4354）が無効なので現状は使わない。
/// サーバーが対応したときのためのインターフェースとして用意している。
Map<String, Object?> buildRtcMembershipContent({
  required String userId,
  required String deviceId,
  required String memberId,
  required List<RtcTransport> transports,
  String application = kCallApplication,
  String callId = kRoomCallId,
  String? intent = 'm.audio',
}) {
  final published = <Map<String, Object?>>[];
  for (final t in transports) {
    final j = t.isLivekit ? t.copyWithType(kLivekitTransportType).json : t.json;
    if (!published.any((p) => _deepEquals(p, j))) published.add(j);
  }
  return {
    'application': {'type': application, 'intent': ?intent},
    'slot_id': '$application#$callId',
    'transports': {
      'published': published,
      'can_subscribe': [kLivekitTransportType],
    },
    'member': {
      'device_id': deviceId,
      'user_id': userId,
      'id': memberId,
      'membership': 'join',
    },
    'msc4354_sticky_key': memberId,
  };
}

/// 退出用の `m.rtc.member` の content（makeMyLeftMembership）。
Map<String, Object?> buildRtcLeftMembershipContent({
  required String memberId,
  String application = kCallApplication,
  String callId = kRoomCallId,
}) => {
  'slot_id': '$application#$callId',
  'member': {'id': memberId, 'membership': 'leave'},
  'msc4354_sticky_key': memberId,
};

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_deepEquals(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// テストや変更検知で使う content の深い比較。
bool rtcContentEquals(Object? a, Object? b) => _deepEquals(a, b);

/// MSC4195 の `/get_token` が割り当てるハッシュ化参加者 ID を計算する。
///
/// `unpaddedBase64(sha256(utf8(jsonEncode([userId, memberId]))))`
String computeHashedBackendIdentity(String userId, String memberId) {
  final digest = sha256.convert(utf8.encode(jsonEncode([userId, memberId])));
  return base64.encode(digest.bytes).replaceAll('=', '');
}

/// Multi-SFU でサブスクライブ接続するリモート SFU の情報。
@immutable
class RtcSubscriberTarget {
  const RtcSubscriberTarget({
    required this.key,
    required this.transports,
    this.ownerServerName,
  });

  /// 重複接続を防ぐための正規化キー（[RtcTransport.endpointKey]）。
  final String key;

  /// 試す順の LiveKit トランスポート（優先トランスポート＋同一メンバーが広告する代替）。
  final List<RtcTransport> transports;

  /// メンバーシップ送信者のホームサーバー名（MSC4195 `get_token` の `server_name` 用）。
  final String? ownerServerName;
}

/// Matrix ユーザー ID（`@localpart:server_name`）からサーバー名を取り出す。
String? extractMatrixServerName(String userId) {
  final i = userId.indexOf(':');
  if (!userId.startsWith('@') || i <= 1 || i + 1 >= userId.length) return null;
  return userId.substring(i + 1);
}

/// LiveKit SFU の WebSocket URL から正規化キー（`url:...`）を作る。空なら null。
String? livekitUrlEndpointKey(String? url) {
  if (url == null) return null;
  final norm = _trimTrailingSlash(url);
  return norm.isEmpty ? null : 'url:$norm';
}

/// Multi-SFU で追加のサブスクライブ接続が必要なリモート SFU を抽出する。
///
/// 自分自身のメンバーシップと、自分の送信先 SFU（[ownTransportKeys]）と同じ SFU は
/// 除外し、同じ SFU を使う複数参加者は 1 件にまとめる。
/// 各ターゲットにはメンバーシップ送信者のサーバー名（[RtcSubscriberTarget.ownerServerName]）と
/// 代替トランスポート（例: CS API 失敗時の `livekit_service_url` フォールバック）を保持する。
Map<String, RtcSubscriberTarget> selectSubscriberTransports({
  required Iterable<RtcCallMembership> memberships,
  required String ownUserId,
  required String ownDeviceId,
  required Set<String> ownTransportKeys,
}) {
  final result = <String, RtcSubscriberTarget>{};
  for (final m in memberships) {
    if (m.userId == ownUserId && m.deviceId == ownDeviceId) continue;
    final lk = m.transports.where((t) => t.isLivekit).toList();
    if (lk.isEmpty) continue;
    // いずれかのトランスポートが自分の送信先 SFU と一致する場合は重複接続しない。
    if (ownTransportKeys.isNotEmpty &&
        lk.any((t) => t.endpointKeys.any(ownTransportKeys.contains))) {
      continue;
    }
    final primary = selectLivekitTransport(lk);
    final key = primary?.endpointKey;
    if (primary == null || key == null) continue;
    final ordered = <RtcTransport>[
      primary,
      for (final t in lk)
        if (t != primary) t,
    ];
    final explicitServer = primary.serverName;
    final inferredServer = explicitServer ?? extractMatrixServerName(m.userId);
    final existing = result[key];
    if (existing == null) {
      result[key] = RtcSubscriberTarget(
        key: key,
        transports: List.unmodifiable(ordered),
        ownerServerName: inferredServer,
      );
    } else {
      final merged = List<RtcTransport>.of(existing.transports);
      for (final t in ordered) {
        if (!merged.contains(t)) merged.add(t);
      }
      // 明示的な server_name を持つ後続メンバーがあればそれを優先して補完する。
      final nextServer =
          explicitServer ?? existing.ownerServerName ?? inferredServer;
      result[key] = RtcSubscriberTarget(
        key: key,
        transports: List.unmodifiable(merged),
        ownerServerName: nextServer,
      );
    }
  }
  return result;
}

String _trimTrailingSlash(String url) {
  var s = url.trim();
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}
