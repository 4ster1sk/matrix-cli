// PlatformIntegration の同期追従・ライフサイクル復帰時更新のテスト（Issue #61）。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/spaces/space_actions.dart';
import 'package:sardry/features/voice/voice_controller.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/platform/android_call_service.dart';
import 'package:sardry/platform/background_fetch_channel.dart';
import 'package:sardry/platform/desktop_shell.dart';
import 'package:sardry/platform/keep_screen_on.dart';
import 'package:sardry/platform/notification_settings.dart';
import 'package:sardry/platform/notifications.dart';
import 'package:sardry/platform/platform_init.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'background_fetch_test_support.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

class _MockVoiceController extends Mock implements VoiceController {}

class _FakeDesktopShell extends DesktopShell {
  _FakeDesktopShell()
    : super(
        closeToTray: () => true,
        onToggleMute: () {},
        onDisconnect: () {},
        beforeQuit: () async {},
      );

  final updates = <TrayCallState>[];
  int startCount = 0;
  int refreshLocalizationsCount = 0;
  bool focused = true;

  @override
  bool get isFocused => focused;

  @override
  Future<void> start() async {
    startCount++;
  }

  @override
  Future<void> updateCall(TrayCallState state) async {
    updates.add(state);
  }

  @override
  void refreshLocalizations() {
    refreshLocalizationsCount++;
  }

  @override
  Future<void> dispose() async {}
}

class _FakeAndroidCallService extends AndroidCallService {
  _FakeAndroidCallService() : super(onToggleMute: () {}, onDisconnect: () {});

  final updates = <({bool inCall, bool muted, String? roomName})>[];
  final syncCalls = <({bool inCall, bool muted, String? roomName})>[];
  int startCount = 0;

  @override
  void start() {
    startCount++;
  }

  @override
  Future<void> update({
    required bool inCall,
    required bool muted,
    String? roomName,
  }) async {
    updates.add((inCall: inCall, muted: muted, roomName: roomName));
  }

  @override
  Future<void> syncIfInCall({
    required bool inCall,
    required bool muted,
    String? roomName,
  }) async {
    syncCalls.add((inCall: inCall, muted: muted, roomName: roomName));
  }

  @override
  Future<void> dispose() async {}
}

class _FakeKeepScreenOn extends KeepScreenOn {
  final enabledCalls = <bool>[];
  int disposeCount = 0;

  @override
  Future<void> setEnabled(bool enabled) async {
    enabledCalls.add(enabled);
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
  }
}

class _FakeNotificationService extends NotificationService {
  _FakeNotificationService(Client client)
    : super(
        client: client,
        settings: () => const NotificationSettings(),
        isRoomVisible: (_) => false,
        onOpenRoom: (_) {},
      );

  int startCount = 0;

  @override
  Future<void> start() async {
    startCount++;
  }

  @override
  Future<void> cancelRoom(String roomId) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> dispose() async {}
}

Future<void> _setAppLifecycleState(AppLifecycleState state) async {
  final message = const StringCodec().encodeMessage(state.toString());
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage('flutter/lifecycle', message, (_) {});
}

SpaceRoomsChunk$2 _chunk(String roomId, String name) =>
    SpaceRoomsChunk$2.fromJson({
      'room_id': roomId,
      'name': name,
      'children_state': <Object>[],
      'num_joined_members': 1,
      'world_readable': false,
      'guest_can_join': false,
    });

