// スレッド一覧ビューの表示・操作テスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/app/widgets/mv_avatar.dart';
import 'package:sardry/features/chat/thread_list_provider.dart';
import 'package:sardry/features/chat/thread_list_view.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

const _roomId = '!room:example.org';
const _alice = '@alice:example.org';
const _bob = '@bob:example.org';

class _FakeThreadListNotifier extends ThreadListNotifier {
  _FakeThreadListNotifier(this._initial, {this.error}) : super(_roomId);

  final ThreadListState _initial;
  final Object? error;
  final filterCalls = <ThreadListFilter>[];
  int refreshCalls = 0;
  int loadMoreCalls = 0;

  @override
  Future<ThreadListState> build() async {
    if (error != null) throw error!;
    return _initial;
  }

  @override
  Future<void> setFilter(ThreadListFilter filter) async {
    filterCalls.add(filter);
    final current = state.value ?? _initial;
    state = AsyncData(
      current.copyWith(
        filter: filter,
        items: filter == ThreadListFilter.all
            ? _initial.items
            : const <ThreadSummary>[],
      ),
    );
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
          theme: buildAppTheme(AppBuiltinThemes.green.dark),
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
      filter: ThreadListFilter.all,
    );

    await pumpView(tester, notifier: _FakeThreadListNotifier(state));

    expect(find.text(l10n.chatThreads), findsOneWidget);
    expect(find.text(l10n.chatThreadsFilterAll), findsOneWidget);
    expect(find.text(l10n.chatThreadsFilterParticipated), findsOneWidget);
    expect(find.byTooltip(l10n.chatThreadsRefresh), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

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
      filter: ThreadListFilter.all,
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
      filter: ThreadListFilter.all,
    );
    final container = await pumpView(
      tester,
      notifier: _FakeThreadListNotifier(state),
    );

    await tester.tap(find.byKey(const ValueKey(r'thread-card:$root1')));
    await tester.pump();

    final nav = container.read(navProvider);
    expect(nav.threadRootId, r'$root1');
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
      filter: ThreadListFilter.all,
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

  testWidgets('絞り込みの切り替えと空表示・更新ボタンが動作する', (tester) async {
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
        filter: ThreadListFilter.all,
      ),
    );
    await pumpView(tester, notifier: notifier);

    await tester.tap(find.byTooltip(l10n.chatThreadsRefresh));
    await tester.pump();
    expect(notifier.refreshCalls, 1);

    await tester.tap(find.byKey(const ValueKey('threads-filter:participated')));
    await tester.pumpAndSettle();
    expect(notifier.filterCalls, [ThreadListFilter.participated]);
    expect(find.text(l10n.chatThreadsEmptyParticipated), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('threads-filter:all')));
    await tester.pumpAndSettle();
    expect(notifier.filterCalls, [
      ThreadListFilter.participated,
      ThreadListFilter.all,
    ]);
    expect(find.text('ルートの本文'), findsOneWidget);
  });

  testWidgets('スレッドがないときはフィルター別の空表示を出す', (tester) async {
    await pumpView(
      tester,
      notifier: _FakeThreadListNotifier(
        const ThreadListState(items: [], filter: ThreadListFilter.all),
      ),
    );

    expect(find.text(l10n.chatThreadsEmptyAll), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('読み込みエラー時にメッセージと再試行ボタンを表示する', (tester) async {
    final notifier = _FakeThreadListNotifier(
      const ThreadListState(items: [], filter: ThreadListFilter.all),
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
      ThreadListState(
        items: items,
        filter: ThreadListFilter.all,
        nextBatch: 'next',
      ),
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
      filter: ThreadListFilter.all,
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
        filter: ThreadListFilter.all,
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
}
