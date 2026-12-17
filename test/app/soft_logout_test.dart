// ソフトログアウト中のトークン更新でログイン画面を一瞬も出さないことのテスト。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/app/app.dart';
import 'package:matrix_voice/app/login_state.dart';
import 'package:matrix_voice/app/navigation.dart';
import 'package:matrix_voice/app/responsive_shell.dart';
import 'package:matrix_voice/core/client_manager.dart';
import 'package:matrix_voice/features/auth/login_page.dart';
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

class _MockVoiceController extends Mock implements VoiceController {}

class _MockPttService extends Mock implements PttService {}

class _FakeDb extends Fake implements DatabaseApi {}

class _FakeAudioSettings extends Fake implements AudioSettings {}

class _FakeBroadcastSettings extends Fake implements BroadcastSettings {}

const _readyCrypto = CryptoSetupInfo(
  status: CryptoSetupStatus.ready,
  hasSsss: false,
  hasKeyBackup: false,
  hasOtherDevices: false,
);

Client _mockClient(Client realClient) {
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
  when(() => client.homeserver).thenReturn(Uri.parse('https://example.org'));
  when(() => client.encryption).thenReturn(null);
  when(() => client.encryptionEnabled).thenReturn(false);
  when(() => client.fetchOwnProfile()).thenAnswer(
    (_) async =>
        Profile(userId: const UserId('@a:example.org'), displayName: 'A'),
  );
  return client;
}

