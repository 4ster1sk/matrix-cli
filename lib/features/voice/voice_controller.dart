// 音声通話の制御（UI から使う唯一の入口）。
//
// Riverpod には依存しない素の Dart クラス。UI 側でラップして使う。
//
// ## 公開 API
//
// ```dart
// final vc = VoiceController(client, settings: savedSettings);
// vc.state / vc.stateStream                 // 自分の通話の状態（VoiceCallState）
// await vc.join(room);                      // 通話に参加（別ルームに参加中なら先に退出）
// await vc.leave();                         // 退出
// await vc.setMuted(true);                  // マイクミュート
// await vc.setDeafened(true);               // スピーカーミュート（自分のマイクもミュート）
// vc.setPttPressed(true);                   // PTT キーの押下状態
// await vc.setParticipantVolume(uid, did, 0.5);
// await vc.updateSettings(newSettings);     // デバイス・音声処理・VAD・入力モード
// vc.roomParticipants(room);                // サイドバー用（未参加ルームの通話参加者）
// vc.roomParticipantsChanged                // 参加者が変わったルーム ID
// vc.activeCallRoomIds                      // 通話が行われているルーム ID
// await vc.startMicTest(); vc.inputLevelDb; await vc.stopMicTest();
// await vc.listAudioDevices(); vc.audioDevicesChanged
// await vc.dispose();
// ```
//
// ## 参加の流れ（docs/design/implementation_plan.md「参加シーケンス」）
//
// 1. トランスポートの探索（/rtc/transports → well-known）
// 2. OpenID トークン → lk-jwt-service で JWT（`/sfu/get` → `/get_token` の順。
//    理由は rtc/livekit_token.dart の冒頭を参照）
// 3. LiveKit に接続し、マイクを publish（暗号化ルームでは E2EE を有効にする）
// 4. `org.matrix.msc3401.call.member` を送信（以後 expires の 80% ごとに更新）
// 5. 暗号化ルームでは `io.element.call.encryption_keys` で鍵を配る
//
// ## 送信の制御
//
// - ミュート/スピーカーミュート: LiveKit の mute（相手にミュートとして通知される）
// - VAD/PTT のゲート: 送信トラックの `enabled` を切り替える（相手にはミュートとして
//   通知しない。Discord と同じく「話していない」だけに見える）
// - VAD のレベルは、送信用とは別のメーター用トラックから測る（送信トラックを
//   無効化している間もレベルを測れるようにするため）。設定画面のマイクテストも同じ
//   メーターを使う。メーターが動かない環境では VAD は「常に開」になる。

import 'dart:async';
import 'dart:typed_data';

// flutter_webrtc は livekit_client 経由の推移的依存（Helper.setVolume に使う）。
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';

import 'audio_backend.dart';
import 'audio_settings.dart';
import 'mic_test_recorder.dart';
import 'rtc/call_membership.dart';
import 'rtc/key_transport.dart';
import 'rtc/livekit_token.dart';
import 'rtc/matrix_key_provider.dart';
import 'rtc/matrix_rtc_api.dart';
import 'rtc/matrix_rtc_session.dart';
import 'rtc/membership_manager.dart';
import 'rtc/transport_discovery.dart';
import 'vad_gate.dart';
import 'voice_models.dart';

/// 入出力デバイス。
class VoiceAudioDevice {
  const VoiceAudioDevice({
    required this.id,
    required this.label,
    required this.isInput,
  });

  final String id;
  final String label;
  final bool isInput;

  @override
  bool operator ==(Object other) =>
      other is VoiceAudioDevice &&
      other.id == id &&
      other.label == label &&
      other.isInput == isInput;

  @override
  int get hashCode => Object.hash(id, label, isInput);

  @override
  String toString() => 'VoiceAudioDevice(${isInput ? 'in' : 'out'} $id $label)';
}

class VoiceController {
  VoiceController(
    this.client, {
    AudioSettings settings = const AudioSettings(),
    http.Client? httpClient,
    MatrixRtcSessionManager? sessionManager,
    this.tokenEndpointOrder = const [
      LivekitTokenEndpoint.sfuGet,
      LivekitTokenEndpoint.getToken,
    ],
    this.membershipConfig = const RtcMembershipConfig(),
    MicTestAudioPlayer? micTestPlayer,
  }) : _settings = settings,
       _http = httpClient ?? http.Client(),
       _ownsHttp = httpClient == null,
       sessions = sessionManager ?? MatrixRtcSessionManager(client),
       _ownsSessions = sessionManager == null,
       _gate = VadGate(thresholdDb: settings.vadThresholdDb),
       _micTestRecorder = MicTestRecorder(player: micTestPlayer) {
    _state = VoiceCallState(inputMode: settings.inputMode);
    sessions.start();
    _sessionsSub = sessions.onRoomChanged.listen(_roomChanged.add);
    _micTestSub = _micTestRecorder.stateStream.listen(_onMicTestStateChanged);
  }

  /// スピーカーミュートを共有する LiveKit の参加者属性のキー（このアプリ独自）。
  static const deafenedAttribute = 'matrix_voice.deafened';

  final Client client;

  /// 全ルームの通話メンバーシップ。
  final MatrixRtcSessionManager sessions;
  final bool _ownsSessions;

  /// lk-jwt-service のエンドポイントを試す順番。
  final List<LivekitTokenEndpoint> tokenEndpointOrder;

