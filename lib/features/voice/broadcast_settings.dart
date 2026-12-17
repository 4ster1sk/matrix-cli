// 配信設定のモデルと永続化。
//
// カメラ配信の有効な向き・初期向きと、画面共有の解像度・フレームレート・
// ビットレート・コーデックなどを保持する。画面共有のキャプチャ／
// 配信オプションの構築や送信解像度の倍率計算もここに置き、UI から切り離した
// 純粋な Dart として保つ。

import 'dart:convert';
import 'dart:math' as math;

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:meta/meta.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging.dart';
import 'voice_models.dart';

/// 画面共有の解像度。
///
/// 送信解像度の上限（幅×高さの枠）を表す。元の映像はこの枠に収まるよう、縦横比を
/// 保ったまま縮小する（拡大はしない）。[source] は制限をかけず、[custom] は
/// [BroadcastSettings.screenShareCustomWidth] / [BroadcastSettings.screenShareCustomHeight]
/// を枠に使う。UI 向けのラベルは l10n 側で用意するため、ここには文言を持たない。
enum ScreenShareResolution {
  /// 元の解像度（制限なし）。
  source,

  /// 854x480。
  p480,

  /// 1280x720。
  p720,

  /// 1920x1080。
  p1080,

  /// 2560x1440。
  p1440,

  /// 3840x2160。
  p2160,

  /// 幅・高さを数値で指定する。
  custom;

  /// 送信解像度の上限（幅）。[source] は制限なし、[custom] は設定値を使うため null。
  int? get maxWidth => switch (this) {
    ScreenShareResolution.source || ScreenShareResolution.custom => null,
    ScreenShareResolution.p480 => 854,
    ScreenShareResolution.p720 => 1280,
    ScreenShareResolution.p1080 => 1920,
    ScreenShareResolution.p1440 => 2560,
    ScreenShareResolution.p2160 => 3840,
  };

  /// 送信解像度の上限（高さ）。[source] は制限なし、[custom] は設定値を使うため null。
  int? get maxHeight => switch (this) {
    ScreenShareResolution.source || ScreenShareResolution.custom => null,
    ScreenShareResolution.p480 => 480,
    ScreenShareResolution.p720 => 720,
    ScreenShareResolution.p1080 => 1080,
    ScreenShareResolution.p1440 => 1440,
    ScreenShareResolution.p2160 => 2160,
  };
}

/// 画面共有の映像コーデック。
///
/// [name] は LiveKit の `VideoPublishOptions.videoCodec` にそのまま渡せる。
/// 同梱の libwebrtc ではどれもソフトウェア（CPU）でエンコードする（VP8・VP9 は libvpx、
/// H.264 は OpenH264）。視聴側の全プラットフォームで再生できるものに限り、
/// ハードウェアデコーダーの普及していない AV1 と、エンコーダーが Windows にしか無い
/// H.265 は扱わない。
enum ScreenShareCodec {
  vp8,
  vp9,
  h264;

  /// 表示用のコーデック名（固有名詞なので翻訳しない）。
  String get label => switch (this) {
    ScreenShareCodec.vp8 => 'VP8',
    ScreenShareCodec.vp9 => 'VP9',
    ScreenShareCodec.h264 => 'H.264',
  };

  /// 送信統計の `mimeType`（`video/VP8` など）からコーデックを引く。不明なら null。
  static ScreenShareCodec? fromMimeType(String? mimeType) {
    if (mimeType == null) return null;
    final lower = mimeType.toLowerCase();
    final name = lower.startsWith('video/') ? lower.substring(6) : lower;
    for (final codec in ScreenShareCodec.values) {
      if (codec.name == name) return codec;
    }
    return null;
  }
}

/// 画面共有のカスタム解像度の幅の範囲。
const int kMinScreenShareCustomWidth = 320;
const int kMaxScreenShareCustomWidth = 7680;

