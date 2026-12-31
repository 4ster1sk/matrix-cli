// スレッド一覧ビューの表示・操作テスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/app/widgets/mv_avatar.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/chat/chat_settings.dart';
import 'package:sardry/features/chat/composer.dart';
import 'package:sardry/features/chat/composer_state.dart';
import 'package:sardry/features/chat/message_actions.dart';
import 'package:sardry/features/chat/thread_list_provider.dart';
import 'package:sardry/features/chat/thread_list_view.dart';
import 'package:sardry/features/chat/timeline_controller.dart';
import 'package:sardry/features/chat/timeline_list.dart';
import 'package:sardry/features/shell/member_list.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

class _MockTimeline extends Mock implements Timeline {}

class _FixedTimelineNotifier extends TimelineNotifier {
  _FixedTimelineNotifier(super.roomId, this._initial);
  final TimelineData _initial;

  @override
  Future<TimelineData> build() async => _initial;
}

const _roomId = '!room:example.org';
const _alice = '@alice:example.org';
const _bob = '@bob:example.org';

class _FakeThreadListNotifier extends ThreadListNotifier {
  _FakeThreadListNotifier(this._initial, {this.error}) : super(_roomId);

  final ThreadListState _initial;
  final Object? error;
  int refreshCalls = 0;
  int loadMoreCalls = 0;

  @override
  Future<ThreadListState> build() async {
    if (error != null) throw error!;
    return _initial;
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }

  @override
  Future<void> loadMore() async {
    loadMoreCalls++;
  }
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  late _MockRoom room;
  late _MockClient client;

  setUpAll(() {
    registerFallbackValue(const UserId(_alice));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    room = _MockRoom();
    client = _MockClient();
    when(() => room.id).thenReturn(const RoomId(_roomId));
    when(() => room.client).thenReturn(client);
    when(() => client.formatLocalpart).thenReturn(false);
    when(() => client.mxidLocalPartFallback).thenReturn(false);
    when(() => room.unsafeGetUserFromMemoryOrFallback(any()))
        .thenAnswer((invocation) {
          final uid = invocation.positionalArguments.first as UserId;
          final name = uid == const UserId(_alice)
              ? 'Alice'
              : uid == const UserId(_bob)
              ? 'Bob'
              : uid.toString();
          return User(uid, room: room, displayName: name);
        });
  });