  /// メンバーシップの送信設定。delayed events の使用はサーバーの対応状況で上書きする。
  final RtcMembershipConfig membershipConfig;

  final http.Client _http;
  final bool _ownsHttp;

  AudioSettings _settings;
  AudioSettings get settings => _settings;

  late VoiceCallState _state;
  VoiceCallState get state => _state;
  final _stateController = StreamController<VoiceCallState>.broadcast();
  Stream<VoiceCallState> get stateStream => _stateController.stream;

  final _roomChanged = StreamController<String>.broadcast();
  StreamSubscription<String>? _sessionsSub;

  /// 通話参加者が変わったルームの ID。
  Stream<String> get roomParticipantsChanged => _roomChanged.stream;

  final _level = StreamController<double>.broadcast();

  /// マイクの入力レベル（dBFS、-100〜0）。マイクテスト中か VAD 動作中だけ流れる。
  Stream<double> get inputLevelDb => _level.stream;

  // ---- 通話中だけ有効なもの ----
  int _generation = 0;
  Room? _room;
  lk.Room? _lkRoom;
  lk.EventsListener<lk.RoomEvent>? _lkListener;
  lk.LocalAudioTrack? _micTrack;
  RtcMembershipManager? _membership;
  MatrixRtcSession? _session;
  StreamSubscription<List<RtcCallMembership>>? _sessionSub;
  StreamSubscription<Object>? _membershipErrorSub;
  MatrixKeyProvider? _keyProvider;
  ToDeviceKeyTransport? _keyTransport;
  RtcEncryptionManager? _encryption;
  StreamSubscription<ToDeviceEvent>? _toDeviceSub;
  String? _localIdentity;

  // ---- ユーザー操作の状態（通話をまたいで保持） ----
  bool _selfMuted = false;
  bool _deafened = false;
  bool _pttPressed = false;
  final Map<String, double> _volumes = {};

  // ---- 入力レベル・VAD・マイクテスト ----
  final VadGate _gate;
  final MicTestRecorder _micTestRecorder;
  StreamSubscription<MicTestState>? _micTestSub;
  bool _wasMicTestActive = false;
  bool _disposed = false;
  _MicLevelMeter? _meter;
  bool _micTest = false;
  bool _meterUnavailable = false;
  double _lastLevelDb = kSilenceDb;
  Timer? _meterWatchdog;

  bool get micTestRunning => _micTest;
  MicTestState get micTestState => _micTestRecorder.state;
  Stream<MicTestState> get micTestStateStream => _micTestRecorder.stateStream;

  void _emit(VoiceCallState s) {
    _state = s;
    if (!_stateController.isClosed) _stateController.add(s);
  }

  void _checkGen(int gen) {
    if (gen != _generation) throw const _JoinCancelled();
  }

  // ===================================================================
  // 参加・退出
  // ===================================================================

  /// [room] の通話に参加する。失敗しても例外は投げず、状態を failed にする。
  Future<void> join(Room room) async {
    if (_state.isActive) {
      if (_state.roomId == room.id) return;
      await leave();
    }
    final gen = ++_generation;
    _room = room;
    _emit(
      VoiceCallState(
        roomId: room.id,
        status: VoiceConnectionStatus.connecting,
        selfMuted: _selfMuted,
        selfDeafened: _deafened,
        inputMode: _settings.inputMode,
        pttPressed: _pttPressed,
        e2ee: room.encrypted,
      ),
    );
    try {
      await _connect(gen, room);
    } on _JoinCancelled {
      return;
    } on Object catch (e) {
      if (gen != _generation) return;
      await _teardown(sendLeave: true);
      _emit(
        VoiceCallState(
          roomId: room.id,
          status: VoiceConnectionStatus.failed,
          selfMuted: _selfMuted,
          selfDeafened: _deafened,
          inputMode: _settings.inputMode,
          e2ee: room.encrypted,
          error: e.toString(),
        ),
      );
    }
  }

