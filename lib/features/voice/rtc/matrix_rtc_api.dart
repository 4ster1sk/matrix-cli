// rtc/ の抽象 API を matrix SDK（famedly）の Client で実装したもの。
//
// - [MatrixRtcMembershipApi]: state event / delayed events（MSC4140）
// - [MatrixRtcToDeviceApi]: Olm で暗号化した to-device の送信
// - [requestRtcOpenIdToken]: OpenID トークンの取得
// - [serverSupportsDelayedEvents]: `/versions` の unstable_features を確認する
//
// Flutter に依存しない純粋な Dart。

import 'package:matrix/matrix.dart';

import 'key_transport.dart';
import 'livekit_token.dart';
import 'membership_manager.dart';

class MatrixRtcMembershipApi implements RtcMembershipApi {
  MatrixRtcMembershipApi(this.client);
  final Client client;

  @override
  Future<void> sendStateEvent(
    String roomId,
    String eventType,
    String stateKey,
    Map<String, Object?> content,
  ) => client.setRoomStateWithKey(RoomId(roomId), eventType, stateKey, content);

  @override
  Future<String> sendDelayedStateEvent(
    String roomId,
    String eventType,
    String stateKey,
    Map<String, Object?> content, {
    required int delayMs,
  }) => client.setRoomStateWithKeyWithDelay(
    roomId,
    eventType,
    stateKey,
    delayMs,
    content,
  );

  @override
  Future<void> restartDelayedEvent(String delayId) =>
      client.manageDelayedEvent(delayId, DelayedEventAction.restart);

  @override
  Future<void> sendDelayedEventNow(String delayId) =>
      client.manageDelayedEvent(delayId, DelayedEventAction.send);

  @override
  Future<void> cancelDelayedEvent(String delayId) =>
      client.manageDelayedEvent(delayId, DelayedEventAction.cancel);
}

class MatrixRtcToDeviceApi implements RtcToDeviceApi {
  MatrixRtcToDeviceApi(this.client);
  final Client client;

  @override
  Future<void> sendEncryptedToDevice(
    String eventType,
    List<RtcKeyTarget> targets,
    Map<String, Object?> content,
  ) async {
    var keys = _lookup(targets);
    if (keys.length < targets.length) {
      // 鍵をまだ知らないデバイスがあれば取得し直す。
      await client.updateUserDeviceKeys(
        additionalUsers: targets.map((t) => t.userId).toSet(),
      );
      keys = _lookup(targets);
    }
    if (keys.isEmpty) return;
    await client.sendToDeviceEncrypted(keys, eventType, content);
  }

  List<DeviceKeys> _lookup(List<RtcKeyTarget> targets) => [
    for (final t in targets)
      ?client.userDeviceKeys[t.userId]?.deviceKeys[t.deviceId],
  ];

  /// 既知のデバイスの curve25519 鍵（自称デバイス ID の確認用）。
  String? curve25519KeyOf(String userId, String deviceId) =>
      client.userDeviceKeys[userId]?.deviceKeys[deviceId]?.curve25519Key;
}

/// `POST /user/{userId}/openid/request_token`。
Future<RtcOpenIdToken> requestRtcOpenIdToken(Client client) async {
  final userId = client.userID;
  if (userId == null) throw StateError('ログインしていません');
  final c = await client.requestOpenIdToken(userId, {});
  return RtcOpenIdToken(
    accessToken: c.accessToken,
    tokenType: c.tokenType,
    matrixServerName: c.matrixServerName,
    expiresIn: c.expiresIn,
  );
}

/// サーバーが delayed events（MSC4140）を有効にしているか。
Future<bool> serverSupportsDelayedEvents(Client client) async {
  try {
    final v = await client.getVersions();
    return v.unstableFeatures?['org.matrix.msc4140'] == true;
  } on Object {
    return false;
  }
}
