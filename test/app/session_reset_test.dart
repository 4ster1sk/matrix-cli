// ログアウト / アカウント切り替え時のセッション状態リセット（Issue #4）のテスト。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/app/app.dart';
import 'package:matrix_voice/app/navigation.dart';
import 'package:matrix_voice/app/session_reset.dart';
import 'package:matrix_voice/core/client_manager.dart';
import 'package:matrix_voice/features/chat/composer_state.dart';
import 'package:matrix_voice/features/e2ee/bootstrap_wizard.dart';
import 'package:matrix_voice/features/e2ee/key_backup.dart';
import 'package:matrix_voice/features/voice/audio_settings.dart';
import 'package:matrix_voice/features/voice/broadcast_settings.dart';
import 'package:matrix_voice/features/voice/ptt_service.dart';
import 'package:matrix_voice/features/voice/voice_controller.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:matrix_voice/features/voice/voice_providers.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements Client {}

class _MockEvent extends Mock implements Event {}

class _MockVoiceController extends Mock implements VoiceController {}

class _MockPttService extends Mock implements PttService {}

class _FakeDb extends Fake implements DatabaseApi {}

class _FakeAudioSettings extends Fake implements AudioSettings {}

class _FakeBroadcastSettings extends Fake implements BroadcastSettings {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeAudioSettings());
    registerFallbackValue(_FakeBroadcastSettings());
  });

  test('resetSessionProviders が E2EE スキップ・ナビ・コンポーザ・暗号化情報・VoiceController をすべて初期化する', () async {
    var cryptoLoads = 0;
    var voiceCreated = 0;

    final container = ProviderContainer(
      overrides: [
        cryptoSetupInfoProvider.overrideWith((ref) async {
          cryptoLoads++;
          return const CryptoSetupInfo(
            status: CryptoSetupStatus.ready,
            hasSsss: true,
            hasKeyBackup: true,
            hasOtherDevices: false,
          );
        }),
        voiceControllerProvider.overrideWith((ref) {
          voiceCreated++;
          final v = _MockVoiceController();
          when(() => v.dispose()).thenAnswer((_) async {});
          ref.onDispose(() => unawaited(v.dispose()));
          return v;
        }),
      ],
    );
    addTearDown(container.dispose);

    // 各セッション状態を変更・初期化しておく
    container.read(e2eeSetupSkippedProvider.notifier).skip();
    container
        .read(navProvider.notifier)
        .openRoom('!room:example.org', spaceId: '!space:example.org');
    container.read(navProvider.notifier).openThread(r'$root');
    final ev = _MockEvent();
    container
        .read(composerTargetProvider('!room:example.org').notifier)
        .reply(ev);
    await container.read(cryptoSetupInfoProvider.future);
    final firstVoice = container.read(voiceControllerProvider);

    expect(container.read(e2eeSetupSkippedProvider), isTrue);
    expect(container.read(navProvider).roomId, '!room:example.org');
    expect(
      container.read(composerTargetProvider('!room:example.org')).replyTo,
      ev,
    );
    expect(cryptoLoads, 1);
    expect(voiceCreated, 1);

    // リセット実行
    resetSessionProviders(container);

    expect(container.read(e2eeSetupSkippedProvider), isFalse);
    final nav = container.read(navProvider);
    expect(nav.spaceId, isNull);
    expect(nav.roomId, isNull);
    expect(nav.threadRootId, isNull);
    expect(nav.lastRoomBySpace, isEmpty);
    expect(
      container.read(composerTargetProvider('!room:example.org')).isEmpty,
      isTrue,
    );

    await container.read(cryptoSetupInfoProvider.future);
    expect(cryptoLoads, 2);

    final secondVoice = container.read(voiceControllerProvider);
    expect(identical(firstVoice, secondVoice), isFalse);
    expect(voiceCreated, 2);
    verify(() => firstVoice.dispose()).called(1);
  });

  test('resetSessionProviders が保存した画面位置を消し、次の操作から保存を再開する', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final store = container.read(navLocationStoreProvider);
    // 実アプリでは platform_init が navProvider を listen し続けている。
    final sub = container.listen(navProvider, (_, _) {});
    addTearDown(sub.close);

    container
        .read(navProvider.notifier)
        .openRoom('!room:example.org', spaceId: '!space:example.org');
    await store.idle;
    expect(await store.load(), isNotNull);

    resetSessionProviders(container);
    // リセット後も画面は navProvider を読む。ここで空の位置が保存されないこと。
    expect(container.read(navProvider).roomId, isNull);
    await store.idle;
    expect(await store.load(), isNull);

    // 再ログイン後の操作で保存が再開する。
    container
        .read(navProvider.notifier)
        .openRoom('!after:example.org', spaceId: '!space:example.org');
    await store.idle;
    expect(
      await store.load(),
      const NavLocation(
        spaceId: '!space:example.org',
        roomId: '!after:example.org',
      ),
    );
  });

  test(
    'performLogout は通話中なら client.logout() より先に voice.leave() を呼び状態をリセットする',
    () async {
      final callOrder = <String>[];
      var loggedIn = true;

      final client = _MockClient();
      when(() => client.isLogged()).thenAnswer((_) => loggedIn);
      when(() => client.logout()).thenAnswer((_) async {
        callOrder.add('logout');
        loggedIn = false;
      });

      final voice = _MockVoiceController();
      when(() => voice.state).thenReturn(
        const VoiceCallState(
          roomId: '!voice:example.org',
          status: VoiceConnectionStatus.connected,
        ),
      );
      when(() => voice.leave()).thenAnswer((_) async {
        callOrder.add('leave');
      });
      when(() => voice.dispose()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(voice.dispose()));
            return voice;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(e2eeSetupSkippedProvider.notifier).skip();
      container.read(navProvider.notifier).openRoom('!room:example.org');

      await performLogout(container: container, client: client);

      expect(callOrder, ['leave', 'logout']);
      expect(container.read(e2eeSetupSkippedProvider), isFalse);
      expect(container.read(navProvider).roomId, isNull);
    },
  );

  test(
    'performLogout は voice.leave() が失敗しても client.logout() とリセットを続行する',
    () async {
      var loggedIn = true;
      final client = _MockClient();
      when(() => client.isLogged()).thenAnswer((_) => loggedIn);
      when(() => client.logout()).thenAnswer((_) async {
        loggedIn = false;
      });

      final voice = _MockVoiceController();
      when(() => voice.state).thenReturn(
        const VoiceCallState(
          roomId: '!voice:example.org',
          status: VoiceConnectionStatus.connected,
        ),
      );
      when(() => voice.leave()).thenThrow(Exception('leave failed'));
      when(() => voice.dispose()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(voice.dispose()));
            return voice;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(e2eeSetupSkippedProvider.notifier).skip();

      await performLogout(container: container, client: client);

      verify(() => client.logout()).called(1);
      expect(container.read(e2eeSetupSkippedProvider), isFalse);
    },
  );

  test('performLogout は非通話時に voice.leave() を呼ばない', () async {
    var loggedIn = true;
    final client = _MockClient();
    when(() => client.isLogged()).thenAnswer((_) => loggedIn);
    when(() => client.logout()).thenAnswer((_) async {
      loggedIn = false;
    });

    final voice = _MockVoiceController();
    when(() => voice.state).thenReturn(const VoiceCallState());
    when(() => voice.dispose()).thenAnswer((_) async {});

    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        voiceControllerProvider.overrideWith((ref) {
          ref.onDispose(() => unawaited(voice.dispose()));
          return voice;
        }),
      ],
    );
    addTearDown(container.dispose);

    await performLogout(container: container, client: client);

    verifyNever(() => voice.leave());
    verify(() => client.logout()).called(1);
  });

  test(
    'performLogout で client.logout() が例外を投げた場合、isLogged() に応じてリセットする',
    () async {
      final clientStillLoggedIn = _MockClient();
      when(() => clientStillLoggedIn.isLogged()).thenReturn(true);
      when(() => clientStillLoggedIn.logout()).thenThrow(Exception('network'));

      final voice1 = _MockVoiceController();
      when(() => voice1.state).thenReturn(const VoiceCallState());
      when(() => voice1.dispose()).thenAnswer((_) async {});

      final c1 = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(clientStillLoggedIn),
          voiceControllerProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(voice1.dispose()));
            return voice1;
          }),
        ],
      );
      addTearDown(c1.dispose);
      c1.read(e2eeSetupSkippedProvider.notifier).skip();

      await expectLater(
        performLogout(container: c1, client: clientStillLoggedIn),
        throwsA(isA<Exception>()),
      );
      expect(c1.read(e2eeSetupSkippedProvider), isTrue);

      final clientLoggedOut = _MockClient();
      when(() => clientLoggedOut.isLogged()).thenReturn(false);
      when(() => clientLoggedOut.logout()).thenThrow(Exception('server error'));

      final voice2 = _MockVoiceController();
      when(() => voice2.state).thenReturn(const VoiceCallState());
      when(() => voice2.dispose()).thenAnswer((_) async {});

      final c2 = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(clientLoggedOut),
          voiceControllerProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(voice2.dispose()));
            return voice2;
          }),
        ],
      );
      addTearDown(c2.dispose);
      c2.read(e2eeSetupSkippedProvider.notifier).skip();

      await expectLater(
        performLogout(container: c2, client: clientLoggedOut),
        throwsA(isA<Exception>()),
      );
      expect(c2.read(e2eeSetupSkippedProvider), isFalse);
    },
  );

  testWidgets(
    'リモートログアウト時にルートが閉じられ、再ログイン時に新しい VoiceController へ AudioSettings が再適用される',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final loginCtrl = StreamController<LoginState>();
      addTearDown(loginCtrl.close);

      final realClient = Client('test_session_reset', database: _FakeDb());

      final client = _MockClient();
      when(() => client.isLogged()).thenReturn(true);
      when(() => client.onUiaRequest).thenReturn(realClient.onUiaRequest);
      when(() => client.onKeyVerificationRequest)
          .thenReturn(realClient.onKeyVerificationRequest);
      when(() => client.onSync).thenReturn(realClient.onSync);
      when(() => client.onRoomState).thenReturn(realClient.onRoomState);
      when(() => client.onLoginStateChanged)
          .thenReturn(realClient.onLoginStateChanged);
      when(() => client.rooms).thenReturn([]);
      when(() => client.userID).thenReturn(const UserId('@a:example.org'));
      when(() => client.homeserver)
          .thenReturn(Uri.parse('https://example.org'));
      when(() => client.encryption).thenReturn(null);
      when(() => client.encryptionEnabled).thenReturn(false);
      when(() => client.fetchOwnProfile()).thenAnswer(
        (_) async =>
            Profile(userId: const UserId('@a:example.org'), displayName: 'A'),
      );

      final voices = <_MockVoiceController>[];
      final ptt = _MockPttService();
      when(
        () => ptt.configure(
          keyName: any(named: 'keyName'),
          enabled: any(named: 'enabled'),
        ),
      ).thenAnswer((_) async {});
      when(() => ptt.dispose()).thenAnswer((_) async {});

      const customSettings = AudioSettings(
        inputMode: VoiceInputMode.pushToTalk,
      );
      await AudioSettingsStore().save(customSettings);
      const customBroadcast = BroadcastSettings(frontCameraEnabled: false);
      await BroadcastSettingsStore().save(customBroadcast);

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          loginStateProvider.overrideWith((ref) async* {
            yield LoginState.loggedIn;
            yield* loginCtrl.stream;
          }),
          cryptoSetupInfoProvider.overrideWith((ref) async {
            return const CryptoSetupInfo(
              status: CryptoSetupStatus.ready,
              hasSsss: false,
              hasKeyBackup: false,
              hasOtherDevices: false,
            );
          }),
          voiceControllerProvider.overrideWith((ref) {
            final v = _MockVoiceController();
            var currentSettings = const AudioSettings();
            var currentBroadcast = const BroadcastSettings();
            when(() => v.state).thenReturn(const VoiceCallState());
            when(() => v.stateStream).thenAnswer((_) => const Stream.empty());
            when(() => v.settings).thenAnswer((_) => currentSettings);
            when(() => v.broadcastSettings).thenAnswer((_) => currentBroadcast);
            when(() => v.updateSettings(any())).thenAnswer((inv) async {
              currentSettings = inv.positionalArguments.first as AudioSettings;
            });
            when(() => v.updateBroadcastSettings(any()))
                .thenAnswer((inv) async {
                  currentBroadcast =
                      inv.positionalArguments.first as BroadcastSettings;
                });
            when(() => v.dispose()).thenAnswer((_) async {});
            voices.add(v);
            ref.onDispose(() => unawaited(v.dispose()));
            return v;
          }),
          pttServiceProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(ptt.dispose()));
            return ptt;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MatrixVoiceApp(),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 設定画面相当のルートを push しておく
      rootNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('pushed-settings')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('pushed-settings'), findsOneWidget);

      container.read(e2eeSetupSkippedProvider.notifier).skip();
      container.read(navProvider.notifier).openRoom('!room:example.org');
      expect(voices.length, 1);

      // リモートログアウトで loggedOut へ遷移
      loginCtrl.add(LoginState.loggedOut);
      await tester.pumpAndSettle();

      expect(find.text('pushed-settings'), findsNothing);
      expect(container.read(e2eeSetupSkippedProvider), isFalse);
      expect(container.read(navProvider).roomId, isNull);
      verify(() => voices.first.dispose()).called(1);

      // 別アカウントで再ログイン
      loginCtrl.add(LoginState.loggedIn);
      await tester.pump();
      await tester.pump();

      expect(voices.length, 2);
      verify(() => voices.last.updateSettings(customSettings)).called(1);
      verify(() => voices.last.updateBroadcastSettings(customBroadcast))
          .called(1);
    },
  );
}
