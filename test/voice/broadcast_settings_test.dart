// 配信設定（カメラの有効な向き・初期カメラ向き・画面共有）のモデルと JSON
// 後方互換、画面共有のキャプチャ／配信オプション構築のテスト。

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix_voice/features/voice/broadcast_settings.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';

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
    test('既定は 1080p / 30fps / 3000kbps / 音声なし / カーソルあり / VP8', () {
      const s = BroadcastSettings();
      expect(s.screenShareResolution, ScreenShareResolution.p1080);
      expect(s.screenShareFps, 30);
      expect(s.screenShareBitrateKbps, 3000);
      expect(s.screenShareAudioEnabled, isFalse);
      expect(s.screenShareShowCursor, isTrue);
      expect(s.screenShareCustomWidth, 1920);
      expect(s.screenShareCustomHeight, 1080);
      expect(s.screenShareCodec, ScreenShareCodec.vp8);
    });

    test('範囲定数とクランプ関数の範囲が一致する', () {
      expect(kMinScreenShareFps, 5);
      expect(kMaxScreenShareFps, 60);
      expect(kMinScreenShareBitrateKbps, 500);
      expect(kMaxScreenShareBitrateKbps, 50000);
      expect(clampScreenShareFps(0), kMinScreenShareFps);
      expect(clampScreenShareFps(1000), kMaxScreenShareFps);
      expect(clampScreenShareBitrateKbps(0), kMinScreenShareBitrateKbps);
      expect(clampScreenShareBitrateKbps(999999), kMaxScreenShareBitrateKbps);
      expect(clampScreenShareCustomWidth(1), kMinScreenShareCustomWidth);
      expect(clampScreenShareCustomWidth(99999), kMaxScreenShareCustomWidth);
      expect(clampScreenShareCustomHeight(1), kMinScreenShareCustomHeight);
      expect(clampScreenShareCustomHeight(99999), kMaxScreenShareCustomHeight);
    });
  });

  group('BroadcastSettings 画面共有の JSON', () {
    test('toJson / fromJson を往復できる', () {
      const s = BroadcastSettings(
        screenShareResolution: ScreenShareResolution.custom,
        screenShareFps: 24,
        screenShareBitrateKbps: 45000,
        screenShareAudioEnabled: true,
        screenShareShowCursor: false,
        screenShareCustomWidth: 2560,
        screenShareCustomHeight: 1080,
        screenShareCodec: ScreenShareCodec.vp9,
      );
      final json = s.toJson();
      expect(json['screenShareResolution'], 'custom');
      expect(json['screenShareFps'], 24);
      expect(json['screenShareBitrateKbps'], 45000);
      expect(json['screenShareAudioEnabled'], isTrue);
      expect(json['screenShareShowCursor'], isFalse);
      expect(json['screenShareCustomWidth'], 2560);
      expect(json['screenShareCustomHeight'], 1080);
      expect(json['screenShareCodec'], 'vp9');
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
      expect(s.screenShareCustomWidth, 1920);
      expect(s.screenShareCustomHeight, 1080);
      expect(s.screenShareCodec, ScreenShareCodec.vp8);
    });

    test('未知の名前・型不正は既定値になる', () {
      final unknown = BroadcastSettings.fromJson(const {
        'screenShareResolution': 'p4320',
        'screenShareCodec': 'mpeg2',
      });
      expect(unknown.screenShareResolution, ScreenShareResolution.p1080);
      expect(unknown.screenShareCodec, ScreenShareCodec.vp8);
      // 扱わないコーデック（AV1・H.265）も既定の VP8 になる。
      for (final name in ['av1', 'h265']) {
        expect(
          BroadcastSettings.fromJson({'screenShareCodec': name})
              .screenShareCodec,
          ScreenShareCodec.vp8,
        );
      }

      final wrongTypes = BroadcastSettings.fromJson(const {
        'screenShareFps': '60',
        'screenShareBitrateKbps': 3000.0,
        'screenShareAudioEnabled': 'yes',
        'screenShareShowCursor': 1,
        'screenShareCustomWidth': '1280',
        'screenShareCustomHeight': 720.0,
      });
      expect(wrongTypes.screenShareFps, 30);
      expect(wrongTypes.screenShareBitrateKbps, 3000);
      expect(wrongTypes.screenShareAudioEnabled, isFalse);
      expect(wrongTypes.screenShareShowCursor, isTrue);
      expect(wrongTypes.screenShareCustomWidth, 1920);
      expect(wrongTypes.screenShareCustomHeight, 1080);
    });

    test('範囲外の fps・ビットレート・カスタム解像度はクランプする', () {
      final low = BroadcastSettings.fromJson(const {
        'screenShareFps': 1,
        'screenShareBitrateKbps': 100,
        'screenShareCustomWidth': 10,
        'screenShareCustomHeight': 10,
      });
      expect(low.screenShareFps, kMinScreenShareFps);
      expect(low.screenShareBitrateKbps, kMinScreenShareBitrateKbps);
      expect(low.screenShareCustomWidth, kMinScreenShareCustomWidth);
      expect(low.screenShareCustomHeight, kMinScreenShareCustomHeight);

      final high = BroadcastSettings.fromJson(const {
        'screenShareFps': 240,
        'screenShareBitrateKbps': 100000,
        'screenShareCustomWidth': 100000,
        'screenShareCustomHeight': 100000,
      });
      expect(high.screenShareFps, kMaxScreenShareFps);
      expect(high.screenShareBitrateKbps, kMaxScreenShareBitrateKbps);
      expect(high.screenShareCustomWidth, kMaxScreenShareCustomWidth);
      expect(high.screenShareCustomHeight, kMaxScreenShareCustomHeight);
    });

    test('copyWith で範囲外を指定してもクランプする', () {
      final low = const BroadcastSettings().copyWith(
        screenShareFps: -1,
        screenShareBitrateKbps: 0,
        screenShareCustomWidth: 0,
        screenShareCustomHeight: 0,
      );
      expect(low.screenShareFps, kMinScreenShareFps);
      expect(low.screenShareBitrateKbps, kMinScreenShareBitrateKbps);
      expect(low.screenShareCustomWidth, kMinScreenShareCustomWidth);
      expect(low.screenShareCustomHeight, kMinScreenShareCustomHeight);

      final high = const BroadcastSettings().copyWith(
        screenShareFps: 120,
        screenShareBitrateKbps: 60000,
      );
      expect(high.screenShareFps, kMaxScreenShareFps);
      expect(high.screenShareBitrateKbps, kMaxScreenShareBitrateKbps);
    });
  });

  group('ScreenShareResolution の上限解像度', () {
    test('source と custom は列挙値だけでは制限なしで null', () {
      expect(ScreenShareResolution.source.maxWidth, isNull);
      expect(ScreenShareResolution.source.maxHeight, isNull);
      expect(ScreenShareResolution.custom.maxWidth, isNull);
      expect(ScreenShareResolution.custom.maxHeight, isNull);
    });

    test('480p〜2160p の幅・高さ', () {
      expect(ScreenShareResolution.p480.maxWidth, 854);
      expect(ScreenShareResolution.p480.maxHeight, 480);
      expect(ScreenShareResolution.p720.maxWidth, 1280);
      expect(ScreenShareResolution.p720.maxHeight, 720);
      expect(ScreenShareResolution.p1080.maxWidth, 1920);
      expect(ScreenShareResolution.p1080.maxHeight, 1080);
      expect(ScreenShareResolution.p1440.maxWidth, 2560);
      expect(ScreenShareResolution.p1440.maxHeight, 1440);
      expect(ScreenShareResolution.p2160.maxWidth, 3840);
      expect(ScreenShareResolution.p2160.maxHeight, 2160);
    });

    test('screenShareMaxSize はカスタムなら設定値、元の解像度なら null', () {
      expect(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.custom,
          screenShareCustomWidth: 1600,
          screenShareCustomHeight: 900,
        ).screenShareMaxSize,
        (width: 1600, height: 900),
      );
      expect(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.source,
        ).screenShareMaxSize,
        (width: null, height: null),
      );
      expect(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p720,
        ).screenShareMaxSize,
        (width: 1280, height: 720),
      );
    });
  });

  group('screenShareScaleResolutionDownBy', () {
    test('枠に収まるよう縦横比を保って縮小し、拡大はしない', () {
      // 4K → 1080p は半分。
      expect(
        screenShareScaleResolutionDownBy(
          sourceWidth: 3840,
          sourceHeight: 2160,
          maxWidth: 1920,
          maxHeight: 1080,
        ),
        2.0,
      );
      // 枠より小さければ 1（拡大しない）。
      expect(
        screenShareScaleResolutionDownBy(
          sourceWidth: 1280,
          sourceHeight: 720,
          maxWidth: 1920,
          maxHeight: 1080,
        ),
        1.0,
      );
      // ウルトラワイド（3440x1440）を 1080p 枠へ: 幅で決まる。
      expect(
        screenShareScaleResolutionDownBy(
          sourceWidth: 3440,
          sourceHeight: 1440,
          maxWidth: 1920,
          maxHeight: 1080,
        ),
        closeTo(3440 / 1920, 1e-9),
      );
      // 縦長のウィンドウ（1000x2000）を 1080p 枠へ: 高さで決まる。
      expect(
        screenShareScaleResolutionDownBy(
          sourceWidth: 1000,
          sourceHeight: 2000,
          maxWidth: 1920,
          maxHeight: 1080,
        ),
        closeTo(2000 / 1080, 1e-9),
      );
    });

    test('制限なし・寸法不明なら 1', () {
      expect(
        screenShareScaleResolutionDownBy(
          sourceWidth: 3840,
          sourceHeight: 2160,
          maxWidth: null,
          maxHeight: null,
        ),
        1.0,
      );
      expect(
        screenShareScaleResolutionDownBy(
          sourceWidth: null,
          sourceHeight: null,
          maxWidth: 1280,
          maxHeight: 720,
        ),
        1.0,
      );
    });
  });

  test('ScreenShareCodec.fromMimeType', () {
    expect(ScreenShareCodec.fromMimeType('video/VP8'), ScreenShareCodec.vp8);
    expect(ScreenShareCodec.fromMimeType('video/H264'), ScreenShareCodec.h264);
    expect(ScreenShareCodec.fromMimeType('VP9'), ScreenShareCodec.vp9);
    expect(ScreenShareCodec.fromMimeType('video/AV1'), isNull);
    expect(ScreenShareCodec.fromMimeType('video/rtx'), isNull);
    expect(ScreenShareCodec.fromMimeType(null), isNull);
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

    test('キャプチャは元の解像度で行い、解像度上限は付けない（送信側で縮小する）', () {
      for (final resolution in ScreenShareResolution.values) {
        final options = buildScreenShareCaptureOptions(
          BroadcastSettings(screenShareResolution: resolution),
          sourceId: 'screen:1',
        );
        final mandatory =
            options.toMediaConstraintsMap()['mandatory']
                as Map<String, dynamic>;
        expect(mandatory['frameRate'], 30.0, reason: resolution.name);
        expect(mandatory.containsKey('maxWidth'), isFalse);
        expect(mandatory.containsKey('maxHeight'), isFalse);
      }
    });

    test('LiveKit に伝える寸法は送信解像度の枠（元の解像度なら 1080p）', () {
      VideoDims dims(BroadcastSettings s) {
        final d = buildScreenShareCaptureOptions(
          s,
          sourceId: 'screen:1',
        ).params.dimensions;
        return (d.width, d.height);
      }

      expect(
        dims(
          const BroadcastSettings(
            screenShareResolution: ScreenShareResolution.p720,
          ),
        ),
        (1280, 720),
      );
      expect(
        dims(
          const BroadcastSettings(
            screenShareResolution: ScreenShareResolution.custom,
            screenShareCustomWidth: 2000,
            screenShareCustomHeight: 1000,
          ),
        ),
        (2000, 1000),
      );
      expect(
        dims(
          const BroadcastSettings(
            screenShareResolution: ScreenShareResolution.source,
          ),
        ),
        (1920, 1080),
      );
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
      expect(copied.params.dimensions.width, 2560);
      expect(copied.showCursor, isFalse);
      expect(copied.toMediaConstraintsMap()['cursor'], 'never');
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

    test('選んだコーデックで配信し、どのコーデックでも backup codec は使わない', () {
      for (final codec in ScreenShareCodec.values) {
        final options = buildScreenSharePublishOptions(
          BroadcastSettings(screenShareCodec: codec),
        );
        expect(options.videoCodec, codec.name);
        expect(options.backupVideoCodec.enabled, isFalse, reason: codec.name);
      }
    });
  });
}

typedef VideoDims = (int, int);