  Future<void> _connect(int gen, Room room) async {
    if (!audioBackendAvailable) throw const NoAudioBackendException();
    final userId = client.userID;
    final deviceId = client.deviceID;
    final homeserver = client.homeserver;
    if (userId == null || deviceId == null || homeserver == null) {
      throw StateError('ログインしていません');
    }
    final memberId = '$userId:$deviceId';

    // 1. トランスポート
    final discovery = RtcTransportDiscovery(
      homeserver: homeserver,
      accessToken: () => client.accessToken,
      serverName: userId.domain ?? homeserver.host,
      httpClient: _http,
    );
    final transport = await discovery.discoverPreferredLivekit();
    _checkGen(gen);

    // 2. JWT
    final tokens = LivekitTokenProvider(
      openIdToken: () => requestRtcOpenIdToken(client),
      httpClient: _http,
      endpointOrder: tokenEndpointOrder,
      homeserver: homeserver,
      accessToken: () => client.accessToken,
    );
    final serviceUrl = transport.livekitServiceUrl;
    final LivekitSfuConfig sfu;
    if (serviceUrl != null) {
      sfu = await tokens.getSfuConfig(
        serviceUrl: serviceUrl,
        roomId: room.id,
        userId: userId,
        deviceId: deviceId,
        memberId: memberId,
      );
    } else {
      sfu = await tokens.getSfuConfigViaHomeserver(
        sfuUrl: transport.url!,
        roomId: room.id,
        memberId: memberId,
        serverName: userId.domain,
      );
    }
    _checkGen(gen);
    _localIdentity = sfu.identity.isNotEmpty ? sfu.identity : memberId;

    // 3. LiveKit
    final e2ee = room.encrypted;
    final keyProvider = e2ee ? await MatrixKeyProvider.create() : null;
    _checkGen(gen);
    _keyProvider = keyProvider;
    final lkRoom = lk.Room(
      roomOptions: lk.RoomOptions(
        defaultAudioCaptureOptions: _captureOptions(),
        defaultAudioPublishOptions: const lk.AudioPublishOptions(red: false),
        // フレームだけを暗号化する（Element Call と同じ。データチャネルは暗号化しない）。
        // ignore: deprecated_member_use
        e2eeOptions: keyProvider == null
            ? null
            : lk.E2EEOptions(keyProvider: keyProvider.keyProvider),
      ),
    );
    _lkRoom = lkRoom;
    final listener = lkRoom.createListener();
    _lkListener = listener;
    listener.listen((event) => _onLivekitEvent(gen, event));
    await lkRoom.connect(sfu.url, sfu.jwt);
    if (gen != _generation) {
      // 接続中に退出・別ルームへの参加が要求された。
      try {
        await lkRoom.disconnect();
        await lkRoom.dispose();
      } on Object {
        // 退出処理側で既に破棄されている。
      }
      throw const _JoinCancelled();
    }
    final outputId = _settings.outputDeviceId;
    if (outputId != null) {
      final out = await _findDevice(outputId, input: false);
      if (out != null) await lkRoom.setAudioOutputDevice(out);
    }
    await _publishDeafenedAttribute();

    // 4. メンバーシップの監視と E2EE の準備
    final session = sessions.sessionFor(room);
    _session = session;
    _sessionSub = session.onMembershipsChanged.listen(
      (list) => _onMembershipsChanged(gen, list),
    );
    if (e2ee) {
      _startEncryption(room, userId, deviceId, memberId, session);
      // 自分の最初の鍵を LiveKit に設定してから publish する。
      await _flushKeyOps();
    }
    _checkGen(gen);

    // 5. マイク
    final track = await lk.LocalAudioTrack.create(_captureOptions());
    _micTrack = track;
    if (gen != _generation) {
      await track.stop();
      throw const _JoinCancelled();
    }
    await lkRoom.localParticipant?.publishAudioTrack(
      track,
      publishOptions: const lk.AudioPublishOptions(red: false),
    );
    _checkGen(gen);
    if (e2ee) await _applyOwnKeyIndex();
    await _applyTransmit();
    await _updateMeter();

    // 6. メンバーシップ
    final membership = RtcMembershipManager(
      api: MatrixRtcMembershipApi(client),
      roomId: room.id,
      userId: userId,
      deviceId: deviceId,
      // 旧い Element Call との互換のため livekit_alias（= ルーム ID）も載せる。
      transports: serviceUrl != null
          ? [
              RtcTransport.livekit(
                livekitServiceUrl: serviceUrl,
                livekitAlias: room.id,
              ),
            ]
          : [transport],
      roomVersion:
          room.getState(EventTypes.RoomCreate)?.content['room_version']
              as String?,
      config: membershipConfig.copyWith(
        // サーバーが MSC4140 を有効にしているときだけ delayed leave を使う。
        useDelayedEvents:
            membershipConfig.useDelayedEvents &&
            await serverSupportsDelayedEvents(client),
      ),
    );
    _membership = membership;
    _checkGen(gen);
    _membershipErrorSub = membership.errors.listen((e) {
      if (gen != _generation) return;
      unawaited(_failCall('メンバーシップを維持できませんでした: $e'));
    });
    await membership.join();
    _checkGen(gen);
    membership.onMembershipsChanged(session.memberships);
    _encryption?.onMembershipsUpdate();

    _emit(
      _state.copyWith(
        status: VoiceConnectionStatus.connected,
        clearError: true,
      ),
    );
    _rebuildParticipants();
  }

  void _startEncryption(
    Room room,
    String userId,
    String deviceId,
    String memberId,
    MatrixRtcSession session,
  ) {
    final api = MatrixRtcToDeviceApi(client);
    final transport = ToDeviceKeyTransport(
      api: api,
      roomId: room.id,
      userId: userId,
      deviceId: deviceId,
      memberId: memberId,
    );
    _keyTransport = transport;
    _toDeviceSub = client.onToDeviceEvent.stream.listen((e) {
      final enc = e.encryptedContent;
      final senderKey = enc?['sender_key'];
      transport.handleToDeviceEvent(
        type: e.type,
        sender: e.senderId,
        content: e.content,
        wasEncrypted: enc != null,
        senderCurve25519Key: senderKey is String ? senderKey : null,
        knownDeviceCurve25519Key: api.curve25519KeyOf,
      );
    });
    final encryption = RtcEncryptionManager(
      userId: userId,
      deviceId: deviceId,
      memberId: memberId,
      ownBackendIdentities: [_localIdentity ?? memberId],
      getMemberships: () => session.memberships,
      transport: transport,
      onMediaKey: _onMediaKey,
    );
    _encryption = encryption;
    encryption
      ..join()
      ..onMembershipsUpdate();
  }

  final List<Future<void>> _keyOps = [];

