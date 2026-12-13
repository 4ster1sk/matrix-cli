// Issue #48: 通話参加時の初期ミュート設定（VoiceJoinMuteMode / AudioSettings / VoiceController / VoiceSettingsPage）のテスト。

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
import 'package:matrix_voice/l10n/generated/app_localizations.dart';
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

  group('AudioSettings joinMuteMode', () {
    test('既定値はスピーカーミュート（マイク・スピーカーともにミュート有効）', () {
      const settings = AudioSettings();
      expect(settings.joinMuteMode, VoiceJoinMuteMode.speakerMuted);
      expect(settings.joinWithMicMuted, isTrue);
      expect(settings.joinWithSpeakerMuted, isTrue);
    });

    test('copyWith と toJson / fromJson のラウンドトリップが全 3 モードで動作する', () {
      const initial = AudioSettings();
      for (final mode in VoiceJoinMuteMode.values) {
        final modified = initial.copyWith(joinMuteMode: mode);
        expect(modified.joinMuteMode, mode);
        final roundTripped = AudioSettings.fromJson(modified.toJson());
        expect(roundTripped, equals(modified));
        expect(roundTripped.joinMuteMode, mode);
      }

      expect(
        initial.copyWith(joinMuteMode: VoiceJoinMuteMode.none).joinWithMicMuted,
        isFalse,
      );
      expect(
        initial
            .copyWith(joinMuteMode: VoiceJoinMuteMode.none)
            .joinWithSpeakerMuted,
        isFalse,
      );
      expect(
        initial
            .copyWith(joinMuteMode: VoiceJoinMuteMode.micMuted)
            .joinWithMicMuted,
        isTrue,
      );
      expect(
        initial
            .copyWith(joinMuteMode: VoiceJoinMuteMode.micMuted)
            .joinWithSpeakerMuted,
        isFalse,
      );
    });

    test('旧バージョン JSON（キー欠落）や不正値からは既定値 speakerMuted にフォールバックする', () {
      final restored = AudioSettings.fromJson(const {
        'inputMode': 'vad',
        'vadThresholdDb': -40,
      });
      expect(restored.joinMuteMode, VoiceJoinMuteMode.speakerMuted);

      final unknown = AudioSettings.fromJson(const {
        'joinMuteMode': 'unknown_value',
      });
      expect(unknown.joinMuteMode, VoiceJoinMuteMode.speakerMuted);

      final invalidType = AudioSettings.fromJson(const {
        'joinMuteMode': 123,
      });
      expect(invalidType.joinMuteMode, VoiceJoinMuteMode.speakerMuted);
    });

    test('joinMuteMode のみ異なる AudioSettings は等価にならない', () {
      const base = AudioSettings();
      final mic = base.copyWith(joinMuteMode: VoiceJoinMuteMode.micMuted);
      final none = base.copyWith(joinMuteMode: VoiceJoinMuteMode.none);
      expect(base == mic, isFalse);
      expect(base == none, isFalse);
      expect(mic == none, isFalse);
    });

    test('AudioSettingsStore で保存・復元できる', () async {
      SharedPreferences.setMockInitialValues({});
      final store = AudioSettingsStore();

      final initial = await store.load();
      expect(initial.joinMuteMode, VoiceJoinMuteMode.speakerMuted);

      await store.save(initial.copyWith(joinMuteMode: VoiceJoinMuteMode.micMuted));

      final loaded = await store.load();
      expect(loaded.joinMuteMode, VoiceJoinMuteMode.micMuted);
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
      return states.firstWhere(
        (s) => s.status == VoiceConnectionStatus.connecting,
      );
    }

    test('VoiceJoinMuteMode の全 3 パターンが join 時に正しく反映される', () async {
      final cases = [
        (VoiceJoinMuteMode.speakerMuted, true, true),
        (VoiceJoinMuteMode.micMuted, true, false),
        (VoiceJoinMuteMode.none, false, false),
      ];
      for (final (mode, expectedMic, expectedSpeaker) in cases) {
        final connecting = await joinAndCaptureConnecting(
          AudioSettings(joinMuteMode: mode),
        );
        expect(connecting.selfMuted, expectedMic, reason: 'mode=$mode');
        expect(connecting.selfDeafened, expectedSpeaker, reason: 'mode=$mode');
      }
    });

    test('手動でミュート解除したあと再入室すると設定の初期状態に戻り、設定変更は次の参加から反映される',
        () async {
      final vc = VoiceController(
        client,
        settings: const AudioSettings(
          joinMuteMode: VoiceJoinMuteMode.speakerMuted,
        ),
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(vc.dispose);

      // 1回目の参加（スピーカー＋マイクミュート）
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
        vc.settings.copyWith(joinMuteMode: VoiceJoinMuteMode.none),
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

    test('speakerMuted で入室後に setDeafened(false) しても selfMuted は維持される',
        () async {
      final vc = VoiceController(
        client,
        settings: const AudioSettings(
          joinMuteMode: VoiceJoinMuteMode.speakerMuted,
        ),
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      addTearDown(vc.dispose);

      await vc.join(room);
      await vc.setDeafened(false);
      expect(vc.state.selfMuted, isTrue);
      expect(vc.state.selfDeafened, isFalse);
    });
  });

  group('VoiceSettingsPage joinMuteMode dropdown', () {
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

    testWidgets('音声設定の最下部にコンボボックスが表示され、選択変更が永続化される',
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
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: VoiceSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dropdownWrapper =
          find.byKey(const Key('voiceSettings.joinMuteMode'));
      await tester.scrollUntilVisible(
        dropdownWrapper,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('通話参加時の初期状態'), findsOneWidget);
      expect(dropdownWrapper, findsOneWidget);
      expect(find.text('スピーカーミュート（マイクもミュート）'), findsOneWidget);

      // ドロップダウンを開いて「マイクミュート」を選択
      await tester.tap(dropdownWrapper);
      await tester.pumpAndSettle();
      await tester.tap(find.text('マイクミュート').last);
      await tester.pumpAndSettle();

      expect(
        container.read(audioSettingsProvider).value?.joinMuteMode,
        VoiceJoinMuteMode.micMuted,
      );

      // ドロップダウンを開いて「ミュートなし」を選択
      await tester.tap(dropdownWrapper);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ミュートなし').last);
      await tester.pumpAndSettle();

      expect(
        container.read(audioSettingsProvider).value?.joinMuteMode,
        VoiceJoinMuteMode.none,
      );

      // SharedPreferences に永続化されていることを確認
      final saved = await AudioSettingsStore().load();
      expect(saved.joinMuteMode, VoiceJoinMuteMode.none);
    });
  });
}
