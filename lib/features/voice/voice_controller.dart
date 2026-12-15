// 音声通話の制御（UI から使う唯一の入口）。
//
// Riverpod には依存しない素の Dart クラス。UI 側でラップして使う。
//
// ## 公開 API
//
// ```dart
// final vc = VoiceController(
//   client,
//   settings: savedAudioSettings,
//   broadcastSettings: savedBroadcastSettings,
// );
// vc.state / vc.stateStream                 // 自分の通話の状態（VoiceCallState）
// await vc.join(room);                      // 通話に参加（別ルームに参加中なら先に退出）
// await vc.leave();                         // 退出
// await vc.setMuted(true);                  // マイクミュート
// await vc.setDeafened(true);               // スピーカーミュート（自分のマイクもミュート）
// vc.setPttPressed(true);                   // PTT キーの押下状態
// await vc.setParticipantVolume(uid, did, 0.5);
// await vc.setCameraEnabled(true);          // ローカルカメラ配信の開始／停止
// await vc.switchCamera();                  // 配信中カメラの前面／背面切替
// await vc.listScreenShareSources();        // 画面共有のキャプチャ元（モニター・ウィンドウ）
// await vc.startScreenShare(sourceId: id);  // 画面共有の開始
// await vc.stopScreenShare();               // 画面共有の停止
// await vc.updateSettings(newSettings);     // デバイス・音声処理・VAD・入力モード
// await vc.updateBroadcastSettings(s);      // カメラ・画面共有の配信設定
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
// - 送信トラックをすべて無効にすると WebRTC が録音ごと止め、同じ録音から音を
//   受け取るメーターにも音が届かなくなる。デスクトップではメーターを常に
//   カスタムキャプチャ（録音を通らない）にし、Android ではメーターを動かしている
//   間は録音の継続を要求する（buildMeterCaptureOptions、android_recording.dart）。
//   それでもレベルが途絶えたら「常に開」に切り替える。

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

// flutter_webrtc は livekit_client 経由の推移的依存（Helper.setVolume に使う）。
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';
import 'package:meta/meta.dart';

import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';
import 'android_recording.dart';
import 'audio_backend.dart';
import 'audio_settings.dart';
import 'broadcast_settings.dart';
import 'participant_audio_settings.dart';
import 'rtc/call_membership.dart';
import 'rtc/key_transport.dart';
import 'rtc/livekit_token.dart';
import 'rtc/matrix_key_provider.dart';
import 'rtc/matrix_rtc_api.dart';
import 'rtc/matrix_rtc_session.dart';
import 'rtc/membership_manager.dart';
import 'rtc/transport_discovery.dart';
import 'stream_audio_settings.dart';
import 'vad_gate.dart';
import 'voice_error_format.dart';
import 'voice_models.dart';

/// マイク入力で RNNoise・入力ゲインが利用可能かどうか（Linux / Windows / Android）。
bool get rnnoiseSupported =>
    Platform.isLinux || Platform.isWindows || Platform.isAndroid;

/// RNNoise / 入力ゲイン使用時に外部キャプチャ（miniaudio）を使うため
/// WebRTC AEC が無効になるプラットフォームかどうか。
///
/// Android は WebRTC の Capture Post-Processing（ExternalAudioProcessingFactory）
/// 上で動作するため WebRTC AEC と併用できる。
bool get rnnoiseDisablesAec => Platform.isLinux || Platform.isWindows;

/// RNNoise カスタムキャプチャ制約（`rnnoise: true`）を運ぶ [lk.AudioCaptureOptions]。
///
/// 全モードで同一の `runtimeType` に揃えることで、`LocalAudioTrack.restartTrack`
/// による通話中のモード切替（オフ ↔ RNNoise）を安全に行う。
class MvAudioCaptureOptions extends lk.AudioCaptureOptions {
  const MvAudioCaptureOptions({
    super.deviceId,
    super.noiseSuppression = true,
    super.echoCancellation = true,
    super.autoGainControl = true,
    super.voiceIsolation = true,
    super.typingNoiseDetection = true,
    this.rnnoise = false,
    this.inputGainDb = kDefaultMicInputGainDb,
  });

  final bool rnnoise;
  final double inputGainDb;

  /// カスタムキャプチャ（RNNoise または入力ゲイン適用）を使うかどうか。
  bool get usesCustomCapturer => rnnoise || inputGainDb.abs() > 0.05;

  @override
  Map<String, dynamic> toMediaConstraintsMap() {
    final map = super.toMediaConstraintsMap();
    if (rnnoise) map['rnnoise'] = true;
    if (inputGainDb.abs() > 0.05) map['inputGainDb'] = inputGainDb;
    return map;
  }
}

/// [AudioSettings] から LiveKit の音声キャプチャオプションを組み立てる。
///
/// - Linux / Windows: `rnnoise` 時は `rnnoise: true` を付け WebRTC NS を無効にする。
///   外部キャプチャ（miniaudio）を使うため RNNoise または入力ゲイン != 0 dB の間は
///   WebRTC AEC を無効にする。
/// - Android: `rnnoise` 時は `rnnoise: true` を付け WebRTC NS を無効にする。
///   WebRTC APM の Capture Post-Processing 上で動作するため WebRTC AEC は維持する。
/// - その他の非対応環境: `rnnoise` 選択時は WebRTC 標準 NS にフォールバックし、
///   ノイズ抑制の退行を防ぐ。
MvAudioCaptureOptions buildAudioCaptureOptions(
  AudioSettings settings, {
  bool? rnnoiseAvailable,
  bool? disablesAec,
}) {
  final canCustom = rnnoiseAvailable ?? rnnoiseSupported;
  final wantNs = settings.noiseSuppressionMode == NoiseSuppressionMode.rnnoise;
  final useRnnoise = wantNs && canCustom;
  final useWebRtcNs = wantNs && !canCustom;
  final gainDb = canCustom
      ? clampMicInputGainDb(settings.inputGainDb)
      : kDefaultMicInputGainDb;
  final usesCustom = useRnnoise || gainDb.abs() > 0.05;
  final aecDisabled = (disablesAec ?? rnnoiseDisablesAec) && usesCustom;
  return MvAudioCaptureOptions(
    deviceId: settings.inputDeviceId,
    noiseSuppression: useWebRtcNs,
    echoCancellation: aecDisabled ? false : settings.echoCancellation,
    autoGainControl: settings.autoGainControl,
    voiceIsolation: useWebRtcNs,
    typingNoiseDetection: useWebRtcNs,
    rnnoise: useRnnoise,
    inputGainDb: gainDb,
  );
}

/// 入力レベル（VAD・マイクテスト）のメーター用キャプチャオプション。
///
/// デスクトップ（Linux / Windows）では、設定にかかわらず常にカスタムキャプチャ
/// （RNNoise）を使う。WebRTC 標準の取り込みは、送信中の音声トラックがすべて無効に
/// なると録音ごと止まる（webrtc-sdk の WebRtcVoiceEngine::OnChannelMuteStateChange）。
/// メーターも同じ録音から音を受け取るので、VAD でゲートを閉じた途端にレベルが
/// 届かなくなり、二度と開かなくなる。カスタムキャプチャはこの録音を通らない。
/// メーターのトラックは送信しないので、RNNoise やエコー除去なしでも通話には影響しない。
///
/// Android は WebRTC の標準録音パイプライン（Capture Post-Processing）を使い、
/// 録音の継続をアプリ側から要求する（android_recording.dart）ため、送信用と同じ
/// オプションをそのまま使う。
MvAudioCaptureOptions buildMeterCaptureOptions(
  AudioSettings settings, {
  bool? rnnoiseAvailable,
  bool? disablesAec,
}) {
  final opts = buildAudioCaptureOptions(
    settings,
    rnnoiseAvailable: rnnoiseAvailable,
    disablesAec: disablesAec,
  );
  final canCustom = rnnoiseAvailable ?? rnnoiseSupported;
  final usesExternalCapturer = disablesAec ?? rnnoiseDisablesAec;
  if (!canCustom || !usesExternalCapturer || opts.usesCustomCapturer) {
    return opts;
  }
  return MvAudioCaptureOptions(
    deviceId: opts.deviceId,
    noiseSuppression: false,
    echoCancellation: false,
    autoGainControl: opts.autoGainControl,
    voiceIsolation: false,
    typingNoiseDetection: false,
    rnnoise: true,
    inputGainDb: opts.inputGainDb,
  );
}

/// 自分の参加者タイルで「発話中」表示にするかどうかの判定。
///
/// 送信中かつ実際に音声が検出されているときだけ発話中とする（PTT キー押下のみの無音では光らせない）。
bool resolveLocalSpeaking({
  required bool transmitting,
  required bool livekitSpeaking,
  required double lastLevelDb,
  required double vadThresholdDb,
}) => transmitting && (livekitSpeaking || lastLevelDb >= vadThresholdDb);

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

/// リモート音声トラックの音量適用関数（テスト差し替え用）。
typedef RemoteAudioVolumeApplier = Future<void> Function(
  double volume,
  rtc.MediaStreamTrack track,
);

/// リモート音声トラックのノイズ除去適用関数（テスト差し替え用）。
typedef RemoteAudioNoiseSuppressionApplier = Future<bool> Function(
  bool enabled,
  rtc.MediaStreamTrack track, {
  double volume,
});

/// ローカルカメラトラックの生成関数（テスト差し替え用）。
typedef CameraTrackFactory = Future<lk.LocalVideoTrack> Function(
  lk.CameraCaptureOptions? options,
);

/// 画面共有トラックの生成関数（テスト差し替え用）。
///
/// システム音声も共有する場合は映像と画面共有音声（`screenShareAudio`）の
/// 2 本が返る。映像だけでよい場合は映像 1 本だけが返る。
typedef ScreenShareTracksFactory = Future<List<lk.LocalTrack>> Function(
  MvScreenShareCaptureOptions options,
);

/// 画面共有のキャプチャ元（モニター・ウィンドウ）一覧の取得関数（テスト差し替え用）。
typedef DesktopSourcesFetcher = Future<List<VoiceScreenShareSource>> Function();

/// OS のネイティブポータル（Wayland）で事前に取得し、まだ LiveKit へ publish していない
/// 画面共有トラックの束。
///
/// ダイアログ上でプレビュー確認・ビットレート調整をしたあと
/// [VoiceController.startPreparedScreenShare] で公開する。キャンセル時は
/// [VoiceController.discardPreparedScreenShare] で確実に解放する。
class PreparedScreenShare {
  PreparedScreenShare({required this.videoTrack, this.audioTrack});

  final lk.LocalVideoTrack videoTrack;
  final lk.LocalAudioTrack? audioTrack;
}

/// 既定の画面共有トラック生成。
///
/// `createScreenShareTracksWithAudio` は内部で `captureScreenAudio: true` を強制する
/// （`LocalTrack.createStream` にそのまま渡る）ため、システム音声を共有しないときは
/// 映像だけを生成する。
Future<List<lk.LocalTrack>> _defaultScreenShareTracksFactory(
  MvScreenShareCaptureOptions options,
) async {
  if (options.captureScreenAudio == true) {
    return lk.LocalVideoTrack.createScreenShareTracksWithAudio(options);
  }
  return [await lk.LocalVideoTrack.createScreenShareTrack(options)];
}

/// Linux の Wayland セッション上か（`libwebrtc` の `IsRunningUnderWayland()` と同条件）。
///
/// 同梱の `libwebrtc` は `RTCDesktopMediaListImpl` で `kScreen` のみ `allow_pipewire` を
/// 有効にしており、Wayland 上で `SourceType.Window` を要求すると `CreateWindowCapturer`
/// が null を返した直後に NULL デリファレンスで SIGSEGV する。
bool isLinuxWaylandSession({bool? isLinux, Map<String, String>? environment}) {
  if (!(isLinux ?? (!kIsWeb && Platform.isLinux))) return false;
  final env = environment ?? Platform.environment;
  final sessionType = env['XDG_SESSION_TYPE'];
  final waylandDisplay = env['WAYLAND_DISPLAY'];
  return sessionType != null &&
      sessionType.startsWith('wayland') &&
      waylandDisplay != null &&
      waylandDisplay.isNotEmpty;
}

/// `desktopCapturer.getSources` に渡すソース種別一覧。
///
/// Linux Wayland では `SourceType.Window` を渡すと `libwebrtc` 内で SIGSEGV するため、
/// `SourceType.Screen` のみを要求する（Wayland では画面・ウィンドウの選択は OS の
/// ポータル側で行われる）。
@visibleForTesting
List<rtc.SourceType> desktopCaptureSourceTypes({
  bool? isLinux,
  Map<String, String>? environment,
}) => isLinuxWaylandSession(isLinux: isLinux, environment: environment)
    ? const [rtc.SourceType.Screen]
    : const [rtc.SourceType.Screen, rtc.SourceType.Window];

/// 既定の画面共有キャプチャ元の列挙。
///
/// 画面共有はデスクトップ（Linux / Windows）専用なので、それ以外では空を返す。
/// サムネイルは全ソース分を並列で要求し、失敗したソースは thumbnail を null にして
/// 一覧から落とさない（一部のウィンドウだけ取得できない環境がある）。
Future<List<VoiceScreenShareSource>> _defaultDesktopSourcesFetcher() async {
  if (kIsWeb || !(Platform.isLinux || Platform.isWindows)) return const [];
  final sources = await rtc.desktopCapturer.getSources(
    types: desktopCaptureSourceTypes(),
  );
  return Future.wait([
    for (final source in sources)
      () async {
        Uint8List? thumbnail;
        try {
          thumbnail = await rtc.desktopCapturer.getThumbnail(source);
        } on Object catch (e) {
          log('voice').fine('画面共有ソースのサムネイル取得に失敗しました: ${source.id}', e);
        }
        return VoiceScreenShareSource(
          id: source.id,
          name: source.name,
          isWindow: source.type == rtc.SourceType.Window,
          thumbnail: thumbnail,
        );
      }(),
  ]);
}

class VoiceController {
  VoiceController(
    this.client, {
    AudioSettings settings = const AudioSettings(),
    BroadcastSettings broadcastSettings = const BroadcastSettings(),
    http.Client? httpClient,
    MatrixRtcSessionManager? sessionManager,
    this.tokenEndpointOrder = const [
      LivekitTokenEndpoint.sfuGet,
      LivekitTokenEndpoint.getToken,
    ],
    this.membershipConfig = const RtcMembershipConfig(),
    StreamAudioSettingsStore? streamAudioSettingsStore,
    ParticipantNoiseSuppressionStore? participantNoiseSuppressionStore,
    RemoteAudioVolumeApplier? applyRemoteVolume,
    RemoteAudioNoiseSuppressionApplier? applyRemoteNoiseSuppression,
    CameraTrackFactory? cameraTrackFactory,
    ScreenShareTracksFactory? screenShareTracksFactory,
    DesktopSourcesFetcher? desktopSourcesFetcher,
    AppLocalizations Function()? l10n,
  }) : _settings = settings,
       // 公開引数名を broadcastSettings に保つため、フィールドは非公開のまま初期化する。
       // ignore: prefer_initializing_formals
       _broadcastSettings = broadcastSettings,
       _l10n = l10n ?? (() => lookupAppLocalizations(const Locale('ja'))),
       _http = httpClient ?? http.Client(),
       _ownsHttp = httpClient == null,
       _streamAudioSettingsStore =
           streamAudioSettingsStore ?? const StreamAudioSettingsStore(),
       _participantNoiseSuppressionStore =
           participantNoiseSuppressionStore ??
           const ParticipantNoiseSuppressionStore(),
       _applyRemoteVolume = applyRemoteVolume ?? rtc.Helper.setVolume,
       _applyRemoteNoiseSuppression =
           applyRemoteNoiseSuppression ??
           rtc.Helper.setRemoteAudioNoiseSuppression,
       _cameraTrackFactory =
           cameraTrackFactory ?? lk.LocalVideoTrack.createCameraTrack,
       _screenShareTracksFactory =
           screenShareTracksFactory ?? _defaultScreenShareTracksFactory,
       _desktopSourcesFetcher =
           desktopSourcesFetcher ?? _defaultDesktopSourcesFetcher,
       sessions = sessionManager ?? MatrixRtcSessionManager(client),
       _ownsSessions = sessionManager == null,
       _gate = VadGate(thresholdDb: settings.vadThresholdDb) {
    _state = VoiceCallState(inputMode: settings.inputMode);
    sessions.start();
    _sessionsSub = sessions.onRoomChanged.listen(_roomChanged.add);
    _roomMemberSub = client.onRoomState.stream.listen((update) {
      if (update.state.type != EventTypes.RoomMember) return;
      final userId = update.state.stateKey;
      if (userId == null) return;
      final isCallMember = sessions
          .membershipsFor(update.roomId)
          .any((m) => m.userId == userId);
      if (_state.isActive && _state.roomId == update.roomId) {
        if (isCallMember ||
            _state.participants.any((p) => p.userId == userId)) {
          _rebuildParticipants();
        }
        return;
      }
      if (isCallMember && !_roomChanged.isClosed) {
        _roomChanged.add(update.roomId);
      }
    });
  }