  void _onMediaKey(RtcMediaKeyUpdate u) {
    final kp = _keyProvider;
    if (kp == null) return;
    final op = () async {
      await kp.setKey(
        participantIdentity: u.backendIdentity,
        index: u.index,
        key: u.key,
      );
      // ネイティブの送信側 FrameCryptor は鍵インデックスを自動で切り替えないので、
      // 自分の鍵が変わったら明示的に切り替える（JS 版 LiveKit は setKey で切り替わる）。
      if (u.isLocal) await _applyOwnKeyIndex(u.index);
    }();
    _keyOps.add(op);
    unawaited(op.whenComplete(() => _keyOps.remove(op)));
  }

  Future<void> _flushKeyOps() async {
    while (_keyOps.isNotEmpty) {
      await Future.wait(List.of(_keyOps));
    }
  }

  Future<void> _applyOwnKeyIndex([int? index]) async {
    final i = index ?? _encryption?.currentKeyIndex;
    final mgr = _lkRoom?.e2eeManager;
    if (i == null || mgr == null) return;
    try {
      await mgr.setKeyIndex(i);
    } on Object {
      // 送信トラックがまだ無い場合など。publish 後にもう一度呼ぶ。
    }
  }

  void _onMembershipsChanged(int gen, List<RtcCallMembership> list) {
    if (gen != _generation) return;
    _membership?.onMembershipsChanged(list);
    _encryption?.onMembershipsUpdate();
    _rebuildParticipants();
  }

  /// 通話から退出する。
  Future<void> leave() async {
    _generation++;
    final roomId = _state.roomId;
    await _teardown(sendLeave: true);
    _emit(
      VoiceCallState(
        selfMuted: _selfMuted,
        selfDeafened: _deafened,
        inputMode: _settings.inputMode,
      ),
    );
    if (roomId != null && !_roomChanged.isClosed) _roomChanged.add(roomId);
  }

  Future<void> _failCall(String message) async {
    final roomId = _state.roomId;
    final e2ee = _state.e2ee;
    _generation++;
    await _teardown(sendLeave: true);
    _emit(
      VoiceCallState(
        roomId: roomId,
        status: VoiceConnectionStatus.failed,
        selfMuted: _selfMuted,
        selfDeafened: _deafened,
        inputMode: _settings.inputMode,
        e2ee: e2ee,
        error: message,
      ),
    );
  }

  Future<void> _teardown({required bool sendLeave}) async {
    final membership = _membership;
    _membership = null;
    await _membershipErrorSub?.cancel();
    _membershipErrorSub = null;
    await _sessionSub?.cancel();
    _sessionSub = null;
    _session = null;
    if (membership != null) {
      if (sendLeave) {
        try {
          await membership.leave(timeout: const Duration(seconds: 5));
        } on Object {
          // 送れなくても expires で消える。
        }
      }
      await membership.dispose();
    }
    await _toDeviceSub?.cancel();
    _toDeviceSub = null;
    await _encryption?.leave();
    _encryption = null;
    await _keyTransport?.dispose();
    _keyTransport = null;
    _keyOps.clear();
    final listener = _lkListener;
    _lkListener = null;
    await listener?.dispose();
    final track = _micTrack;
    _micTrack = null;
    final lkRoom = _lkRoom;
    _lkRoom = null;
    try {
      await lkRoom?.disconnect();
    } on Object {
      // 既に切断されている。
    }
    try {
      await track?.stop();
    } on Object {
      // 既に止まっている。
    }
    try {
      await lkRoom?.dispose();
    } on Object {
      // 破棄済み。
    }
    _keyProvider = null;
    _room = null;
    _localIdentity = null;
    _gate.reset();
    await _updateMeter();
  }

  // ===================================================================
  // LiveKit のイベント
  // ===================================================================

  void _onLivekitEvent(int gen, lk.RoomEvent event) {
    if (gen != _generation) return;
    switch (event) {
      case lk.RoomReconnectingEvent():
      case lk.RoomAttemptReconnectEvent():
        if (_state.status == VoiceConnectionStatus.connected) {
          _emit(_state.copyWith(status: VoiceConnectionStatus.reconnecting));
        }
      case lk.RoomReconnectedEvent():
        if (_state.status == VoiceConnectionStatus.reconnecting) {
          _emit(_state.copyWith(status: VoiceConnectionStatus.connected));
        }
        unawaited(_publishDeafenedAttribute());
      case lk.RoomDisconnectedEvent(:final reason):
        if (reason != lk.DisconnectReason.clientInitiated && _state.isActive) {
          unawaited(_failCall('SFU から切断されました（${reason?.name}）'));
          return;
        }
      case lk.TrackSubscribedEvent(:final participant, :final track):
        if (track is lk.RemoteAudioTrack) {
          unawaited(_applyRemoteAudio(participant.identity, track));
        }
      default:
        break;
    }
    _rebuildParticipants();
  }

  Future<void> _applyRemoteAudio(
    String identity,
    lk.RemoteAudioTrack track,
  ) async {
    try {
      if (_deafened) {
        await track.disable();
      } else {
        await track.enable();
        final v = _volumes[_keyForIdentity(identity)];
        if (v != null) await rtc.Helper.setVolume(v, track.mediaStreamTrack);
      }
    } on Object {
      // 破棄済みのトラックなど。
    }
  }

  /// LiveKit の参加者 ID（`<user_id>:<device_id>`）を VoiceParticipant.key に変換する。
  static String _keyForIdentity(String identity) {
    final parsed = parseLegacyIdentity(identity);
    return parsed == null ? identity : '${parsed.userId}|${parsed.deviceId}';
  }

