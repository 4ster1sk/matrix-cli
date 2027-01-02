// バックグラウンド自動取得ドメインの単体・Widget テスト。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/settings/settings_background_fetch_card.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:sardry/platform/background_fetch_channel.dart';
import 'package:sardry/platform/background_fetch_models.dart';
import 'package:sardry/platform/background_sync_runner.dart';
import 'package:sardry/platform/notification_common.dart';
import 'package:sardry/platform/notification_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'background_fetch_test_support.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

class _MockEvent extends Mock implements Event {}

class _MockPushruleEvaluator extends Mock implements PushruleEvaluator {}

class _MockDispatcher extends Mock implements NotificationDispatcher {}

class _SyncHarness {
  _SyncHarness()
    : client = _MockClient(),
      dispatcher = _MockDispatcher(),
      room = _MockRoom(),
      event = _MockEvent(),
      pushrules = _MockPushruleEvaluator() {
    when(() => client.onNotification).thenReturn(notificationController);
    when(() => client.onSync).thenReturn(syncController);
    when(() => client.onSyncStatus).thenReturn(statusController);
    when(() => client.onSessionCleared).thenReturn(sessionController);
    when(() => client.prevBatch).thenAnswer((_) => prevBatch);
    when(() => client.isLogged()).thenAnswer((_) => loggedIn);
    when(() => client.userID).thenReturn(const UserId('@me:example.org'));
    when(() => client.abortSync()).thenAnswer((_) async {});
    when(() => client.dispose(closeDatabase: any(named: 'closeDatabase')))
        .thenAnswer((_) async {});
    when(() => client.pushruleEvaluator).thenReturn(pushrules);
    when(() => client.getRoomById(any())).thenAnswer((invocation) {
      final id = invocation.positionalArguments.first as RoomId;
      return id == const RoomId(roomId) ? room : null;
    });
    when(() => room.id).thenReturn(const RoomId(roomId));
    when(() => room.isDirectChat).thenReturn(true);
    when(() => room.notificationCount).thenReturn(1);
    when(() => event.eventId).thenReturn(const EventId(eventId));
    when(() => event.room).thenReturn(room);
    when(() => event.senderId).thenReturn(const UserId('@sender:example.org'));
    when(() => pushrules.match(any())).thenReturn(EvaluatedPushRuleAction());
    when(
      () => dispatcher.showMessageNotification(
        event: any(named: 'event'),
        settings: any(named: 'settings'),
        l10n: any(named: 'l10n'),
      ),
    ).thenAnswer((_) async => true);
    when(() => dispatcher.showReauthNotification(any()))
        .thenAnswer((_) async {});
    when(() => dispatcher.cancelRoom(any())).thenAnswer((_) async {});
  }

  static const roomId = '!room:example.org';
  static const eventId = r'$event1';

  final _MockClient client;
  final _MockDispatcher dispatcher;
  final _MockRoom room;
  final _MockEvent event;
  final _MockPushruleEvaluator pushrules;
  final notificationController = CachedStreamController<Event>();
  final syncController = CachedStreamController<SyncUpdate>();
  final statusController = CachedStreamController<SyncStatusUpdate>();
  final sessionController = CachedStreamController<SessionClearReason>();
  final store = NotifiedEventStore();
  final l10n = lookupAppLocalizations(const Locale('ja'));
  String? prevBatch = 'prev';
  bool loggedIn = true;

  Future<Map<String, Object?>> run({
    bool headless = false,
    bool reauthNotified = false,
    BackgroundSyncControl? control,
    Duration timeout = const Duration(seconds: 50),
  }) => runSingleBackgroundSync(
    client: client,
    headless: headless,
    settings: const NotificationSettings(),
    l10n: l10n,
    dispatcher: dispatcher,
    notifiedStore: store,
    reauthNotified: reauthNotified,
    control: control,
    timeout: timeout,
  );

  void stubMainSync(Future<void> Function() body) {
    when(() => client.oneShotSync(timeout: any(named: 'timeout')))
        .thenAnswer((_) => body());
  }