  /// スピーカーミュートを共有する LiveKit の参加者属性のキー（このアプリ独自）。
  static const deafenedAttribute = 'matrix_voice.deafened';

  final Client client;

  /// ユーザー向け文言の取得（ロケールは呼び出し時点のもの）。
  final AppLocalizations Function() _l10n;

  /// 全ルームの通話メンバーシップ。
  final MatrixRtcSessionManager sessions;
  final bool _ownsSessions;

  /// lk-jwt-service のエンドポイントを試す順番。
  final List<LivekitTokenEndpoint> tokenEndpointOrder;

  /// メンバーシップの送信設定。delayed events の使用はサーバーの対応状況で上書きする。
  final RtcMembershipConfig membershipConfig;

  final http.Client _http;
  final bool _ownsHttp;
  final ParticipantNoiseSuppressionStore _participantNoiseSuppressionStore;
  final RemoteAudioVolumeApplier _applyRemoteVolume;
  final RemoteAudioNoiseSuppressionApplier _applyRemoteNoiseSuppression;
  final CameraTrackFactory _cameraTrackFactory;
  final ScreenShareTracksFactory _screenShareTracksFactory;
  final DesktopSourcesFetcher _desktopSourcesFetcher;

  AudioSettings _settings;
  AudioSettings get settings => _settings;

  BroadcastSettings _broadcastSettings;
  BroadcastSettings get broadcastSettings => _broadcastSettings;

  late VoiceCallState _state;
  VoiceCallState get state => _state;
  final _stateController = StreamController<VoiceCallState>.broadcast();
  Stream<VoiceCallState> get stateStream => _stateController.stream;

  final _roomChanged = StreamController<String>.broadcast();
  StreamSubscription<String>? _sessionsSub;
  StreamSubscription<Object?>? _roomMemberSub;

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
  Set<String> _publishTransportKeys = const {};
  LivekitTokenProvider? _tokenProvider;
  final Map<String, _SubscriberSfu> _subscriberSfus = {};
  final Set<String> _mutedStreamAudios = {};
  final Map<String, double> _streamAudioVolumes = {};
  final StreamAudioSettingsStore _streamAudioSettingsStore;

  /// 配信音声設定の復元処理（多重起動防止のため Future を保持する）。
  Future<void>? _streamAudioRestore;
  bool _streamAudioRestoreStarted = false;
  bool _streamAudioRestored = false;

  /// 復元前にユーザーがミュートを操作した配信 ID。
  ///
  /// 解除は集合から消すだけなので、操作した事実を別に覚えておかないと
  /// 遅れて届いた保存値で再ミュートされてしまう。
  final Set<String> _streamAudioMutedTouched = {};

  Timer? _streamAudioSaveTimer;

  /// 配信音声設定の保存を直列化するための実行中 Future。
  Future<void>? _streamAudioSave;
  bool _streamAudioSavePending = false;

  /// 視聴中の映像トラック（リモート配信とローカルカメラ・ローカル画面共有）。
  final Map<String, lk.VideoTrack> _videoTracks = {};
  final Set<String> _watchedStreamIds = {};
  String? _focusedStreamId;

  // ---- ローカルカメラ配信 ----
  lk.LocalVideoTrack? _cameraTrack;
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _cameraPublication;

  /// 最後に配信したカメラ向き（停止後も保持する）。
  ///
  /// 再開始時はこの値ではなく設定の初期向き（`effectiveDefaultCameraFacing`）を使う。
  VoiceCameraFacing _cameraFacing = VoiceCameraFacing.back;

  /// 開始処理中のカメラ向き（開始していないときは null）。
  ///
  /// 生成〜publish の間に設定でその向きが無効化された場合の自動停止判定に使う。
  VoiceCameraFacing? _cameraStartingFacing;
  bool _cameraBusy = false;

  /// カメラの開始・停止・切替を直列化するための実行中 Future。
  Future<void>? _cameraOp;

  /// 生成待ちのトラックを破棄すべきか（停止要求・退出・設定による自動停止）。
  bool _cameraStopRequested = false;

  /// ローカルカメラ配信の配信 ID（ログイン情報が無ければ null）。
  String? get _localCameraStreamId {
    final me = client.userID;
    final device = client.deviceID;
    if (me == null || device == null) return null;
    return '$me|$device|${VoiceVideoSource.camera.name}';
  }

  // ---- ローカル画面共有 ----
  lk.LocalVideoTrack? _screenShareTrack;
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _screenSharePublication;
  lk.LocalAudioTrack? _screenShareAudioTrack;
  lk.LocalTrackPublication<lk.LocalAudioTrack>? _screenShareAudioPublication;

  /// 画面共有の開始・停止を直列化するための実行中 Future。
  Future<void>? _screenShareOp;
  bool _screenShareBusy = false;

  /// 生成待ちのトラックを破棄すべきか（停止要求・退出）。
  bool _screenShareStopRequested = false;

  /// 共有中のキャプチャ元の表示名（共有していないときは null）。
  String? _screenShareSourceName;

  /// ローカル画面共有の配信 ID（ログイン情報が無ければ null）。
  String? get _localScreenShareStreamId {
    final me = client.userID;
    final device = client.deviceID;
    if (me == null || device == null) return null;
    return '$me|$device|${VoiceVideoSource.screenShare.name}';
  }

  Iterable<lk.Room> get _allLkRooms sync* {
    if (_lkRoom != null) yield _lkRoom!;
    for (final s in _subscriberSfus.values) {
      if (s.room != null) yield s.room!;
    }
  }

  // ---- ユーザー操作の状態 ----
  // _selfMuted / _deafened は join() のたびに _settings の初期設定でリセットされる。
  bool _selfMuted = false;
  bool _deafened = false;
  bool _pttPressed = false;
  final Map<String, double> _volumes = {};
  final Map<String, bool> _participantNoiseSuppressionOverrides = {};
  Future<void>? _participantNsRestore;
  bool _participantNsRestoreStarted = false;
  bool _participantNsRestored = false;
  final Set<String> _participantNsTouched = {};
  Timer? _participantNsSaveTimer;
  Future<void>? _participantNsSave;
  bool _participantNsSavePending = false;

  // ---- 入力レベル・VAD ----
  final VadGate _gate;
  _MicLevelMeter? _meter;
  bool _micTest = false;
  bool _meterUnavailable = false;
  double _lastLevelDb = kSilenceDb;
  Timer? _meterWatchdog;

  /// メーターのレベルが途中で途絶えた。メーターを作り直すまで VAD は「常に開」にする。
  bool _meterStalled = false;

  /// Android で録音の継続を要求しているか。
  bool _keepingRecording = false;

  bool get micTestRunning => _micTest;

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

  /// 同じルームへの多重 join（別ルームからの退出待機中の連打など）を防ぐ。
  String? _joiningRoomId;