  /// `@user:server:DEVICE` を分解する（デバイス ID は最後の `:` 以降）。
  static ({String userId, String deviceId})? parseLegacyIdentity(
    String identity,
  ) {
    if (!identity.startsWith('@')) return null;
    final i = identity.lastIndexOf(':');
    final first = identity.indexOf(':');
    if (i <= first) return null;
    return (
      userId: identity.substring(0, i),
      deviceId: identity.substring(i + 1),
    );
  }

  // ===================================================================
  // 参加者一覧
  // ===================================================================

  void _rebuildParticipants() {
    final room = _room;
    if (room == null || !_state.isActive) return;
    final memberships = _session?.memberships ?? const <RtcCallMembership>[];
    final lkRoom = _lkRoom;
    final me = client.userID;
    final myDevice = client.deviceID;
    final remoteByKey = <String, lk.RemoteParticipant>{};
    if (lkRoom != null) {
      for (final p in lkRoom.remoteParticipants.values) {
        remoteByKey[_keyForIdentity(p.identity)] = p;
      }
    }
    final out = <VoiceParticipant>[];
    final seen = <String>{};
    VoiceParticipant build(String userId, String deviceId) {
      final key = '$userId|$deviceId';
      final isLocal = userId == me && deviceId == myDevice;
      final base = _baseParticipant(room, userId, deviceId, isLocal: isLocal);
      if (isLocal) {
        final local = lkRoom?.localParticipant;
        final speaking =
            _state.transmitting &&
            ((local?.isSpeaking ?? false) ||
                _lastLevelDb >= _settings.vadThresholdDb);
        return base.copyWith(
          isSpeaking: speaking,
          isMuted: _selfMuted || _deafened,
          isDeafened: _deafened,
          quality: _quality(local?.connectionQuality),
        );
      }
      final p = remoteByKey[key];
      if (p == null) return base.copyWith(volume: _volumes[key]);
      return base.copyWith(
        isSpeaking: p.isSpeaking,
        isMuted: p.isMuted,
        isDeafened: p.attributes[deafenedAttribute] == 'true',
        quality: _quality(p.connectionQuality),
        volume: _volumes[key],
      );
    }

    for (final m in memberships) {
      if (!seen.add(m.key)) continue;
      out.add(build(m.userId, m.deviceId));
    }
    // メンバーシップがまだ sync で届いていない自分も表示する。
    if (me != null && myDevice != null && seen.add('$me|$myDevice')) {
      out.add(build(me, myDevice));
    }
    // メンバーシップが無いが SFU にはいる参加者（期限切れ直前など）。
    for (final e in remoteByKey.entries) {
      if (seen.contains(e.key)) continue;
      final parsed = parseLegacyIdentity(e.value.identity);
      if (parsed == null) continue;
      seen.add(e.key);
      out.add(build(parsed.userId, parsed.deviceId));
    }
    if (_listEquals(out, _state.participants)) return;
    _emit(_state.copyWith(participants: List.unmodifiable(out)));
    if (!_roomChanged.isClosed) _roomChanged.add(room.id);
  }

  VoiceParticipant _baseParticipant(
    Room room,
    String userId,
    String deviceId, {
    bool isLocal = false,
  }) {
    final user = room.unsafeGetUserFromMemoryOrFallback(UserId(userId));
    return VoiceParticipant(
      userId: userId,
      deviceId: deviceId,
      displayName: user.calcDisplayname(),
      avatarUrl: user.avatarUrl,
      isLocal: isLocal,
      volume: _volumes['$userId|$deviceId'] ?? 1.0,
    );
  }

  static VoiceQuality _quality(lk.ConnectionQuality? q) => switch (q) {
    lk.ConnectionQuality.excellent => VoiceQuality.excellent,
    lk.ConnectionQuality.good => VoiceQuality.good,
    lk.ConnectionQuality.poor || lk.ConnectionQuality.lost => VoiceQuality.poor,
    _ => VoiceQuality.unknown,
  };