/// 画面共有のカスタム解像度の高さの範囲。
const int kMinScreenShareCustomHeight = 180;
const int kMaxScreenShareCustomHeight = 4320;

/// 画面共有のカスタム解像度の既定値。
const int kDefaultScreenShareCustomWidth = 1920;
const int kDefaultScreenShareCustomHeight = 1080;

/// カスタム解像度の幅を許容範囲に丸める。
int clampScreenShareCustomWidth(int width) =>
    width.clamp(kMinScreenShareCustomWidth, kMaxScreenShareCustomWidth).toInt();

/// カスタム解像度の高さを許容範囲に丸める。
int clampScreenShareCustomHeight(int height) => height
    .clamp(kMinScreenShareCustomHeight, kMaxScreenShareCustomHeight)
    .toInt();

/// 画面共有のフレームレートの最小値。
const int kMinScreenShareFps = 5;

/// 画面共有のフレームレートの既定値。
const int kDefaultScreenShareFps = 30;

/// 画面共有のフレームレートの最大値。
const int kMaxScreenShareFps = 60;

/// 画面共有のビットレートの最小値（kbps）。
const int kMinScreenShareBitrateKbps = 500;

/// 画面共有のビットレートの既定値（kbps）。
const int kDefaultScreenShareBitrateKbps = 3000;

/// 画面共有のビットレートの最大値（kbps）。
const int kMaxScreenShareBitrateKbps = 50000;

/// 画面共有のフレームレートを許容範囲（5〜60 fps）に丸める。
int clampScreenShareFps(int fps) =>
    fps.clamp(kMinScreenShareFps, kMaxScreenShareFps).toInt();

/// 画面共有のビットレートを許容範囲（500〜50000 kbps）に丸める。
int clampScreenShareBitrateKbps(int kbps) =>
    kbps.clamp(kMinScreenShareBitrateKbps, kMaxScreenShareBitrateKbps).toInt();

@immutable
class BroadcastSettings {
  const BroadcastSettings({
    this.backCameraEnabled = true,
    this.frontCameraEnabled = true,
    this.defaultCameraFacing = VoiceCameraFacing.back,
    this.screenShareResolution = ScreenShareResolution.p1080,
    this.screenShareFps = kDefaultScreenShareFps,
    this.screenShareBitrateKbps = kDefaultScreenShareBitrateKbps,
    this.screenShareAudioEnabled = false,
    this.screenShareShowCursor = true,
    this.screenShareCustomWidth = kDefaultScreenShareCustomWidth,
    this.screenShareCustomHeight = kDefaultScreenShareCustomHeight,
    this.screenShareCodec = ScreenShareCodec.vp8,
  });

  /// リアカメラ（背面カメラ）での配信を許可するか。
  final bool backCameraEnabled;

  /// フロントカメラ（前面カメラ）での配信を許可するか。
  final bool frontCameraEnabled;

  /// カメラ配信開始時の初期カメラ向き。
  final VoiceCameraFacing defaultCameraFacing;

  /// 画面共有の送信解像度。
  final ScreenShareResolution screenShareResolution;

  /// 画面共有のフレームレート（5〜60 fps）。
  final int screenShareFps;

  /// 画面共有のビットレート（500〜50000 kbps）。
  final int screenShareBitrateKbps;

  /// 画面共有でシステム音声（ループバック）も送信するか。
  final bool screenShareAudioEnabled;

  /// 画面共有にマウスカーソルを含めるか。
  final bool screenShareShowCursor;

  /// [ScreenShareResolution.custom] のときの送信解像度の上限（幅）。
  final int screenShareCustomWidth;

  /// [ScreenShareResolution.custom] のときの送信解像度の上限（高さ）。
  final int screenShareCustomHeight;

  /// 画面共有の映像コーデック。
  final ScreenShareCodec screenShareCodec;