void main() {
  const spaceId = '!space:example.org';
  const roomId = '!voice:example.org';
  const unjoinedRoomId = '!unjoined:example.org';

  late _MockClient client;
  late _MockRoom room;
  late _MockVoiceController voiceController;
  late _FakeDesktopShell desktop;
  late _FakeAndroidCallService android;
  late _FakeNotificationService notifications;
  late _FakeKeepScreenOn keepScreenOn;
  late StreamController<int> syncTicks;
  late StreamController<VoiceCallState> callStates;
  late CachedStreamController<SyncStatusUpdate> syncStatusController;
  late CachedStreamController<({String roomId, StrippedStateEvent state})>
  roomStateController;

  setUpAll(() {
    registerFallbackValue(const RoomId(roomId));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = _MockClient();
    room = _MockRoom();
    voiceController = _MockVoiceController();
    desktop = _FakeDesktopShell();
    android = _FakeAndroidCallService();
    notifications = _FakeNotificationService(client);
    keepScreenOn = _FakeKeepScreenOn();
    syncTicks = StreamController<int>.broadcast();
    callStates = StreamController<VoiceCallState>.broadcast();
    syncStatusController = CachedStreamController();
    roomStateController = CachedStreamController();

    when(() => client.onSyncStatus).thenReturn(syncStatusController);
    when(() => room.id).thenReturn(const RoomId(roomId));
    when(() => room.getLocalizedDisplayname()).thenReturn('旧ルーム');
    when(() => client.getRoomById(any())).thenAnswer((invocation) {
      final id = invocation.positionalArguments.first as RoomId;
      return id == const RoomId(roomId) ? room : null;
    });
    when(() => client.onRoomState).thenReturn(roomStateController);
    when(() => voiceController.state).thenReturn(const VoiceCallState());
  });

  tearDown(() async {
    await syncTicks.close();
    await callStates.close();
    await syncStatusController.close();
    await roomStateController.close();
  });

  Future<void> pumpIntegration(
    WidgetTester tester,
    ProviderContainer container, {
    BackgroundFetchChannel? backgroundFetch,
    DateTime Function()? now,
  }) async {
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PlatformIntegration(
          desktop: desktop,
          android: android,
          notifications: notifications,
          keepScreenOn: keepScreenOn,
          backgroundFetch: backgroundFetch,
          now: now,
          child: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();
  }

  const connectedCall = VoiceCallState(
    status: VoiceConnectionStatus.connected,
    roomId: roomId,
  );

  testWidgets(
    'sync tick で通話中ルーム名が変わったらデスクトップと Android の update が新しい名前で呼ばれ、変わっていなければ追加更新しない',
    (tester) async {
      var currentName = '旧ルーム';
      when(() => room.getLocalizedDisplayname()).thenAnswer((_) => currentName);

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
        ],
      );
      await pumpIntegration(tester, container);

      callStates.add(connectedCall);
      await tester.pumpAndSettle();
      expect(desktop.updates.map((s) => s.roomName).toList(), ['旧ルーム']);
      expect(android.updates.map((s) => s.roomName).toList(), ['旧ルーム']);

      desktop.updates.clear();
      android.updates.clear();
      currentName = '新ルーム';
      syncTicks.add(1);
      await tester.pumpAndSettle();
      expect(desktop.updates.map((s) => s.roomName).toList(), ['新ルーム']);
      expect(android.updates.map((s) => s.roomName).toList(), ['新ルーム']);
      expect(android.updates.single.inCall, isTrue);

      // ルーム名が変わっていない sync tick では追加の update を呼ばない。
      desktop.updates.clear();
      android.updates.clear();
      syncTicks.add(2);
      await tester.pumpAndSettle();
      expect(desktop.updates, isEmpty);
      expect(android.updates, isEmpty);
    },
  );

  group('画面常時点灯', () {
    const stream = VoiceVideoStream(
      streamId: 'stream-1',
      userId: '@alice:example.org',
      deviceId: 'DEVICE',
      displayName: 'Alice',
      source: VoiceVideoSource.screenShare,
    );

    VoiceCallState watchingCall({bool watching = true}) => VoiceCallState(
      status: VoiceConnectionStatus.connected,
      roomId: roomId,
      videoStreams: const [stream],
      watchedStreamIds: watching ? const {'stream-1'} : const {},
    );

    testWidgets('マウント時点ですでに視聴中なら有効にする', (tester) async {
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWithValue(AsyncData(watchingCall())),
        ],
      );
      container
          .read(navProvider.notifier)
          .openRoom(roomId, view: MainView.voice);

      await pumpIntegration(tester, container);

      expect(keepScreenOn.enabledCalls, [true]);
    });

    testWidgets('視聴開始・画面切替・視聴終了・通話切断・破棄に連動する', (tester) async {
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
        ],
      );
      await pumpIntegration(tester, container);
      container
          .read(navProvider.notifier)
          .openRoom(roomId, view: MainView.voice);
      await tester.pumpAndSettle();
      keepScreenOn.enabledCalls.clear();

      // 視聴開始 → テキスト切替 → ボイス復帰 → 別ルーム移動 → 復帰
      callStates.add(watchingCall());
      await tester.pumpAndSettle();
      container.read(navProvider.notifier).setMainView(MainView.chat);
      await tester.pumpAndSettle();
      container.read(navProvider.notifier).setMainView(MainView.voice);
      await tester.pumpAndSettle();
      container
          .read(navProvider.notifier)
          .openRoom('!other:example.org', view: MainView.voice);
      await tester.pumpAndSettle();
      container
          .read(navProvider.notifier)
          .openRoom(roomId, view: MainView.voice);
      await tester.pumpAndSettle();

      // 視聴終了 → 再視聴 → 通話切断
      callStates.add(watchingCall(watching: false));
      await tester.pumpAndSettle();
      callStates.add(watchingCall());
      await tester.pumpAndSettle();
      callStates.add(const VoiceCallState());
      await tester.pumpAndSettle();

      expect(keepScreenOn.enabledCalls, [
        true,
        false,
        true,
        false,
        true,
        false,
        true,
        false,
      ]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(keepScreenOn.disposeCount, 1);
    });
  });

  testWidgets('アプリ復帰時に選択中スペースの階層キャッシュを再取得する', (tester) async {
    var callCount = 0;
    when(
      () => client.getSpaceHierarchy(
        const RoomId(spaceId),
        maxDepth: any(named: 'maxDepth'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async {
      callCount++;
      return GetSpaceHierarchyResponse(
        rooms: [_chunk(unjoinedRoomId, 'ルーム$callCount')],
      );
    });

    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        voiceControllerProvider.overrideWithValue(voiceController),
        loginStateProvider.overrideWithValue(
          const AsyncData(LoginState.loggedIn),
        ),
        syncTickProvider.overrideWithValue(const AsyncData(0)),
        voiceCallStateProvider.overrideWithValue(
          const AsyncData(VoiceCallState()),
        ),
        spaceHierarchyRefreshIntervalProvider.overrideWithValue(Duration.zero),
      ],
    );
    await pumpIntegration(tester, container);
    container.read(navProvider.notifier).selectSpace(spaceId);

    final sub = container.listen(spaceHierarchyProvider(spaceId), (_, _) {});
    addTearDown(sub.close);

    expect(
      (await container.read(
        spaceHierarchyProvider(spaceId).future,
      ))[unjoinedRoomId]?.name,
      'ルーム1',
    );
    expect(callCount, 1);

    await _setAppLifecycleState(AppLifecycleState.paused);
    await _setAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(callCount, 2);
    expect(
      container
          .read(spaceHierarchyProvider(spaceId))
          .value?[unjoinedRoomId]
          ?.name,
      'ルーム2',
    );
  });

  group('バックグラウンド自動取得のライフサイクル配線', () {
    testWidgets('paused（非通話）で backgroundSync を止め onAppPaused(false) を呼ぶ', (
      tester,
    ) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(true);
      when(() => client.abortSync()).thenAnswer((_) async {});
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();

      await _setAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();

      expect(fake.onAppPausedCalls, [false]);
      verify(() => client.backgroundSync = false).called(1);
      verify(() => client.abortSync()).called(1);
    });

    testWidgets('paused（通話中）は backgroundSync を継続し onAppPaused(true) を呼ぶ', (
      tester,
    ) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(true);
      when(() => client.abortSync()).thenAnswer((_) async {});
      when(() => voiceController.state).thenReturn(connectedCall);
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();

      await _setAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();

      expect(fake.onAppPausedCalls, [true]);
      verifyNever(() => client.backgroundSync = false);
      verifyNever(() => client.abortSync());
    });

    testWidgets('未ログインでも resumed で backgroundSync を true に戻す', (tester) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(false);
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedOut),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();

      await _setAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();

      verify(() => client.backgroundSync = true).called(1);
    });

    testWidgets('resumed で onAppResumed を呼び backgroundSync を再開する', (
      tester,
    ) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(true);
      when(() => client.abortSync()).thenAnswer((_) async {});
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();
      expect(fake.onAppResumedCalls, 1);

      await _setAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      await _setAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();

      expect(fake.onAppResumedCalls, 2);
      verify(() => client.backgroundSync = true).called(1);
    });

    testWidgets('バックグラウンド中に通話が終了したら long-poll を止める', (tester) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(true);
      when(() => client.abortSync()).thenAnswer((_) async {});
      when(() => voiceController.state).thenReturn(connectedCall);
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();

      callStates.add(connectedCall);
      await tester.pumpAndSettle();
      await _setAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      expect(fake.onAppPausedCalls, [true]);
      clearInteractions(client);

      when(() => voiceController.state).thenReturn(const VoiceCallState());
      callStates.add(const VoiceCallState());
      await tester.pumpAndSettle();

      expect(fake.syncAppStateCalls.last['inCall'], isFalse);
      verify(() => client.backgroundSync = false).called(1);
      verify(() => client.abortSync()).called(1);
    });
  });

  group('フォアグラウンド同期成功の記録', () {
    testWidgets('SyncStatus.finished でのみ記録し 1 分間スロットリングする', (tester) async {
      final fake = FakeBackgroundFetchChannel();
      var current = DateTime.utc(2026, 1, 1, 12);
      when(() => client.isLogged()).thenReturn(true);
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(
        tester,
        container,
        backgroundFetch: fake,
        now: () => current,
      );
      await tester.pumpAndSettle();

      // syncTickProvider の変化だけでは記録しない。
      syncTicks.add(1);
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, isEmpty);

      syncStatusController.add(
        const SyncStatusUpdate(SyncStatus.waitingForResponse),
      );
      syncStatusController.add(const SyncStatusUpdate(SyncStatus.processing));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, isEmpty);

      syncStatusController.add(const SyncStatusUpdate(SyncStatus.finished));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, [current.millisecondsSinceEpoch]);

      // 1 分未満は記録しない。
      current = current.add(const Duration(seconds: 30));
      syncStatusController.add(const SyncStatusUpdate(SyncStatus.finished));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, hasLength(1));

      // 1 分以上経過したら記録する。
      current = current.add(const Duration(seconds: 31));
      syncStatusController.add(const SyncStatusUpdate(SyncStatus.finished));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, [
        DateTime.utc(2026, 1, 1, 12).millisecondsSinceEpoch,
        current.millisecondsSinceEpoch,
      ]);

      // 破棄後は購読が解除され記録しない。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      current = current.add(const Duration(minutes: 5));
      syncStatusController.add(const SyncStatusUpdate(SyncStatus.finished));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, hasLength(2));
    });

    testWidgets('未ログイン時は記録しない', (tester) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(false);
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedOut),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();

      syncStatusController.add(const SyncStatusUpdate(SyncStatus.finished));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, isEmpty);
    });

    testWidgets('バックグラウンド中は finished でも記録しない', (tester) async {
      final fake = FakeBackgroundFetchChannel();
      when(() => client.isLogged()).thenReturn(true);
      when(() => client.abortSync()).thenAnswer((_) async {});
      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          voiceControllerProvider.overrideWithValue(voiceController),
          loginStateProvider.overrideWithValue(
            const AsyncData(LoginState.loggedIn),
          ),
          syncTickProvider.overrideWith((ref) => syncTicks.stream),
          voiceCallStateProvider.overrideWith((ref) => callStates.stream),
          backgroundFetchChannelProvider.overrideWithValue(fake),
        ],
      );
      await pumpIntegration(tester, container, backgroundFetch: fake);
      await tester.pumpAndSettle();

      await _setAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      syncStatusController.add(const SyncStatusUpdate(SyncStatus.finished));
      await tester.pumpAndSettle();
      expect(fake.recordedSyncTimestamps, isEmpty);
    });
  });
}