  void stubHeadlessInit(Future<void> Function() body) {
    when(
      () => client.init(
        waitForFirstSync: any(named: 'waitForFirstSync'),
        waitUntilLoadCompletedLoaded: any(
          named: 'waitUntilLoadCompletedLoaded',
        ),
      ),
    ).thenAnswer((_) => body());
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(const RoomId('!fallback:example.org'));
    registerFallbackValue(_MockEvent());
    registerFallbackValue(const NotificationSettings());
    registerFallbackValue(lookupAppLocalizations(const Locale('ja')));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('間隔・日次回数・Standby Bucket', () {
    test('カスタム間隔は 10〜1440 の整数だけ受け付ける', () {
      expect(parseBackgroundFetchInterval('9'), isNull);
      expect(parseBackgroundFetchInterval('10'), 10);
      expect(parseBackgroundFetchInterval('30'), 30);
      expect(parseBackgroundFetchInterval('1440'), 1440);
      expect(parseBackgroundFetchInterval('1441'), isNull);
      expect(parseBackgroundFetchInterval('abc'), isNull);
      expect(parseBackgroundFetchInterval(''), isNull);
      expect(parseBackgroundFetchInterval(' 15 '), 15);
      expect(parseBackgroundFetchInterval('-10'), isNull);
      expect(parseBackgroundFetchInterval('10.5'), isNull);
    });

    test('1日あたりの確認回数を計算する', () {
      expect(estimatedDailyFetchCount(10), 144);
      expect(estimatedDailyFetchCount(15), 96);
      expect(estimatedDailyFetchCount(30), 48);
      expect(estimatedDailyFetchCount(60), 24);
      expect(estimatedDailyFetchCount(0), 0);
    });

    test('Android の Standby Bucket 定数を enum に変換する', () {
      expect(standbyBucketKindFromValue(5), StandbyBucketKind.exempted);
      expect(standbyBucketKindFromValue(10), StandbyBucketKind.active);
      expect(standbyBucketKindFromValue(20), StandbyBucketKind.workingSet);
      expect(standbyBucketKindFromValue(30), StandbyBucketKind.frequent);
      expect(standbyBucketKindFromValue(40), StandbyBucketKind.rare);
      expect(standbyBucketKindFromValue(45), StandbyBucketKind.restricted);
      expect(standbyBucketKindFromValue(50), StandbyBucketKind.never);
      expect(standbyBucketKindFromValue(-1), StandbyBucketKind.unknown);
    });
  });

  group('runSingleBackgroundSync', () {
    test('SyncStatus.finished 後にまとめて通知投稿し、通知済み記録を保存する', () async {
      final h = _SyncHarness();
      final order = <String>[];
      final syncCompleter = Completer<void>();
      h.stubMainSync(() async {
        order.add('sync');
        h.notificationController.add(h.event);
        await syncCompleter.future;
      });
      when(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      ).thenAnswer((_) async {
        order.add('show');
        return true;
      });

      final future = h.run();
      await pumpEventQueue();
      // notification イベントを受信しても finished までは表示しない。
      expect(order, ['sync']);
      verifyNever(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      );

      h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      syncCompleter.complete();
      final result = await future;

      expect(result['status'], 'success');
      expect(result['notifiedCount'], 1);
      expect(order, ['sync', 'show']);
      expect(await h.store.containsEvent(_SyncHarness.eventId), isTrue);
      expect(
        await h.store.activeNotifiedRoomIds(),
        contains(_SyncHarness.roomId),
      );
    });

    test('初回 sync（prevBatch が null）では通知しない', () async {
      final h = _SyncHarness()..prevBatch = null;
      h.stubMainSync(() async {
        h.notificationController.add(h.event);
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      });

      final result = await h.run();

      expect(result['status'], 'success');
      expect(result['notifiedCount'], 0);
      verifyNever(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      );
    });

    test('通知済みイベント ID は再通知しない', () async {
      final h = _SyncHarness();
      await h.store.markNotified(_SyncHarness.eventId, _SyncHarness.roomId);
      h.stubMainSync(() async {
        h.notificationController.add(h.event);
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      });

      final result = await h.run();

      expect(result['status'], 'success');
      expect(result['notifiedCount'], 0);
      verifyNever(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      );
    });

    test('他端末で既読になったルームの通知をキャンセルする', () async {
      final h = _SyncHarness();
      await h.store.markNotified('old-event', _SyncHarness.roomId);
      when(() => h.room.notificationCount).thenReturn(0);
      h.stubMainSync(() async {
        h.syncController.add(
          SyncUpdate(
            nextBatch: 'next',
            rooms: RoomsUpdate(join: {_SyncHarness.roomId: JoinedRoomUpdate()}),
          ),
        );
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      });

      final result = await h.run();

      expect(result['status'], 'success');
      expect(result['cancelledCount'], 1);
      verify(() => h.dispatcher.cancelRoom(_SyncHarness.roomId)).called(1);
      expect(
        await h.store.activeNotifiedRoomIds(),
        isNot(contains(_SyncHarness.roomId)),
      );
    });

    test('SyncStatus.error 時は通知せず error を返す', () async {
      final h = _SyncHarness();
      h.stubMainSync(() async {
        h.notificationController.add(h.event);
        h.statusController.add(const SyncStatusUpdate(SyncStatus.error));
      });

      final result = await h.run();

      expect(result['status'], 'error');
      expect(result['notifiedCount'], 0);
      verifyNever(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      );
    });

    test(
      'onSessionCleared 時は reauthNotified=false なら再ログイン通知を出して logged_out を返す',
      () async {
        final h = _SyncHarness();
        h.stubMainSync(() async {
          h.sessionController.add(SessionClearReason.unknownToken);
          h.statusController.add(const SyncStatusUpdate(SyncStatus.error));
        });

        final result = await h.run(reauthNotified: false);

        expect(result['status'], 'logged_out');
        verify(() => h.dispatcher.showReauthNotification(h.l10n)).called(1);
      },
    );

    test('未ログインかつ reauthNotified=true なら再ログイン通知を出さない', () async {
      final h = _SyncHarness()..loggedIn = false;
      h.stubMainSync(() async {
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      });

      final result = await h.run(reauthNotified: true);

      expect(result['status'], 'logged_out');
      verifyNever(() => h.dispatcher.showReauthNotification(any()));
    });

    test('abort 呼び出し時に abortSync して aborted を返す', () async {
      final h = _SyncHarness();
      final control = BackgroundSyncControl();
      final completer = Completer<void>();
      h.stubMainSync(() => completer.future);

      final future = h.run(control: control);
      await pumpEventQueue();
      control.abort();
      final result = await future;

      expect(result['status'], 'aborted');
      verify(() => h.client.abortSync()).called(greaterThanOrEqualTo(1));
    });

    test('開始前に abort 済みの control では headless の init を開始しない', () async {
      final h = _SyncHarness()..prevBatch = null;
      final control = BackgroundSyncControl()..abort();
      h.stubHeadlessInit(() async {
        fail('aborted control must not call init()');
      });

      final result = await h.run(headless: true, control: control);

      expect(result['status'], 'aborted');
      verifyNever(
        () => h.client.init(
          waitForFirstSync: any(named: 'waitForFirstSync'),
          waitUntilLoadCompletedLoaded: any(
            named: 'waitUntilLoadCompletedLoaded',
          ),
        ),
      );
      verify(() => h.client.dispose(closeDatabase: true)).called(1);
    });

    test('headless の init 中に abort されたら init 完了を待ってから dispose する', () async {
      final h = _SyncHarness()..prevBatch = null;
      final control = BackgroundSyncControl();
      final initCompleter = Completer<void>();
      final order = <String>[];
      h.stubHeadlessInit(() async {
        order.add('init-start');
        await initCompleter.future;
        order.add('init-done');
      });
      when(() => h.client.dispose(closeDatabase: any(named: 'closeDatabase')))
          .thenAnswer((_) async {
            order.add('dispose');
          });

      final future = h.run(headless: true, control: control);
      await pumpEventQueue();
      control.abort();
      await pumpEventQueue();
      expect(order, ['init-start']);

      initCompleter.complete();
      final result = await future;

      expect(result['status'], 'aborted');
      expect(order, ['init-start', 'init-done', 'dispose']);
    });

    test('logged_out 時は通知済み記録を消去する', () async {
      final h = _SyncHarness()..loggedIn = false;
      await h.store.markNotified('old-event', _SyncHarness.roomId);
      h.stubMainSync(() async {
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      });

      final result = await h.run();

      expect(result['status'], 'logged_out');
      expect(await h.store.containsEvent('old-event'), isFalse);
      expect(await h.store.activeNotifiedRoomIds(), isEmpty);
    });

    test(
      'headless 経路では init 前に backgroundSync=false とし、終了時に DB を閉じて破棄する',
      () async {
        final h = _SyncHarness()..prevBatch = null;
        final order = <String>[];
        h.stubHeadlessInit(() async {
          order.add('init');
          h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
        });
        when(() => h.client.dispose(closeDatabase: any(named: 'closeDatabase')))
            .thenAnswer((invocation) async {
              order.add('dispose:${invocation.namedArguments[#closeDatabase]}');
            });

        final result = await h.run(headless: true);

        expect(result['status'], 'success');
        expect(order, ['init', 'dispose:true']);
        verifyInOrder([
          () => h.client.backgroundSync = false,
          () => h.client.init(
            waitForFirstSync: any(named: 'waitForFirstSync'),
            waitUntilLoadCompletedLoaded: any(
              named: 'waitUntilLoadCompletedLoaded',
            ),
          ),
        ]);
        verify(() => h.client.dispose(closeDatabase: true)).called(1);
      },
    );

    test('headless 経路で prevBatch があれば通知する', () async {
      final h = _SyncHarness()..prevBatch = null;
      h.stubHeadlessInit(() async {
        // init() が DB から前回の batch を復元する状況を模す。
        h.prevBatch = 'stored';
        h.statusController.add(
          const SyncStatusUpdate(SyncStatus.waitingForResponse),
        );
        h.notificationController.add(h.event);
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
        await pumpEventQueue();
      });

      final result = await h.run(headless: true);

      expect(result['status'], 'success');
      expect(result['notifiedCount'], 1);
      verify(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      ).called(1);
      expect(await h.store.containsEvent(_SyncHarness.eventId), isTrue);
    });

    test('headless 経路で prevBatch がない初回は通知しない', () async {
      final h = _SyncHarness()..prevBatch = null;
      h.stubHeadlessInit(() async {
        h.statusController.add(
          const SyncStatusUpdate(SyncStatus.waitingForResponse),
        );
        h.notificationController.add(h.event);
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
        await pumpEventQueue();
      });

      final result = await h.run(headless: true);

      expect(result['status'], 'success');
      expect(result['notifiedCount'], 0);
      verifyNever(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      );
    });

    test('headless 経路で init が例外を投げた場合は error を返し logged_out 扱いにしない', () async {
      final h = _SyncHarness()
        ..prevBatch = null
        ..loggedIn = false;
      await h.store.markNotified('old-event', _SyncHarness.roomId);
      h.stubHeadlessInit(() async {
        throw StateError('init failed');
      });

      final result = await h.run(headless: true);

      expect(result['status'], 'error');
      verifyNever(() => h.dispatcher.showReauthNotification(any()));
      expect(await h.store.containsEvent('old-event'), isTrue);
    });

    test(
      'headless 経路で init がタイムアウトした場合は error を返し logged_out 扱いにしない',
      () async {
        final h = _SyncHarness()
          ..prevBatch = null
          ..loggedIn = false;
        await h.store.markNotified('old-event', _SyncHarness.roomId);
        final initCompleter = Completer<void>();
        h.stubHeadlessInit(() => initCompleter.future);
        when(() => h.client.abortSync()).thenAnswer((_) async {
          if (!initCompleter.isCompleted) initCompleter.complete();
        });

        final result = await h.run(
          headless: true,
          timeout: const Duration(milliseconds: 20),
        );

        expect(result['status'], 'error');
        verifyNever(() => h.dispatcher.showReauthNotification(any()));
        expect(await h.store.containsEvent('old-event'), isTrue);
      },
    );

    test('通知投稿中に abort されたら表示済みを記録して aborted を返す', () async {
      final h = _SyncHarness();
      final showStarted = Completer<void>();
      final showCompleter = Completer<bool>();
      final control = BackgroundSyncControl();
      h.stubMainSync(() async {
        h.notificationController.add(h.event);
        h.statusController.add(const SyncStatusUpdate(SyncStatus.finished));
      });
      when(
        () => h.dispatcher.showMessageNotification(
          event: any(named: 'event'),
          settings: any(named: 'settings'),
          l10n: any(named: 'l10n'),
        ),
      ).thenAnswer((_) {
        showStarted.complete();
        return showCompleter.future;
      });

      final future = h.run(control: control);
      await showStarted.future;
      control.abort();
      showCompleter.complete(true);
      final result = await future;

      expect(result['status'], 'aborted');
      expect(result['notifiedCount'], 1);
      expect(await h.store.containsEvent(_SyncHarness.eventId), isTrue);
    });
  });

  group('BackgroundFetchController', () {
    ProviderContainer createContainer(
      FakeBackgroundFetchChannel fake, {
      Future<void> Function()? requester,
    }) {
      final container = ProviderContainer(
        overrides: [
          backgroundFetchChannelProvider.overrideWithValue(fake),
          backgroundFetchPermissionRequesterProvider.overrideWithValue(
            requester ?? () async {},
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('build で getStatus を読み込む', () async {
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          enabled: true,
          intervalMinutes: 60,
        ),
      );
      final container = createContainer(fake);

      final status = await container.read(backgroundFetchProvider.future);

      expect(status.enabled, isTrue);
      expect(status.intervalMinutes, 60);
      expect(fake.getStatusCalls, 1);
    });

    test('ON にすると通知権限が未許可なら要求し、チャネルへ保存する', () async {
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          notificationsPermissionGranted: false,
        ),
      );
      var permissionRequests = 0;
      final container = createContainer(
        fake,
        requester: () async => permissionRequests++,
      );
      await container.read(backgroundFetchProvider.future);

      await container.read(backgroundFetchProvider.notifier).setEnabled(true);

      expect(permissionRequests, 1);
      expect(fake.setEnabledCalls, [true]);
      expect(container.read(backgroundFetchProvider).value?.enabled, isTrue);
    });

    test('OFF と間隔変更をチャネルへ反映する', () async {
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(enabled: true),
      );
      final container = createContainer(fake);
      await container.read(backgroundFetchProvider.future);
      final notifier = container.read(backgroundFetchProvider.notifier);

      await notifier.setEnabled(false);
      expect(fake.setEnabledCalls, [false]);
      expect(container.read(backgroundFetchProvider).value?.enabled, isFalse);

      await notifier.setIntervalMinutes(60);
      expect(fake.setIntervalCalls, [60]);
      expect(
        container.read(backgroundFetchProvider).value?.intervalMinutes,
        60,
      );
    });

    test('読み込みエラー時は AsyncError になる', () async {
      final fake = FakeBackgroundFetchChannel()
        ..getStatusError = StateError('load failed');
      final container = createContainer(fake);

      await expectLater(
        container.read(backgroundFetchProvider.future),
        throwsStateError,
      );
      expect(
        container.read(backgroundFetchProvider),
        isA<AsyncError<BackgroundFetchStatus>>(),
      );
    });

    test('保存エラー時は AsyncError になる', () async {
      final fake = FakeBackgroundFetchChannel();
      final container = createContainer(fake);
      await container.read(backgroundFetchProvider.future);
      fake.setEnabledError = StateError('save failed');

      await container.read(backgroundFetchProvider.notifier).setEnabled(true);

      expect(
        container.read(backgroundFetchProvider),
        isA<AsyncError<BackgroundFetchStatus>>(),
      );
    });
  });