  static bool _listEquals(List<VoiceParticipant> a, List<VoiceParticipant> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// サイドバー用: [room] の通話参加者。
  ///
  /// 自分が参加中のルームなら LiveKit の情報で補完した一覧、それ以外はルーム状態の
  /// メンバーシップから作った一覧（発話中などは分からない）を返す。
  List<VoiceParticipant> roomParticipants(Room room) {
    if (_state.isActive && _state.roomId == room.id) {
      return _state.participants;
    }
    final me = client.userID;
    final myDevice = client.deviceID;
    final seen = <String>{};
    return [
      for (final m in sessions.sessionFor(room).memberships)
        if (seen.add(m.key))
          _baseParticipant(
            room,
            m.userId,
            m.deviceId,
            isLocal: m.userId == me && m.deviceId == myDevice,
          ),
    ];
  }

  /// 通話が行われている（参加者が 1 人以上いる）ルームの ID。
  Set<String> get activeCallRoomIds => sessions.activeCalls.keys.toSet();

  // ===================================================================
  // ミュート・スピーカーミュート・PTT・音量
  // ===================================================================

  Future<void> setMuted(bool muted) async {
    _selfMuted = muted;
    if (!muted && _deafened) {
      // Discord と同じく、スピーカーミュート中にマイクを戻したら両方解除する。
      await setDeafened(false);
      return;
    }
    _emit(_state.copyWith(selfMuted: muted));
    await _applyTransmit();
    await _updateMeter();
    _rebuildParticipants();
  }

  Future<void> setDeafened(bool deafened) async {
    _deafened = deafened;
    _emit(_state.copyWith(selfDeafened: deafened));
    final lkRoom = _lkRoom;
    if (lkRoom != null) {
      for (final p in lkRoom.remoteParticipants.values) {
        for (final pub in p.audioTrackPublications) {
          final t = pub.track;
          if (t != null) await _applyRemoteAudio(p.identity, t);
        }
      }
    }
    await _publishDeafenedAttribute();
    await _applyTransmit();
    await _updateMeter();
    _rebuildParticipants();
  }

  Future<void> _publishDeafenedAttribute() async {
    final local = _lkRoom?.localParticipant;
    if (local == null) return;
    try {
      await local.setAttributes({
        deafenedAttribute: _deafened ? 'true' : 'false',
      });
    } on Object {
      // JWT に属性更新の権限が無い場合は共有できないだけ。
    }
  }

  /// PTT キーの押下状態。入力モードが PTT のときだけ送信に影響する。
  void setPttPressed(bool pressed) {
    if (_pttPressed == pressed) return;
    _pttPressed = pressed;
    _emit(_state.copyWith(pttPressed: pressed));
    unawaited(_applyTransmit());
  }

  /// 参加者ごとの再生音量（0.0〜1.0）。このデバイスだけの設定。
  Future<void> setParticipantVolume(
    String userId,
    String deviceId,
    double volume,
  ) async {
    final v = volume.clamp(0.0, 1.0).toDouble();
    _volumes['$userId|$deviceId'] = v;
    final p = _lkRoom?.remoteParticipants['$userId:$deviceId'];
    if (p != null && !_deafened) {
      for (final pub in p.audioTrackPublications) {
        final t = pub.track;
        if (t == null) continue;
        try {
          await rtc.Helper.setVolume(v, t.mediaStreamTrack);
        } on Object {
          // 非対応のプラットフォーム。
        }
      }
    }
    _rebuildParticipants();
  }

  /// ミュート・VAD・PTT を送信トラックに反映する。
  Future<void> _applyTransmit() async {
    final effectiveMuted = _selfMuted || _deafened;
    final testingAudio =
        _micTestRecorder.state.isRecording || _micTestRecorder.state.isPlaying;
    final gateOpen =
        !testingAudio &&
        (_settings.inputMode == VoiceInputMode.vad
            ? (_gate.isOpen || _meterUnavailable)
            : _pttPressed);
    final track = _micTrack;
    if (track != null) {
      try {
        if (effectiveMuted) {
          if (!track.muted) await track.mute();
        } else {
          if (track.muted) await track.unmute();
          track.mediaStreamTrack.enabled = gateOpen;
        }
      } on Object {
        // トラックが破棄された直後など。
      }
    }
    final transmitting =
        track != null &&
        _state.status != VoiceConnectionStatus.disconnected &&
        !effectiveMuted &&
        gateOpen;
    if (transmitting != _state.transmitting) {
      _emit(_state.copyWith(transmitting: transmitting));
      _rebuildParticipants();
    }
  }

  // ===================================================================
  // 設定
  // ===================================================================

  lk.AudioCaptureOptions _captureOptions() => lk.AudioCaptureOptions(
    deviceId: _settings.inputDeviceId,
    noiseSuppression: _settings.noiseSuppression,
    echoCancellation: _settings.echoCancellation,
    autoGainControl: _settings.autoGainControl,
  );

  /// 設定を反映する（保存は呼び出し側で AudioSettingsStore を使う）。
  Future<void> updateSettings(AudioSettings next) async {
    final prev = _settings;
    _settings = next;
    _gate.thresholdDb = next.vadThresholdDb;
    final captureChanged =
        prev.inputDeviceId != next.inputDeviceId ||
        prev.noiseSuppression != next.noiseSuppression ||
        prev.echoCancellation != next.echoCancellation ||
        prev.autoGainControl != next.autoGainControl;
    if (captureChanged) {
      final lkRoom = _lkRoom;
      final inputId = next.inputDeviceId;
      if (lkRoom != null && inputId != null) {
        final dev = await _findDevice(inputId, input: true);
        if (dev != null) await lkRoom.setAudioInputDevice(dev);
      }
      final track = _micTrack;
      if (track != null && !track.muted) {
        try {
          await track.restartTrack(_captureOptions());
        } on Object {
          // 失敗したら次のミュート解除で新しい設定が使われる。
        }
      } else if (track != null) {
        track.currentOptions = _captureOptions();
      }
      if (_micTestRecorder.state.isRecording) {
        await _micTestRecorder.reset();
      }
      await _restartMeter();
    }
    if (prev.outputDeviceId != next.outputDeviceId) {
      final outId = next.outputDeviceId;
      final dev = outId == null ? null : await _findDevice(outId, input: false);
      if (dev != null) {
        if (_lkRoom != null) {
          await _lkRoom!.setAudioOutputDevice(dev);
        } else {
          await lk.Hardware.instance.selectAudioOutput(dev);
        }
      }
    }
    if (prev.inputMode != next.inputMode) {
      _gate.reset();
      _emit(_state.copyWith(inputMode: next.inputMode));
    }
    await _applyTransmit();
    await _updateMeter();
  }

  Future<lk.MediaDevice?> _findDevice(String id, {required bool input}) async {
    if (!audioBackendAvailable) return null;
    final list = input
        ? await lk.Hardware.instance.audioInputs()
        : await lk.Hardware.instance.audioOutputs();
    for (final d in list) {
      if (d.deviceId == id) return d;
    }
    return null;
  }

  /// 入出力デバイスの一覧。
  Future<List<VoiceAudioDevice>> listAudioDevices() async {
    if (!audioBackendAvailable) return const [];
    final all = await lk.Hardware.instance.enumerateDevices();
    return [
      for (final d in all)
        if (d.kind == 'audioinput' || d.kind == 'audiooutput')
          VoiceAudioDevice(
            id: d.deviceId,
            label: d.label,
            isInput: d.kind == 'audioinput',
          ),
    ];
  }

  /// デバイスの抜き差し。
  Stream<void> get audioDevicesChanged => audioBackendAvailable
      ? lk.Hardware.instance.onDeviceChange.stream.map((_) {})
      : const Stream<void>.empty();

  // ===================================================================
  // 入力レベル（マイクテスト・VAD）
  // ===================================================================

  /// 設定画面のマイクテストを始める（通話していなくても使える）。
  Future<void> startMicTest() async {
    if (_disposed || !audioBackendAvailable) return;
    _micTest = true;
    await _updateMeter();
  }

  Future<void> stopMicTest() async {
    _micTest = false;
    await _micTestRecorder.reset();
    await _applyTransmit();
    await _updateMeter();
  }

  /// 最大 10 秒間の録音テストを開始する（終了後に自動再生）。
  Future<void> startMicTestRecording() async {
    if (_disposed || !audioBackendAvailable) return;
    _micTest = true;
    await _updateMeter();
    if (_disposed || !_micTest) return;
    await _micTestRecorder.startRecording();
  }

  /// 録音テストを途中で終了し、録音済みの音声を再生する。
  Future<void> stopMicTestRecordingAndPlay() =>
      _micTestRecorder.stopRecordingAndPlay();

  /// 録音済みのテスト音声をもう一度再生する。
  Future<void> replayMicTest() => _micTestRecorder.replay();

  /// テスト音声の再生を停止する。
  Future<void> stopMicTestPlayback() => _micTestRecorder.stopPlayback();

  void _onMicTestStateChanged(MicTestState state) {
    final active = state.isRecording || state.isPlaying;
    if (_wasMicTestActive != active) {
      _wasMicTestActive = active;
      unawaited(_applyTransmit());
    }
    if (!state.isRecording && _meter != null) {
      unawaited(_updateMeter());
    }
  }

  void _onMicRawFrame(
    Uint8List data,
    bool isFloat32,
    int sampleRate,
    int channels,
  ) {
    if (!_micTestRecorder.state.isRecording) return;
    final pcm16 = isFloat32 ? float32ToPcm16(data) : data;
    _micTestRecorder.addPcm16Frame(
      pcm16,
      sampleRate: sampleRate,
      channels: channels,
    );
  }

  bool get _meterNeeded {
    if (_micTest) return true;
    final inCall = _micTrack != null;
    return inCall &&
        _settings.inputMode == VoiceInputMode.vad &&
        !_selfMuted &&
        !_deafened;
  }

  Future<void> _updateMeter() async {
    if (_disposed) return;
    if (_meterNeeded) {
      final needsLoopback = _lkRoom == null;
      if (_meter == null) {
        await _startMeter();
      } else if (_meter!.usesLoopback != needsLoopback) {
        // VC 退出時は ADM が止まってフレームが途絶えるため、録音中でも即切り替え。
        if (needsLoopback || !_micTestRecorder.state.isRecording) {
          await _restartMeter();
        }
      }
    } else {
      await _stopMeter();
    }
  }

  Future<void> _restartMeter() async {
    if (_meter == null) return;
    await _stopMeter();
    await _updateMeter();
  }

  Future<void> _startMeter() async {
    if (_disposed) return;
    final meter = _MicLevelMeter(
      _captureOptions(),
      _onLevel,
      onRawFrame: _onMicRawFrame,
      usesLoopback: _lkRoom == null,
    );
    _meter = meter;
    _meterWatchdog?.cancel();
    try {
      await meter.start();
    } on Object {
      if (identical(_meter, meter)) _meter = null;
      await meter.stop();
      _setMeterUnavailable(true);
      return;
    }
    if (_disposed || !identical(_meter, meter)) {
      await meter.stop();
      return;
    }
    // フレームが一定時間届かなければ、この環境ではメーターが使えないとみなす。
    _meterWatchdog = Timer(const Duration(milliseconds: 1500), () {
      if (identical(_meter, meter) && !meter.receivedFrame) {
        _setMeterUnavailable(true);
      }
    });
  }

  Future<void> _stopMeter() async {
    _meterWatchdog?.cancel();
    _meterWatchdog = null;
    final m = _meter;
    _meter = null;
    _lastLevelDb = kSilenceDb;
    await m?.stop();
  }

  void _setMeterUnavailable(bool v) {
    if (_meterUnavailable == v) return;
    _meterUnavailable = v;
    unawaited(_applyTransmit());
  }

  int _lastLevelEmitMs = 0;

  void _onLevel(double db) {
    _lastLevelDb = db;
    if (_meterUnavailable) _setMeterUnavailable(false);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastLevelEmitMs >= 50 && !_level.isClosed) {
      _lastLevelEmitMs = now;
      _level.add(db);
    }
    if (_gate.feed(db, now)) {
      unawaited(_applyTransmit());
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    await _teardown(sendLeave: true);
    _micTest = false;
    await _micTestSub?.cancel();
    _micTestSub = null;
    await _micTestRecorder.dispose();
    await _stopMeter();
    await _sessionsSub?.cancel();
    if (_ownsSessions) await sessions.dispose();
    await _stateController.close();
    await _roomChanged.close();
    await _level.close();
    if (_ownsHttp) _http.close();
  }
}

class _JoinCancelled implements Exception {
  const _JoinCancelled();
}

/// 送信には使わないメーター専用のマイクトラック。
class _MicLevelMeter {
  _MicLevelMeter(
    this.options,
    this.onLevel, {
    this.onRawFrame,
    this.usesLoopback = false,
  });