  /// [room] の通話に参加する。失敗しても例外は投げず、状態を failed にする。
  Future<void> join(Room room) async {
    if (_joiningRoomId == room.id) return;
    if (_state.isActive && _state.roomId == room.id) return;
    _joiningRoomId = room.id;
    try {
      if (_state.isActive) {
        await _leaveInternal();
        if (_joiningRoomId != room.id) return;
      }
      final gen = ++_generation;
      _room = room;
      _selfMuted = _settings.joinWithMicMuted;
      _deafened = _settings.joinWithSpeakerMuted;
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
            error: formatVoiceError(e, _l10n()),
          ),
        );
      }
    } finally {
      if (_joiningRoomId == room.id) _joiningRoomId = null;
    }
  }

  Future<void> _connect(int gen, Room room) async {
    if (!audioBackendAvailable) throw const NoAudioBackendException();
    final userId = client.userID;
    final deviceId = client.deviceID;
    final homeserver = client.homeserver;
    if (userId == null || deviceId == null || homeserver == null) {
      throw const VoiceNotLoggedInException();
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
    _tokenProvider = tokens;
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
        serverName: transport.serverName ?? userId.domain,
      );
    }
    _checkGen(gen);
    _localIdentity = sfu.identity.isNotEmpty ? sfu.identity : memberId;
    final sfuUrlKey = livekitUrlEndpointKey(sfu.url);
    _publishTransportKeys = {...transport.endpointKeys, ?sfuUrlKey};

    // 3. LiveKit
    final e2ee = room.encrypted;
    final keyProvider = e2ee ? await MatrixKeyProvider.create() : null;
    _checkGen(gen);
    _keyProvider = keyProvider;
    final lkRoom = lk.Room(
      roomOptions: lk.RoomOptions(
        adaptiveStream: true,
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
    await lkRoom.connect(
      sfu.url,
      sfu.jwt,
      connectOptions: const lk.ConnectOptions(autoSubscribe: false),
    );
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
    for (final p in lkRoom.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        _checkGen(gen);
        final t = pub.track;
        if (t != null) {
          await _applyRemoteAudio(p.identity, t, source: pub.source);
        }
      }
    }
    _syncTrackSubscriptions();
    _checkGen(gen);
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
    final inputId = _settings.inputDeviceId;
    if (inputId != null) {
      final inDev = await _findDevice(inputId, input: true);
      if (inDev != null) {
        await lkRoom.setAudioInputDevice(inDev);
      } else {
        log('voice').warning('設定済みの入力デバイスが見つかりません: $inputId');
      }
    }
    final captureOpts = _captureOptions();
    log('voice').info(
      'マイクキャプチャ開始: deviceId=${captureOpts.deviceId ?? "(default)"} '
      'nsMode=${_settings.noiseSuppressionMode.name} rnnoise=${captureOpts.rnnoise} '
      'gainDb=${captureOpts.inputGainDb.toStringAsFixed(1)} '
      'ns=${captureOpts.noiseSuppression} aec=${captureOpts.echoCancellation} '
      'agc=${captureOpts.autoGainControl} mode=${_settings.inputMode.name}',
    );
    final track = await lk.LocalAudioTrack.create(captureOpts);
    _micTrack = track;
    if (gen != _generation) {
      await track.stop();
      throw const _JoinCancelled();
    }
    // 初期ミュート設定が有効な場合、publish 前にトラックを無効化して一瞬の音声漏れを防ぐ。
    // LiveKit へのミュート通知は publish 直後の _applyTransmit() で track.mute() により行う。
    if (_selfMuted || _deafened) {
      track.mediaStreamTrack.enabled = false;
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
      final l10n = _l10n();
      unawaited(
        _failCall(l10n.voiceErrorMembershipLost(formatVoiceError(e, l10n))),
      );
    });
    await membership.join();
    _checkGen(gen);
    membership.onMembershipsChanged(session.memberships);
    _encryption?.onMembershipsUpdate();
    _syncSubscriberSfus(gen, session.memberships);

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
    final subProviders = u.isLocal
        ? const <MatrixKeyProvider>[]
        : [
            for (final s in _subscriberSfus.values)
              if (s.keyProvider != null) s.keyProvider!,
          ];
    if (kp == null && subProviders.isEmpty) return;
    final op = () async {
      if (kp != null) {
        if (u.isLocal) {
          await kp.setKey(
            participantIdentity: u.backendIdentity,
            index: u.index,
            key: u.key,
          );
          // ネイティブの送信側 FrameCryptor は鍵インデックスを自動で切り替えないので、
          // 自分の鍵が変わったら明示的に切り替える（JS 版 LiveKit は setKey で切り替わる）。
          await _applyOwnKeyIndex(u.index);
        } else {
          try {
            await kp.setKey(
              participantIdentity: u.backendIdentity,
              index: u.index,
              key: u.key,
            );
          } on Object catch (e) {
            log('voice').fine('プライマリ SFU へのリモート鍵設定をスキップ: $e');
          }
        }
      }
      for (final skp in subProviders) {
        try {
          await skp.setKey(
            participantIdentity: u.backendIdentity,
            index: u.index,
            key: u.key,
          );
        } on Object catch (e) {
          log('voice').fine('サブスクライブ SFU への鍵設定をスキップ: $e');
        }
      }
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
    _syncSubscriberSfus(gen, list);
    _rebuildParticipants();
    if (_volumes.isNotEmpty ||
        _participantNoiseSuppressionOverrides.isNotEmpty ||
        _settings.defaultRemoteNoiseSuppression ||
        _mutedStreamAudios.isNotEmpty ||
        _streamAudioVolumes.isNotEmpty) {
      unawaited(_reapplyRemoteAudioStates(gen, list));
    }
  }

  /// メンバーシップより先にハッシュ化 ID の音声トラックを受信していた場合に
  /// 個別音量・ノイズ除去（マイク）および配信音声ミュート（画面共有）を再適用する。
  Future<void> _reapplyRemoteAudioStates(
    int gen,
    List<RtcCallMembership> memberships,
  ) async {
    if (gen != _generation || _deafened) return;
    final idMap = _buildIdentityKeyMap(memberships);
    for (final r in _allLkRooms) {
      for (final p in r.remoteParticipants.values) {
        if (gen != _generation || _deafened) return;
        final participantKey = _lookupIdentityKey(p.identity, idMap);
        final userId = _userIdFromParticipantKey(participantKey);
        final v = _volumes[participantKey];
        final nsEnabled = effectiveParticipantNoiseSuppression(userId);
        for (final pub in p.audioTrackPublications) {
          final t = pub.track;
          if (t == null) continue;
          if (pub.source == lk.TrackSource.screenShareAudio) {
            await _applyRemoteAudio(p.identity, t, source: pub.source);
            continue;
          }
          await _applyRemoteMicAudioProcessing(
            t.mediaStreamTrack,
            volume: v,
            noiseSuppression: nsEnabled,
          );
        }
      }
    }
  }

  /// 他参加者が publish している別 SFU（Multi-SFU）へのサブスクライブ接続を同期する。
  void _syncSubscriberSfus(int gen, List<RtcCallMembership> memberships) {
    if (gen != _generation) return;
    final room = _room;
    final tokens = _tokenProvider;
    final userId = client.userID;
    final deviceId = client.deviceID;
    if (room == null || tokens == null || userId == null || deviceId == null) {
      return;
    }
    final desired = selectSubscriberTransports(
      memberships: memberships,
      ownUserId: userId,
      ownDeviceId: deviceId,
      ownTransportKeys: _publishTransportKeys,
    );
    for (final key in _subscriberSfus.keys.toList()) {
      if (!desired.containsKey(key)) {
        unawaited(_removeSubscriberSfu(gen, key));
      }
    }
    for (final entry in desired.entries) {
      final existing = _subscriberSfus[entry.key];
      if (existing != null) {
        existing.target = entry.value;
        continue;
      }
      final sub = _SubscriberSfu(target: entry.value);
      _subscriberSfus[entry.key] = sub;
      unawaited(
        _connectSubscriberSfu(gen, sub, room, tokens, userId, deviceId),
      );
    }
  }

  Future<LivekitSfuConfig> _acquireSubscriberSfuConfig({
    required RtcSubscriberTarget target,
    required LivekitTokenProvider tokens,
    required String roomId,
    required String userId,
    required String deviceId,
    required String memberId,
  }) async {
    Object? lastError;
    for (final t in target.transports) {
      // 1. livekit_service_url がある場合は OpenID フロー（/sfu/get → /get_token）
      final serviceUrl = t.livekitServiceUrl?.trim();
      if (serviceUrl != null && serviceUrl.isNotEmpty) {
        try {
          return await tokens.getSfuConfig(
            serviceUrl: serviceUrl,
            roomId: roomId,
            userId: userId,
            deviceId: deviceId,
            memberId: memberId,
          );
        } on Object catch (e) {
          lastError = e;
          log('voice').fine('リモート SFU (${target.key}) OpenID 取得に失敗、次を試行: $e');
        }
      }
      // 2. url がある場合は MSC4195 CS API フロー（相手サーバーの server_name を指定）
      final url = t.url?.trim();
      if (url != null && url.isNotEmpty) {
        try {
          return await tokens.getSfuConfigViaHomeserver(
            sfuUrl: url,
            roomId: roomId,
            memberId: memberId,
            serverName: t.serverName ?? target.ownerServerName,
          );
        } on Object catch (e) {
          lastError = e;
          log('voice').fine(
            'リモート SFU (${target.key}) CS API 取得に失敗 (server_name=${t.serverName ?? target.ownerServerName}): $e',
          );
        }
      }
    }
    throw lastError ??
        LivekitTokenException(
          'リモート SFU の JWT を取得できませんでした',
          code: LivekitTokenErrorCode.jwtUnavailable,
        );
  }

  Future<void> _connectSubscriberSfu(
    int gen,
    _SubscriberSfu sub,
    Room room,
    LivekitTokenProvider tokens,
    String userId,
    String deviceId,
  ) async {
    if (gen != _generation || sub.disposed || sub.connecting) return;
    sub.retryTimer?.cancel();
    sub.retryTimer = null;
    final myAttempt = ++sub.attempt;
    sub.connecting = true;
    final memberId = '$userId:$deviceId';
    lk.Room? localRoom;
    lk.EventsListener<lk.RoomEvent>? localListener;
    try {
      final target = sub.target;
      log('voice').info(
        'リモート SFU にサブスクライブ接続を開始: ${sub.key} '
        '(server=${target.ownerServerName}, transports=${target.transports.length})',
      );
      final sfu = await _acquireSubscriberSfuConfig(
        target: target,
        tokens: tokens,
        roomId: room.id,
        userId: userId,
        deviceId: deviceId,
        memberId: memberId,
      );
      if (gen != _generation || sub.disposed) return;

      final e2ee = room.encrypted;
      final keyProvider = e2ee ? await MatrixKeyProvider.create() : null;
      if (gen != _generation || sub.disposed) return;
      sub.keyProvider = keyProvider;

      // 既に受信済みのリモート鍵をスナップショットしてから接続前に投入する
      // （await 中の _keyRings 更新による ConcurrentModificationError を防ぐ）。
      final enc = _encryption;
      if (keyProvider != null && enc != null) {
        final existingKeys = enc.allKeys.where((u) => !u.isLocal).toList();
        for (final u in existingKeys) {
          if (gen != _generation || sub.disposed) return;
          await keyProvider.setKey(
            participantIdentity: u.backendIdentity,
            index: u.index,
            key: u.key,
          );
        }
      }
      if (gen != _generation || sub.disposed) return;

      final lkRoom = lk.Room(
        roomOptions: lk.RoomOptions(
          adaptiveStream: true,
          // ignore: deprecated_member_use
          e2eeOptions: keyProvider == null
              ? null
              : lk.E2EEOptions(keyProvider: keyProvider.keyProvider),
        ),
      );
      localRoom = lkRoom;
      sub.room = lkRoom;
      final listener = lkRoom.createListener();
      localListener = listener;
      sub.listener = listener;
      listener.listen((event) => _onSubscriberLivekitEvent(gen, sub, event));

      await lkRoom.connect(
        sfu.url,
        sfu.jwt,
        connectOptions: const lk.ConnectOptions(autoSubscribe: false),
      );
      if (gen != _generation || sub.disposed) {
        await _disposeSubscriberRoom(sub);
        await _disposeLivekitPair(localListener, localRoom);
        return;
      }
      sub.retryCount = 0;

      for (final p in lkRoom.remoteParticipants.values) {
        for (final pub in p.audioTrackPublications) {
          if (gen != _generation || sub.disposed) return;
          final t = pub.track;
          if (t != null) {
            await _applyRemoteAudio(p.identity, t, source: pub.source);
          }
        }
      }
      _syncTrackSubscriptions();
      if (gen != _generation || sub.disposed) return;
      final outputId = _settings.outputDeviceId;
      if (outputId != null) {
        final out = await _findDevice(outputId, input: false);
        if (gen != _generation || sub.disposed) return;
        if (out != null) {
          await lkRoom.setAudioOutputDevice(out);
        }
      }
      if (gen != _generation || sub.disposed) return;
      log('voice').info('リモート SFU にサブスクライブ接続完了: ${sub.key}');
      _rebuildParticipants();
    } on Object catch (e) {
      if (gen != _generation || sub.disposed) {
        await _disposeSubscriberRoom(sub);
        await _disposeLivekitPair(localListener, localRoom);
        return;
      }
      log('voice').warning('リモート SFU (${sub.key}) への接続に失敗しました', e);
      await _disposeSubscriberRoom(sub);
      await _disposeLivekitPair(localListener, localRoom);
      _scheduleSubscriberRetry(gen, sub, room, tokens, userId, deviceId);
    } finally {
      if (sub.attempt == myAttempt) sub.connecting = false;
    }
  }

  Future<void> _disposeLivekitPair(
    lk.EventsListener<lk.RoomEvent>? listener,
    lk.Room? lkRoom,
  ) async {
    try {
      await listener?.dispose();
    } on Object {
      // 破棄済み。
    }
    try {
      await lkRoom?.disconnect();
    } on Object {
      // 既に切断されている。
    }
    try {
      await lkRoom?.dispose();
    } on Object {
      // 破棄済み。
    }
  }

  void _scheduleSubscriberRetry(
    int gen,
    _SubscriberSfu sub,
    Room room,
    LivekitTokenProvider tokens,
    String userId,
    String deviceId,
  ) {
    if (gen != _generation || sub.disposed) return;
    final shift = sub.retryCount < 4 ? sub.retryCount : 4;
    final delaySec = (2 << shift).clamp(2, 30);
    sub.retryCount++;
    sub.retryTimer?.cancel();
    sub.retryTimer = Timer(Duration(seconds: delaySec), () {
      if (gen != _generation || sub.disposed) return;
      unawaited(
        _connectSubscriberSfu(gen, sub, room, tokens, userId, deviceId),
      );
    });
  }

  void _onSubscriberLivekitEvent(
    int gen,
    _SubscriberSfu sub,
    lk.RoomEvent event,
  ) {
    if (gen != _generation || sub.disposed) return;
    switch (event) {
      case lk.RoomReconnectedEvent():
        _clearPendingSubscribesForRoom(sub.room);
        _syncTrackSubscriptions();
      case lk.RoomDisconnectedEvent(:final reason):
        // connect() 中の失敗による切断は _connectSubscriberSfu の catch 側でリトライする。
        if (reason != lk.DisconnectReason.clientInitiated && !sub.connecting) {
          log('voice')
              .warning('リモート SFU (${sub.key}) から切断されました（${reason?.name}）');
          final room = _room;
          final tokens = _tokenProvider;
          final userId = client.userID;
          final deviceId = client.deviceID;
          if (room != null &&
              tokens != null &&
              userId != null &&
              deviceId != null) {
            unawaited(() async {
              await _disposeSubscriberRoom(sub);
              _scheduleSubscriberRetry(
                gen,
                sub,
                room,
                tokens,
                userId,
                deviceId,
              );
            }());
          }
        }
      case lk.ParticipantConnectedEvent(:final participant):
        _syncParticipantSubscriptions(sub.room, participant);
      case lk.TrackPublishedEvent(:final participant, :final publication):
        _syncPublicationSubscription(sub.room, participant, publication);
      case lk.TrackUnpublishedEvent(:final publication):
      case lk.TrackUnsubscribedEvent(:final publication):
        _pendingSubscribeSids.remove(publication.sid);
      case lk.TrackSubscribedEvent(
        :final participant,
        :final publication,
        :final track,
      ):
        _pendingSubscribeSids.remove(publication.sid);
        if (track is lk.RemoteAudioTrack) {
          log('voice').info(
            'リモート SFU (${sub.key}) の音声トラックを購読: '
            'identity=${participant.identity} source=${publication.source.name}',
          );
          unawaited(
            _applyRemoteAudio(
              participant.identity,
              track,
              source: publication.source,
            ),
          );
        } else if (track is lk.RemoteVideoTrack) {
          log('voice').info(
            'リモート SFU (${sub.key}) の映像トラックを購読: '
            'identity=${participant.identity} source=${publication.source.name}',
          );
        }
        _syncPublicationSubscription(sub.room, participant, publication);
      case lk.TrackE2EEStateEvent(:final participant, :final state):
        if (state != lk.E2EEState.kOk && state != lk.E2EEState.kNew) {
          log('voice').warning(
            'リモート SFU (${sub.key}) E2EE 状態: identity=${participant.identity} state=${state.name}',
          );
        }
      default:
        break;
    }
    _rebuildParticipants();
  }

  Future<void> _removeSubscriberSfu(int gen, String key) async {
    final sub = _subscriberSfus.remove(key);
    if (sub == null) return;
    sub.disposed = true;
    sub.retryTimer?.cancel();
    sub.retryTimer = null;
    await _disposeSubscriberRoom(sub);
    if (gen == _generation) _rebuildParticipants();
  }

  Future<void> _disposeSubscriberRoom(_SubscriberSfu sub) async {
    final listener = sub.listener;
    sub.listener = null;
    final lkRoom = sub.room;
    sub.room = null;
    sub.keyProvider = null;
    await _disposeLivekitPair(listener, lkRoom);
  }

  /// 通話から退出する。
  Future<void> leave() async {
    _joiningRoomId = null;
    await _leaveInternal();
  }

  Future<void> _leaveInternal() async {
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
    // 退出直後に終了しても直前の音量・ノイズ除去変更を失わないようにする。
    await _flushStreamAudioSave();
    await _flushParticipantNoiseSuppressionSave();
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
    // 最初の await より前にカメラの進行中操作を中断し、新しい配信を防ぐ。
    _cameraStopRequested = true;
    _cameraBusy = false;
    _cameraStartingFacing = null;
    final cameraTrack = _cameraTrack;
    _cameraTrack = null;
    // 退出時は removePublishedTrack が room の切断と競合するため呼ばず、端末だけ解放する。
    _cameraPublication = null;
    // 画面共有も同じく、最初の await より前に中断フラグとフィールドを落とす。
    _screenShareStopRequested = true;
    _screenShareBusy = false;
    final screenShareTrack = _screenShareTrack;
    _screenShareTrack = null;
    _screenSharePublication = null;
    final screenShareAudioTrack = _screenShareAudioTrack;
    _screenShareAudioTrack = null;
    _screenShareAudioPublication = null;
    _screenShareSourceName = null;
    // 最初の await より前に全サブスクライブ SFU のタイマーを停止し、新規接続・再試行を防ぐ。
    final subs = _subscriberSfus.values.toList();
    _subscriberSfus.clear();
    for (final sub in subs) {
      sub.disposed = true;
      sub.retryTimer?.cancel();
      sub.retryTimer = null;
    }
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
    await _disposeCameraTrack(cameraTrack);
    await _disposeLocalTrack(screenShareTrack);
    await _disposeLocalTrack(screenShareAudioTrack);
    try {
      await lkRoom?.dispose();
    } on Object {
      // 破棄済み。
    }
    if (subs.isNotEmpty) {
      await Future.wait(subs.map(_disposeSubscriberRoom));
    }
    _publishTransportKeys = const {};
    _tokenProvider = null;
    _keyProvider = null;
    _room = null;
    _localIdentity = null;
    _videoTracks.clear();
    _pendingSubscribeSids.clear();
    // 配信音声の音量・ローカルミュートは通話をまたいで記憶するためクリアしない。
    _watchedStreamIds.clear();
    _focusedStreamId = null;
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
        _clearPendingSubscribesForRoom(_lkRoom);
        _syncTrackSubscriptions();
      case lk.RoomDisconnectedEvent(:final reason):
        if (reason != lk.DisconnectReason.clientInitiated && _state.isActive) {
          unawaited(
            _failCall(_l10n().voiceErrorSfuDisconnected('${reason?.name}')),
          );
          return;
        }
      case lk.ParticipantConnectedEvent(:final participant):
        _syncParticipantSubscriptions(_lkRoom, participant);
      case lk.TrackPublishedEvent(:final participant, :final publication):
        _syncPublicationSubscription(_lkRoom, participant, publication);
      case lk.TrackUnpublishedEvent(:final publication):
      case lk.TrackUnsubscribedEvent(:final publication):
        _pendingSubscribeSids.remove(publication.sid);
      case lk.TrackSubscribedEvent(
        :final participant,
        :final publication,
        :final track,
      ):
        _pendingSubscribeSids.remove(publication.sid);
        if (track is lk.RemoteAudioTrack) {
          log('voice').info(
            'プライマリ SFU の音声トラックを購読: '
            'identity=${participant.identity} source=${publication.source.name}',
          );
          unawaited(
            _applyRemoteAudio(
              participant.identity,
              track,
              source: publication.source,
            ),
          );
        } else if (track is lk.RemoteVideoTrack) {
          log('voice').info(
            'プライマリ SFU の映像トラックを購読: '
            'identity=${participant.identity} source=${publication.source.name}',
          );
        }
        _syncPublicationSubscription(_lkRoom, participant, publication);
      case lk.TrackE2EEStateEvent(:final participant, :final state):
        if (state != lk.E2EEState.kOk && state != lk.E2EEState.kNew) {
          log('voice').warning(
            'プライマリ SFU E2EE 状態: identity=${participant.identity} state=${state.name}',
          );
        }
      default:
        break;
    }
    _rebuildParticipants();
  }

  /// テスト用: 受信したリモート音声トラックへのミュート・音量・RNNoise 適用を直接実行する。
  @visibleForTesting
  Future<void> applyRemoteAudioForTest(
    String identity,
    lk.RemoteAudioTrack track, {
    required lk.TrackSource source,
  }) => _applyRemoteAudio(identity, track, source: source);

  Future<void> _applyRemoteAudio(
    String identity,
    lk.RemoteAudioTrack track, {
    required lk.TrackSource source,
  }) async {
    try {
      final participantKey = _keyForIdentity(identity);
      if (source == lk.TrackSource.screenShareAudio) {
        final streamId = '$participantKey|${VoiceVideoSource.screenShare.name}';
        if (_deafened ||
            !_watchedStreamIds.contains(streamId) ||
            _mutedStreamAudios.contains(streamId)) {
          track.mediaStreamTrack.enabled = false;
          await track.disable();
          await _applyRemoteVolume(0, track.mediaStreamTrack);
        } else {
          track.mediaStreamTrack.enabled = true;
          await track.enable();
          final v = _streamAudioVolumes[streamId] ?? kDefaultParticipantVolume;
          await _applyRemoteVolume(v, track.mediaStreamTrack);
        }
        return;
      }
      if (_deafened) {
        track.mediaStreamTrack.enabled = false;
        await track.disable();
        await _applyRemoteVolume(0, track.mediaStreamTrack);
      } else {
        track.mediaStreamTrack.enabled = true;
        await track.enable();
        final v = _volumes[participantKey];
        final userId = _userIdFromParticipantKey(participantKey);
        final nsEnabled = effectiveParticipantNoiseSuppression(userId);
        await _applyRemoteMicAudioProcessing(
          track.mediaStreamTrack,
          volume: v ?? kDefaultParticipantVolume,
          noiseSuppression: nsEnabled,
        );
      }
    } on Object {
      // 破棄済みのトラックなど。
    }
  }

  Future<void> _applyRemoteMicAudioProcessing(
    rtc.MediaStreamTrack mediaTrack, {
    required double? volume,
    required bool noiseSuppression,
  }) async {
    final effectiveVolume = volume ?? kDefaultParticipantVolume;
    try {
      await _applyRemoteNoiseSuppression(
        noiseSuppression,
        mediaTrack,
        volume: effectiveVolume,
      );
    } on Object {
      // 非対応または破棄済み。
    }
    if (!noiseSuppression && volume != null) {
      try {
        await _applyRemoteVolume(volume, mediaTrack);
      } on Object {
        // 非対応または破棄済み。
      }
    }
  }

  static String _userIdFromParticipantKey(String participantKey) {
    final sep = participantKey.indexOf('|');
    return sep > 0 ? participantKey.substring(0, sep) : participantKey;
  }

  /// LiveKit の参加者 ID（`<user_id>:<device_id>` または MSC4195 ハッシュ化 ID）を
  /// VoiceParticipant.key に変換する。
  String _keyForIdentity(
    String identity, [
    Iterable<RtcCallMembership>? memberships,
  ]) => resolveIdentityKey(
    identity,
    memberships ?? _session?.memberships ?? const [],
  );

  /// LiveKit の参加者 ID をメンバーシップ一覧から VoiceParticipant.key に解決する。
  /// ハッシュ化 ID の場合はメンバーシップの [RtcCallMembership.backendIdentities] と照合し、
  /// 見つからなければレガシー形式（`@user:server:DEVICE`）を分解する。
  static String resolveIdentityKey(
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

  static Map<String, String> _buildIdentityKeyMap(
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

  static String _lookupIdentityKey(
    String identity,
    Map<String, String> identityMap,
  ) {
    final mapped = identityMap[identity];
    if (mapped != null) return mapped;
    final parsed = parseLegacyIdentity(identity);
    return parsed == null ? identity : '${parsed.userId}|${parsed.deviceId}';
  }

  /// ハッシュ化 ID ベースだった配信 ID を、メンバーシップ解決後の正規 ID へ移行する。
  static String migrateStreamId(
    String streamId,
    Map<String, String> identityMap,
  ) {
    final sep = streamId.lastIndexOf('|');
    if (sep <= 0) return streamId;
    final rawKey = streamId.substring(0, sep);
    final suffix = streamId.substring(sep);
    final resolved = identityMap[rawKey];
    return resolved == null ? streamId : '$resolved$suffix';
  }

  // ===================================================================
  // 参加者一覧
  // ===================================================================

  void _rebuildParticipants() {
    final room = _room;
    if (room == null || !_state.isActive) return;
    final prevWatched = Set<String>.of(_watchedStreamIds);
    final prevFocused = _focusedStreamId;
    final memberships = _session?.memberships ?? const <RtcCallMembership>[];
    final identityMap = _buildIdentityKeyMap(memberships);
    // メンバーシップ遅延到着でハッシュ化 ID が解決された場合、配信ミュート・音量・視聴・選択状態を引き継ぐ。
    if (identityMap.isNotEmpty) {
      migrateStreamAudioKeys(identityMap);
      if (_watchedStreamIds.isNotEmpty) {
        final migrated = {
          for (final id in _watchedStreamIds) migrateStreamId(id, identityMap),
        };
        _watchedStreamIds
          ..clear()
          ..addAll(migrated);
      }
      if (_focusedStreamId != null) {
        _focusedStreamId = migrateStreamId(_focusedStreamId!, identityMap);
      }
    }
    final lkRoom = _lkRoom;
    final me = client.userID;
    final myDevice = client.deviceID;
    final remoteByKey = <String, lk.RemoteParticipant>{};
    final nextVideoTracks = <String, lk.VideoTrack>{};
    final videoMetaByStreamId =
        <String, ({String participantKey, VoiceVideoSource source})>{};
    final screenShareAudioKeys = <String>{};
    for (final r in _allLkRooms) {
      for (final p in r.remoteParticipants.values) {
        final key = _lookupIdentityKey(p.identity, identityMap);
        final existing = remoteByKey[key];
        if (existing == null || _preferRemoteParticipant(p, existing)) {
          remoteByKey[key] = p;
        }
        for (final pub in p.audioTrackPublications) {
          if (pub.source == lk.TrackSource.screenShareAudio && !pub.muted) {
            screenShareAudioKeys.add(key);
          }
        }
        for (final pub in p.videoTrackPublications) {
          if (pub.muted) continue;
          final source = switch (pub.source) {
            lk.TrackSource.screenShareVideo => VoiceVideoSource.screenShare,
            lk.TrackSource.camera => VoiceVideoSource.camera,
            _ => null,
          };
          if (source == null) continue;
          final streamId = '$key|${source.name}';
          videoMetaByStreamId[streamId] = (participantKey: key, source: source);
          final track = pub.track;
          if (track != null) {
            nextVideoTracks[streamId] = track;
          }
        }
      }
    }
    final localCameraId = _localCameraStreamId;
    final localCamera = _cameraTrack;
    final localScreenShareId = _localScreenShareStreamId;
    final localScreenShare = _screenShareTrack;
    if (localScreenShare != null && localScreenShareId != null) {
      nextVideoTracks[localScreenShareId] = localScreenShare;
    }
    if (localCamera != null && localCameraId != null) {
      nextVideoTracks[localCameraId] = localCamera;
    }
    _videoTracks
      ..clear()
      ..addAll(nextVideoTracks);
    final out = <VoiceParticipant>[];
    final participantByKey = <String, VoiceParticipant>{};
    final seen = <String>{};
    VoiceParticipant build(String userId, String deviceId) {
      final key = '$userId|$deviceId';
      final isLocal = userId == me && deviceId == myDevice;
      final base = _baseParticipant(room, userId, deviceId, isLocal: isLocal);
      if (isLocal) {
        final local = lkRoom?.localParticipant;
        final speaking = resolveLocalSpeaking(
          transmitting: _state.transmitting,
          livekitSpeaking: local?.isSpeaking ?? false,
          lastLevelDb: _lastLevelDb,
          vadThresholdDb: _settings.vadThresholdDb,
        );
        return base.copyWith(
          isSpeaking: speaking,
          isMuted: _selfMuted || _deafened,
          isDeafened: _deafened,
          quality: _quality(local?.connectionQuality),
        );
      }
      final p = remoteByKey[key];
      final ns = effectiveParticipantNoiseSuppression(userId);
      if (p == null) {
        return base.copyWith(volume: _volumes[key], noiseSuppression: ns);
      }
      return base.copyWith(
        isSpeaking: p.isSpeaking,
        isMuted: p.isMuted,
        isDeafened: p.attributes[deafenedAttribute] == 'true',
        quality: _quality(p.connectionQuality),
        volume: _volumes[key],
        noiseSuppression: ns,
      );
    }

    void addParticipant(String userId, String deviceId) {
      final vp = build(userId, deviceId);
      out.add(vp);
      participantByKey[vp.key] = vp;
    }

    for (final m in memberships) {
      if (!seen.add(m.key)) continue;
      addParticipant(m.userId, m.deviceId);
    }
    // メンバーシップがまだ sync で届いていない自分も表示する。
    if (me != null && myDevice != null && seen.add('$me|$myDevice')) {
      addParticipant(me, myDevice);
    }
    // メンバーシップが無いが SFU にはいる参加者（期限切れ直前など）。
    for (final e in remoteByKey.entries) {
      if (seen.contains(e.key)) continue;
      final parsed = parseLegacyIdentity(e.value.identity);
      if (parsed == null) continue;
      seen.add(e.key);
      addParticipant(parsed.userId, parsed.deviceId);
    }

    // 映像配信一覧を構築する。
    //
    // 並び順は「ローカル画面共有 → ローカルカメラ → リモートの画面共有 →
    // リモートのカメラ」に固定する。自分の配信を先頭に置き、タイルの停止操作が
    // 別の配信に当たらないようにする。リモートは画面共有を優先し、参加者順を維持する。
    final streams = <VoiceVideoStream>[];
    final localVp = me != null && myDevice != null
        ? participantByKey['$me|$myDevice']
        : null;
    if (localScreenShare != null &&
        localScreenShareId != null &&
        localVp != null) {
      streams.add(
        VoiceVideoStream(
          streamId: localScreenShareId,
          userId: localVp.userId,
          deviceId: localVp.deviceId,
          displayName: localVp.displayName,
          avatarUrl: localVp.avatarUrl,
          source: VoiceVideoSource.screenShare,
          isLocal: true,
          trackId: _resolveScreenSharePublication(localScreenShare)?.sid,
          // ローカル音声は再生しないため、リモート用の音声操作（ミュート・音量）は
          // UI に出さない。hasAudio はその表示条件なので常に false にする。
          hasAudio: false,
        ),
      );
    }
    if (localCamera != null && localCameraId != null && localVp != null) {
      streams.add(
        VoiceVideoStream(
          streamId: localCameraId,
          userId: localVp.userId,
          deviceId: localVp.deviceId,
          displayName: localVp.displayName,
          avatarUrl: localVp.avatarUrl,
          source: VoiceVideoSource.camera,
          isLocal: true,
          cameraFacing: _cameraFacing,
          trackId: _resolveCameraPublication(localCamera)?.sid,
          hasAudio: false,
        ),
      );
    }
    for (final source in const [
      VoiceVideoSource.screenShare,
      VoiceVideoSource.camera,
    ]) {
      for (final vp in out) {
        final streamId = '${vp.key}|${source.name}';
        if (!videoMetaByStreamId.containsKey(streamId)) continue;
        final track = nextVideoTracks[streamId];
        final hasAudio =
            source == VoiceVideoSource.screenShare &&
            screenShareAudioKeys.contains(vp.key);
        streams.add(
          VoiceVideoStream(
            streamId: streamId,
            userId: vp.userId,
            deviceId: vp.deviceId,
            displayName: vp.displayName,
            avatarUrl: vp.avatarUrl,
            source: source,
            trackId: track == null
                ? null
                : (track.sid ?? '${identityHashCode(track)}'),
            hasAudio: hasAudio,
            isAudioMuted: hasAudio && _mutedStreamAudios.contains(streamId),
            audioVolume:
                _streamAudioVolumes[streamId] ?? kDefaultParticipantVolume,
          ),
        );
      }
    }
    // 参加者一覧にまだ無いが映像トラックが届いているリモート参加者も補完する。
    for (final e in videoMetaByStreamId.entries) {
      if (streams.any((s) => s.streamId == e.key)) continue;
      final track = nextVideoTracks[e.key];
      final meta = e.value;
      final vp = participantByKey[meta.participantKey];
      final parts = meta.participantKey.split('|');
      final uid = vp?.userId ?? parts.first;
      final did = vp?.deviceId ?? (parts.length > 1 ? parts[1] : '');
      final hasAudio =
          meta.source == VoiceVideoSource.screenShare &&
          screenShareAudioKeys.contains(meta.participantKey);
      streams.add(
        VoiceVideoStream(
          streamId: e.key,
          userId: uid,
          deviceId: did,
          displayName: vp?.displayName ?? uid,
          avatarUrl: vp?.avatarUrl,
          source: meta.source,
          trackId: track == null
              ? null
              : (track.sid ?? '${identityHashCode(track)}'),
          hasAudio: hasAudio,
          isAudioMuted: hasAudio && _mutedStreamAudios.contains(e.key),
          audioVolume: _streamAudioVolumes[e.key] ?? kDefaultParticipantVolume,
        ),
      );
    }

    final activeStreamIds = {for (final s in streams) s.streamId};
    _watchedStreamIds.removeWhere((id) => !activeStreamIds.contains(id));
    if (_focusedStreamId != null &&
        (!activeStreamIds.contains(_focusedStreamId) ||
            !_watchedStreamIds.contains(_focusedStreamId))) {
      _focusedStreamId = null;
    }
    if (!_setEquals(_watchedStreamIds, prevWatched) ||
        _focusedStreamId != prevFocused) {
      _syncTrackSubscriptions();
    }

    final participantsUnchanged = _listEquals(out, _state.participants);
    final streamsUnchanged = _listEquals(streams, _state.videoStreams);
    final watchedUnchanged = _setEquals(
      _watchedStreamIds,
      _state.watchedStreamIds,
    );
    final focusUnchanged = _focusedStreamId == _state.focusedStreamId;
    final cameraEnabled = _cameraTrack != null;
    final cameraBusy = _cameraBusy;
    final cameraFacing = _cameraFacing;
    final screenShareEnabled = _screenShareTrack != null;
    final screenShareBusy = _screenShareBusy;
    final screenShareSourceName = _screenShareSourceName;
    // カメラと画面共有の配信状態（busy・有効・共有元名）が変わったか。
    final broadcastUnchanged =
        cameraEnabled == _state.cameraEnabled &&
        cameraBusy == _state.cameraBusy &&
        cameraFacing == _state.cameraFacing &&
        screenShareEnabled == _state.screenShareEnabled &&
        screenShareBusy == _state.screenShareBusy &&
        screenShareSourceName == _state.screenShareSourceName;
    if (participantsUnchanged &&
        streamsUnchanged &&
        watchedUnchanged &&
        focusUnchanged &&
        broadcastUnchanged) {
      return;
    }
    _emit(
      _state.copyWith(
        participants: List.unmodifiable(out),
        videoStreams: List.unmodifiable(streams),
        watchedStreamIds: Set.unmodifiable(_watchedStreamIds),
        focusedStreamId: _focusedStreamId,
        clearFocusedStreamId: _focusedStreamId == null,
        cameraEnabled: cameraEnabled,
        cameraBusy: cameraBusy,
        cameraFacing: cameraFacing,
        screenShareEnabled: screenShareEnabled,
        screenShareBusy: screenShareBusy,
        screenShareSourceName: screenShareSourceName,
        clearScreenShareSourceName: screenShareSourceName == null,
      ),
    );
    if (!participantsUnchanged && !_roomChanged.isClosed) {
      _roomChanged.add(room.id);
    }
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
      volume: _volumes['$userId|$deviceId'] ?? kDefaultParticipantVolume,
      noiseSuppression: isLocal
          ? false
          : effectiveParticipantNoiseSuppression(userId),
    );
  }

  static bool _preferRemoteParticipant(
    lk.RemoteParticipant candidate,
    lk.RemoteParticipant existing,
  ) {
    // Multi-SFU では相手がこちらの SFU に受信専用で接続し、別 SFU に音声・映像を publish
    // しているため、同一参加者が複数 SFU に現れる。メディアトラックを持つ方を優先する。
    final candHasMedia =
        candidate.audioTrackPublications.isNotEmpty ||
        candidate.videoTrackPublications.isNotEmpty;
    final existHasMedia =
        existing.audioTrackPublications.isNotEmpty ||
        existing.videoTrackPublications.isNotEmpty;
    if (candHasMedia != existHasMedia) return candHasMedia;
    if (candidate.isSpeaking != existing.isSpeaking) {
      return candidate.isSpeaking;
    }
    return false;
  }

  static VoiceQuality _quality(lk.ConnectionQuality? q) => switch (q) {
    lk.ConnectionQuality.excellent => VoiceQuality.excellent,
    lk.ConnectionQuality.good => VoiceQuality.good,
    lk.ConnectionQuality.poor || lk.ConnectionQuality.lost => VoiceQuality.poor,
    _ => VoiceQuality.unknown,
  };

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _setEquals<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);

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
    _emit(_state.copyWith(selfMuted: _selfMuted, selfDeafened: deafened));
    for (final r in _allLkRooms) {
      for (final p in r.remoteParticipants.values) {
        for (final pub in p.audioTrackPublications) {
          final t = pub.track;
          if (t != null) {
            await _applyRemoteAudio(p.identity, t, source: pub.source);
          }
        }
      }
    }
    _syncTrackSubscriptions();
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

  /// 参加者ごとの再生音量（0.0〜2.0、1.0 = 100%）。マイク音声のみを対象とする。
  Future<void> setParticipantVolume(
    String userId,
    String deviceId,
    double volume,
  ) async {
    final v = clampParticipantVolume(volume);
    final key = '$userId|$deviceId';
    _volumes[key] = v;
    if (!_deafened) {
      for (final r in _allLkRooms) {
        for (final p in r.remoteParticipants.values) {
          if (_keyForIdentity(p.identity) != key) continue;
          for (final pub in p.audioTrackPublications) {
            if (pub.source == lk.TrackSource.screenShareAudio) continue;
            final t = pub.track;
            if (t == null) continue;
            try {
              await _applyRemoteVolume(v, t.mediaStreamTrack);
            } on Object {
              // 非対応のプラットフォーム。
            }
          }
        }
      }
    }
    _rebuildParticipants();
  }

  /// 指定ユーザーに対する実効ノイズ除去設定（個別設定 > 全ユーザー既定値）。
  bool effectiveParticipantNoiseSuppression(String userId) =>
      _participantNoiseSuppressionOverrides[userId] ??
      _settings.defaultRemoteNoiseSuppression;

  /// ユーザー単位のノイズ除去（RNNoise）を切り替える。マイク音声のみを対象とする。
  Future<void> setParticipantNoiseSuppression(
    String userId,
    String deviceId,
    bool enabled,
  ) async {
    if (_participantNsRestoreStarted && !_participantNsRestored) {
      _participantNsTouched.add(userId);
    }
    if (enabled == _settings.defaultRemoteNoiseSuppression) {
      _participantNoiseSuppressionOverrides.remove(userId);
    } else {
      _participantNoiseSuppressionOverrides[userId] = enabled;
    }
    _scheduleParticipantNoiseSuppressionSave();
    if (!_deafened) {
      await _applyNoiseSuppressionToUserRooms(userId);
    }
    _rebuildParticipants();
  }

  /// 保存済みのユーザー別ノイズ除去オーバーライドを復元する。
  Future<void> restoreParticipantNoiseSuppressionPreferences() =>
      _participantNsRestore ??=
          _restoreParticipantNoiseSuppressionPreferences();

  Future<void> _restoreParticipantNoiseSuppressionPreferences() async {
    _participantNsRestoreStarted = true;
    try {
      final saved = await _participantNoiseSuppressionStore.load();
      for (final entry in saved.entries) {
        if (_participantNsTouched.contains(entry.key)) continue;
        _participantNoiseSuppressionOverrides[entry.key] = entry.value;
      }
      if (!_deafened) {
        for (final userId in saved.keys) {
          await _applyNoiseSuppressionToUserRooms(userId);
        }
      }
      _rebuildParticipants();
    } finally {
      _participantNsRestored = true;
      _participantNsTouched.clear();
      if (_participantNsSavePending) {
        _scheduleParticipantNoiseSuppressionSave();
      }
    }
  }

  Future<void> _applyNoiseSuppressionToUserRooms(String userId) async {
    final nsEnabled = effectiveParticipantNoiseSuppression(userId);
    for (final r in _allLkRooms) {
      for (final p in r.remoteParticipants.values) {
        final participantKey = _keyForIdentity(p.identity);
        if (_userIdFromParticipantKey(participantKey) != userId) continue;
        final v = _volumes[participantKey];
        for (final pub in p.audioTrackPublications) {
          if (pub.source == lk.TrackSource.screenShareAudio) continue;
          final t = pub.track;
          if (t == null) continue;
          await _applyRemoteMicAudioProcessing(
            t.mediaStreamTrack,
            volume: v,
            noiseSuppression: nsEnabled,
          );
        }
      }
    }
  }

  Future<void> _applyNoiseSuppressionToAllRooms() async {
    if (_deafened) return;
    for (final r in _allLkRooms) {
      for (final p in r.remoteParticipants.values) {
        final participantKey = _keyForIdentity(p.identity);
        final userId = _userIdFromParticipantKey(participantKey);
        final v = _volumes[participantKey];
        final nsEnabled = effectiveParticipantNoiseSuppression(userId);
        for (final pub in p.audioTrackPublications) {
          if (pub.source == lk.TrackSource.screenShareAudio) continue;
          final t = pub.track;
          if (t == null) continue;
          await _applyRemoteMicAudioProcessing(
            t.mediaStreamTrack,
            volume: v,
            noiseSuppression: nsEnabled,
          );
        }
      }
    }
  }

  void _scheduleParticipantNoiseSuppressionSave() {
    _participantNsSavePending = true;
    if (_participantNsRestoreStarted && !_participantNsRestored) return;
    if (_participantNsSave != null) return;
    _participantNsSaveTimer ??= Timer(const Duration(milliseconds: 200), () {
      _participantNsSaveTimer = null;
      _startParticipantNoiseSuppressionSave();
    });
  }

  void _startParticipantNoiseSuppressionSave() {
    if (!_participantNsSavePending) return;
    _participantNsSavePending = false;
    final snapshot = Map<String, bool>.of(
      _participantNoiseSuppressionOverrides,
    );
    late final Future<void> save;
    save = _participantNoiseSuppressionStore.save(snapshot).whenComplete(() {
      if (identical(_participantNsSave, save)) {
        _participantNsSave = null;
        if (_participantNsSavePending) {
          _startParticipantNoiseSuppressionSave();
        }
      }
    });
    _participantNsSave = save;
  }

  Future<void> _flushParticipantNoiseSuppressionSave() async {
    _participantNsSaveTimer?.cancel();
    _participantNsSaveTimer = null;
    if (_participantNsRestoreStarted && !_participantNsRestored) {
      await _participantNsRestore;
    }
    if (_participantNsSave != null) {
      await _participantNsSave;
    }
    if (_participantNsSavePending) {
      _startParticipantNoiseSuppressionSave();
      await _participantNsSave;
    }
  }

  /// 参加者マイク音声トラックを購読すべきかを返す。
  @visibleForTesting
  static bool shouldSubscribeParticipantAudio({required bool deafened}) =>
      !deafened;

  /// 指定の配信映像トラックを購読すべきかを返す。
  @visibleForTesting
  static bool shouldSubscribeStreamVideo({
    required String streamId,
    required Set<String> watchedStreamIds,
  }) => watchedStreamIds.contains(streamId);

  /// 指定の配信音声トラック（`screenShareAudio`）を購読すべきかを返す。
  @visibleForTesting
  static bool shouldSubscribeStreamAudio({
    required String streamId,
    required Set<String> watchedStreamIds,
    required bool deafened,
    required bool muted,
  }) => !deafened && !muted && watchedStreamIds.contains(streamId);

  /// `subscribe()` 送信済みで `TrackSubscribedEvent` 待ちのトラック SID。
  final Set<String> _pendingSubscribeSids = {};

  void _clearPendingSubscribesForRoom(lk.Room? room) {
    if (room == null) return;
    for (final p in room.remoteParticipants.values) {
      for (final pub in p.trackPublications.values) {
        _pendingSubscribeSids.remove(pub.sid);
      }
    }
  }

  /// スピーカーミュート中は音声トラックを購読せず、配信映像・配信音声は視聴中のものだけ購読する。
  void _syncTrackSubscriptions() {
    for (final r in _allLkRooms) {
      if (r.connectionState != lk.ConnectionState.connected) continue;
      for (final p in r.remoteParticipants.values) {
        _syncParticipantSubscriptions(r, p);
      }
    }
  }

  void _syncParticipantSubscriptions(lk.Room? room, lk.RemoteParticipant p) {
    if (room == null || room.connectionState != lk.ConnectionState.connected) {
      return;
    }
    for (final pub in p.videoTrackPublications) {
      _syncPublicationSubscription(room, p, pub);
    }
    for (final pub in p.audioTrackPublications) {
      _syncPublicationSubscription(room, p, pub);
    }
  }

  void _syncPublicationSubscription(
    lk.Room? room,
    lk.RemoteParticipant p,
    lk.RemoteTrackPublication pub,
  ) {
    if (room == null || room.connectionState != lk.ConnectionState.connected) {
      return;
    }
    final key = _keyForIdentity(p.identity);
    final bool want;
    if (pub.kind == lk.TrackType.VIDEO) {
      final source = switch (pub.source) {
        lk.TrackSource.screenShareVideo => VoiceVideoSource.screenShare,
        lk.TrackSource.camera => VoiceVideoSource.camera,
        _ => null,
      };
      if (source == null) return;
      final streamId = '$key|${source.name}';
      want = shouldSubscribeStreamVideo(
        streamId: streamId,
        watchedStreamIds: _watchedStreamIds,
      );
    } else if (pub.kind == lk.TrackType.AUDIO) {
      if (pub.source == lk.TrackSource.screenShareAudio) {
        final streamId = '$key|${VoiceVideoSource.screenShare.name}';
        want = shouldSubscribeStreamAudio(
          streamId: streamId,
          watchedStreamIds: _watchedStreamIds,
          deafened: _deafened,
          muted: _mutedStreamAudios.contains(streamId),
        );
      } else {
        // スピーカーミュート中は参加者マイク音声も購読しない。
        want = shouldSubscribeParticipantAudio(deafened: _deafened);
      }
    } else {
      return;
    }

    if (want) {
      if (!pub.subscribed &&
          pub.subscriptionAllowed &&
          _pendingSubscribeSids.add(pub.sid)) {
        unawaited(_subscribePublication(pub));
      }
    } else {
      _pendingSubscribeSids.remove(pub.sid);
      if (pub.subscribed) {
        unawaited(_unsubscribePublication(pub));
      }
    }
  }

  Future<void> _subscribePublication(lk.RemoteTrackPublication pub) async {
    try {
      await pub.subscribe();
    } on Object catch (e) {
      _pendingSubscribeSids.remove(pub.sid);
      log('voice').fine('トラック購読要求をスキップ (sid=${pub.sid}): $e');
    }
  }

  Future<void> _unsubscribePublication(lk.RemoteTrackPublication pub) async {
    try {
      await pub.unsubscribe();
    } on Object catch (e) {
      log('voice').fine('トラック購読解除をスキップ (sid=${pub.sid}): $e');
    }
  }

  /// 指定した配信の視聴（購読）を開始する（拡大表示には切り替えない）。
  void watchStream(String streamId) {
    if (!_state.videoStreams.any((s) => s.streamId == streamId)) return;
    if (!_watchedStreamIds.add(streamId)) return;
    _emit(
      _state.copyWith(watchedStreamIds: Set.unmodifiable(_watchedStreamIds)),
    );
    _syncTrackSubscriptions();
  }

  /// 指定した配信の視聴（購読）を終了する。拡大表示中だった場合は解除する。
  void unwatchStream(String streamId) {
    final removed = _watchedStreamIds.remove(streamId);
    final clearedFocus = _focusedStreamId == streamId;
    if (!removed && !clearedFocus) return;
    if (clearedFocus) _focusedStreamId = null;
    _emit(
      _state.copyWith(
        watchedStreamIds: Set.unmodifiable(_watchedStreamIds),
        clearFocusedStreamId: clearedFocus,
      ),
    );
    _syncTrackSubscriptions();
  }

  /// メインステージに拡大表示する配信を選択する（null で小画面モードへ戻す）。
  ///
  /// 未視聴の配信を指定した場合は自動的に視聴（購読）も開始する。
  /// null を指定した場合は拡大表示のみ解除し、視聴（購読）は継続する。
  void setFocusedStream(String? streamId) {
    if (streamId != null &&
        !_state.videoStreams.any((s) => s.streamId == streamId)) {
      return;
    }
    final addedWatch = streamId != null && _watchedStreamIds.add(streamId);
    if (_focusedStreamId == streamId && !addedWatch) return;
    _focusedStreamId = streamId;
    _emit(
      _state.copyWith(
        watchedStreamIds: addedWatch
            ? Set.unmodifiable(_watchedStreamIds)
            : null,
        focusedStreamId: streamId,
        clearFocusedStreamId: streamId == null,
      ),
    );
    if (addedWatch) _syncTrackSubscriptions();
  }

  /// 配信 ID に対応する映像トラックを返す（UI の VideoTrackRenderer 用）。
  lk.VideoTrack? videoTrackFor(String streamId) => _videoTracks[streamId];

  /// 保存済みの配信音声設定（音量・ローカルミュート）を復元する。
  ///
  /// 既に購読中の画面共有音声があれば再適用し、参加者一覧にも反映する。
  /// 復元の完了前にユーザーが操作した設定は上書きしない。
  Future<void> restoreStreamAudioPreferences() =>
      _streamAudioRestore ??= _restoreStreamAudioPreferences();

  Future<void> _restoreStreamAudioPreferences() async {
    _streamAudioRestoreStarted = true;
    try {
      final saved = await _streamAudioSettingsStore.load();
      for (final entry in saved.entries) {
        final setting = entry.value;
        // 復元前にユーザーが解除していた場合は、その操作を優先する。
        if (setting.muted && !_streamAudioMutedTouched.contains(entry.key)) {
          _mutedStreamAudios.add(entry.key);
        }
        // 復元前にユーザーが音量を変更していた場合は、その値を優先する。
        if (setting.volume != kDefaultParticipantVolume &&
            !_streamAudioVolumes.containsKey(entry.key)) {
          _streamAudioVolumes[entry.key] = setting.volume;
        }
      }
      // 復元より先に参加・購読していたトラックにも反映する。
      for (final streamId in saved.keys) {
        await _applyStreamAudioToRooms(streamId);
      }
      _syncTrackSubscriptions();
      _rebuildParticipants();
    } finally {
      _streamAudioRestored = true;
      _streamAudioMutedTouched.clear();
      // 復元中に保留したユーザー操作があれば、ここでまとめて保存する。
      if (_streamAudioSavePending) _scheduleStreamAudioSave();
    }
  }

  /// 現在の音量・ローカルミュートを保存用の設定にまとめる。
  ///
  /// 既定値（100%・ミュート解除）のエントリは含めない。
  Map<String, StreamAudioSettings> _streamAudioSettingsSnapshot() {
    final streamIds = <String>{
      ..._streamAudioVolumes.keys,
      ..._mutedStreamAudios,
    };
    final out = <String, StreamAudioSettings>{};
    for (final id in streamIds) {
      final setting = StreamAudioSettings(
        volume: _streamAudioVolumes[id] ?? kDefaultParticipantVolume,
        muted: _mutedStreamAudios.contains(id),
      );
      if (!setting.isDefault) out[id] = setting;
    }
    return out;
  }

  /// 保存を予約する。実行中の保存があれば、その完了後に最新状態を保存し直す。
  ///
  /// スライダーのドラッグなどで連続して呼ばれても、保存の順序が逆転しない。
  /// 復元完了までは保存しない（未復元のエントリを空のスナップショットで
  /// 上書きしてしまわないため）。
  void _scheduleStreamAudioSave() {
    _streamAudioSavePending = true;
    if (_streamAudioRestoreStarted && !_streamAudioRestored) return;
    if (_streamAudioSave != null) return;
    _streamAudioSaveTimer ??= Timer(const Duration(milliseconds: 200), () {
      _streamAudioSaveTimer = null;
      _startStreamAudioSave();
    });
  }

  /// メンバーシップ遅延到着でハッシュ化 ID が解決されたときに、
  /// 配信音声のミュート・音量・操作履歴を正規キーへ移行する。
  @visibleForTesting
  void migrateStreamAudioKeys(Map<String, String> identityMap) {
    if (identityMap.isEmpty) return;
    var streamAudioMigrated = false;
    final migratedStreamIds = <String>{};
    if (_mutedStreamAudios.isNotEmpty) {
      final migrated = <String>{};
      for (final id in _mutedStreamAudios) {
        final next = migrateStreamId(id, identityMap);
        if (next != id) {
          streamAudioMigrated = true;
          migratedStreamIds.add(next);
        }
        migrated.add(next);
      }
      _mutedStreamAudios
        ..clear()
        ..addAll(migrated);
    }
    if (_streamAudioMutedTouched.isNotEmpty) {
      final migrated = <String>{
        for (final id in _streamAudioMutedTouched)
          migrateStreamId(id, identityMap),
      };
      _streamAudioMutedTouched
        ..clear()
        ..addAll(migrated);
    }
    if (_streamAudioVolumes.isNotEmpty) {
      // 挿入順に依存せず、ハッシュ化 ID 側（今回の通話での操作）で正規キー側を上書きする。
      final preserved = <String, double>{};
      final overrides = <String, double>{};
      for (final e in _streamAudioVolumes.entries) {
        final next = migrateStreamId(e.key, identityMap);
        if (next != e.key) {
          streamAudioMigrated = true;
          migratedStreamIds.add(next);
          overrides[next] = e.value;
        } else {
          preserved[e.key] = e.value;
        }
      }
      _streamAudioVolumes
        ..clear()
        ..addAll(preserved)
        ..addAll(overrides);
    }
    // 正規化したキーを保存データにも反映し、購読中のトラックにも再適用する。
    if (streamAudioMigrated) {
      _scheduleStreamAudioSave();
      for (final streamId in migratedStreamIds) {
        unawaited(_applyStreamAudioToRooms(streamId));
      }
      _syncTrackSubscriptions();
    }
  }

  void _startStreamAudioSave() {
    _streamAudioSaveTimer?.cancel();
    _streamAudioSaveTimer = null;
    if (_streamAudioSave != null) return;
    _streamAudioSave = _runStreamAudioSave();
  }

  Future<void> _runStreamAudioSave() async {
    try {
      while (_streamAudioSavePending) {
        _streamAudioSavePending = false;
        await _streamAudioSettingsStore.save(_streamAudioSettingsSnapshot());
      }
    } on Object catch (e) {
      log('voice').warning('配信音声設定の保存に失敗しました', e);
    } finally {
      _streamAudioSave = null;
    }
    // 保存中に新しい変更が来ていたら、改めて保存を予約する。
    if (_streamAudioSavePending) _scheduleStreamAudioSave();
  }

  /// 予約済みの保存をキャンセルして即座に書き込む（退出・終了時用）。
  Future<void> _flushStreamAudioSave() async {
    final restore = _streamAudioRestore;
    if (restore != null) await restore;
    for (;;) {
      _streamAudioSaveTimer?.cancel();
      _streamAudioSaveTimer = null;
      final save = _streamAudioSave;
      if (save != null) {
        await save;
        continue;
      }
      if (!_streamAudioSavePending) break;
      _startStreamAudioSave();
    }
  }

  /// 配信（画面共有）の独立音声トラックのみをローカルミュート／解除する。
  ///
  /// 配信者のマイク音声（`TrackSource.microphone`）には影響しない。
  Future<void> setStreamAudioMuted(String streamId, bool muted) async {
    // 復元が遅れて届いても、この操作を打ち消さないように記録する。
    _streamAudioMutedTouched.add(streamId);
    if (muted) {
      _mutedStreamAudios.add(streamId);
    } else {
      _mutedStreamAudios.remove(streamId);
    }
    _scheduleStreamAudioSave();
    await _applyStreamAudioToRooms(streamId);
    _syncTrackSubscriptions();
    _rebuildParticipants();
  }

  /// 配信（画面共有）の独立音声トラックの再生音量（0.0〜2.0、1.0 = 100%）を設定する。
  ///
  /// 配信者のマイク音声（`TrackSource.microphone`）には影響しない。
  Future<void> setStreamAudioVolume(String streamId, double volume) async {
    _streamAudioVolumes[streamId] = clampParticipantVolume(volume);
    _scheduleStreamAudioSave();
    await _applyStreamAudioToRooms(streamId);
    _rebuildParticipants();
  }

  Future<void> _applyStreamAudioToRooms(String streamId) async {
    final suffix = '|${VoiceVideoSource.screenShare.name}';
    if (!streamId.endsWith(suffix)) return;
    final participantKey = streamId.substring(
      0,
      streamId.length - suffix.length,
    );
    for (final r in _allLkRooms) {
      for (final p in r.remoteParticipants.values) {
        if (_keyForIdentity(p.identity) != participantKey) continue;
        for (final pub in p.audioTrackPublications) {
          if (pub.source != lk.TrackSource.screenShareAudio) continue;
          final t = pub.track;
          if (t != null) {
            await _applyRemoteAudio(p.identity, t, source: pub.source);
          }
        }
      }
    }
  }

  bool _gateOpen() => _settings.inputMode == VoiceInputMode.vad
      ? (_gate.isOpen || _meterUnavailable)
      : _pttPressed;

  /// ミュート・VAD・PTT を送信トラックに反映する。
  Future<void> _applyTransmit() async {
    final effectiveMuted = _selfMuted || _deafened;
    final gateOpen = _gateOpen();
    final track = _micTrack;
    if (track != null) {
      try {
        if (effectiveMuted) {
          if (!track.muted) await track.mute();
        } else {
          if (track.muted) {
            await track.unmute();
            if (_state.e2ee) await _applyOwnKeyIndex();
          }
          track.mediaStreamTrack.enabled = gateOpen;
        }
      } on Object catch (e) {
        // トラックが破棄された直後など。
        log('voice').fine('送信トラックの更新をスキップ: $e');
      }
    }
    final transmitting =
        track != null &&
        _state.status != VoiceConnectionStatus.disconnected &&
        !effectiveMuted &&
        gateOpen;
    if (transmitting != _state.transmitting) {
      log('voice').fine(
        '送信状態変更: transmitting=$transmitting mode=${_settings.inputMode.name} '
        'gateOpen=$gateOpen muted=$effectiveMuted',
      );
      _emit(_state.copyWith(transmitting: transmitting));
      _rebuildParticipants();
    }
  }

  // ===================================================================
  // ローカルカメラ配信
  // ===================================================================

  /// カメラ向きを LiveKit の [lk.CameraPosition] へ変換する。
  static lk.CameraPosition toLivekitCameraPosition(VoiceCameraFacing facing) =>
      facing == VoiceCameraFacing.front
      ? lk.CameraPosition.front
      : lk.CameraPosition.back;

  /// テスト用: 接続済み扱いの LiveKit ルームを差し込む。
  ///
  /// 本番経路からは呼ばない。`_connect` を通さずにカメラ・画面共有の制御だけを検証する
  /// ためのシーム。[matrixRoom] を渡すと参加者一覧・映像配信一覧まで構築される。
  @visibleForTesting
  void debugAttachLkRoomForCameraTest(
    lk.Room room, {
    VoiceConnectionStatus status = VoiceConnectionStatus.connected,
    Room? matrixRoom,
  }) {
    _lkRoom = room;
    _room = matrixRoom;
    _emit(_state.copyWith(status: status, roomId: '!camera-test:example.org'));
  }

  /// テスト用: 接続状態だけを変更する（再接続中の停止処理の検証用）。
  @visibleForTesting
  void debugSetConnectionStatusForCameraTest(VoiceConnectionStatus status) =>
      _emit(_state.copyWith(status: status));

  /// カメラ配信を開始（true）／停止（false）する。
  ///
  /// 開始は接続済みのときだけ行い、未接続・再接続中なら何もしない（例外にしない）。
  /// 停止は再接続中でも実行し、端末のカメラを確実に解放する。開始に失敗しても
  /// 通話は切断せず、[VoiceCameraException] を投げて呼び出し側が通知できるようにする。
  /// 開始・停止は直列に処理し、処理中は [VoiceCallState.cameraBusy] を立てる。
  Future<void> setCameraEnabled(bool enabled) async {
    if (enabled) {
      if (_lkRoom == null || _state.status != VoiceConnectionStatus.connected) {
        return;
      }
    } else if (_cameraTrack == null && !_cameraBusy) {
      // 配信も開始処理も無いため、無駄な busy 表示はしない。
      return;
    }
    _cameraStopRequested = !enabled;
    _cameraBusy = true;
    _emit(_state.copyWith(cameraBusy: true));
    await _runCameraOp(enabled ? _startLocalCamera : _stopLocalCamera);
  }

  /// 配信中カメラを前面／背面へ切り替える。
  ///
  /// カメラ未起動・未接続・切替先が設定で無効なら何もしない。
  Future<void> switchCamera() async {
    if (_cameraTrack == null ||
        _lkRoom == null ||
        _state.status != VoiceConnectionStatus.connected) {
      return;
    }
    final next = _cameraFacing == VoiceCameraFacing.back
        ? VoiceCameraFacing.front
        : VoiceCameraFacing.back;
    if (!_broadcastSettings.isCameraFacingEnabled(next)) return;
    _cameraBusy = true;
    _emit(_state.copyWith(cameraBusy: true));
    await _runCameraOp(() => _switchLocalCamera(next));
  }

  /// カメラ操作を前回の完了後に直列で実行し、終了時に busy を下ろす。
  ///
  /// 前回の失敗は握りつぶして後続を止めない。呼び出し元には今回の例外を返す。
  Future<void> _runCameraOp(Future<void> Function() action) async {
    final run = (_cameraOp ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) => action());
    _cameraOp = run;
    try {
      await run;
    } finally {
      if (identical(_cameraOp, run)) {
        _cameraOp = null;
        _cameraBusy = false;
        _emit(
          _state.copyWith(
            cameraBusy: false,
            cameraEnabled: _cameraTrack != null,
            cameraFacing: _cameraFacing,
          ),
        );
        _rebuildParticipants();
      }
    }
  }

  /// テスト用: 進行中・予約済みのカメラ操作が終わるまで待つ。
  @visibleForTesting
  Future<void> waitForCameraOperations() async {
    while (_cameraOp != null) {
      await _cameraOp;
    }
  }

  Future<void> _startLocalCamera() async {
    if (_cameraTrack != null) return;
    final facing = _broadcastSettings.effectiveDefaultCameraFacing;
    if (facing == null) {
      throw const VoiceCameraException(VoiceCameraErrorCode.disabled);
    }
    _cameraStartingFacing = facing;
    try {
      await _startLocalCameraWithFacing(facing);
    } finally {
      _cameraStartingFacing = null;
    }
  }

  Future<void> _startLocalCameraWithFacing(VoiceCameraFacing facing) async {
    final room = _lkRoom;
    if (room == null || _state.status != VoiceConnectionStatus.connected) {
      return;
    }
    final gen = _generation;
    lk.LocalVideoTrack track;
    try {
      track = await _cameraTrackFactory(
        lk.CameraCaptureOptions(
          cameraPosition: toLivekitCameraPosition(facing),
          params: lk.VideoParametersPresets.h720_169,
        ),
      );
    } on Object catch (e) {
      throw VoiceCameraException(
        isCameraPermissionDenied(e)
            ? VoiceCameraErrorCode.permissionDenied
            : VoiceCameraErrorCode.unavailable,
        e,
      );
    }
    // 生成待ちの間に停止要求・退出・設定変更（使用中カメラの無効化）があったら公開せず破棄する。
    bool shouldAbort() =>
        gen != _generation ||
        _cameraStopRequested ||
        !_broadcastSettings.isCameraFacingEnabled(facing);
    if (shouldAbort()) {
      await _disposeCameraTrack(track);
      return;
    }
    final local = room.localParticipant;
    if (local == null) {
      await _disposeCameraTrack(track);
      throw const VoiceCameraException(VoiceCameraErrorCode.unavailable);
    }
    lk.LocalTrackPublication<lk.LocalVideoTrack> publication;
    try {
      publication = await local.publishVideoTrack(
        track,
        publishOptions: const lk.VideoPublishOptions(simulcast: true),
      );
    } on Object catch (e) {
      await _disposeCameraTrack(track);
      throw VoiceCameraException(VoiceCameraErrorCode.publishFailed, e);
    }
    // publish 待ちの間にも停止要求・無効化が来る可能性がある。
    if (shouldAbort()) {
      try {
        await local.removePublishedTrack(publication.sid);
      } on Object {
        // 既に外れている。
      }
      await _disposeCameraTrack(track);
      return;
    }
    _cameraTrack = track;
    _cameraPublication = publication;
    _cameraFacing = facing;
    final localId = _localCameraStreamId;
    if (localId != null) _watchedStreamIds.add(localId);
    // E2EE ルームでは自分の鍵インデックスを映像の送信側にも適用する。
    if (_state.e2ee) await _applyOwnKeyIndex();
    _rebuildParticipants();
  }

  Future<void> _stopLocalCamera() async {
    // 先にフィールドを空にし、停止待ちの間に再開始・参照されないようにする。
    final track = _cameraTrack;
    final publication = track == null
        ? _cameraPublication
        : _resolveCameraPublication(track);
    _cameraTrack = null;
    _cameraPublication = null;
    final local = _lkRoom?.localParticipant;
    if (publication != null && local != null) {
      try {
        await local.removePublishedTrack(publication.sid);
      } on Object {
        // 退出処理と競合した場合など。
      }
    }
    await _disposeCameraTrack(track);
    final localId = _localCameraStreamId;
    if (localId != null) {
      _watchedStreamIds.remove(localId);
      if (_focusedStreamId == localId) _focusedStreamId = null;
    }
    _cameraStopRequested = false;
    _rebuildParticipants();
  }

  /// [track] に対応する現在のローカル publication を解決する。
  ///
  /// full reconnect では LiveKit の `rePublishAllTracks()` が publication を
  /// 作り直して sid が変わる。フィールドに保持した古い sid ではなく、
  /// LiveKit 側が現在持っている publication を優先して unpublish する。
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _resolveCameraPublication(
    lk.LocalVideoTrack track,
  ) {
    final local = _lkRoom?.localParticipant;
    if (local != null) {
      for (final pub in local.videoTrackPublications) {
        if (identical(pub.track, track)) return pub;
      }
    }
    return _cameraPublication;
  }

  Future<void> _switchLocalCamera(VoiceCameraFacing next) async {
    final track = _cameraTrack;
    if (track == null) return;
    // 設定が変わっていた場合の二重ガード（無効なカメラへは切り替えない）。
    if (!_broadcastSettings.isCameraFacingEnabled(next)) return;
    // 退出・切断（_teardown）はカメラ操作の直列キューを待たずにトラックを解放する。
    // await の後に世代とトラックの一致を確認し、古い操作は新しいストリームごと破棄する。
    final gen = _generation;
    bool isStale() => gen != _generation || !identical(_cameraTrack, track);
    try {
      await track.setCameraPosition(toLivekitCameraPosition(next));
    } on Object catch (e) {
      if (isStale()) {
        await _disposeCameraTrack(track);
        return;
      }
      // restartTrack は旧カメラを停止済みなので、旧向きへ戻せない場合は配信を止める。
      try {
        await track.setCameraPosition(toLivekitCameraPosition(_cameraFacing));
      } on Object {
        await _stopLocalCamera();
        throw VoiceCameraException(VoiceCameraErrorCode.switchFailed, e);
      }
      if (isStale()) {
        await _disposeCameraTrack(track);
        return;
      }
      throw VoiceCameraException(VoiceCameraErrorCode.switchFailed, e);
    }
    if (isStale()) {
      await _disposeCameraTrack(track);
      return;
    }
    // 切替待ちの間に切替先が設定で無効化された場合、そのカメラで配信を続けない。
    // （切替中は _cameraFacing が旧向きのため、_applyBroadcastSettings の自動停止では拾えない）
    if (!_broadcastSettings.isCameraFacingEnabled(next)) {
      await _stopLocalCamera();
      return;
    }
    _cameraFacing = next;
    _rebuildParticipants();
  }

  /// カメラ権限拒否とみなせる例外か。
  ///
  /// flutter_webrtc の `getUserMedia` は `PlatformException` を握りつぶして
  /// `"Unable to getUserMedia: DOMException, NotAllowedError"` のような **String** を
  /// throw することがあるため、文字列表現も併せて判定する。
  @visibleForTesting
  static bool isCameraPermissionDenied(Object error) =>
      error is PlatformException
      ? (error.message ?? '').contains('NotAllowedError')
      : '$error'.contains('NotAllowedError');

  Future<void> _disposeCameraTrack(lk.LocalVideoTrack? track) =>
      _disposeLocalTrack(track);

  /// [track] を止めて解放する（ローカルカメラ・画面共有の共通処理）。
  Future<void> _disposeLocalTrack(lk.LocalTrack? track) async {
    if (track == null) return;
    try {
      await track.stop();
    } on Object {
      // 既に止まっている。
    }
    try {
      await track.dispose();
    } on Object {
      // 破棄済み。
    }
  }

  /// [keepVideo] と共有している `MediaStream` を壊さずに [track] だけを止める。
  ///
  /// `createScreenShareTracksWithAudio` が返す映像・音声は同一の `MediaStream` に属し、
  /// `LocalTrack.stop()` は `mediaStream.dispose()` まで呼ぶ。映像を継続したい経路では
  /// 共有ストリームを破棄せず `mediaStreamTrack.stop()` だけを呼ぶ。
  Future<void> _stopTrackKeepingSharedStream(
    lk.LocalTrack track, {
    required lk.LocalVideoTrack keepVideo,
  }) async {
    var sharesStream = true;
    try {
      final trackStream = track.mediaStream;
      final videoStream = keepVideo.mediaStream;
      sharesStream =
          identical(trackStream, videoStream) ||
          trackStream.id == videoStream.id;
    } on Object {
      // モック等で mediaStream が未設定の場合は安全側（共有扱い）に倒す。
      sharesStream = true;
    }
    if (!sharesStream) {
      await _disposeLocalTrack(track);
      return;
    }
    try {
      await track.mediaStreamTrack.stop();
    } on Object {
      // 既に止まっている。
    }
  }

  // ===================================================================
  // ローカル画面共有配信
  // ===================================================================

  /// 画面共有のキャプチャ元（モニター・ウィンドウ）を列挙する。
  ///
  /// 非対応プラットフォームでは空リストが返る。列挙に失敗した場合は
  /// [VoiceScreenShareException]（unavailable）を投げ、通話は継続する。
  Future<List<VoiceScreenShareSource>> listScreenShareSources() async {
    try {
      return await _desktopSourcesFetcher();
    } on Object catch (e) {
      log('voice').warning('画面共有のキャプチャ元の取得に失敗しました', e);
      throw VoiceScreenShareException(VoiceScreenShareErrorCode.unavailable, e);
    }
  }

  /// OS のネイティブポータル（Wayland）で画面共有トラックを事前取得する。
  ///
  /// まだ LiveKit へ publish せず、呼び出し側（ダイアログ）がプレビュー確認や
  /// ビットレート調整を終えてから [startPreparedScreenShare] で公開する。
  /// キャンセル時は必ず [discardPreparedScreenShare] を呼ぶこと。
  Future<PreparedScreenShare> prepareScreenShare({
    String sourceId = '0',
  }) async {
    final options = buildScreenShareCaptureOptions(
      _broadcastSettings,
      sourceId: sourceId,
    );
    List<lk.LocalTrack> tracks;
    try {
      tracks = await _screenShareTracksFactory(options);
    } on Object catch (e) {
      throw VoiceScreenShareException(classifyScreenShareCaptureError(e), e);
    }
    final extracted = await _extractScreenShareTracks(tracks);
    final video = extracted.video;
    if (video == null) {
      await _disposeLocalTrack(extracted.audio);
      throw const VoiceScreenShareException(
        VoiceScreenShareErrorCode.unavailable,
      );
    }
    return PreparedScreenShare(videoTrack: video, audioTrack: extracted.audio);
  }

  /// [prepareScreenShare] で取得した未公開の画面共有トラックを破棄する。
  Future<void> discardPreparedScreenShare(PreparedScreenShare prepared) async {
    await _disposeLocalTrack(prepared.videoTrack);
    await _disposeLocalTrack(prepared.audioTrack);
  }

  /// [prepareScreenShare] で取得済みの画面共有を公開する。
  ///
  /// 未接続・再接続中・共有中・処理中などで公開できない場合は、[prepared] の
  /// トラックをここで解放してリークを防ぐ。
  Future<void> startPreparedScreenShare(
    PreparedScreenShare prepared, {
    String? sourceName,
  }) async {
    if (_lkRoom == null ||
        _state.status != VoiceConnectionStatus.connected ||
        _screenShareTrack != null ||
        _screenShareBusy) {
      await discardPreparedScreenShare(prepared);
      return;
    }
    _screenShareStopRequested = false;
    _screenShareBusy = true;
    _emit(_state.copyWith(screenShareBusy: true));
    await _runScreenShareOp(
      () => _publishPreparedScreenShare(prepared, sourceName: sourceName),
    );
  }

  /// 画面共有トラック一覧から先頭の映像・音声を取り出し、余りトラックを止める。
  Future<({lk.LocalVideoTrack? video, lk.LocalAudioTrack? audio})>
  _extractScreenShareTracks(List<lk.LocalTrack> tracks) async {
    lk.LocalVideoTrack? videoTrack;
    lk.LocalAudioTrack? audioTrack;
    final extras = <lk.LocalTrack>[];
    for (final track in tracks) {
      if (track is lk.LocalVideoTrack && videoTrack == null) {
        videoTrack = track;
      } else if (track is lk.LocalAudioTrack && audioTrack == null) {
        audioTrack = track;
      } else {
        extras.add(track);
      }
    }
    for (final extra in extras) {
      if (videoTrack != null) {
        await _stopTrackKeepingSharedStream(extra, keepVideo: videoTrack);
      } else {
        await _disposeLocalTrack(extra);
      }
    }
    return (video: videoTrack, audio: audioTrack);
  }

  /// 画面共有を開始する。
  ///
  /// 開始は接続済みのときだけ行い、未接続・再接続中なら何もしない（例外にしない）。
  /// 既に共有中・開始処理中でも何もしない。開始に失敗しても通話は切断せず、
  /// [VoiceScreenShareException] を投げて呼び出し側が通知できるようにする。
  Future<void> startScreenShare({
    required String sourceId,
    String? sourceName,
  }) async {
    if (_lkRoom == null || _state.status != VoiceConnectionStatus.connected) {
      return;
    }
    // 共有中・開始処理中は連打とみなして無視する（停止は stopScreenShare）。
    if (_screenShareTrack != null || _screenShareBusy) return;
    _screenShareStopRequested = false;
    _screenShareBusy = true;
    _emit(_state.copyWith(screenShareBusy: true));
    await _runScreenShareOp(
      () => _startScreenShare(sourceId: sourceId, sourceName: sourceName),
    );
  }

  /// 画面共有を停止する。
  ///
  /// 共有中でも開始処理中でもないときは何もしない。停止は再接続中でも実行し、
  /// キャプチャを確実に解放する。
  Future<void> stopScreenShare() async {
    if (_screenShareTrack == null && !_screenShareBusy) return;
    _screenShareStopRequested = true;
    _screenShareBusy = true;
    _emit(_state.copyWith(screenShareBusy: true));
    await _runScreenShareOp(_stopScreenShare);
  }

  /// 画面共有の操作を前回の完了後に直列で実行し、終了時に busy を下ろす。
  ///
  /// 前回の失敗は握りつぶして後続を止めない。呼び出し元には今回の例外を返す。
  Future<void> _runScreenShareOp(Future<void> Function() action) async {
    final run = (_screenShareOp ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) => action());
    _screenShareOp = run;
    try {
      await run;
    } finally {
      if (identical(_screenShareOp, run)) {
        _screenShareOp = null;
        _screenShareBusy = false;
        _emit(
          _state.copyWith(
            screenShareBusy: false,
            screenShareEnabled: _screenShareTrack != null,
            screenShareSourceName: _screenShareSourceName,
            clearScreenShareSourceName: _screenShareSourceName == null,
          ),
        );
        _rebuildParticipants();
      }
    }
  }

  /// テスト用: 進行中・予約済みの画面共有操作が終わるまで待つ。
  @visibleForTesting
  Future<void> waitForScreenShareOperations() async {
    while (_screenShareOp != null) {
      await _screenShareOp;
    }
  }

  Future<void> _startScreenShare({
    required String sourceId,
    String? sourceName,
  }) async {
    if (_screenShareTrack != null) return;
    final room = _lkRoom;
    if (room == null || _state.status != VoiceConnectionStatus.connected) {
      return;
    }
    final gen = _generation;
    // 開始直後に停止された場合は、ポータルのプロンプトやキャプチャ自体を起動しない。
    if (gen != _generation || _screenShareStopRequested) return;

    // 生成待ちの間に停止要求・退出があったら公開せず破棄する。
    bool shouldAbort() => gen != _generation || _screenShareStopRequested;

    final options = buildScreenShareCaptureOptions(
      _broadcastSettings,
      sourceId: sourceId,
    );
    List<lk.LocalTrack> tracks;
    try {
      tracks = await _screenShareTracksFactory(options);
    } on Object catch (e) {
      // 停止要求・退出による中断なら、ユーザー操作直後にエラーを出さず黙って終わる。
      if (shouldAbort()) return;
      throw VoiceScreenShareException(classifyScreenShareCaptureError(e), e);
    }
    // 映像と（システム音声を共有していれば）音声を取り出す。余ったトラックは破棄する。
    final extracted = await _extractScreenShareTracks(tracks);
    final video = extracted.video;
    final audioTrack = extracted.audio;
    if (video == null) {
      await _disposeLocalTrack(audioTrack);
      if (shouldAbort()) return;
      throw const VoiceScreenShareException(
        VoiceScreenShareErrorCode.unavailable,
      );
    }
    await _publishScreenShareTracks(
      video: video,
      audioTrack: audioTrack,
      gen: gen,
      sourceName: sourceName,
    );
  }

  Future<void> _publishPreparedScreenShare(
    PreparedScreenShare prepared, {
    String? sourceName,
  }) async {
    if (_screenShareTrack != null ||
        _lkRoom == null ||
        _state.status != VoiceConnectionStatus.connected ||
        _screenShareStopRequested) {
      await discardPreparedScreenShare(prepared);
      return;
    }
    var audioTrack = prepared.audioTrack;
    // 事前取得のあとに設定でシステム音声が OFF にされた場合は、共有 MediaStream を
    // 壊さずに音声トラックだけを止めて映像のみで配信する。
    if (audioTrack != null && !_broadcastSettings.screenShareAudioEnabled) {
      await _stopTrackKeepingSharedStream(
        audioTrack,
        keepVideo: prepared.videoTrack,
      );
      audioTrack = null;
    }
    await _publishScreenShareTracks(
      video: prepared.videoTrack,
      audioTrack: audioTrack,
      gen: _generation,
      sourceName: sourceName,
    );
  }

  Future<void> _publishScreenShareTracks({
    required lk.LocalVideoTrack video,
    required lk.LocalAudioTrack? audioTrack,
    required int gen,
    String? sourceName,
  }) async {
    var activeAudioTrack = audioTrack;
    // publish 前に OS 側でキャプチャが終了したか。
    var videoEnded = false;
    // publish 待ちの間に停止要求・退出・OS 側終了があったら公開せず破棄する。
    bool shouldAbort() =>
        gen != _generation || _screenShareStopRequested || videoEnded;

    Future<void> discardTracks() async {
      await _disposeLocalTrack(video);
      await _disposeLocalTrack(activeAudioTrack);
    }

    final room = _lkRoom;
    // OS 側の終了を publish 前から拾えるように、トラック生成直後にハンドラを設定する。
    // publish 前は `_screenShareTrack` がまだ null なので、自動停止ではなくこの開始処理の
    // 中断（videoEnded）として扱う。
    _installScreenShareEndedHandler(
      video,
      gen,
      onEndedWhileStarting: () => videoEnded = true,
    );
    if (room == null || shouldAbort()) {
      await discardTracks();
      return;
    }
    final local = room.localParticipant;
    if (local == null) {
      await discardTracks();
      if (shouldAbort()) return;
      throw const VoiceScreenShareException(
        VoiceScreenShareErrorCode.unavailable,
      );
    }
    lk.LocalTrackPublication<lk.LocalVideoTrack> publication;
    try {
      publication = await local.publishVideoTrack(
        video,
        publishOptions: buildScreenSharePublishOptions(_broadcastSettings),
      );
    } on Object catch (e) {
      await discardTracks();
      // 停止要求・退出・OS 側終了による中断ならエラー通知しない。
      if (shouldAbort()) return;
      throw VoiceScreenShareException(
        VoiceScreenShareErrorCode.publishFailed,
        e,
      );
    }
    // publish 待ちの間にも停止要求・退出・OS 側終了が来る可能性がある。
    if (shouldAbort()) {
      try {
        await local.removePublishedTrack(publication.sid);
      } on Object {
        // 既に外れている。
      }
      await discardTracks();
      return;
    }
    // 映像が公開できたときだけシステム音声を続けて公開する。音声だけ失敗しても
    // 映像の共有は続け、共有 MediaStream を壊さないよう音声トラック本体だけを止める。
    //
    // `publishAudioTrack` は `track.isActive == false` のまま失敗すると内部で
    // `track.stop()`（= `mediaStream.dispose()`）を呼んで映像のストリームまで壊すため、
    // 先に `audio.start()` でアクティブ化してから publish する。
    lk.LocalTrackPublication<lk.LocalAudioTrack>? audioPublication;
    final audio = activeAudioTrack;
    if (audio != null) {
      try {
        await audio.start();
        audioPublication = await local.publishAudioTrack(
          audio,
          publishOptions: const lk.AudioPublishOptions(red: false),
        );
      } on Object catch (e) {
        log('voice').warning('画面共有の音声トラックの publish に失敗しました', e);
        await _stopTrackKeepingSharedStream(audio, keepVideo: video);
        activeAudioTrack = null;
      }
    }
    if (shouldAbort()) {
      try {
        await local.removePublishedTrack(publication.sid);
      } on Object {
        // 既に外れている。
      }
      if (audioPublication != null) {
        try {
          await local.removePublishedTrack(audioPublication.sid);
        } on Object {
          // 既に外れている。
        }
      }
      await discardTracks();
      return;
    }
    // publish 待ちに OS 側で終了した場合（videoEnded）や停止要求・退出があった場合は、
    // 直前の shouldAbort() で unpublish・破棄してここへ到達しない。ここから先は
    // 共有状態を確定させるだけでよい。
    _screenShareTrack = video;
    _screenSharePublication = publication;
    _screenShareAudioTrack = activeAudioTrack;
    _screenShareAudioPublication = audioPublication;
    _screenShareSourceName = sourceName;
    final localId = _localScreenShareStreamId;
    if (localId != null) _watchedStreamIds.add(localId);
    // E2EE ルームでは自分の鍵インデックスを画面共有の送信側にも適用する。
    if (_state.e2ee) await _applyOwnKeyIndex();
    _rebuildParticipants();
  }

  Future<void> _stopScreenShare() async {
    final gen = _generation;
    // 先にフィールドを空にし、停止待ちの間に再開始・参照されないようにする。
    final track = _screenShareTrack;
    final audioTrack = _screenShareAudioTrack;
    final publication = track == null
        ? _screenSharePublication
        : _resolveScreenSharePublication(track);
    final audioPublication = audioTrack == null
        ? _screenShareAudioPublication
        : _resolveScreenShareAudioPub(audioTrack);
    _screenShareTrack = null;
    _screenSharePublication = null;
    _screenShareAudioTrack = null;
    _screenShareAudioPublication = null;
    _screenShareSourceName = null;
    final local = _lkRoom?.localParticipant;
    if (local != null) {
      if (publication != null) {
        try {
          await local.removePublishedTrack(publication.sid);
        } on Object {
          // 退出処理と競合した場合など。
        }
      }
      if (audioPublication != null) {
        try {
          await local.removePublishedTrack(audioPublication.sid);
        } on Object {
          // 退出処理と競合した場合など。
        }
      }
    }
    await _disposeLocalTrack(track);
    await _disposeLocalTrack(audioTrack);
    // 退出→再参加→新しい共有の開始と競合した場合、古い停止処理で新しい共有の
    // 視聴・選択状態を消さない（トラックの解放は上で済ませてある）。
    if (gen != _generation) return;
    final localId = _localScreenShareStreamId;
    if (localId != null) {
      _watchedStreamIds.remove(localId);
      if (_focusedStreamId == localId) _focusedStreamId = null;
    }
    _screenShareStopRequested = false;
    _rebuildParticipants();
  }

  /// [track] に対応する現在のローカル映像 publication を解決する。
  ///
  /// full reconnect では LiveKit の `rePublishAllTracks()` が publication を
  /// 作り直して sid が変わるため、フィールドに保持した古い sid ではなく、
  /// LiveKit 側が現在持っている publication を優先して unpublish する。
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _resolveScreenSharePublication(
    lk.LocalVideoTrack track,
  ) {
    final local = _lkRoom?.localParticipant;
    if (local != null) {
      for (final pub in local.videoTrackPublications) {
        if (identical(pub.track, track)) return pub;
      }
    }
    return _screenSharePublication;
  }

  /// [track] に対応する現在の画面共有音声の publication を解決する。
  lk.LocalTrackPublication<lk.LocalAudioTrack>? _resolveScreenShareAudioPub(
    lk.LocalAudioTrack track,
  ) {
    final local = _lkRoom?.localParticipant;
    if (local != null) {
      for (final pub in local.audioTrackPublications) {
        if (identical(pub.track, track)) return pub;
      }
    }
    return _screenShareAudioPublication;
  }

  /// OS 側でキャプチャが終了した（ウィンドウ閉鎖・Wayland ポータルの終了など）ことを検知する。
  ///
  /// [track] が共有中のトラックなら [stopScreenShare] を呼ぶ。共有中でない
  /// （publish 前・停止済みの）ときは [onEndedWhileStarting] を呼ぶだけで、
  /// 開始処理側が中断判定（中止すべきか）に使えるようにする。停止済みなら
  /// どちらも実質何もしないので、自分自身の停止で発火してもループしない。
  void _installScreenShareEndedHandler(
    lk.LocalVideoTrack track,
    int gen, {
    void Function()? onEndedWhileStarting,
  }) {
    try {
      final mediaTrack = track.mediaStreamTrack;
      // LiveKit は同じ `onEnded` で `TrackEndedEvent` を流しているため、上書きせず包む。
      final previous = mediaTrack.onEnded;
      mediaTrack.onEnded = () {
        try {
          previous?.call();
        } on Object catch (e) {
          log('voice').fine('画面共有の終了通知の転送に失敗しました', e);
        }
        if (gen != _generation) return;
        if (identical(_screenShareTrack, track)) {
          log('voice').info('画面共有が OS 側で終了しました');
          unawaited(
            stopScreenShare().catchError((Object e, StackTrace s) {
              log('voice').warning('画面共有の自動停止に失敗しました', e, s);
            }),
          );
          return;
        }
        // publish 前（または停止済み）は、開始処理に中断だけを伝える。
        onEndedWhileStarting?.call();
      };
    } on Object catch (e) {
      log('voice').fine('画面共有の終了検知を設定できませんでした', e);
    }
  }

  /// 画面共有の取得失敗を [VoiceScreenShareErrorCode] へ分類する。
  ///
  /// flutter_webrtc は `getUserMedia` の失敗を `PlatformException` ではなく
  /// `"Unable to getUserMedia: DOMException, NotAllowedError"` のような **String** で
  /// throw することがあるため、文字列表現も併せて判定する（カメラと同じ扱い）。
  /// ユーザーがピッカーを取り消した場合の [VoiceScreenShareErrorCode.cancelled] は
  /// キャプチャ開始前に分かるので、UI 側（ピッカー）が付ける。
  @visibleForTesting
  static VoiceScreenShareErrorCode classifyScreenShareCaptureError(
    Object error,
  ) {
    final message = error is PlatformException
        ? '${error.message ?? ''} ${error.details ?? ''}'
        : '$error';
    if (message.contains('NotAllowedError')) {
      return VoiceScreenShareErrorCode.permissionDenied;
    }
    // ネイティブのキャプチャ失敗は、存在しないソース ID を渡したときに
    // `Incorrect video->deviceId` のような文言で返ってくる。
    if (message.contains('NotFound') ||
        message.contains('source not found') ||
        message.contains('Incorrect video->deviceId')) {
      return VoiceScreenShareErrorCode.sourceNotFound;
    }
    return VoiceScreenShareErrorCode.unavailable;
  }

  /// 配信中の画面共有へビットレート・フレームレートを即時反映する。
  ///
  /// simulcast を使わない設定なのでエンコーディングは 1 つ。ネゴシエーション前などで
  /// `encodings` が空の場合は何もしない（その場合は次回開始時の publishOptions が効く）。
  Future<void> _applyScreenShareEncoding(BroadcastSettings settings) async {
    final sender = _screenShareTrack?.sender;
    if (sender == null) return;
    try {
      final params = sender.parameters;
      final encodings = params.encodings;
      if (encodings == null || encodings.isEmpty) {
        // ネゴシエーション前など、まだエンコーディングが無い場合は何もできない。
        // 次回の共有開始時に publishOptions として反映される。
        log('voice').fine('画面共有のエンコーディングがまだ無いため、設定の即時反映をスキップします');
        return;
      }
      final maxBitrate =
          clampScreenShareBitrateKbps(settings.screenShareBitrateKbps) * 1000;
      final maxFramerate = clampScreenShareFps(settings.screenShareFps);
      final previous = [
        for (final e in encodings) (e.maxBitrate, e.maxFramerate),
      ];
      void rollback() {
        for (var i = 0; i < encodings.length; i++) {
          encodings[i].maxBitrate = previous[i].$1;
          encodings[i].maxFramerate = previous[i].$2;
        }
      }

      var changed = false;
      for (final encoding in encodings) {
        if (encoding.maxBitrate != maxBitrate) {
          encoding.maxBitrate = maxBitrate;
          changed = true;
        }
        if (encoding.maxFramerate != maxFramerate) {
          encoding.maxFramerate = maxFramerate;
          changed = true;
        }
      }
      if (!changed) return;
      try {
        final result = await sender.setParameters(params);
        if (!result) {
          rollback();
          log('voice').warning('画面共有のビットレート・フレームレートの反映が拒否されました');
        }
      } on Object catch (e) {
        rollback();
        log('voice').warning('画面共有のビットレート・フレームレートの反映に失敗しました', e);
      }
    } on Object catch (e) {
      log('voice').warning('画面共有のビットレート・フレームレートの反映に失敗しました', e);
    }
  }

  // ===================================================================
  // 設定
  // ===================================================================

  MvAudioCaptureOptions _captureOptions() =>
      buildAudioCaptureOptions(_settings);

  bool _updatingSettings = false;
  AudioSettings? _pendingSettings;

  /// 設定を反映する（保存は呼び出し側で AudioSettingsStore を使う）。
  ///
  /// 連続呼び出し（スライダーのドラッグ等）による `restartTrack` やメーター再起動の
  /// 並行競合を防ぐため、実行中は最新の設定を保留して直列に適用する。
  Future<void> updateSettings(AudioSettings next) async {
    _pendingSettings = next;
    if (_updatingSettings) return;
    _updatingSettings = true;
    try {
      while (_pendingSettings != null) {
        final target = _pendingSettings!;
        _pendingSettings = null;
        await _applySettings(target);
      }
    } finally {
      _updatingSettings = false;
    }
  }

  Future<void> _applySettings(AudioSettings next) async {
    final prev = _settings;
    final prevOpts = buildAudioCaptureOptions(prev);
    final nextOpts = buildAudioCaptureOptions(next);
    _settings = next;
    _gate.thresholdDb = next.vadThresholdDb;
    final gainChanged = prev.inputGainDb != next.inputGainDb;
    final capturerModeSwitched =
        rnnoiseDisablesAec &&
        (prevOpts.usesCustomCapturer != nextOpts.usesCustomCapturer);
    final captureChanged =
        prev.inputDeviceId != next.inputDeviceId ||
        prev.noiseSuppressionMode != next.noiseSuppressionMode ||
        prev.echoCancellation != next.echoCancellation ||
        prev.autoGainControl != next.autoGainControl ||
        capturerModeSwitched;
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
          await track.restartTrack(nextOpts);
          if (identical(_micTrack, track)) {
            // 新トラックは enabled=true で開始されるため、ゲート状態を即時反映して音漏れを防ぐ。
            track.mediaStreamTrack.enabled =
                !(_selfMuted || _deafened) && _gateOpen();
            if (_state.e2ee) await _applyOwnKeyIndex();
          }
        } on Object catch (e) {
          // 失敗したら次のミュート解除で新しい設定が使われる。
          log('voice').warning('マイクトラックの再起動に失敗しました', e);
        }
      } else if (track != null) {
        track.currentOptions = nextOpts;
      }
      await _restartMeter();
    } else if (gainChanged &&
        (nextOpts.usesCustomCapturer ||
            (rnnoiseSupported && !rnnoiseDisablesAec))) {
      // ミュート解除時の restartTrack で旧ゲインへ巻き戻らないよう currentOptions も同期する。
      _micTrack?.currentOptions = nextOpts;
      // カスタムキャプチャまたは Android の Capture Post-Processing 稼働中なら
      // トラック再起動なしでリアルタイムにゲインを反映。
      await rtc.Helper.setMicInputGain(nextOpts.inputGainDb);
    }
    if (prev.outputDeviceId != next.outputDeviceId) {
      final outId = next.outputDeviceId;
      final dev = outId == null ? null : await _findDevice(outId, input: false);
      if (dev != null) {
        final rooms = _allLkRooms.toList();
        if (rooms.isNotEmpty) {
          for (final r in rooms) {
            await r.setAudioOutputDevice(dev);
          }
        } else {
          await lk.Hardware.instance.selectAudioOutput(dev);
        }
      }
    }
    if (prev.inputMode != next.inputMode) {
      _gate.reset();
      _emit(_state.copyWith(inputMode: next.inputMode));
    }
    if (prev.defaultRemoteNoiseSuppression !=
        next.defaultRemoteNoiseSuppression) {
      await _applyNoiseSuppressionToAllRooms();
      _rebuildParticipants();
    }
    await _applyTransmit();
    await _updateMeter();
  }

  bool _updatingBroadcastSettings = false;
  BroadcastSettings? _pendingBroadcastSettings;

  /// 配信設定を反映する（保存は呼び出し側で BroadcastSettingsStore を使う）。
  ///
  /// 連続呼び出しを直列化し、実行中は最新の設定を保留する。
  Future<void> updateBroadcastSettings(BroadcastSettings next) async {
    _pendingBroadcastSettings = next;
    if (_updatingBroadcastSettings) return;
    _updatingBroadcastSettings = true;
    try {
      while (_pendingBroadcastSettings != null) {
        final target = _pendingBroadcastSettings!;
        _pendingBroadcastSettings = null;
        await _applyBroadcastSettings(target);
      }
    } finally {
      _updatingBroadcastSettings = false;
    }
  }

  Future<void> _applyBroadcastSettings(BroadcastSettings next) async {
    final prev = _broadcastSettings;
    _broadcastSettings = next;
    // 配信中・開始処理中のカメラが無効化されたら、勝手に別の向きへ切り替えず停止する。
    final activeCameraFacing = _cameraTrack != null
        ? _cameraFacing
        : _cameraStartingFacing;
    if (activeCameraFacing != null &&
        !next.isCameraFacingEnabled(activeCameraFacing)) {
      // 配信設定の反映（および呼び出し元）をカメラ停止待ちで遅らせない。
      // 停止要求は同期的に立ち、実際の解放はカメラ操作の直列キューで進む。
      unawaited(
        setCameraEnabled(false).catchError((Object e, StackTrace s) {
          log('voice').warning('カメラの自動停止に失敗しました', e, s);
        }),
      );
    }
    // 画面共有中にフレームレート・ビットレートが変わったら、次回の開始を待たずに
    // 送信エンコーディングへ即時反映する。ただしネイティブのキャプチャ FPS は
    // 開始時に固定されるため、フレームレートは開始時の値以下への引き下げのみ効く。
    // 解像度・システム音声の有無・カーソル表示・FPS の引き上げは次回開始時に反映される。
    if (_screenShareTrack != null &&
        (prev.screenShareFps != next.screenShareFps ||
            prev.screenShareBitrateKbps != next.screenShareBitrateKbps)) {
      await _applyScreenShareEncoding(next);
    }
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
    if (!audioBackendAvailable) return;
    _micTest = true;
    await _updateMeter();
  }

  Future<void> stopMicTest() async {
    _micTest = false;
    await _updateMeter();
  }

  bool get _meterNeeded {
    if (_micTest) return true;
    final inCall = _micTrack != null;
    return inCall && !_selfMuted && !_deafened;
  }

  Future<void> _updateMeter() async {
    if (_meterNeeded) {
      if (_meter == null) await _startMeter();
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
    final meter = _MicLevelMeter(buildMeterCaptureOptions(_settings), _onLevel);
    _meter = meter;
    _meterWatchdog?.cancel();
    _meterStalled = false;
    await _setKeepRecording(true);
    if (!identical(_meter, meter)) return;
    try {
      await meter.start();
    } on Object {
      if (identical(_meter, meter)) _meter = null;
      _setMeterUnavailable(true);
      return;
    }
    if (!identical(_meter, meter)) {
      await meter.stop();
      return;
    }
    // フレームが一定時間届かなければ、この環境ではメーターが使えないとみなす。
    // 届いたあとで途絶えた場合も同じ（ゲートが閉じたまま開かなくなるのを防ぐ）。
    final startedMs = DateTime.now().millisecondsSinceEpoch;
    _meterWatchdog = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!identical(_meter, meter)) {
        timer.cancel();
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!meter.receivedFrame) {
        if (now - startedMs >= kMeterStallTimeoutMs) _setMeterUnavailable(true);
        return;
      }
      if (!_meterStalled &&
          meterStalled(lastFrameMs: meter.lastFrameMs, nowMs: now)) {
        _meterStalled = true;
        log('voice').warning('入力レベルが途絶えたため、入力感度の判定をやめて常に送信します');
        _setMeterUnavailable(true);
      }
    });
  }

  /// Android: メーターを動かしている間は録音を止めないよう WebRTC に頼む。
  Future<void> _setKeepRecording(bool keep) async {
    if (!Platform.isAndroid || _keepingRecording == keep) return;
    _keepingRecording = keep;
    await setAndroidKeepRecording(keep);
  }

  Future<void> _stopMeter() async {
    _meterWatchdog?.cancel();
    _meterWatchdog = null;
    final m = _meter;
    _meter = null;
    _lastLevelDb = kSilenceDb;
    _meterStalled = false;
    await m?.stop();
    // 新しいメーターがすぐ作られていれば、録音の要求はそのまま続ける。
    if (_meter == null) await _setKeepRecording(false);
  }

  void _setMeterUnavailable(bool v) {
    if (_meterUnavailable == v) return;
    _meterUnavailable = v;
    unawaited(_applyTransmit());
  }

  int _lastLevelEmitMs = 0;
  int _lastSpeakingRebuildMs = 0;

  void _onLevel(double db) {
    final wasAbove = _lastLevelDb >= _settings.vadThresholdDb;
    _lastLevelDb = db;
    final isAbove = db >= _settings.vadThresholdDb;
    if (_meterUnavailable && !_meterStalled) _setMeterUnavailable(false);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastLevelEmitMs >= 50 && !_level.isClosed) {
      _lastLevelEmitMs = now;
      _level.add(db);
    }
    if (_gate.feed(db, now)) {
      unawaited(_applyTransmit());
    } else if (_state.transmitting &&
        wasAbove != isAbove &&
        now - _lastSpeakingRebuildMs >= 80) {
      _lastSpeakingRebuildMs = now;
      _rebuildParticipants();
    }
  }

  Future<void> dispose() async {
    _generation++;
    await _sessionsSub?.cancel();
    await _roomMemberSub?.cancel();
    // teardown の待ち時間で終了タイムアウトに巻き込まれないよう、先に書き切る。
    await _flushStreamAudioSave();
    await _flushParticipantNoiseSuppressionSave();
    await _teardown(sendLeave: true);
    _micTest = false;
    await _stopMeter();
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

/// Multi-SFU で他参加者の音声を受信するためだけの追加 SFU 接続。
class _SubscriberSfu {
  _SubscriberSfu({required this.target});

  RtcSubscriberTarget target;
  String get key => target.key;
  lk.Room? room;
  lk.EventsListener<lk.RoomEvent>? listener;
  MatrixKeyProvider? keyProvider;
  Timer? retryTimer;
  int retryCount = 0;
  int attempt = 0;
  bool connecting = false;
  bool disposed = false;
}

/// 送信には使わないメーター専用のマイクトラック。
class _MicLevelMeter {
  _MicLevelMeter(this.options, this.onLevel);

  final lk.AudioCaptureOptions options;
  final void Function(double db) onLevel;
  lk.LocalAudioTrack? _track;
  lk.CancelListenFunc? _cancel;
  bool receivedFrame = false;

  /// 最後にフレームが届いた時刻（ms）。
  int? lastFrameMs;
  bool _stopped = false;

  Future<void> start() async {
    final track = await lk.LocalAudioTrack.create(options);
    if (_stopped) {
      await track.stop();
      return;
    }
    _track = track;
    await track.start();
    _cancel = track.addAudioRenderer(
      options: const lk.AudioRendererOptions(
        sampleRate: 16000,
        channels: 1,
        format: lk.AudioFormat.Int16,
      ),
      onFrame: (frame) {
        if (_stopped) return;
        receivedFrame = true;
        lastFrameMs = DateTime.now().millisecondsSinceEpoch;
        onLevel(
          frame.format == lk.AudioFormat.Float32
              ? float32RmsDb(frame.data)
              : pcm16RmsDb(frame.data),
        );
      },
    );
  }

  Future<void> stop() async {
    _stopped = true;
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
