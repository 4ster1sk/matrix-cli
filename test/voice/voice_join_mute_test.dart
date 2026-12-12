// Issue #48: 通話参加時の初期ミュート設定（AudioSettings / VoiceController / VoiceSettingsPage）のテスト。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/features/voice/audio_settings.dart';
import 'package:matrix_voice/features/voice/ui/voice_settings_page.dart';
import 'package:matrix_voice/features/voice/voice_controller.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:matrix_voice/features/voice/voice_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockVoiceController extends Mock implements VoiceController {}

class _FakeAudioSettings extends Fake implements AudioSettings {}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(_FakeAudioSettings());
  });

  group('AudioSettings join mute defaults', () {
    test('既定値はマイク・スピーカーともにミュート有効（true）', () {
      const settings = AudioSettings();
      expect(settings.joinWithMicMuted, isTrue);
      expect(settings.joinWithSpeakerMuted, isTrue);
    });

    test('copyWith と toJson / fromJson のラウンドトリップが正しく動作する', () {
      const initial = AudioSettings();
      final modified = initial.copyWith(
        joinWithMicMuted: false,
        joinWithSpeakerMuted: false,
      );
      expect(modified.joinWithMicMuted, isFalse);
      expect(modified.joinWithSpeakerMuted, isFalse);

      final roundTripped = AudioSettings.fromJson(modified.toJson());
      expect(roundTripped, equals(modified));
      expect(roundTripped.joinWithMicMuted, isFalse);
      expect(roundTripped.joinWithSpeakerMuted, isFalse);

      final partial = modified.copyWith(joinWithMicMuted: true);
      expect(partial.joinWithMicMuted, isTrue);
      expect(partial.joinWithSpeakerMuted, isFalse);
    });

    test('旧バージョン JSON（キー欠落）や不正型からは既定値 true にフォールバックする', () {
      final restored = AudioSettings.fromJson(const {
        'inputMode': 'vad',
        'vadThresholdDb': -40,
      });
      expect(restored.joinWithMicMuted, isTrue);
      expect(restored.joinWithSpeakerMuted, isTrue);

      final invalidTypes = AudioSettings.fromJson(const {
        'joinWithMicMuted': 'false',
        'joinWithSpeakerMuted': 0,
      });
      expect(invalidTypes.joinWithMicMuted, isTrue);
      expect(invalidTypes.joinWithSpeakerMuted, isTrue);
    });

    test('joinWith* のみ異なる AudioSettings は等価にならない', () {
      const base = AudioSettings();
      final diffMic = base.copyWith(joinWithMicMuted: false);
      final diffSpeaker = base.copyWith(joinWithSpeakerMuted: false);
      expect(base == diffMic, isFalse);
      expect(base == diffSpeaker, isFalse);
      expect(diffMic == diffSpeaker, isFalse);
    });

    test('AudioSettingsStore で保存・復元できる', () async {
      SharedPreferences.setMockInitialValues({});
      final store = AudioSettingsStore();

      final initial = await store.load();
      expect(initial.joinWithMicMuted, isTrue);
      expect(initial.joinWithSpeakerMuted, isTrue);

      await store.save(
        initial.copyWith(
          joinWithMicMuted: false,
          joinWithSpeakerMuted: true,
        ),
      );

      final loaded = await store.load();
      expect(loaded.joinWithMicMuted, isFalse);
      expect(loaded.joinWithSpeakerMuted, isTrue);
    });
  });

  group('VoiceController.join initial mute state', () {
    late Client client;
    late Room room;

    setUp(() async {
      client = Client(
        'join-mute-test',
        database: await MatrixSdkDatabase.init(
          'join_mute_${DateTime.now().microsecondsSinceEpoch}',
          database: await databaseFactoryFfi.openDatabase(
            ':memory:',
            options: OpenDatabaseOptions(singleInstance: false),
          ),
        ),
      );
      await client.init(waitForFirstSync: false);
      await client.handleSync(
        SyncUpdate.fromJson({
          'next_batch': 'b1',
          'rooms': {
            'join': {
              '!voice:example.org': {
                'state': {
                  'events': [
                    {
                      'type': 'm.room.create',
                      'state_key': '',
                      'sender': '@alice:example.org',
                      'event_id': r'$create',
                      'origin_server_ts': 1,
                      'content': {'creator': '@alice:example.org'},
                    },
                  ],
                },
                'timeline': {'events': <Object?>[]},
              },
            },
          },
        }),
      );
      room = client.getRoomById(const RoomId('!voice:example.org'))!;
    });

    tearDown(() async {
      await client.dispose();
    });

    Future<VoiceCallState> joinAndCaptureConnecting(AudioSettings settings) async {
      final vc = VoiceController(
        client,
        settings: settings,
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(vc.dispose);

      final states = <VoiceCallState>[];
      final sub = vc.stateStream.listen(states.add);
      addTearDown(sub.cancel);

      await vc.join(room);
      final connecting = states.firstWhere(
        (s) => s.status == VoiceConnectionStatus.connecting,
      );
      return connecting;
    }

    test('joinWithMicMuted / joinWithSpeakerMuted の 4 パターンが join 時に反映される',
        () async {
      for (final micMuted in [true, false]) {
        for (final speakerMuted in [true, false]) {
          final connecting = await joinAndCaptureConnecting(
            AudioSettings(
              joinWithMicMuted: micMuted,
              joinWithSpeakerMuted: speakerMuted,
            ),
          );
          expect(
            connecting.selfMuted,
            micMuted,
            reason: 'micMuted=$micMuted speakerMuted=$speakerMuted',
          );
          expect(
            connecting.selfDeafened,
            speakerMuted,
            reason: 'micMuted=$micMuted speakerMuted=$speakerMuted',
          );
        }
      }
    });

    test('通話中に手動でミュート解除したあと再入室すると設定の初期状態に戻る', () async {
      final vc = VoiceController(
        client,
        settings: const AudioSettings(
          joinWithMicMuted: true,
          joinWithSpeakerMuted: true,
        ),
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(vc.dispose);

      // 1回目の参加（両方ミュート）
      await vc.join(room);
      expect(vc.state.selfMuted, isTrue);
      expect(vc.state.selfDeafened, isTrue);

      // スピーカーミュート中にマイクミュート解除すると両方解除される
      await vc.setMuted(false);
      expect(vc.state.selfMuted, isFalse);
      expect(vc.state.selfDeafened, isFalse);

      // 2回目の参加で再び初期設定に戻る
      final states = <VoiceCallState>[];
      final sub = vc.stateStream.listen(states.add);
      addTearDown(sub.cancel);

      await vc.join(room);
      final connecting = states.firstWhere(
        (s) => s.status == VoiceConnectionStatus.connecting,
      );
      expect(connecting.selfMuted, isTrue);
      expect(connecting.selfDeafened, isTrue);

      // 設定を変更しても現在のミュート状態は即座には変わらず、次の参加から反映される
      await vc.updateSettings(
        vc.settings.copyWith(
          joinWithMicMuted: false,
          joinWithSpeakerMuted: false,
        ),
      );
      expect(vc.state.selfMuted, isTrue);
      expect(vc.state.selfDeafened, isTrue);

      states.clear();
      await vc.join(room);
      final nextConnecting = states.firstWhere(
        (s) => s.status == VoiceConnectionStatus.connecting,
      );
      expect(nextConnecting.selfMuted, isFalse);
      expect(nextConnecting.selfDeafened, isFalse);
    });

    test('true/true と false/true の入室後に setDeafened(false) したときの selfMuted 維持挙動',
        () async {
      // true/true: スピーカーミュート解除後もマイクミュートは維持される
      final vcBoth = VoiceController(
        client,
        settings: const AudioSettings(
          joinWithMicMuted: true,
          joinWithSpeakerMuted: true,
        ),
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(vcBoth.dispose);

      await vcBoth.join(room);
      await vcBoth.setDeafened(false);
      expect(vcBoth.state.selfMuted, isTrue);
      expect(vcBoth.state.selfDeafened, isFalse);

      // false/true: スピーカーミュート解除でマイクもミュート解除状態になる
      final vcSpeakerOnly = VoiceController(
        client,
        settings: const AudioSettings(
          joinWithMicMuted: false,
          joinWithSpeakerMuted: true,
        ),
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(vcSpeakerOnly.dispose);

      await vcSpeakerOnly.join(room);
      expect(vcSpeakerOnly.state.selfMuted, isFalse);
      expect(vcSpeakerOnly.state.selfDeafened, isTrue);

      await vcSpeakerOnly.setDeafened(false);
      expect(vcSpeakerOnly.state.selfMuted, isFalse);
      expect(vcSpeakerOnly.state.selfDeafened, isFalse);
    });
  });

  group('VoiceSettingsPage join mute toggles', () {
    late _MockVoiceController mockController;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockController = _MockVoiceController();
      when(() => mockController.audioDevicesChanged)
          .thenAnswer((_) => const Stream<void>.empty());
      when(() => mockController.inputLevelDb)
          .thenAnswer((_) => const Stream<double>.empty());
      when(() => mockController.listAudioDevices())
          .thenAnswer((_) async => const []);
      when(() => mockController.startMicTest()).thenAnswer((_) async {});
      when(() => mockController.stopMicTest()).thenAnswer((_) async {});
      when(() => mockController.updateSettings(any())).thenAnswer((_) async {});
    });

    testWidgets('音声設定の最下部にマイクミュート・スピーカーミュートのトグルが表示され永続化される',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          voiceControllerProvider.overrideWithValue(mockController),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: VoiceSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final micCard = find.byKey(const Key('voiceSettings.joinWithMicMuted'));
      final speakerCard =
          find.byKey(const Key('voiceSettings.joinWithSpeakerMuted'));

      await tester.scrollUntilVisible(
        micCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('通話参加時の初期状態'), findsOneWidget);
      expect(micCard, findsOneWidget);
      expect(speakerCard, findsOneWidget);

      final micSwitch = find.descendant(
        of: micCard,
        matching: find.byType(Switch),
      );
      final speakerSwitch = find.descendant(
        of: speakerCard,
        matching: find.byType(Switch),
      );

      expect(tester.widget<Switch>(micSwitch).value, isTrue);
      expect(tester.widget<Switch>(speakerSwitch).value, isTrue);

      await tester.tap(micSwitch);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(micSwitch).value, isFalse);
      expect(
        container.read(audioSettingsProvider).value?.joinWithMicMuted,
        isFalse,
      );
      expect(
        container.read(audioSettingsProvider).value?.joinWithSpeakerMuted,
        isTrue,
      );

      await tester.tap(speakerSwitch);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(speakerSwitch).value, isFalse);

      // SharedPreferences に永続化されていることを確認
      final saved = await AudioSettingsStore().load();
      expect(saved.joinWithMicMuted, isFalse);
      expect(saved.joinWithSpeakerMuted, isFalse);
    });

    testWidgets('狭幅（520px 未満）でも縦並びレイアウトで表示・トグルできる', (tester) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          voiceControllerProvider.overrideWithValue(mockController),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: VoiceSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final speakerCard =
          find.byKey(const Key('voiceSettings.joinWithSpeakerMuted'));
      await tester.scrollUntilVisible(
        speakerCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final micCard = find.byKey(const Key('voiceSettings.joinWithMicMuted'));
      expect(micCard, findsOneWidget);
      expect(speakerCard, findsOneWidget);

      final speakerSwitch = find.descendant(
        of: speakerCard,
        matching: find.byType(Switch),
      );
      await tester.tap(speakerSwitch);
      await tester.pumpAndSettle();

      expect(
        container.read(audioSettingsProvider).value?.joinWithSpeakerMuted,
        isFalse,
      );
    });
  });
}