  group('SettingsBackgroundFetchCard', () {
    Future<void> pumpCard(
      WidgetTester tester,
      FakeBackgroundFetchChannel fake, {
      Map<String, Object> prefs = const {},
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backgroundFetchChannelProvider.overrideWithValue(fake),
            backgroundFetchPermissionRequesterProvider.overrideWithValue(
              () async {},
            ),
          ],
          child: const MaterialApp(
            locale: Locale('ja'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SingleChildScrollView(child: SettingsBackgroundFetchCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('OFF 時の表示と ON 切替', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('ja'));
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          enabled: false,
          intervalMinutes: 30,
        ),
      );
      await pumpCard(tester, fake);

      expect(find.text(l10n.settingsBackgroundFetchNextOff), findsOneWidget);
      expect(
        find.text(l10n.settingsBackgroundFetchPowerSavingNote),
        findsOneWidget,
      );
      final toggle = tester.widget<Switch>(
        find.byKey(const Key('settings.backgroundFetch.enabled')),
      );
      expect(toggle.value, isFalse);

      await tester.tap(
        find.byKey(const Key('settings.backgroundFetch.enabled')),
      );
      await tester.pumpAndSettle();

      expect(fake.setEnabledCalls, [true]);
      expect(
        tester
            .widget<Switch>(
              find.byKey(const Key('settings.backgroundFetch.enabled')),
            )
            .value,
        isTrue,
      );
    });

    testWidgets('プリセット選択とカスタム間隔のバリデーション', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('ja'));
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(enabled: true),
      );
      await pumpCard(tester, fake);

      await tester.tap(
        find.byKey(const Key('settings.backgroundFetch.interval.60')),
      );
      await tester.pumpAndSettle();
      expect(fake.setIntervalCalls, [60]);

      await tester.enterText(
        find.byKey(const Key('settings.backgroundFetch.customInterval')),
        '9',
      );
      await tester.tap(
        find.byKey(const Key('settings.backgroundFetch.applyInterval')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.settingsBackgroundFetchIntervalError),
        findsOneWidget,
      );
      expect(fake.setIntervalCalls, [60]);

      await tester.enterText(
        find.byKey(const Key('settings.backgroundFetch.customInterval')),
        '45',
      );
      await tester.tap(
        find.byKey(const Key('settings.backgroundFetch.applyInterval')),
      );
      await tester.pumpAndSettle();
      expect(fake.setIntervalCalls, [60, 45]);
    });

    testWidgets('通知権限未許可の警告と OS 通知設定への導線', (tester) async {
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          enabled: true,
          notificationsPermissionGranted: false,
        ),
      );
      await pumpCard(tester, fake);

      expect(
        find.byKey(const Key('settings.backgroundFetch.permissionWarning')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(
          const Key('settings.backgroundFetch.openNotificationSettings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.openedSettings, contains('notification'));
    });

    testWidgets('バッテリー最適化が未除外なら除外ボタンを表示し導線を呼ぶ', (tester) async {
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          enabled: true,
          ignoringBatteryOptimizations: false,
        ),
      );
      await pumpCard(tester, fake);

      expect(
        find.byKey(
          const Key(
            'settings.backgroundFetch.requestIgnoreBatteryOptimizations',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(
          const Key(
            'settings.backgroundFetch.requestIgnoreBatteryOptimizations',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.openedSettings, contains('batteryRequest'));
    });

    testWidgets('バッテリー最適化が除外済みなら案内を隠して除外済み表示にする', (tester) async {
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          enabled: true,
          ignoringBatteryOptimizations: true,
        ),
      );
      await pumpCard(tester, fake);

      expect(
        find.byKey(const Key('settings.backgroundFetch.batteryIgnored')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key(
            'settings.backgroundFetch.requestIgnoreBatteryOptimizations',
          ),
        ),
        findsNothing,
      );
    });

    testWidgets('連続失敗の警告を表示する', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('ja'));
      final fake = FakeBackgroundFetchChannel(
        initial: const BackgroundFetchStatus(
          enabled: true,
          consecutiveFailures: 3,
        ),
      );
      await pumpCard(tester, fake);

      expect(
        find.text(l10n.settingsBackgroundFetchFailureWarning(3)),
        findsOneWidget,
      );
    });
  });

  group('BackgroundFetchChannel プロトコル', () {
    test('syncAppState は未指定の項目を省略し、各メソッドの引数を送る', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('test/background_fetch_protocol');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'waitForBackgroundSyncIdle') return true;
            return <String, Object?>{'enabled': false};
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final api = BackgroundFetchChannel(channel: channel, isAndroid: true);

      await api.syncAppState(loggedIn: true, inCall: false);
      expect(calls.last.method, 'syncAppState');
      final syncArgs = calls.last.arguments as Map;
      expect(syncArgs['loggedIn'], isTrue);
      expect(syncArgs['inCall'], isFalse);
      expect(syncArgs.containsKey('notificationsEnabled'), isFalse);
      expect(syncArgs.containsKey('isForeground'), isFalse);

      await api.setIntervalMinutes(45);
      expect(calls.last.method, 'setIntervalMinutes');
      expect(calls.last.arguments, {'minutes': 45});

      expect(await api.waitForBackgroundSyncIdle(timeoutMs: 1234), isTrue);
      expect(calls.last.method, 'waitForBackgroundSyncIdle');
      expect(calls.last.arguments, {'timeoutMs': 1234});

      await api.notifyMainSyncHandlersReady();
      expect(calls.last.method, 'mainSyncHandlersReady');
    });
  });
}
