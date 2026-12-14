// 配信設定（カメラの有効な向き・初期カメラ向き）のモデルと JSON 後方互換のテスト。

import 'package:flutter_test/flutter_test.dart';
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
}