  /// 送信解像度の上限（幅×高さの枠）。元の解像度（制限なし）なら両方 null。
  ({int? width, int? height}) get screenShareMaxSize =>
      switch (screenShareResolution) {
        ScreenShareResolution.custom => (
          width: screenShareCustomWidth,
          height: screenShareCustomHeight,
        ),
        final r => (width: r.maxWidth, height: r.maxHeight),
      };

  /// [facing] のカメラが設定で有効になっているか。
  bool isCameraFacingEnabled(VoiceCameraFacing facing) => switch (facing) {
    VoiceCameraFacing.back => backCameraEnabled,
    VoiceCameraFacing.front => frontCameraEnabled,
  };

  /// 有効なカメラが 1 つでもあるか。
  bool get anyCameraEnabled => backCameraEnabled || frontCameraEnabled;

  /// 通話中にカメラを切り替えられるか（両方のカメラが有効か）。
  bool get canSwitchCamera => backCameraEnabled && frontCameraEnabled;

  /// 有効なカメラを考慮した実効の初期カメラ向き。両方無効なら null。
  VoiceCameraFacing? get effectiveDefaultCameraFacing {
    if (isCameraFacingEnabled(defaultCameraFacing)) return defaultCameraFacing;
    if (backCameraEnabled) return VoiceCameraFacing.back;
    if (frontCameraEnabled) return VoiceCameraFacing.front;
    return null;
  }

  BroadcastSettings copyWith({
    bool? backCameraEnabled,
    bool? frontCameraEnabled,
    VoiceCameraFacing? defaultCameraFacing,
    ScreenShareResolution? screenShareResolution,
    int? screenShareFps,
    int? screenShareBitrateKbps,
    bool? screenShareAudioEnabled,
    bool? screenShareShowCursor,
    int? screenShareCustomWidth,
    int? screenShareCustomHeight,
    ScreenShareCodec? screenShareCodec,
  }) {
    final back = backCameraEnabled ?? this.backCameraEnabled;
    final front = frontCameraEnabled ?? this.frontCameraEnabled;
    final facing = _normalizeCameraFacing(
      defaultCameraFacing ?? this.defaultCameraFacing,
      backEnabled: back,
      frontEnabled: front,
    );
    return BroadcastSettings(
      backCameraEnabled: back,
      frontCameraEnabled: front,
      defaultCameraFacing: facing,
      screenShareResolution:
          screenShareResolution ?? this.screenShareResolution,
      screenShareFps: clampScreenShareFps(
        screenShareFps ?? this.screenShareFps,
      ),
      screenShareBitrateKbps: clampScreenShareBitrateKbps(
        screenShareBitrateKbps ?? this.screenShareBitrateKbps,
      ),
      screenShareAudioEnabled:
          screenShareAudioEnabled ?? this.screenShareAudioEnabled,
      screenShareShowCursor:
          screenShareShowCursor ?? this.screenShareShowCursor,
      screenShareCustomWidth: clampScreenShareCustomWidth(
        screenShareCustomWidth ?? this.screenShareCustomWidth,
      ),
      screenShareCustomHeight: clampScreenShareCustomHeight(
        screenShareCustomHeight ?? this.screenShareCustomHeight,
      ),
      screenShareCodec: screenShareCodec ?? this.screenShareCodec,
    );
  }

  /// 無効な向きが初期カメラ向きに残らないよう、有効な側へ寄せる。
  ///
  /// 両方無効のときは選択状態を保持する（UI 側で「選択なし」として表示する）。
  static VoiceCameraFacing _normalizeCameraFacing(
    VoiceCameraFacing facing, {
    required bool backEnabled,
    required bool frontEnabled,
  }) {
    if (facing == VoiceCameraFacing.back && !backEnabled) {
      return frontEnabled ? VoiceCameraFacing.front : facing;
    }
    if (facing == VoiceCameraFacing.front && !frontEnabled) {
      return backEnabled ? VoiceCameraFacing.back : facing;
    }
    return facing;
  }