_MockVoiceController _mockVoice() {
  final voice = _MockVoiceController();
  when(() => voice.state).thenReturn(const VoiceCallState());
  when(() => voice.stateStream).thenAnswer((_) => const Stream.empty());
  when(() => voice.settings).thenReturn(const AudioSettings());
  when(() => voice.broadcastSettings).thenReturn(const BroadcastSettings());
  when(() => voice.updateSettings(any())).thenAnswer((_) async {});
  when(() => voice.updateBroadcastSettings(any())).thenAnswer((_) async {});
  when(() => voice.dispose()).thenAnswer((_) async {});
  return voice;
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeAudioSettings());
    registerFallbackValue(_FakeBroadcastSettings());
  });

  group('loginStateAction', () {
    test('loggedIn と softLoggedOut をログイン中として扱う', () {
      expect(isLoggedInState(LoginState.loggedIn), isTrue);
      expect(isLoggedInState(LoginState.softLoggedOut), isTrue);
      expect(isLoggedInState(LoginState.loggedOut), isFalse);
      expect(isLoggedInState(null), isFalse);
    });

    test('ソフトログアウトの開始・復帰では何もしない', () {
      expect(
        loginStateAction(LoginState.loggedIn, LoginState.softLoggedOut),
        LoginStateAction.none,
      );
      expect(
        loginStateAction(LoginState.softLoggedOut, LoginState.loggedIn),
        LoginStateAction.none,
      );
    });

    test('ログイン中またはソフトログアウト中から loggedOut でセッションをリセットする', () {
      expect(
        loginStateAction(LoginState.loggedIn, LoginState.loggedOut),
        LoginStateAction.resetSession,
      );
      expect(
        loginStateAction(LoginState.softLoggedOut, LoginState.loggedOut),
        LoginStateAction.resetSession,
      );
    });

    test('未ログインまたは初期状態から loggedIn は新規ログインとして暗号化情報を再取得する', () {
      expect(
        loginStateAction(LoginState.loggedOut, LoginState.loggedIn),
        LoginStateAction.refreshCryptoSetup,
      );
      expect(
        loginStateAction(null, LoginState.loggedIn),
        LoginStateAction.refreshCryptoSetup,
      );
    });
  });

  testWidgets(
    'loggedIn → softLoggedOut → loggedIn でシェルを維持し、LoginPage と暗号化情報の再取得を起こさない',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final loginCtrl = StreamController<LoginState>();
      addTearDown(loginCtrl.close);

      final realClient = Client('test_soft_logout_shell', database: _FakeDb());
      final client = _mockClient(realClient);
      final ptt = _MockPttService();
      when(
        () => ptt.configure(
          keyName: any(named: 'keyName'),
          enabled: any(named: 'enabled'),
        ),
      ).thenAnswer((_) async {});
      when(() => ptt.dispose()).thenAnswer((_) async {});

      var cryptoLoads = 0;
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          loginStateProvider.overrideWith((ref) async* {
            yield LoginState.loggedIn;
            yield* loginCtrl.stream;
          }),
          cryptoSetupInfoProvider.overrideWith((ref) async {
            cryptoLoads++;
            return _readyCrypto;
          }),
          voiceControllerProvider.overrideWith((ref) {
            final v = _mockVoice();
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

      expect(find.byType(ResponsiveShell), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(cryptoLoads, 1);

      // ソフトログアウト中もシェルを維持し、ログイン画面を出さない。
      loginCtrl.add(LoginState.softLoggedOut);
      await tester.pump();
      await tester.pump();

      expect(find.byType(LoginPage), findsNothing);
      expect(find.byType(ResponsiveShell), findsOneWidget);
      expect(find.byType(BootstrapWizard), findsNothing);
      expect(cryptoLoads, 1);

      // トークン更新成功で loggedIn に戻っても同じセッションなので再取得しない。
      loginCtrl.add(LoginState.loggedIn);
      await tester.pump();
      await tester.pump();

      expect(find.byType(LoginPage), findsNothing);
      expect(find.byType(ResponsiveShell), findsOneWidget);
      expect(find.byType(BootstrapWizard), findsNothing);
      expect(cryptoLoads, 1);
    },
  );

  testWidgets('loggedOut → loggedIn の新規ログインでは暗号化情報を再取得する', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final loginCtrl = StreamController<LoginState>();
    addTearDown(loginCtrl.close);

    final realClient = Client(
      'test_relogin_crypto_refresh',
      database: _FakeDb(),
    );
    final client = _mockClient(realClient);
    final ptt = _MockPttService();
    when(
      () => ptt.configure(
        keyName: any(named: 'keyName'),
        enabled: any(named: 'enabled'),
      ),
    ).thenAnswer((_) async {});
    when(() => ptt.dispose()).thenAnswer((_) async {});

    var cryptoLoads = 0;
    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        loginStateProvider.overrideWith((ref) async* {
          yield LoginState.loggedOut;
          yield* loginCtrl.stream;
        }),
        cryptoSetupInfoProvider.overrideWith((ref) async {
          cryptoLoads++;
          return _readyCrypto;
        }),
        voiceControllerProvider.overrideWith((ref) {
          final v = _mockVoice();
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

    expect(find.byType(LoginPage), findsOneWidget);
    expect(cryptoLoads, 0);

    loginCtrl.add(LoginState.loggedIn);
    await tester.pump();
    await tester.pump();

    expect(find.byType(LoginPage), findsNothing);
    expect(find.byType(ResponsiveShell), findsOneWidget);
    expect(cryptoLoads, 1);
  });

  testWidgets('loggedOut では LoginPage を表示する', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final realClient = Client('test_logged_out_page', database: _FakeDb());
    final client = _mockClient(realClient);
    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        loginStateProvider.overrideWith((ref) async* {
          yield LoginState.loggedOut;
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

    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('softLoggedOut → loggedOut でルートを閉じセッションをリセットし、LoginPage を表示する', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final loginCtrl = StreamController<LoginState>();
    addTearDown(loginCtrl.close);

    final realClient = Client('test_soft_logout_reset', database: _FakeDb());
    final client = _mockClient(realClient);
    final ptt = _MockPttService();
    when(
      () => ptt.configure(
        keyName: any(named: 'keyName'),
        enabled: any(named: 'enabled'),
      ),
    ).thenAnswer((_) async {});
    when(() => ptt.dispose()).thenAnswer((_) async {});

    final voices = <_MockVoiceController>[];
    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        loginStateProvider.overrideWith((ref) async* {
          yield LoginState.loggedIn;
          yield* loginCtrl.stream;
        }),
        cryptoSetupInfoProvider.overrideWith((ref) async => _readyCrypto),
        voiceControllerProvider.overrideWith((ref) {
          final v = _mockVoice();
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

    rootNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('pushed-settings')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('pushed-settings'), findsOneWidget);

    container.read(e2eeSetupSkippedProvider.notifier).skip();
    container.read(navProvider.notifier).openRoom('!room:example.org');

    // ソフトログアウト中はルートもセッション状態も維持する。
    loginCtrl.add(LoginState.softLoggedOut);
    await tester.pump();
    await tester.pump();
    expect(find.text('pushed-settings'), findsOneWidget);
    expect(find.byType(LoginPage), findsNothing);
    expect(container.read(e2eeSetupSkippedProvider), isTrue);
    expect(container.read(navProvider).roomId, '!room:example.org');
    expect(voices.length, 1);

    // トークン更新に失敗して loggedOut になったらリセットする。
    loginCtrl.add(LoginState.loggedOut);
    await tester.pumpAndSettle();

    expect(find.text('pushed-settings'), findsNothing);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(container.read(e2eeSetupSkippedProvider), isFalse);
    expect(container.read(navProvider).roomId, isNull);
    verify(() => voices.first.dispose()).called(1);
  });
}
