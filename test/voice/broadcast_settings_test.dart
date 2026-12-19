// 配信設定（カメラの有効な向き・初期カメラ向き・画面共有）のモデルと JSON
// 後方互換、画面共有のキャプチャ／配信オプション構築のテスト。

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:sardry/features/voice/broadcast_settings.dart';
import 'package:sardry/features/voice/voice_models.dart';

void main() {
  group('BroadcastSettings カメラ既定値', () {
    test('既定ではリア・フロントとも有効で初期はリア', () {
      const s = BroadcastSettings();
      expect(s.backCameraEnabled, isTrue);
      expect(s.frontCameraEnabled, isTrue);
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
      expect(s.anyCameraEnabled, isTrue);
      expect(s.canSwitchCamera, isTrue);
      expect(s.effectiveDefaultCameraFacing, VoiceCameraFacing.back);
    });
  });

  group('BroadcastSettings カメラ getter の全組み合わせ', () {
    void expectCase({
      required bool back,
      required bool front,
      required VoiceCameraFacing defaultFacing,
      required bool any,
      required bool canSwitch,
      required VoiceCameraFacing? effective,
    }) {
      final s = BroadcastSettings(
        backCameraEnabled: back,
        frontCameraEnabled: front,
        defaultCameraFacing: defaultFacing,
      );
      expect(s.anyCameraEnabled, any, reason: 'any $back/$front');
      expect(s.canSwitchCamera, canSwitch, reason: 'switch $back/$front');
      expect(
        s.effectiveDefaultCameraFacing,
        effective,
        reason: 'effective $back/$front/$defaultFacing',
      );
      expect(s.isCameraFacingEnabled(VoiceCameraFacing.back), back);
      expect(s.isCameraFacingEnabled(VoiceCameraFacing.front), front);
    }

    test('両方有効', () {
      expectCase(
        back: true,
        front: true,
        defaultFacing: VoiceCameraFacing.front,
        any: true,
        canSwitch: true,
        effective: VoiceCameraFacing.front,
      );
    });

    test('リアのみ有効（初期がフロントでも実効はリア）', () {
      expectCase(
        back: true,
        front: false,
        defaultFacing: VoiceCameraFacing.front,
        any: true,
        canSwitch: false,
        effective: VoiceCameraFacing.back,
      );
    });

    test('フロントのみ有効（初期がリアでも実効はフロント）', () {
      expectCase(
        back: false,
        front: true,
        defaultFacing: VoiceCameraFacing.back,
        any: true,
        canSwitch: false,
        effective: VoiceCameraFacing.front,
      );
    });

    test('両方無効', () {
      expectCase(
        back: false,
        front: false,
        defaultFacing: VoiceCameraFacing.back,
        any: false,
        canSwitch: false,
        effective: null,
      );
    });
  });

  group('BroadcastSettings.copyWith のフォールバック', () {
    test('初期がリアのときフロントだけ無効にしてもリアのまま', () {
      final s = const BroadcastSettings().copyWith(frontCameraEnabled: false);
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
    });

    test('初期がフロントのときフロントを無効にするとリアへ寄せる', () {
      final s = const BroadcastSettings()
          .copyWith(defaultCameraFacing: VoiceCameraFacing.front)
          .copyWith(frontCameraEnabled: false);
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
    });

    test('初期がリアのときリアを無効にするとフロントへ寄せる', () {
      final s = const BroadcastSettings().copyWith(backCameraEnabled: false);
      expect(s.defaultCameraFacing, VoiceCameraFacing.front);
    });

    test('両方無効にしても最後の向きは保持する（UI では選択なし表示）', () {
      final s = const BroadcastSettings()
          .copyWith(defaultCameraFacing: VoiceCameraFacing.front)
          .copyWith(backCameraEnabled: false, frontCameraEnabled: false);
      expect(s.defaultCameraFacing, VoiceCameraFacing.front);
      expect(s.effectiveDefaultCameraFacing, isNull);
    });

    test('無効な向きを明示指定しても有効な側へ寄せる', () {
      final s = const BroadcastSettings().copyWith(
        backCameraEnabled: true,
        frontCameraEnabled: false,
        defaultCameraFacing: VoiceCameraFacing.front,
      );
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
    });
  });

  group('BroadcastSettings JSON', () {
    test('toJson / fromJson を往復できる', () {
      const s = BroadcastSettings(
        backCameraEnabled: false,
        frontCameraEnabled: true,
        defaultCameraFacing: VoiceCameraFacing.front,
      );
      final json = s.toJson();
      expect(json['backCameraEnabled'], isFalse);
      expect(json['frontCameraEnabled'], isTrue);
      expect(json['defaultCameraFacing'], 'front');
      expect(BroadcastSettings.fromJson(json), s);
    });

    test('未知の enum 名は既定値になる', () {
      final s = BroadcastSettings.fromJson(const {
        'defaultCameraFacing': 'sideways',
      });
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
    });

    test('不正な型のカメラ設定は既定値になる', () {
      final s = BroadcastSettings.fromJson(const {
        'backCameraEnabled': 'yes',
        'frontCameraEnabled': 1,
      });
      expect(s.backCameraEnabled, isTrue);
      expect(s.frontCameraEnabled, isTrue);
    });

    test('fromJson でも無効側の初期向きを有効な側へ正規化する', () {
      final s = BroadcastSettings.fromJson(const {
        'backCameraEnabled': true,
        'frontCameraEnabled': false,
        'defaultCameraFacing': 'front',
      });
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
    });
  });

  group('BroadcastSettings 画面共有の既定値', () {
    test('既定は 1080p / 30fps / 3000kbps / 音声なし / カーソルあり', () {
      const s = BroadcastSettings();
      expect(s.screenShareResolution, ScreenShareResolution.p1080);
      expect(s.screenShareFps, 30);
      expect(s.screenShareBitrateKbps, 3000);
      expect(s.screenShareAudioEnabled, isFalse);
      expect(s.screenShareShowCursor, isTrue);
    });

    test('範囲定数とクランプ関数の範囲が一致する', () {
      expect(kMinScreenShareFps, 5);
      expect(kMaxScreenShareFps, 60);
      expect(kMinScreenShareBitrateKbps, 500);
      expect(kMaxScreenShareBitrateKbps, 15000);
      expect(clampScreenShareFps(0), kMinScreenShareFps);
      expect(clampScreenShareFps(1000), kMaxScreenShareFps);
      expect(clampScreenShareBitrateKbps(0), kMinScreenShareBitrateKbps);
      expect(clampScreenShareBitrateKbps(999999), kMaxScreenShareBitrateKbps);
    });
  });

  group('BroadcastSettings 画面共有の JSON', () {
    test('toJson / fromJson を往復できる', () {
      const s = BroadcastSettings(
        screenShareResolution: ScreenShareResolution.p720,
        screenShareFps: 24,
        screenShareBitrateKbps: 4500,
        screenShareAudioEnabled: true,
        screenShareShowCursor: false,
      );
      final json = s.toJson();
      expect(json['screenShareResolution'], 'p720');
      expect(json['screenShareFps'], 24);
      expect(json['screenShareBitrateKbps'], 4500);
      expect(json['screenShareAudioEnabled'], isTrue);
      expect(json['screenShareShowCursor'], isFalse);
      expect(BroadcastSettings.fromJson(json), s);
    });

    test('画面共有キーの無い旧 JSON は既定値で補完する', () {
      final s = BroadcastSettings.fromJson(const {
        'backCameraEnabled': false,
        'frontCameraEnabled': true,
        'defaultCameraFacing': 'front',
      });
      expect(s.backCameraEnabled, isFalse);
      expect(s.screenShareResolution, ScreenShareResolution.p1080);
      expect(s.screenShareFps, 30);
      expect(s.screenShareBitrateKbps, 3000);
      expect(s.screenShareAudioEnabled, isFalse);
      expect(s.screenShareShowCursor, isTrue);
    });

    test('未知の解像度名・型不正は既定値になる', () {
      final unknown = BroadcastSettings.fromJson(const {
        'screenShareResolution': 'p2160',
      });
      expect(unknown.screenShareResolution, ScreenShareResolution.p1080);

      final wrongTypes = BroadcastSettings.fromJson(const {
        'screenShareFps': '60',
        'screenShareBitrateKbps': 3000.0,
        'screenShareAudioEnabled': 'yes',
        'screenShareShowCursor': 1,
      });
      expect(wrongTypes.screenShareFps, 30);
      expect(wrongTypes.screenShareBitrateKbps, 3000);
      expect(wrongTypes.screenShareAudioEnabled, isFalse);
      expect(wrongTypes.screenShareShowCursor, isTrue);
    });

    test('範囲外の fps・ビットレートはクランプする', () {
      final low = BroadcastSettings.fromJson(const {
        'screenShareFps': 1,
        'screenShareBitrateKbps': 100,
      });
      expect(low.screenShareFps, kMinScreenShareFps);
      expect(low.screenShareBitrateKbps, kMinScreenShareBitrateKbps);

      final high = BroadcastSettings.fromJson(const {
        'screenShareFps': 240,
        'screenShareBitrateKbps': 100000,
      });
      expect(high.screenShareFps, kMaxScreenShareFps);
      expect(high.screenShareBitrateKbps, kMaxScreenShareBitrateKbps);
    });

    test('copyWith で範囲外を指定してもクランプする', () {
      final low = const BroadcastSettings().copyWith(
        screenShareFps: -1,
        screenShareBitrateKbps: 0,
      );
      expect(low.screenShareFps, kMinScreenShareFps);
      expect(low.screenShareBitrateKbps, kMinScreenShareBitrateKbps);

      final high = const BroadcastSettings().copyWith(
        screenShareFps: 120,
        screenShareBitrateKbps: 50000,
      );
      expect(high.screenShareFps, kMaxScreenShareFps);
      expect(high.screenShareBitrateKbps, kMaxScreenShareBitrateKbps);
    });
  });

  group('ScreenShareResolution の上限解像度', () {
    test('source は制限なしで null', () {
      expect(ScreenShareResolution.source.maxWidth, isNull);
      expect(ScreenShareResolution.source.maxHeight, isNull);
    });

    test('720p / 1080p / 1440p の幅・高さ', () {
      expect(ScreenShareResolution.p720.maxWidth, 1280);
      expect(ScreenShareResolution.p720.maxHeight, 720);
      expect(ScreenShareResolution.p1080.maxWidth, 1920);
      expect(ScreenShareResolution.p1080.maxHeight, 1080);
      expect(ScreenShareResolution.p1440.maxWidth, 2560);
      expect(ScreenShareResolution.p1440.maxHeight, 1440);
    });
  });

  group('buildScreenShareCaptureOptions', () {
    test('deviceId は exact 指定、カーソルは always になる', () {
      final options = buildScreenShareCaptureOptions(
        const BroadcastSettings(),
        sourceId: 'screen:1',
      );
      expect(options.sourceId, 'screen:1');
      expect(options.deviceId, 'screen:1');
      expect(options.showCursor, isTrue);

      final map = options.toMediaConstraintsMap();
      expect(map['deviceId'], {'exact': 'screen:1'});
      expect(map['cursor'], 'always');
    });

    test('カーソル無効なら never を渡す', () {
      final options = buildScreenShareCaptureOptions(
        const BroadcastSettings(screenShareShowCursor: false),
        sourceId: 'window:2',
      );
      expect(options.toMediaConstraintsMap()['cursor'], 'never');
    });

    test('mandatory に frameRate と解像度上限が入る', () {
      final options = buildScreenShareCaptureOptions(
        const BroadcastSettings(),
        sourceId: 'screen:1',
      );
      final mandatory =
          options.toMediaConstraintsMap()['mandatory'] as Map<String, dynamic>;
      expect(mandatory['frameRate'], 30.0);
      expect(mandatory['maxWidth'], 1920);
      expect(mandatory['maxHeight'], 1080);
    });

    test('元の解像度では解像度上限を付けない', () {
      final options = buildScreenShareCaptureOptions(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.source,
          screenShareFps: 24,
        ),
        sourceId: 'screen:1',
      );
      expect(options.maxWidth, isNull);
      expect(options.maxHeight, isNull);
      final mandatory =
          options.toMediaConstraintsMap()['mandatory'] as Map<String, dynamic>;
      expect(mandatory['frameRate'], 24.0);
      expect(mandatory.containsKey('maxWidth'), isFalse);
      expect(mandatory.containsKey('maxHeight'), isFalse);
    });

    test('システム音声とフレームレートの設定が反映される', () {
      final options = buildScreenShareCaptureOptions(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p720,
          screenShareFps: 60,
          screenShareAudioEnabled: true,
        ),
        sourceId: 'screen:1',
      );
      expect(options.captureScreenAudio, isTrue);
      expect(options.maxFrameRate, 60.0);
      expect(options.maxWidth, 1280);
      expect(options.maxHeight, 720);
    });

    test('範囲外の fps はクランプしてから渡す', () {
      final low = buildScreenShareCaptureOptions(
        const BroadcastSettings(screenShareFps: 1),
        sourceId: 'screen:1',
      );
      expect(low.maxFrameRate, kMinScreenShareFps.toDouble());

      final high = buildScreenShareCaptureOptions(
        const BroadcastSettings(screenShareFps: 120),
        sourceId: 'screen:1',
      );
      expect(high.maxFrameRate, kMaxScreenShareFps.toDouble());
    });

    test('copyWith(captureScreenAudio: true) が型と制約を保持する', () {
      final options = buildScreenShareCaptureOptions(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p1440,
          screenShareFps: 45,
          screenShareShowCursor: false,
        ),
        sourceId: 'screen:7',
      );
      final copied = options.copyWith(captureScreenAudio: true);

      expect(copied, isA<MvScreenShareCaptureOptions>());
      expect(copied.captureScreenAudio, isTrue);
      expect(copied.sourceId, 'screen:7');
      expect(copied.maxFrameRate, 45.0);
      expect(copied.maxWidth, 2560);
      expect(copied.maxHeight, 1440);
      expect(copied.showCursor, isFalse);
      expect(copied.toMediaConstraintsMap()['cursor'], 'never');
      final mandatory =
          copied.toMediaConstraintsMap()['mandatory'] as Map<String, dynamic>;
      expect(mandatory['maxWidth'], 2560);
      expect(mandatory['maxHeight'], 1440);
    });
  });

  group('buildScreenSharePublishOptions', () {
    test('simulcast なし・ビットレートと FPS・解像度優先を設定する', () {
      final options = buildScreenSharePublishOptions(
        const BroadcastSettings(
          screenShareFps: 24,
          screenShareBitrateKbps: 4500,
        ),
      );
      expect(options.simulcast, isFalse);
      expect(
        options.degradationPreference,
        lk.DegradationPreference.maintainResolution,
      );
      final encoding = options.screenShareEncoding;
      expect(encoding, isNotNull);
      expect(encoding!.maxBitrate, 4500000);
      expect(encoding.maxFramerate, 24);
    });

    test('範囲外の fps・ビットレートはクランプする', () {
      final low = buildScreenSharePublishOptions(
        const BroadcastSettings(screenShareFps: 0, screenShareBitrateKbps: 1),
      );
      expect(
        low.screenShareEncoding!.maxBitrate,
        kMinScreenShareBitrateKbps * 1000,
      );
      expect(low.screenShareEncoding!.maxFramerate, kMinScreenShareFps);

      final high = buildScreenSharePublishOptions(
        const BroadcastSettings(
          screenShareFps: 999,
          screenShareBitrateKbps: 999999,
        ),
      );
      expect(
        high.screenShareEncoding!.maxBitrate,
        kMaxScreenShareBitrateKbps * 1000,
      );
      expect(high.screenShareEncoding!.maxFramerate, kMaxScreenShareFps);
    });
  });

  group('classifyCameraNetwork', () {
    test('Wi-Fi や有線を含む場合は Wi-Fi 扱いになる', () {
      expect(
        classifyCameraNetwork([ConnectivityResult.wifi]),
        CameraNetworkType.wifi,
      );
      expect(
        classifyCameraNetwork([ConnectivityResult.ethernet]),
        CameraNetworkType.wifi,
      );
      expect(
        classifyCameraNetwork([
          ConnectivityResult.wifi,
          ConnectivityResult.vpn,
        ]),
        CameraNetworkType.wifi,
      );
      expect(
        classifyCameraNetwork([
          ConnectivityResult.wifi,
          ConnectivityResult.mobile,
        ]),
        CameraNetworkType.wifi,
      );
    });

    test('Wi-Fi を含まずモバイル回線を含む場合はモバイル扱いになる', () {
      expect(
        classifyCameraNetwork([ConnectivityResult.mobile]),
        CameraNetworkType.mobile,
      );
      expect(
        classifyCameraNetwork([
          ConnectivityResult.mobile,
          ConnectivityResult.vpn,
        ]),
        CameraNetworkType.mobile,
      );
    });

    test('空や none の場合は tryClassify が null、classify は Wi-Fi にフォールバックする', () {
      expect(tryClassifyCameraNetwork(const []), isNull);
      expect(tryClassifyCameraNetwork([ConnectivityResult.none]), isNull);
      expect(classifyCameraNetwork(const []), CameraNetworkType.wifi);
      expect(
        classifyCameraNetwork([ConnectivityResult.none]),
        CameraNetworkType.wifi,
      );
    });
  });

  group('BroadcastSettings カメラ画質設定', () {
    test('既定では Wi-Fi 720p/30fps/3000kbps、モバイル 720p/30fps/1200kbps', () {
      const s = BroadcastSettings();
      expect(s.cameraWifiQuality, kDefaultCameraWifiQuality);
      expect(s.cameraWifiQuality.resolution, CameraResolution.p720);
      expect(s.cameraWifiQuality.fps, 30);
      expect(s.cameraWifiQuality.bitrateKbps, 3000);

      expect(s.cameraMobileQuality, kDefaultCameraMobileQuality);
      expect(s.cameraMobileQuality.resolution, CameraResolution.p720);
      expect(s.cameraMobileQuality.fps, 30);
      expect(s.cameraMobileQuality.bitrateKbps, 1200);
    });

    test('withCameraQuality と copyWith が回線別にクランプして更新する', () {
      final s = const BroadcastSettings()
          .withCameraQuality(
            CameraNetworkType.wifi,
            const CameraQualityProfile(
              resolution: CameraResolution.p1080,
              fps: 99,
              bitrateKbps: 100,
            ),
          )
          .withCameraQuality(
            CameraNetworkType.mobile,
            const CameraQualityProfile(
              resolution: CameraResolution.p480,
              fps: 5,
              bitrateKbps: 20000,
            ),
          );

      expect(s.cameraWifiQuality.resolution, CameraResolution.p1080);
      expect(s.cameraWifiQuality.fps, kMaxCameraFps);
      expect(s.cameraWifiQuality.bitrateKbps, kMinCameraWifiBitrateKbps);

      expect(s.cameraMobileQuality.resolution, CameraResolution.p480);
      expect(s.cameraMobileQuality.fps, kMinCameraFps);
      expect(s.cameraMobileQuality.bitrateKbps, kMaxCameraBitrateKbps);
    });

    test('JSON 往復と旧 JSON・型不正時のフォールバック', () {
      final original = const BroadcastSettings()
          .withCameraQuality(
            CameraNetworkType.wifi,
            const CameraQualityProfile(
              resolution: CameraResolution.p1080,
              fps: 60,
              bitrateKbps: 5000,
            ),
          )
          .withCameraQuality(
            CameraNetworkType.mobile,
            const CameraQualityProfile(
              resolution: CameraResolution.p480,
              fps: 24,
              bitrateKbps: 800,
            ),
          );
      final restored = BroadcastSettings.fromJson(original.toJson());
      expect(restored, original);

      // 旧 JSON（カメラ画質キーなし）は既定値にフォールバックする。
      final legacy = BroadcastSettings.fromJson({
        'backCameraEnabled': true,
        'frontCameraEnabled': false,
      });
      expect(legacy.cameraWifiQuality, kDefaultCameraWifiQuality);
      expect(legacy.cameraMobileQuality, kDefaultCameraMobileQuality);

      // 型不正・範囲外は安全にフォールバック／クランプする。
      final broken = BroadcastSettings.fromJson({
        'cameraWifiQuality': 'invalid',
        'cameraMobileQuality': {
          'resolution': 'unknown',
          'fps': 1,
          'bitrateKbps': 50,
        },
      });
      expect(broken.cameraWifiQuality, kDefaultCameraWifiQuality);
      expect(broken.cameraMobileQuality.resolution, CameraResolution.p720);
      expect(broken.cameraMobileQuality.fps, kMinCameraFps);
      expect(
        broken.cameraMobileQuality.bitrateKbps,
        kMinCameraMobileBitrateKbps,
      );
    });
  });

  group('buildCameraCaptureOptions / buildCameraPublishOptions', () {
    test('回線種別に応じた解像度・FPS・ビットレートと simulcast:false を組み立てる', () {
      final settings = const BroadcastSettings()
          .withCameraQuality(
            CameraNetworkType.wifi,
            const CameraQualityProfile(
              resolution: CameraResolution.p1080,
              fps: 60,
              bitrateKbps: 6000,
            ),
          )
          .withCameraQuality(
            CameraNetworkType.mobile,
            const CameraQualityProfile(
              resolution: CameraResolution.p480,
              fps: 24,
              bitrateKbps: 900,
            ),
          );

      final wifiCapture = buildCameraCaptureOptions(
        settings,
        facing: VoiceCameraFacing.front,
        network: CameraNetworkType.wifi,
      );
      expect(wifiCapture.cameraPosition, lk.CameraPosition.front);
      expect(wifiCapture.maxFrameRate, isNull);
      expect(
        wifiCapture.params.dimensions,
        const lk.VideoDimensions(1920, 1080),
      );
      expect(wifiCapture.params.encoding?.maxFramerate, 60);
      expect(wifiCapture.params.encoding?.maxBitrate, 6000000);

      final wifiPublish = buildCameraPublishOptions(
        settings,
        network: CameraNetworkType.wifi,
      );
      expect(wifiPublish.simulcast, isFalse);
      expect(
        wifiPublish.degradationPreference,
        lk.DegradationPreference.balanced,
      );
      expect(wifiPublish.videoEncoding?.maxBitrate, 6000000);
      expect(wifiPublish.videoEncoding?.maxFramerate, 60);

      final mobileCapture = buildCameraCaptureOptions(
        settings,
        facing: VoiceCameraFacing.back,
        network: CameraNetworkType.mobile,
      );
      expect(mobileCapture.cameraPosition, lk.CameraPosition.back);
      expect(
        mobileCapture.params.dimensions,
        const lk.VideoDimensions(854, 480),
      );
      expect(mobileCapture.params.encoding?.maxFramerate, 24);

      final mobilePublish = buildCameraPublishOptions(
        settings,
        network: CameraNetworkType.mobile,
      );
      expect(mobilePublish.simulcast, isFalse);
      expect(mobilePublish.videoEncoding?.maxBitrate, 900000);
      expect(mobilePublish.videoEncoding?.maxFramerate, 24);
    });
  });
}