  Event makeEvent({
    required String id,
    required String sender,
    required int ts,
    String body = '',
    String type = EventTypes.Message,
    Map<String, Object?>? content,
  }) => Event(
    eventId: EventId(id),
    type: type,
    content: content ?? {'msgtype': 'm.text', 'body': body},
    senderId: UserId(sender),
    originServerTs: DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true),
    room: room,
  );

  ThreadSummary summary({
    required String rootId,
    required Event rootEvent,
    required int replyCount,
    required Event latestReply,
    required int updatedAt,
    bool participated = false,
  }) => ThreadSummary(
    rootEventId: rootId,
    rootEvent: rootEvent,
    replyCount: replyCount,
    latestReply: latestReply,
    lastUpdatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt, isUtc: true),
    currentUserParticipated: participated,
  );

  Future<ProviderContainer> pumpView(
    WidgetTester tester, {
    required _FakeThreadListNotifier notifier,
    Size size = const Size(800, 700),
    bool compact = false,
    AppPalette? palette,
  }) async {
    final container = ProviderContainer(
      overrides: [
        threadListProvider.overrideWith2((_) => notifier),
        userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
      ],
    );
    addTearDown(container.dispose);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(palette ?? AppBuiltinThemes.green.dark),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: compact ? 340 : 600,
                height: 600,
                child: const ThreadListView(roomId: _roomId),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('ヘッダーとスレッドカード（ルート・返信数・最新返信）を表示する', (tester) async {
    final root1 = makeEvent(
      id: r'$root1',
      sender: _alice,
      ts: 1000,
      body: 'ルートの本文',
    );
    final latest1 = makeEvent(
      id: r'$latest1',
      sender: _bob,
      ts: 5000,
      body: '最新の返信',
    );
    final root2 = makeEvent(
      id: r'$root2',
      sender: _bob,
      ts: 2000,
      body: '二つ目のルート',
    );
    final latest2 = makeEvent(
      id: r'$latest2',
      sender: _alice,
      ts: 4000,
      body: '二つ目の返信',
    );
    final state = ThreadListState(
      items: [
        summary(
          rootId: r'$root1',
          rootEvent: root1,
          replyCount: 3,
          latestReply: latest1,
          updatedAt: 5000,
        ),
        summary(
          rootId: r'$root2',
          rootEvent: root2,
          replyCount: 1,
          latestReply: latest2,
          updatedAt: 4000,
        ),
      ],
    );

    final palette = AppBuiltinThemes.purple.light;
    await pumpView(
      tester,
      notifier: _FakeThreadListNotifier(state),
      palette: palette,
    );

    expect(find.text(l10n.chatThreads), findsOneWidget);
    expect(find.text('すべて'), findsNothing);
    expect(find.text('参加中'), findsNothing);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(find.text('2'), findsOneWidget);

    for (final icon in tester.widgetList<Icon>(
      find.byIcon(Icons.forum_outlined),
    )) {
      expect(icon.color, palette.accentBright);
    }
    expect(
      tester.widget<Text>(find.text(l10n.chatThreadReplyCount(3))).style?.color,
      palette.accentText,
    );

    expect(find.text('Alice'), findsNWidgets(2));
    expect(find.text('Bob'), findsNWidgets(2));
    expect(find.text('ルートの本文'), findsOneWidget);
    expect(find.text('二つ目のルート'), findsOneWidget);
    expect(find.text(l10n.chatThreadReplyCount(3)), findsOneWidget);
    expect(find.text(l10n.chatThreadReplyCount(1)), findsOneWidget);
    expect(find.text('最新の返信'), findsOneWidget);
    expect(find.text('二つ目の返信'), findsOneWidget);
    expect(find.byType(MvAvatar), findsNWidgets(4));
  });

  testWidgets('削除済み・復号不可・添付ファイルのプレビューを表示する', (tester) async {
    final redacted = Event.fromJson({
      'event_id': r'$redacted',
      'type': EventTypes.Message,
      'sender': _alice,
      'origin_server_ts': 1000,
      'content': <String, Object?>{},
      'unsigned': {
        'redacted_because': {
          'event_id': r'$redactEvent',
          'type': EventTypes.Message,
          'sender': _bob,
          'origin_server_ts': 1100,
          'content': {'body': 'redacted'},
        },
      },
    }, room);
    final encrypted = makeEvent(
      id: r'$encrypted',
      sender: _bob,
      ts: 2000,
      type: EventTypes.Encrypted,
      content: {
        'algorithm': 'm.megolm.v1.aes-sha2',
        'ciphertext': 'xxx',
        'sender_key': 'key',
        'device_id': 'DEV',
        'session_id': 'sess',
      },
    );
    final attachment = makeEvent(
      id: r'$attachment',
      sender: _alice,
      ts: 3000,
      content: {
        'msgtype': 'm.image',
        'body': '',
        'url': 'mxc://example.org/image',
      },
    );
    final summaryOnly = summary(
      rootId: r'$redacted',
      rootEvent: redacted,
      replyCount: 1,
      latestReply: encrypted,
      updatedAt: 2000,
    );
    final state = ThreadListState(
      items: [
        summaryOnly,
        summary(
          rootId: r'$attachment',
          rootEvent: attachment,
          replyCount: 1,
          latestReply: attachment,
          updatedAt: 3000,
        ),
      ],
    );

    await pumpView(tester, notifier: _FakeThreadListNotifier(state));

    expect(find.text(l10n.chatMessageRedacted), findsOneWidget);
    expect(find.text(l10n.chatMessageUndecryptable), findsOneWidget);
    expect(find.text(l10n.chatThreadAttachment), findsWidgets);
  });

  testWidgets('カードをタップすると対応するスレッドを開く', (tester) async {
    final root = makeEvent(
      id: r'$root1',
      sender: _alice,
      ts: 1000,
      body: 'ルートの本文',
    );
    final latest = makeEvent(
      id: r'$latest1',
      sender: _bob,
      ts: 2000,
      body: '最新の返信',
    );
    final state = ThreadListState(
      items: [
        summary(
          rootId: r'$root1',
          rootEvent: root,
          replyCount: 1,
          latestReply: latest,
          updatedAt: 2000,
        ),
      ],
    );
    final container = await pumpView(
      tester,
      notifier: _FakeThreadListNotifier(state),
    );

    await tester.tap(find.byKey(const ValueKey(r'thread-card:$root1')));
    await tester.pump();

    final nav = container.read(navProvider);
    expect(nav.threadRootId, r'$root1');
    expect(nav.threadFocusEventId, isNull);
    expect(nav.rightPanel, RightPanel.thread);
  });

  testWidgets('開いているスレッドのカードはアクセント色と左ボーダーで強調される', (tester) async {
    final root = makeEvent(
      id: r'$root1',
      sender: _alice,
      ts: 1000,
      body: 'ルートの本文',
    );
    final latest = makeEvent(
      id: r'$latest1',
      sender: _bob,
      ts: 2000,
      body: '最新の返信',
    );
    final state = ThreadListState(
      items: [
        summary(
          rootId: r'$root1',
          rootEvent: root,
          replyCount: 1,
          latestReply: latest,
          updatedAt: 2000,
        ),
      ],
    );
    final container = await pumpView(
      tester,
      notifier: _FakeThreadListNotifier(state),
      compact: true,
    );

    final card = find.byKey(const ValueKey(r'thread-card:$root1'));
    var material = tester.widget<Material>(
      find.descendant(of: card, matching: find.byType(Material)).first,
    );
    expect(material.color, isNot(tester.element(card).appColors.accentSurface));

    container.read(navProvider.notifier).openThread(r'$root1');
    await tester.pump();

    final colors = tester.element(card).appColors;
    material = tester.widget<Material>(
      find.descendant(of: card, matching: find.byType(Material)).first,
    );
    expect(material.color, colors.accentSurface);
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side.color, colors.accentBright);

    final decorated = tester.widgetList<Container>(
      find.descendant(of: card, matching: find.byType(Container)),
    );
    expect(
      decorated.any((c) {
        final decoration = c.foregroundDecoration;
        if (decoration is! BoxDecoration) return false;
        final border = decoration.border;
        return border is Border &&
            border.left.width == 3 &&
            border.left.color == colors.accentBright;
      }),
      isTrue,
    );
  });

  testWidgets('スレッドがないときは空表示を出す', (tester) async {
    await pumpView(
      tester,
      notifier: _FakeThreadListNotifier(const ThreadListState(items: [])),
    );

    expect(find.text(l10n.chatThreadsEmptyAll), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('読み込みエラー時にメッセージと再試行ボタンを表示する', (tester) async {
    final notifier = _FakeThreadListNotifier(
      const ThreadListState(items: []),
      error: StateError('failed'),
    );
    await pumpView(tester, notifier: notifier);

    expect(find.text(l10n.chatThreadsLoadFailed), findsOneWidget);
    expect(find.text(l10n.chatThreadsRetry), findsOneWidget);

    await tester.tap(find.text(l10n.chatThreadsRetry));
    await tester.pump();
    expect(notifier.refreshCalls, 1);
  });

  testWidgets('末尾までスクロールすると loadMore を呼ぶ', (tester) async {
    final items = <ThreadSummary>[
      for (var i = 0; i < 12; i++)
        summary(
          rootId:
              r'$root'
              '$i',
          rootEvent: makeEvent(
            id:
                r'$root'
                '$i',
            sender: _alice,
            ts: 1000 + i,
            body: 'ルート $i',
          ),
          replyCount: 1,
          latestReply: makeEvent(
            id:
                r'$latest'
                '$i',
            sender: _bob,
            ts: 2000 + i,
            body: '返信 $i',
          ),
          updatedAt: 2000 + i,
        ),
    ];
    final notifier = _FakeThreadListNotifier(
      ThreadListState(items: items, nextBatch: 'next'),
    );
    await pumpView(tester, notifier: notifier);

    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();

    expect(notifier.loadMoreCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('狭い幅（302px）でもヘッダーとスレッドカードがオーバーフローしない', (tester) async {
    final root = makeEvent(
      id: r'$root1',
      sender: _alice,
      ts: 1000,
      body: 'とても長いスレッドのルートメッセージ本文でモバイル幅でも折り返して表示されることを確認する',
    );
    final latest = makeEvent(
      id: r'$latest1',
      sender: _bob,
      ts: 2000,
      body: 'とても長い最新返信プレビューテキストで狭い画面幅でもはみ出さずに省略される',
    );
    final state = ThreadListState(
      items: [
        for (var i = 0; i < 12; i++)
          summary(
            rootId:
                r'$root'
                '$i',
            rootEvent: root,
            replyCount: 123,
            latestReply: latest,
            updatedAt: 2000 + i,
          ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        threadListProvider.overrideWith2((_) => _FakeThreadListNotifier(state)),
        userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
      ],
    );
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppBuiltinThemes.green.dark),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 302,
                height: 600,
                child: ThreadListView(roomId: _roomId),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(l10n.chatThreadReplyCount(123)), findsWidgets);
  });

  testWidgets('追加読み込みエラー時にフッターへ再試行ボタンを表示し loadMore を呼ぶ', (tester) async {
    final root = makeEvent(
      id: r'$root1',
      sender: _alice,
      ts: 1000,
      body: 'ルートの本文',
    );
    final latest = makeEvent(
      id: r'$latest1',
      sender: _bob,
      ts: 2000,
      body: '最新の返信',
    );
    final notifier = _FakeThreadListNotifier(
      ThreadListState(
        items: [
          summary(
            rootId: r'$root1',
            rootEvent: root,
            replyCount: 1,
            latestReply: latest,
            updatedAt: 2000,
          ),
        ],
        nextBatch: 'p2',
        loadMoreError: 'network error',
      ),
    );
    await pumpView(tester, notifier: notifier);

    expect(find.text(l10n.chatThreadsLoadMoreFailed), findsOneWidget);
    await tester.tap(find.text(l10n.chatThreadsRetry));
    await tester.pump();
    expect(notifier.loadMoreCalls, 1);
  });

  testWidgets(
    'TimelineList は threadListProvider の集計で過去スレッドのサマリーを表示し設定で切り替えられる',
    (tester) async {
      final root = makeEvent(
        id: r'$root1',
        sender: _alice,
        ts: 1000,
        body: '過去のスレッド親メッセージ',
      );
      final latest = makeEvent(
        id: r'$latest1',
        sender: _bob,
        ts: 5000,
        body: 'タイムライン範囲外の返信',
      );
      final timeline = _MockTimeline();
      when(() => timeline.events).thenReturn([root]);
      when(() => timeline.room).thenReturn(room);
      when(() => timeline.canRequestHistory).thenReturn(false);
      when(() => timeline.aggregatedEvents).thenReturn({});
      when(() => client.userID).thenReturn(const UserId('@me:example.org'));
      when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);
      when(() => room.isUnread).thenReturn(false);
      when(() => room.notificationCount).thenReturn(0);
      when(() => room.membership).thenReturn(Membership.join);
      when(() => room.isSpace).thenReturn(false);
      when(() => room.states).thenReturn({});
      when(() => room.spaceParents).thenReturn(const []);
      when(() => room.spaceChildren).thenReturn(const []);
      when(() => client.encryptionEnabled).thenReturn(false);
      when(() => room.getLocalizedDisplayname()).thenReturn('general');
      when(() => room.topic).thenReturn('');
      when(() => room.encrypted).thenReturn(false);
      when(() => room.isDirectChat).thenReturn(false);
      when(() => room.canSendDefaultMessages).thenReturn(true);
      when(() => room.canSendEvent(any())).thenReturn(true);
      when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
      when(() => room.getState(any())).thenReturn(null);
      when(() => room.getState(any(), any())).thenReturn(null);
      when(() => client.rooms).thenReturn([room]);
      when(() => client.accountData).thenReturn({});

      final threadState = ThreadListState(
        items: [
          summary(
            rootId: r'$root1',
            rootEvent: root,
            replyCount: 4,
            latestReply: latest,
            updatedAt: 5000,
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
          timelineProvider(_roomId).overrideWith(
            () => _FixedTimelineNotifier(
              _roomId,
              TimelineData(timeline: timeline, version: 1),
            ),
          ),
          threadListProvider.overrideWith2(
            (_) => _FakeThreadListNotifier(threadState),
          ),
          userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
        ],
      );
      addTearDown(container.dispose);

      final palette = AppBuiltinThemes.purple.light;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(palette),
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: TimelineList(roomId: _roomId)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // unsigned にも timeline.events にも返信が無いが、threadListProvider の集計で常時表示される。
      final rootBodyFinder = find.text('過去のスレッド親メッセージ');
      final summaryTextFinder = find.text(l10n.chatThreadReplyCount(4));
      expect(rootBodyFinder, findsOneWidget);
      expect(summaryTextFinder, findsOneWidget);

      // サマリーカードは本文の上に表示され、カラーテーマのアクセント色に追従する。
      expect(
        tester.getTopLeft(summaryTextFinder).dy,
        lessThan(tester.getTopLeft(rootBodyFinder).dy),
      );
      final summaryIcon = tester.widget<Icon>(
        find.byIcon(Icons.forum_outlined),
      );
      expect(summaryIcon.color, palette.accentBright);
      final summaryText = tester.widget<Text>(summaryTextFinder);
      expect(summaryText.style?.color, palette.accentText);

      // スレッド返信のインライン表示を OFF にしてもサマリーは常時表示のまま。
      await container
          .read(chatSettingsProvider.notifier)
          .change((c) => c.copyWith(showThreadRepliesInTimeline: false));
      await tester.pumpAndSettle();
      expect(summaryTextFinder, findsOneWidget);
    },
  );

  testWidgets('RightColumn のスレッドパネルはドラッグで幅を変更でき、メンバー一覧ではハンドルを出さない', (
    tester,
  ) async {
    final root = makeEvent(
      id: r'$root1',
      sender: _alice,
      ts: 1000,
      body: 'スレッド親',
    );
    final timeline = _MockTimeline();
    when(() => timeline.events).thenReturn([root]);
    when(() => timeline.room).thenReturn(room);
    when(() => timeline.canRequestHistory).thenReturn(false);
    when(() => timeline.aggregatedEvents).thenReturn({});
    when(() => client.userID).thenReturn(const UserId('@me:example.org'));
    when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);
    when(() => client.rooms).thenReturn([room]);
    when(() => client.accountData).thenReturn({});
    when(
      () => client.getRelatingEventsWithRelType(
        any(),
        any(),
        any(),
        from: any(named: 'from'),
        limit: any(named: 'limit'),
        dir: any(named: 'dir'),
      ),
    ).thenAnswer((_) async => GetRelatingEventsWithRelTypeResponse(chunk: []));
    when(() => room.getLocalizedDisplayname()).thenReturn('general');
    when(() => room.membership).thenReturn(Membership.join);
    when(() => room.isSpace).thenReturn(false);
    when(() => room.states).thenReturn({});
    when(() => room.spaceParents).thenReturn(const []);
    when(() => room.spaceChildren).thenReturn(const []);
    when(() => room.encrypted).thenReturn(false);
    when(() => client.encryption).thenReturn(null);
    when(() => client.encryptionEnabled).thenReturn(false);
    when(() => room.canSendDefaultMessages).thenReturn(true);
    when(() => room.canSendEvent(any())).thenReturn(true);
    when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
    when(() => room.getState(any())).thenReturn(null);
    when(() => room.getState(any(), any())).thenReturn(null);
    when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));
    when(() => room.requestParticipants(any(), any()))
        .thenAnswer((_) async => []);

    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
        timelineProvider(_roomId).overrideWith(
          () => _FixedTimelineNotifier(
            _roomId,
            TimelineData(timeline: timeline, version: 1),
          ),
        ),
        userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
      ],
    );
    addTearDown(container.dispose);

    final palette = AppBuiltinThemes.purple.light;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(palette),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                RightColumn(roomId: _roomId, maxAvailableWidth: 600),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // メンバー一覧表示中はリサイズハンドルを表示しない。
    expect(
      find.byKey(const ValueKey('thread-pane-resize-handle')),
      findsNothing,
    );

    // スレッドを開くとリサイズハンドルが表示され、左ドラッグで幅が広がる。
    container.read(navProvider.notifier).openThread(r'$root1');
    await tester.pumpAndSettle();

    // ヘッダーは [forum アイコン] [スレッド] ... [×] の並びで、アイコンはテーマ色に追従する。
    final forumIconFinder = find.descendant(
      of: find.byType(RightColumn),
      matching: find.byIcon(Icons.forum_outlined),
    );
    final titleFinder = find.descendant(
      of: find.byType(RightColumn),
      matching: find.text(l10n.chatThreads),
    );
    final closeIconFinder = find.descendant(
      of: find.byType(RightColumn),
      matching: find.byIcon(Icons.close),
    );
    expect(forumIconFinder, findsOneWidget);
    expect(titleFinder, findsOneWidget);
    expect(closeIconFinder, findsOneWidget);
    expect(tester.widget<Icon>(forumIconFinder).color, palette.accentBright);
    expect(
      tester.getCenter(forumIconFinder).dx,
      lessThan(tester.getTopLeft(titleFinder).dx),
    );
    expect(
      tester.getTopRight(titleFinder).dx,
      lessThanOrEqualTo(tester.getTopLeft(closeIconFinder).dx),
    );
    final rightColRect = tester.getRect(find.byType(RightColumn));
    expect(
      rightColRect.right - tester.getRect(closeIconFinder).right,
      inInclusiveRange(0, 32),
    );

    final handle = find.byKey(const ValueKey('thread-pane-resize-handle'));
    expect(handle, findsOneWidget);
    final beforeWidth = container.read(navProvider).threadPaneWidth;
    expect(beforeWidth, MvSize.threadPane);

    await tester.drag(handle, const Offset(-80, 0));
    await tester.pumpAndSettle();

    final afterWidth = container.read(navProvider).threadPaneWidth;
    expect(afterWidth, greaterThan(beforeWidth));
    expect(afterWidth, closeTo(beforeWidth + 80, 1.0));

    // ドラッグ途中にスレッドが閉じられた場合、未確定の _dragWidth が残留しない。
    final dragStart = tester.getCenter(handle);
    final gesture = await tester.startGesture(dragStart);
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();

    container.read(navProvider.notifier).closeThread();
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();

    container.read(navProvider.notifier).openThread(r'$root1');
    await tester.pumpAndSettle();
    expect(
      container.read(navProvider).threadPaneWidth,
      closeTo(afterWidth, 1.0),
    );
    final panelWidth =
        tester.getRect(find.byType(RightColumn)).width -
        kThreadPaneResizeHandleWidth;
    expect(panelWidth, closeTo(afterWidth, 1.0));
  });

  testWidgets(
    'TimelineList で /threads 一覧に載らない古いスレッドでも unsigned の latest_event からサマリーを表示する',
    (tester) async {
      final rootWithUnsigned = Event.fromJson({
        'event_id': r'$old_root',
        'type': EventTypes.Message,
        'sender': _alice,
        'origin_server_ts': 1000,
        'content': {'msgtype': MessageTypes.Text, 'body': '古いスレッドの親'},
        'unsigned': {
          'm.relations': {
            RelationshipTypes.thread: {
              'count': 0,
              'latest_event': {
                'event_id': r'$old_reply',
                'type': EventTypes.Message,
                'sender': _bob,
                'origin_server_ts': 2000,
                'content': {'msgtype': MessageTypes.Text, 'body': '古い返信'},
              },
            },
          },
        },
      }, room);
      final timeline = _MockTimeline();
      when(() => timeline.events).thenReturn([rootWithUnsigned]);
      when(() => timeline.room).thenReturn(room);
      when(() => timeline.canRequestHistory).thenReturn(false);
      when(() => timeline.aggregatedEvents).thenReturn({});
      when(() => client.userID).thenReturn(const UserId('@me:example.org'));
      when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);
      when(() => client.rooms).thenReturn([room]);
      when(() => client.accountData).thenReturn({});
      when(() => room.getLocalizedDisplayname()).thenReturn('general');
      when(() => room.membership).thenReturn(Membership.join);
      when(() => room.isSpace).thenReturn(false);
      when(() => room.states).thenReturn({});
      when(() => room.spaceParents).thenReturn(const []);
      when(() => room.spaceChildren).thenReturn(const []);
      when(() => room.encrypted).thenReturn(false);
      when(() => client.encryption).thenReturn(null);
      when(() => client.encryptionEnabled).thenReturn(false);
      when(() => room.canSendDefaultMessages).thenReturn(true);
      when(() => room.canSendEvent(any())).thenReturn(true);
      when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
      when(() => room.getState(any())).thenReturn(null);
      when(() => room.getState(any(), any())).thenReturn(null);
      when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
          timelineProvider(_roomId).overrideWith(
            () => _FixedTimelineNotifier(
              _roomId,
              TimelineData(timeline: timeline, version: 1),
            ),
          ),
          // /threads 1 ページ目に含まれないケースを模擬する。
          threadListProvider(_roomId).overrideWith(
            () => _FakeThreadListNotifier(
              const ThreadListState(items: <ThreadSummary>[]),
            ),
          ),
          userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(AppBuiltinThemes.green.dark),
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: TimelineList(roomId: _roomId)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('古いスレッドの親'), findsOneWidget);
      expect(find.text(l10n.chatThreadReplyCount(1)), findsOneWidget);
    },
  );

  testWidgets(
    'TimelineList は showThreadRepliesInTimeline でスレッド内返信のインライン表示を切り替えられる',
    (tester) async {
      final root = makeEvent(
        id: r'$root1',
        sender: _alice,
        ts: 1000,
        body: 'スレッド親のメッセージ',
      );
      final threadReply = makeEvent(
        id: r'$reply1',
        sender: _bob,
        ts: 2000,
        content: {
          'msgtype': MessageTypes.Text,
          'body': 'スレッド内の返信本文',
          'm.relates_to': {
            'rel_type': RelationshipTypes.thread,
            'event_id': r'$root1',
            'is_falling_back': true,
            'm.in_reply_to': {'event_id': r'$root1'},
          },
        },
      );
      final timeline = _MockTimeline();
      // Timeline.events は新しい順（index 0 が最新）。
      when(() => timeline.events).thenReturn([threadReply, root]);
      when(() => timeline.room).thenReturn(room);
      when(() => timeline.canRequestHistory).thenReturn(false);
      when(() => timeline.aggregatedEvents).thenReturn({});
      when(() => client.userID).thenReturn(const UserId('@me:example.org'));
      when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);
      when(() => client.rooms).thenReturn([room]);
      when(() => client.accountData).thenReturn({});
      when(() => room.isUnread).thenReturn(false);
      when(() => room.notificationCount).thenReturn(0);
      when(() => room.getLocalizedDisplayname()).thenReturn('general');
      when(() => room.membership).thenReturn(Membership.join);
      when(() => room.isSpace).thenReturn(false);
      when(() => room.states).thenReturn({});
      when(() => room.spaceParents).thenReturn(const []);
      when(() => room.spaceChildren).thenReturn(const []);
      when(() => room.encrypted).thenReturn(false);
      when(() => client.encryption).thenReturn(null);
      when(() => client.encryptionEnabled).thenReturn(false);
      when(() => room.canSendDefaultMessages).thenReturn(true);
      when(() => room.canSendEvent(any())).thenReturn(true);
      when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
      when(() => room.getState(any())).thenReturn(null);
      when(() => room.getState(any(), any())).thenReturn(null);
      when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));

      final container = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
          timelineProvider(_roomId).overrideWith(
            () => _FixedTimelineNotifier(
              _roomId,
              TimelineData(timeline: timeline, version: 1),
            ),
          ),
          threadListProvider(_roomId).overrideWith(
            () => _FakeThreadListNotifier(
              const ThreadListState(items: <ThreadSummary>[]),
            ),
          ),
          userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
        ],
      );
      addTearDown(container.dispose);

      final palette = AppBuiltinThemes.purple.light;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(palette),
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: TimelineList(roomId: _roomId)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 既定（true）でスレッド内の返信本文と元スレッドコンテキストが表示される。
      final senderFinder = find.text('Bob');
      final contextFinder = find.text(l10n.chatThreadReplyContext);
      final replyBodyFinder = find.text('スレッド内の返信本文');
      expect(find.text('スレッド親のメッセージ'), findsOneWidget);
      expect(replyBodyFinder, findsOneWidget);
      expect(contextFinder, findsOneWidget);
      // is_falling_back: true の通常返信プレビュー（↩）は重複表示しない。
      expect(find.textContaining('↩'), findsNothing);

      // 「スレッドの返信」コンテキストは送信者名の下・本文の上に配置される。
      expect(
        tester.getBottomLeft(senderFinder).dy,
        lessThanOrEqualTo(tester.getTopLeft(contextFinder).dy),
      );
      expect(
        tester.getBottomLeft(contextFinder).dy,
        lessThanOrEqualTo(tester.getTopLeft(replyBodyFinder).dy),
      );

      // スレッド関連アイコンとラベルはテーマカラーに追従する。
      for (final icon in tester.widgetList<Icon>(
        find.byIcon(Icons.forum_outlined),
      )) {
        expect(icon.color, palette.accentBright);
      }
      expect(
        tester.widget<Text>(contextFinder).style?.color,
        palette.accentText,
      );

      // スレッド元コンテキストをタップすると親スレッドが開き、その返信がフォーカスされる。
      await tester.tap(contextFinder);
      await tester.pump();
      expect(container.read(navProvider).threadRootId, r'$root1');
      expect(container.read(navProvider).threadFocusEventId, r'$reply1');
      expect(container.read(navProvider).rightPanel, RightPanel.thread);

      // フォーカスがクリアされたあとも同じ返信を押せば再びフォーカスされる。
      container.read(navProvider.notifier).clearThreadFocus();
      await tester.pump();
      await tester.tap(contextFinder);
      await tester.pump();
      expect(container.read(navProvider).threadFocusEventId, r'$reply1');

      // OFF にするとスレッド内返信は非表示になる（親メッセージのサマリーは残る）。
      await container
          .read(chatSettingsProvider.notifier)
          .change((c) => c.copyWith(showThreadRepliesInTimeline: false));
      await tester.pumpAndSettle();
      expect(replyBodyFinder, findsNothing);
      expect(contextFinder, findsNothing);
      expect(find.text(l10n.chatThreadReplyCount(1)), findsOneWidget);

      // ON に戻すとスレッド内返信は再び表示される。
      await container
          .read(chatSettingsProvider.notifier)
          .change((c) => c.copyWith(showThreadRepliesInTimeline: true));
      await tester.pumpAndSettle();
      expect(replyBodyFinder, findsOneWidget);
      expect(contextFinder, findsOneWidget);
    },
  );

  testWidgets('インラインスレッド返信の元コンテキストは削除済み・未復号・添付のみ・狭幅(320px)でも自然に描画される', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final redactedRoot = Event.fromJson({
      'event_id': r'$rootRedacted',
      'type': EventTypes.Message,
      'sender': _alice,
      'origin_server_ts': 1000,
      'content': const <String, Object?>{},
      'unsigned': {
        'redacted_because': {
          'event_id': r'$redact1',
          'type': EventTypes.Redaction,
          'sender': _alice,
          'origin_server_ts': 1500,
          'content': const <String, Object?>{},
        },
      },
    }, room);
    final encryptedRoot = Event.fromJson({
      'event_id': r'$rootEncrypted',
      'type': EventTypes.Encrypted,
      'sender': _alice,
      'origin_server_ts': 2000,
      'content': const <String, Object?>{'algorithm': 'm.megolm.v1.aes-sha2'},
    }, room);
    final attachmentRoot = Event.fromJson({
      'event_id': r'$rootAttachment',
      'type': EventTypes.Message,
      'sender': _alice,
      'origin_server_ts': 3000,
      'content': const <String, Object?>{
        'msgtype': MessageTypes.File,
        'body': '',
        'url': 'mxc://example.org/file1',
      },
    }, room);

    Event replyTo(String id, String rootId, int ts, String body) => makeEvent(
      id: id,
      sender: _bob,
      ts: ts,
      content: {
        'msgtype': MessageTypes.Text,
        'body': body,
        'm.relates_to': {
          'rel_type': RelationshipTypes.thread,
          'event_id': rootId,
          'is_falling_back': true,
          'm.in_reply_to': {'event_id': rootId},
        },
      },
    );

    final r1 = replyTo(r'$r1', r'$rootRedacted', 4000, '削除親への返信');
    final r2 = replyTo(r'$r2', r'$rootEncrypted', 5000, '暗号化親への返信');
    final r3 = replyTo(r'$r3', r'$rootAttachment', 6000, '添付親への返信');

    final timeline = _MockTimeline();
    when(() => timeline.events)
        .thenReturn([r3, r2, r1, attachmentRoot, encryptedRoot, redactedRoot]);
    when(() => timeline.room).thenReturn(room);
    when(() => timeline.canRequestHistory).thenReturn(false);
    when(() => timeline.aggregatedEvents).thenReturn({});
    when(() => client.userID).thenReturn(const UserId('@me:example.org'));
    when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);
    when(() => client.rooms).thenReturn([room]);
    when(() => client.accountData).thenReturn({});
    when(() => room.isUnread).thenReturn(false);
    when(() => room.notificationCount).thenReturn(0);
    when(() => room.getLocalizedDisplayname()).thenReturn('general');
    when(() => room.membership).thenReturn(Membership.join);
    when(() => room.isSpace).thenReturn(false);
    when(() => room.states).thenReturn({});
    when(() => room.spaceParents).thenReturn(const []);
    when(() => room.spaceChildren).thenReturn(const []);
    when(() => room.encrypted).thenReturn(false);
    when(() => client.encryption).thenReturn(null);
    when(() => client.encryptionEnabled).thenReturn(false);
    when(() => room.canSendDefaultMessages).thenReturn(true);
    when(() => room.canSendEvent(any())).thenReturn(true);
    when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
    when(() => room.getState(any())).thenReturn(null);
    when(() => room.getState(any(), any())).thenReturn(null);
    when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));

    SharedPreferences.setMockInitialValues({
      'chat_settings.v1':
          '{"sendKeyMode":"enter","showThreadRepliesInTimeline":true}',
    });

    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
        timelineProvider(_roomId).overrideWith(
          () => _FixedTimelineNotifier(
            _roomId,
            TimelineData(timeline: timeline, version: 1),
          ),
        ),
        threadListProvider(_roomId).overrideWith(
          () => _FakeThreadListNotifier(
            const ThreadListState(items: <ThreadSummary>[]),
          ),
        ),
        userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppBuiltinThemes.green.dark),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: TimelineList(roomId: _roomId)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining(l10n.chatMessageRedacted), findsAtLeast(1));
    expect(find.textContaining(l10n.chatMessageUndecryptable), findsAtLeast(1));
    expect(find.textContaining(l10n.chatThreadAttachment), findsOneWidget);
  });

  testWidgets(
    'MessageActionsHandler はインラインスレッド返信で親スレッドを開いて返信・編集対象を設定し、Composer が編集本文を初期反映する',
    (tester) async {
      const me = '@me:example.org';
      when(() => client.userID).thenReturn(const UserId(me));
      when(() => room.canSendDefaultMessages).thenReturn(true);
      when(() => room.canSendEvent(any())).thenReturn(true);
      when(() => room.getLocalizedDisplayname()).thenReturn('general');
      when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
      when(() => room.getState(any())).thenReturn(null);
      when(() => room.getState(any(), any())).thenReturn(null);
      when(() => room.states).thenReturn({});
      when(() => room.encrypted).thenReturn(false);
      when(() => client.encryption).thenReturn(null);
      when(() => client.encryptionEnabled).thenReturn(false);
      when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);

      final inlineReply = makeEvent(
        id: r'$replyMe',
        sender: me,
        ts: 2000,
        content: {
          'msgtype': MessageTypes.Text,
          'body': '編集したいスレッド返信',
          'm.relates_to': {
            'rel_type': RelationshipTypes.thread,
            'event_id': r'$root1',
            'is_falling_back': true,
            'm.in_reply_to': {'event_id': r'$root1'},
          },
        },
      );
      final timeline = _MockTimeline();
      when(() => timeline.events).thenReturn([inlineReply]);
      when(() => timeline.room).thenReturn(room);
      when(() => timeline.aggregatedEvents).thenReturn({});

      final container = ProviderContainer(
        overrides: [clientProvider.overrideWithValue(client)],
      );
      addTearDown(container.dispose);

      late MessageActionsHandler actions;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(AppBuiltinThemes.green.dark),
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  actions = MessageActionsHandler(ref, inlineReply, timeline);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      expect(actions.isInlineThreadReply, isTrue);
      expect(actions.canThread, isFalse);
      expect(actions.canReply, isTrue);
      expect(actions.canEdit, isTrue);

      actions.openThread();
      expect(container.read(navProvider).threadRootId, r'$root1');
      expect(container.read(navProvider).threadFocusEventId, r'$replyMe');
      expect(container.read(navProvider).rightPanel, RightPanel.thread);

      final threadComposerKey = composerKey(_roomId, r'$root1');
      actions.reply();
      expect(
        container.read(composerTargetProvider(threadComposerKey)).replyTo,
        same(inlineReply),
      );
      expect(container.read(navProvider).threadFocusEventId, r'$replyMe');

      actions.edit();
      expect(
        container.read(composerTargetProvider(threadComposerKey)).editing,
        same(inlineReply),
      );
      expect(container.read(navProvider).threadFocusEventId, r'$replyMe');

      // edit() 後にマウントされたスレッド用 Composer が本文を初期反映する。
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(AppBuiltinThemes.green.dark),
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Composer(room: room, threadRootId: r'$root1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, '編集したいスレッド返信');
    },
  );
}