  static const _requestSampleRate = 16000;
  static const _requestChannels = 1;

  final lk.AudioCaptureOptions options;
  final void Function(double db) onLevel;
  final void Function(
    Uint8List data,
    bool isFloat32,
    int sampleRate,
    int channels,
  )? onRawFrame;

  /// VC 未接続時（Linux 等）に libwebrtc の ADM 録音を開始するため、
  /// ローカルのダミー PeerConnection ペアに接続するか。
  final bool usesLoopback;

  lk.LocalAudioTrack? _track;
  lk.CancelListenFunc? _cancel;
  rtc.RTCPeerConnection? _pcOut;
  rtc.RTCPeerConnection? _pcIn;
  bool receivedFrame = false;
  bool _stopped = false;

  Future<void> start() async {
    final track = await lk.LocalAudioTrack.create(options);
    if (_stopped) {
      await track.stop();
      return;
    }
    _track = track;
    await track.start();
    if (_stopped) {
      await stop();
      return;
    }
    _cancel = track.addAudioRenderer(
      options: const lk.AudioRendererOptions(
        sampleRate: _requestSampleRate,
        channels: _requestChannels,
        format: lk.AudioFormat.Int16,
      ),
      onFrame: (frame) {
        if (_stopped) return;
        receivedFrame = true;
        final isFloat32 = frame.format == lk.AudioFormat.Float32;
        onRawFrame?.call(
          frame.data,
          isFloat32,
          frame.sampleRate,
          frame.channels,
        );
        onLevel(isFloat32 ? float32RmsDb(frame.data) : pcm16RmsDb(frame.data));
      },
    );
    if (usesLoopback) {
      await _startDummyLoopback(track);
    }
  }