  Map<String, Object?> toJson() => {
    'backCameraEnabled': backCameraEnabled,
    'frontCameraEnabled': frontCameraEnabled,
    'defaultCameraFacing': defaultCameraFacing.name,
    'screenShareResolution': screenShareResolution.name,
    'screenShareFps': screenShareFps,
    'screenShareBitrateKbps': screenShareBitrateKbps,
    'screenShareAudioEnabled': screenShareAudioEnabled,
    'screenShareShowCursor': screenShareShowCursor,
    'screenShareCustomWidth': screenShareCustomWidth,
    'screenShareCustomHeight': screenShareCustomHeight,
    'screenShareCodec': screenShareCodec.name,
  };

  /// 保存済み JSON から復元する。型が合わないフィールドは例外にせず既定値を使う。
  factory BroadcastSettings.fromJson(Map<String, Object?> json) {
    const d = BroadcastSettings();
    T? field<T>(String key) {
      final v = json[key];
      if (v == null || v is T) return v as T?;
      log('voice').fine('配信設定の $key の型が不正なため既定値を使います: ${v.runtimeType}');
      return null;
    }

    final backCameraEnabled =
        field<bool>('backCameraEnabled') ?? d.backCameraEnabled;
    final frontCameraEnabled =
        field<bool>('frontCameraEnabled') ?? d.frontCameraEnabled;
    final defaultCameraFacing = _normalizeCameraFacing(
      VoiceCameraFacing.values.firstWhere(
        (f) => f.name == json['defaultCameraFacing'],
        orElse: () => d.defaultCameraFacing,
      ),
      backEnabled: backCameraEnabled,
      frontEnabled: frontCameraEnabled,
    );
    return BroadcastSettings(
      backCameraEnabled: backCameraEnabled,
      frontCameraEnabled: frontCameraEnabled,
      defaultCameraFacing: defaultCameraFacing,
      screenShareResolution: ScreenShareResolution.values.firstWhere(
        (r) => r.name == json['screenShareResolution'],
        orElse: () => d.screenShareResolution,
      ),
      // 旧 JSON（画面共有キーなし）や型不正は既定値を使い、範囲外はクランプする。
      screenShareFps: clampScreenShareFps(
        field<int>('screenShareFps') ?? d.screenShareFps,
      ),
      screenShareBitrateKbps: clampScreenShareBitrateKbps(
        field<int>('screenShareBitrateKbps') ?? d.screenShareBitrateKbps,
      ),
      screenShareAudioEnabled:
          field<bool>('screenShareAudioEnabled') ?? d.screenShareAudioEnabled,
      screenShareShowCursor:
          field<bool>('screenShareShowCursor') ?? d.screenShareShowCursor,
      screenShareCustomWidth: clampScreenShareCustomWidth(
        field<int>('screenShareCustomWidth') ?? d.screenShareCustomWidth,
      ),
      screenShareCustomHeight: clampScreenShareCustomHeight(
        field<int>('screenShareCustomHeight') ?? d.screenShareCustomHeight,
      ),
      screenShareCodec: ScreenShareCodec.values.firstWhere(
        (c) => c.name == json['screenShareCodec'],
        orElse: () => d.screenShareCodec,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BroadcastSettings &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// [lk.ScreenShareCaptureOptions] に画面共有独自の制約（カーソル）を足したもの。
///
/// 親クラスは `sourceId` を `deviceId` として保持し、`toMediaConstraintsMap()` で
/// desktop 向けの制約を組み立てる。ここでは flutter-webrtc のネイティブ実装が
/// 実際に解釈する `cursor` を追加する。
///
/// ネイティブは `mandatory.maxWidth` / `mandatory.maxHeight` でキャプチャ時に縮小
/// できるが、共有中に解像度を変えられるよう使わない（[buildScreenShareCaptureOptions]）。
class MvScreenShareCaptureOptions extends lk.ScreenShareCaptureOptions {
  const MvScreenShareCaptureOptions({
    super.sourceId,
    super.maxFrameRate,
    super.params = lk.VideoParametersPresets.screenShareH1080FPS30,
    super.captureScreenAudio,
    super.useiOSBroadcastExtension,
    super.preferCurrentTab,
    super.selfBrowserSurface,
    this.showCursor = true,
  });

  /// キャプチャにマウスカーソルを含めるか。
  final bool showCursor;

  /// キャプチャ元の ID。親クラスの [deviceId] と同じ。
  String? get sourceId => deviceId;

  @override
  Map<String, dynamic> toMediaConstraintsMap() {
    final map = super.toMediaConstraintsMap();

    // 親実装は desktop のときだけ deviceId を設定する。画面共有は desktop 専用なので
    // ここでも同じ形（exact 指定）で明示する。
    if (deviceId != null) {
      map['deviceId'] = {'exact': deviceId};
    }

    // カーソル表示は Helper.setScreenCaptureCursor だとプロセス全体に効いてしまうため、
    // キャプチャ単位の制約として渡す（ネイティブが "always" / "never" を解釈する）。
    map['cursor'] = showCursor ? 'always' : 'never';

    // 親の mandatory を残しつつ、フレームレートだけを整える。
    final mandatory = <String, dynamic>{};
    final parentMandatory = map['mandatory'];
    if (parentMandatory is Map) {
      mandatory.addAll(parentMandatory.cast<String, dynamic>());
    }
    // 親は maxFrameRate が null でも frameRate: null を入れるので一度落とし、
    // 非 null かつ 0 でないときだけ設定し直す。
    mandatory.remove('frameRate');
    final frameRate = maxFrameRate;
    if (frameRate != null && frameRate != 0) {
      mandatory['frameRate'] = frameRate;
    }
    if (mandatory.isEmpty) {
      map.remove('mandatory');
    } else {
      map['mandatory'] = mandatory;
    }
    return map;
  }

  /// `LocalVideoTrack.createScreenShareTracksWithAudio` は内部で
  /// `copyWith(captureScreenAudio: true)` する。親の copyWith は親クラスを返して
  /// カーソル設定を落としてしまうため、ここで上書きして保持する。
  @override
  MvScreenShareCaptureOptions copyWith({
    bool? useiOSBroadcastExtension,
    bool? captureScreenAudio,
    lk.VideoParameters? params,
    String? sourceId,
    double? maxFrameRate,
    bool? preferCurrentTab,
    String? selfBrowserSurface,
    bool? showCursor,
  }) => MvScreenShareCaptureOptions(
    sourceId: sourceId ?? deviceId,
    maxFrameRate: maxFrameRate ?? this.maxFrameRate,
    params: params ?? this.params,
    captureScreenAudio: captureScreenAudio ?? this.captureScreenAudio,
    useiOSBroadcastExtension:
        useiOSBroadcastExtension ?? this.useiOSBroadcastExtension,
    preferCurrentTab: preferCurrentTab ?? this.preferCurrentTab,
    selfBrowserSurface: selfBrowserSurface ?? this.selfBrowserSurface,
    showCursor: showCursor ?? this.showCursor,
  );
}

/// 送信解像度の枠に対応する LiveKit の [lk.VideoParameters] を返す。
///
/// デスクトップでは LiveKit がこの寸法を配信の解像度として扱う（サーバーへ伝える
/// レイヤー情報や backup codec のエンコーディング計算に使う）。実際の送信解像度は
/// [screenShareScaleResolutionDownBy] の倍率で決まり、ビットレートと
/// フレームレートは [buildScreenSharePublishOptions] の `screenShareEncoding` で決まる。
lk.VideoParameters _screenShareVideoParameters(BroadcastSettings settings) {
  final size = settings.screenShareMaxSize;
  // 元の解像度（制限なし）では実寸が分からないので 1080p として扱う。
  final width = size.width ?? 1920;
  final height = size.height ?? 1080;
  return lk.VideoParameters(
    dimensions: lk.VideoDimensions(width, height),
    encoding: _screenShareEncoding(settings),
  );
}

lk.VideoEncoding _screenShareEncoding(BroadcastSettings settings) =>
    lk.VideoEncoding(
      maxBitrate:
          clampScreenShareBitrateKbps(settings.screenShareBitrateKbps) * 1000,
      maxFramerate: clampScreenShareFps(settings.screenShareFps),
    );

/// [BroadcastSettings] から画面共有のキャプチャオプションを組み立てる。
///
/// キャプチャは常に元の解像度で行い、送信解像度は送信側の
/// `scaleResolutionDownBy`（[screenShareScaleResolutionDownBy]）で縮小する。
/// キャプチャ時に縮小すると共有中に解像度を上げられず、キャプチャし直すと
/// Wayland では OS の共有ダイアログがもう一度出てしまうため。
MvScreenShareCaptureOptions buildScreenShareCaptureOptions(
  BroadcastSettings settings, {
  required String sourceId,
}) => MvScreenShareCaptureOptions(
  sourceId: sourceId,
  maxFrameRate: clampScreenShareFps(settings.screenShareFps).toDouble(),
  params: _screenShareVideoParameters(settings),
  captureScreenAudio: settings.screenShareAudioEnabled,
  showCursor: settings.screenShareShowCursor,
);

/// [BroadcastSettings] から画面共有の配信オプションを組み立てる。
///
/// 画面共有は解像度を優先し、帯域が詰まっても解像度を落としすぎないよう
/// `maintainResolution` を指定する。シムキャストは使わない（1 本の高画質配信）。
///
/// LiveKit の backup codec は無効にする。VP8 以外では既定で有効になり、再生できない
/// 視聴者がいると VP8 も並行してエンコードする（エンコーダーが 2 つ動く）ため。
/// サーバーが受け付けないコーデックは livekit_client が自動で受け付けるものに切り替える。
lk.VideoPublishOptions buildScreenSharePublishOptions(
  BroadcastSettings settings,
) {
  final encoding = _screenShareEncoding(settings);
  return lk.VideoPublishOptions(
    simulcast: false,
    videoCodec: settings.screenShareCodec.name,
    backupVideoCodec: const lk.BackupVideoCodec(enabled: false),
    screenShareEncoding: encoding,
    degradationPreference: lk.DegradationPreference.maintainResolution,
  );
}

/// 元の映像（[sourceWidth]×[sourceHeight]）を送信解像度の枠
/// （[maxWidth]×[maxHeight]、null は制限なし）に収めるための縮小倍率を返す。
///
/// 縦横比は保ち、拡大はしない（戻り値は 1 以上）。寸法が分からないときは 1。
double screenShareScaleResolutionDownBy({
  required int? sourceWidth,
  required int? sourceHeight,
  required int? maxWidth,
  required int? maxHeight,
}) {
  var scale = 1.0;
  if (sourceWidth != null && sourceWidth > 0 && maxWidth != null) {
    scale = math.max(scale, sourceWidth / math.max(1, maxWidth));
  }
  if (sourceHeight != null && sourceHeight > 0 && maxHeight != null) {
    scale = math.max(scale, sourceHeight / math.max(1, maxHeight));
  }
  return scale;
}

/// [BroadcastSettings] を shared_preferences に保存する。
class BroadcastSettingsStore {
  static const _key = 'broadcast_settings.v1';

  Future<BroadcastSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const BroadcastSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        log('voice').warning('保存された配信設定が JSON オブジェクトではないため既定値を使います');
        return const BroadcastSettings();
      }
      return BroadcastSettings.fromJson(decoded.cast<String, Object?>());
    } on FormatException catch (e) {
      log('voice').warning('保存された配信設定の JSON が壊れているため既定値を使います', e);
      return const BroadcastSettings();
    }
  }

  Future<void> save(BroadcastSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }
}
