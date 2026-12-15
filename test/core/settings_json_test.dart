// 保存済み設定 JSON の形や型が不正なときに既定値へフォールバックすることの単体テスト（Issue #33）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/chat/chat_settings.dart';
import 'package:matrix_voice/features/voice/audio_settings.dart';
import 'package:matrix_voice/features/voice/broadcast_settings.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:matrix_voice/platform/notification_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AudioSettingsStore.load', () {
    Future<AudioSettings> loadWith(String raw) {
      SharedPreferences.setMockInitialValues({'audio_settings.v1': raw});
      return AudioSettingsStore().load();
    }

    test('壊れた JSON / Map 以外の JSON は既定値になる', () async {
      expect(await loadWith('{broken'), const AudioSettings());
      expect(await loadWith('[]'), const AudioSettings());
      expect(await loadWith('"text"'), const AudioSettings());
      expect(await loadWith('42'), const AudioSettings());
      expect(await loadWith('null'), const AudioSettings());
    });

    test('型が不正なフィールドだけ既定値にし、他のフィールドは保持する', () async {
      final s = await loadWith('''{
        "inputDeviceId": 1,
        "outputDeviceId": "speaker-1",
        "inputMode": "pushToTalk",
        "vadThresholdDb": "x",
        "pttKey": ["keyV"],
        "noiseSuppressionMode": false,
        "noiseSuppression": false,
        "inputGainDb": "6",
        "echoCancellation": "yes",
        "autoGainControl": false,
        "joinMuteMode": 3
      }''');
      const d = AudioSettings();
      expect(s.inputDeviceId, isNull);
      expect(s.outputDeviceId, 'speaker-1');
      expect(s.inputMode, VoiceInputMode.pushToTalk);
      expect(s.vadThresholdDb, d.vadThresholdDb);
      expect(s.pttKey, d.pttKey);
      // noiseSuppressionMode が不正なら旧キー noiseSuppression を使う。
      expect(s.noiseSuppressionMode, NoiseSuppressionMode.off);
      expect(s.inputGainDb, d.inputGainDb);
      expect(s.echoCancellation, d.echoCancellation);
      expect(s.autoGainControl, isFalse);
      expect(s.joinMuteMode, d.joinMuteMode);
    });

    test('旧キー noiseSuppression の型も不正なら既定のノイズ抑制モードになる', () async {
      final s = await loadWith('{"noiseSuppression": "off"}');
      expect(
        s.noiseSuppressionMode,
        const AudioSettings().noiseSuppressionMode,
      );
    });
  });

  group('BroadcastSettingsStore.load', () {
    Future<BroadcastSettings> loadWith(String raw) {
      SharedPreferences.setMockInitialValues({'broadcast_settings.v1': raw});
      return BroadcastSettingsStore().load();
    }

    test('保存キー broadcast_settings.v1 で往復できる', () async {
      SharedPreferences.setMockInitialValues({});
      const s = BroadcastSettings(frontCameraEnabled: false);
      await BroadcastSettingsStore().save(s);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('broadcast_settings.v1'), isNotNull);
      expect(await BroadcastSettingsStore().load(), s);
    });

    test('壊れた JSON / Map 以外の JSON は既定値になる', () async {
      for (final raw in ['{broken', '[]', '"text"', '42', 'null']) {
        expect(await loadWith(raw), const BroadcastSettings(), reason: raw);
      }
    });

    test('未知の enum や型が不正なフィールドだけ既定値にし、他は保持する', () async {
      final s = await loadWith('''{
        "backCameraEnabled": "yes",
        "frontCameraEnabled": false,
        "defaultCameraFacing": "sideways"
      }''');
      expect(s.backCameraEnabled, isTrue);
      expect(s.frontCameraEnabled, isFalse);
      expect(s.defaultCameraFacing, VoiceCameraFacing.back);
    });
  });

  group('NotificationSettingsNotifier.build', () {
    Future<NotificationSettings> loadWith(String raw) async {
      SharedPreferences.setMockInitialValues({'notification_settings.v1': raw});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c.read(notificationSettingsProvider.future);
    }

    List<bool> flags(NotificationSettings s) => [
      s.enabled,
      s.mentionsAndDmsOnly,
      s.playSound,
      s.closeToTray,
    ];

    test('壊れた JSON / Map 以外の JSON は既定値になる', () async {
      for (final raw in ['{broken', '[]', '[1, 2]', '"text"', 'true', 'null']) {
        expect(flags(await loadWith(raw)), [
          true,
          true,
          true,
          true,
        ], reason: raw);
      }
    });

    test('bool 以外のフィールドだけ既定値にし、他のフィールドは保持する', () async {
      final s = await loadWith(
        '{"enabled": "yes", "mentionsAndDmsOnly": false, "playSound": 0, "closeToTray": false}',
      );
      expect(flags(s), [true, false, true, false]);
    });
  });

  group('ChatSettingsNotifier.build', () {
    test('Map 以外の JSON や型が不正な sendKeyMode は既定値になる', () async {
      for (final raw in [
        '[]',
        '"text"',
        'null',
        '{"sendKeyMode": 1}',
        '{"sendKeyMode": ["ctrlEnter"]}',
      ]) {
        SharedPreferences.setMockInitialValues({'chat_settings.v1': raw});
        final c = ProviderContainer();
        addTearDown(c.dispose);
        expect(
          (await c.read(chatSettingsProvider.future)).sendKeyMode,
          SendKeyMode.enter,
          reason: raw,
        );
      }
    });
  });
}