  /// Linux の libwebrtc ではトラックが PeerConnection に繋がっていないと ADM が
  /// 録音を開始せず AudioRenderer にフレームが流れないため、ローカルの無音ループバックで
  /// キャプチャパイプラインを起動する。
  Future<void> _startDummyLoopback(lk.LocalAudioTrack track) async {
    rtc.RTCPeerConnection? pcOut;
    rtc.RTCPeerConnection? pcIn;
    try {
      pcOut = await rtc.createPeerConnection(const <String, Object?>{});
      pcIn = await rtc.createPeerConnection(const <String, Object?>{});
      if (_stopped) {
        await _closePc(pcOut);
        await _closePc(pcIn);
        return;
      }
      _pcOut = pcOut;
      _pcIn = pcIn;

      pcIn.onTrack = (event) {
        // 受信側は即無効化＋音量 0 にしてスピーカー出力（ハウリング）を防ぐ。
        event.track.enabled = false;
        unawaited(
          rtc.Helper.setVolume(0.0, event.track).catchError((Object _) {}),
        );
      };
      pcOut.onIceCandidate = (c) {
        if (_stopped || c.candidate == null) return;
        unawaited(pcIn?.addCandidate(c).catchError((Object _) {}));
      };
      pcIn.onIceCandidate = (c) {
        if (_stopped || c.candidate == null) return;
        unawaited(pcOut?.addCandidate(c).catchError((Object _) {}));
      };

      await pcOut.addTrack(track.mediaStreamTrack, track.mediaStream);
      if (_stopped) return;
      final offer = await pcOut.createOffer();
      if (_stopped) return;
      await pcOut.setLocalDescription(offer);
      if (_stopped) return;
      await pcIn.setRemoteDescription(offer);
      if (_stopped) return;
      final answer = await pcIn.createAnswer();
      if (_stopped) return;
      await pcIn.setLocalDescription(answer);
      if (_stopped) return;
      await pcOut.setRemoteDescription(answer);
    } on Object {
      // テスト環境や非対応環境で PeerConnection を作れない場合は無視する。
      await _closePc(pcOut);
      await _closePc(pcIn);
      if (identical(_pcOut, pcOut)) _pcOut = null;
      if (identical(_pcIn, pcIn)) _pcIn = null;
    }
  }

  Future<void> _closePc(rtc.RTCPeerConnection? pc) async {
    if (pc == null) return;
    pc.onIceCandidate = null;
    pc.onTrack = null;
    try {
      await pc.close();
    } on Object {
      // 既に閉じている。
    }
    try {
      await pc.dispose();
    } on Object {
      // 既に破棄されている。
    }
  }

  Future<void> stop() async {
    _stopped = true;
    final pcOut = _pcOut;
    final pcIn = _pcIn;
    _pcOut = null;
    _pcIn = null;
    await _closePc(pcOut);
    await _closePc(pcIn);
    try {
      await _cancel?.call();
    } on Object {
      // 既に止まっている。
    }
    _cancel = null;
    try {
      await _track?.stop();
    } on Object {
      // 既に止まっている。
    }
    _track = null;
  }
}
