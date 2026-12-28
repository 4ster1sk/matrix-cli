// スレッド一覧プロバイダー（/threads 取得・フォールバック・ライブマージ）の単体テスト。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/chat/thread_list_provider.dart';
import 'package:sardry/features/chat/timeline_controller.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

class _MockTimeline extends Mock implements Timeline {}

class _MockEncryption extends Mock implements Encryption {}

const _roomId = '!room:example.org';
const _me = '@me:example.org';
const _alice = '@alice:example.org';
const _bob = '@bob:example.org';

class _FixedTimelineNotifier extends TimelineNotifier {
  _FixedTimelineNotifier(super.roomId, this._initial);
  final TimelineData _initial;

  @override
  Future<TimelineData> build() async => _initial;

  void emit(TimelineData data) => state = AsyncData(data);
}

void main() {
  late _MockClient client;
  late _MockRoom room;

  setUpAll(() {
    registerFallbackValue(Include.all);
    registerFallbackValue(const RoomId(_roomId));
    registerFallbackValue('');
    final fallbackRoom = _MockRoom();
    when(() => fallbackRoom.id).thenReturn(const RoomId(_roomId));
    registerFallbackValue(
      Event.fromJson({
        'event_id': r'$fallback',
        'type': EventTypes.Message,
        'content': {'msgtype': 'm.text', 'body': 'fallback'},
        'sender': _alice,
        'origin_server_ts': 1,
      }, fallbackRoom),
    );
  });

  setUp(() {
    client = _MockClient();
    room = _MockRoom();
    when(() => client.getRoomById(const RoomId(_roomId))).thenReturn(room);
    when(() => client.userID).thenReturn(const UserId(_me));
    when(() => client.encryption).thenReturn(null);
    when(() => room.id).thenReturn(const RoomId(_roomId));
    when(() => room.client).thenReturn(client);
  });

  MatrixEvent matrixEvent({
    required String id,
    required int ts,
    String type = EventTypes.Message,
    String sender = _alice,
    Map<String, Object?>? content,
    Map<String, Object?>? unsigned,
  }) => MatrixEvent.fromJson({
    'event_id': id,
    'type': type,
    'content': content ?? {'msgtype': 'm.text', 'body': 'msg $id'},
    'sender': sender,
    'origin_server_ts': ts,
    'unsigned': ?unsigned,
  });

  Map<String, Object?> latestJson(
    String id, {
    required int ts,
    String sender = _bob,
    String body = '最新の返信',
  }) => {
    'event_id': id,
    'type': EventTypes.Message,
    'content': {'msgtype': 'm.text', 'body': body},
    'sender': sender,
    'origin_server_ts': ts,
  };

  MatrixEvent threadRoot({
    required String id,
    required int ts,
    String sender = _alice,
    String body = 'スレッドのルート',
    int count = 1,
    bool participated = false,
    Map<String, Object?>? latest,
  }) => matrixEvent(
    id: id,
    ts: ts,
    sender: sender,
    content: {'msgtype': 'm.text', 'body': body},
    unsigned: {
      'm.relations': {
        'm.thread': {
          'count': count,
          'current_user_participated': participated,
          'latest_event': ?latest,
        },
      },
    },
  );

  Event realEvent({
    required String id,
    required int ts,
    String sender = _alice,
    String body = '本文',
    String type = EventTypes.Message,
    Map<String, Object?>? content,
  }) => Event.fromJson({
    'event_id': id,
    'type': type,
    'content': content ?? {'msgtype': 'm.text', 'body': body},
    'sender': sender,
    'origin_server_ts': ts,
  }, room);

  Event threadReply({
    required String rootId,
    required String id,
    required int ts,
    String sender = _bob,
    String body = '返信',
  }) => realEvent(
    id: id,
    ts: ts,
    sender: sender,
    body: body,
    content: {
      'msgtype': 'm.text',
      'body': body,
      'm.relates_to': {
        'rel_type': RelationshipTypes.thread,
        'event_id': rootId,
      },
    },
  );

  TimelineData timelineData(List<Event> events) {
    final timeline = _MockTimeline();
    when(() => timeline.events).thenReturn(events);
    when(() => timeline.room).thenReturn(room);
    when(() => timeline.canRequestHistory).thenReturn(false);
    return TimelineData(timeline: timeline, version: 1);
  }

  ProviderContainer makeContainer({required TimelineData timeline}) {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        clientProvider.overrideWithValue(client),
        timelineProvider(_roomId)
            .overrideWith(() => _FixedTimelineNotifier(_roomId, timeline)),
      ],
    );
    addTearDown(container.dispose);
    // autoDispose されないように購読しておく。
    final sub = container.listen(threadListProvider(_roomId), (_, _) {});
    addTearDown(sub.close);
    return container;
  }

  Future<void> stubThreadRoots(
    Future<GetThreadRootsResponse> Function(Invocation invocation) handler,
  ) async {
    when(
      () => client.getThreadRoots(
        const RoomId(_roomId),
        include: any(named: 'include'),
        limit: any(named: 'limit'),
        from: any(named: 'from'),
      ),
    ).thenAnswer(handler);
  }

  group('ThreadListNotifier', () {
    test('getThreadRoots の結果を変換して更新日時の降順に並べる', () async {
      final r1 = threadRoot(
        id: r'$r1',
        ts: 1000,
        count: 2,
        latest: latestJson(r'$l1', ts: 5000, body: '最新1'),
      );
      final r2 = threadRoot(
        id: r'$r2',
        ts: 2000,
        sender: _bob,
        count: 5,
        participated: true,
        latest: latestJson(r'$l2', ts: 7000, body: '最新2'),
      );
      await stubThreadRoots(
        (_) async =>
            GetThreadRootsResponse(chunk: [r1, r2], nextBatch: 'next-page'),
      );

      final container = makeContainer(timeline: timelineData(const []));
      final state = await container.read(threadListProvider(_roomId).future);

      expect(state.items.map((e) => e.rootEventId), [r'$r2', r'$r1']);
      expect(state.filter, ThreadListFilter.all);
      expect(state.usedLocalFallback, isFalse);
      expect(state.nextBatch, 'next-page');
      expect(state.hasMore, isTrue);

      final first = state.items.first;
      expect(first.rootEvent?.body, 'スレッドのルート');
      expect(first.replyCount, 5);
      expect(first.latestReply?.eventId, r'$l2');
      expect(first.latestReply?.body, '最新2');
      expect(first.lastUpdatedAt.millisecondsSinceEpoch, 7000);
      expect(first.currentUserParticipated, isTrue);

      final second = state.items.last;
      expect(second.replyCount, 2);
      expect(second.latestReply?.eventId, r'$l1');
      expect(second.lastUpdatedAt.millisecondsSinceEpoch, 5000);
      expect(second.currentUserParticipated, isFalse);

      verify(
        () => client.getThreadRoots(
          const RoomId(_roomId),
          include: Include.all,
          limit: 30,
        ),
      ).called(1);
    });

    test('loadMore で次ページを追加し setFilter でサーバーに再問い合わせする', () async {
      final a = threadRoot(
        id: r'$a',
        ts: 1000,
        count: 1,
        latest: latestJson(r'$la', ts: 5000),
      );
      final b = threadRoot(
        id: r'$b',
        ts: 2000,
        count: 1,
        latest: latestJson(r'$lb', ts: 4000),
      );
      final p = threadRoot(
        id: r'$p',
        ts: 3000,
        count: 3,
        participated: true,
        latest: latestJson(r'$lp', ts: 6000),
      );
      final calls = <({Include? include, String? from})>[];
      await stubThreadRoots((invocation) async {
        final include = invocation.namedArguments[#include] as Include?;
        final from = invocation.namedArguments[#from] as String?;
        calls.add((include: include, from: from));
        if (include == Include.participated) {
          return GetThreadRootsResponse(chunk: [p]);
        }
        if (from == null) {
          return GetThreadRootsResponse(chunk: [a], nextBatch: 'page2');
        }
        return GetThreadRootsResponse(chunk: [b]);
      });

      final container = makeContainer(timeline: timelineData(const []));
      var state = await container.read(threadListProvider(_roomId).future);
      expect(state.items.map((e) => e.rootEventId), [r'$a']);
      expect(state.nextBatch, 'page2');

      await container.read(threadListProvider(_roomId).notifier).loadMore();
      state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.items.map((e) => e.rootEventId), [r'$a', r'$b']);
      expect(state.nextBatch, isNull);
      expect(state.hasMore, isFalse);
      expect(state.loadingMore, isFalse);
      expect(calls.length, 2);
      expect(calls.last.from, 'page2');
      expect(calls.last.include, Include.all);

      await container
          .read(threadListProvider(_roomId).notifier)
          .setFilter(ThreadListFilter.participated);
      state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.filter, ThreadListFilter.participated);
      expect(state.items.map((e) => e.rootEventId), [r'$p']);
      expect(calls.length, 3);
      expect(calls.last.include, Include.participated);
      expect(calls.last.from, isNull);
    });

    test('E2EE の root と latest_event を復号し、復号失敗してもクラッシュしない', () async {
      final encryption = _MockEncryption();
      when(() => client.encryption).thenReturn(encryption);
      when(() => encryption.decryptRoomEvent(any())).thenAnswer((
        invocation,
      ) async {
        final event = invocation.positionalArguments.first as Event;
        return switch (event.eventId) {
          r'$encRoot' => realEvent(id: r'$encRoot', ts: 1000, body: '復号ルート'),
          r'$encLatest' => realEvent(
            id: r'$encLatest',
            ts: 6000,
            sender: _bob,
            body: '復号返信',
          ),
          _ => throw StateError('decrypt failed'),
        };
      });
      final encryptedContent = {
        'algorithm': 'm.megolm.v1.aes-sha2',
        'ciphertext': 'cipher',
        'sender_key': 'key',
        'device_id': 'DEV',
        'session_id': 'session',
      };
      final encRoot = matrixEvent(
        id: r'$encRoot',
        ts: 1000,
        type: EventTypes.Encrypted,
        content: encryptedContent,
        unsigned: {
          'm.relations': {
            'm.thread': {
              'count': 1,
              'current_user_participated': false,
              'latest_event': {
                'event_id': r'$encLatest',
                'type': EventTypes.Encrypted,
                'content': encryptedContent,
                'sender': _bob,
                'origin_server_ts': 6000,
              },
            },
          },
        },
      );
      final failRoot = matrixEvent(
        id: r'$failRoot',
        ts: 2000,
        type: EventTypes.Encrypted,
        content: encryptedContent,
        unsigned: {
          'm.relations': {
            'm.thread': {
              'count': 1,
              'current_user_participated': false,
              'latest_event': {
                'event_id': r'$failLatest',
                'type': EventTypes.Encrypted,
                'content': encryptedContent,
                'sender': _bob,
                'origin_server_ts': 3000,
              },
            },
          },
        },
      );
      await stubThreadRoots(
        (_) async => GetThreadRootsResponse(chunk: [encRoot, failRoot]),
      );

      final container = makeContainer(timeline: timelineData(const []));
      final state = await container.read(threadListProvider(_roomId).future);

      expect(state.items.map((e) => e.rootEventId), [
        r'$encRoot',
        r'$failRoot',
      ]);
      expect(state.items.first.rootEvent?.body, '復号ルート');
      expect(state.items.first.latestReply?.body, '復号返信');
      expect(state.items.last.rootEvent?.type, EventTypes.Encrypted);
      expect(state.items.last.latestReply?.type, EventTypes.Encrypted);
    });

    test('未対応の /threads は timeline の threadReplies にフォールバックする', () async {
      await stubThreadRoots((_) async {
        throw MatrixException.fromJson({
          'errcode': 'M_UNRECOGNIZED',
          'error': 'unrecognized',
        });
      });
      final timeline = timelineData([
        realEvent(id: r'$root1', ts: 1000, sender: _alice, body: 'ルート1'),
        threadReply(
          rootId: r'$root1',
          id: r'$rep1',
          ts: 3000,
          sender: _bob,
          body: '返信1',
        ),
        threadReply(
          rootId: r'$root1',
          id: r'$rep2',
          ts: 4000,
          sender: _me,
          body: '返信2',
        ),
        realEvent(id: r'$root2', ts: 500, sender: _bob, body: 'ルート2'),
        threadReply(
          rootId: r'$root2',
          id: r'$rep3',
          ts: 2000,
          sender: _alice,
          body: '返信3',
        ),
      ]);

      final container = makeContainer(timeline: timeline);
      final state = await container.read(threadListProvider(_roomId).future);

      expect(state.usedLocalFallback, isTrue);
      expect(state.hasMore, isFalse);
      expect(state.items.map((e) => e.rootEventId), [r'$root1', r'$root2']);
      final first = state.items.first;
      expect(first.rootEvent?.body, 'ルート1');
      expect(first.replyCount, 2);
      expect(first.latestReply?.eventId, r'$rep2');
      expect(first.currentUserParticipated, isTrue);
      final second = state.items.last;
      expect(second.replyCount, 1);
      expect(second.latestReply?.eventId, r'$rep3');
      expect(second.currentUserParticipated, isFalse);

      await container
          .read(threadListProvider(_roomId).notifier)
          .setFilter(ThreadListFilter.participated);
      final filtered = container.read(threadListProvider(_roomId)).requireValue;
      expect(filtered.usedLocalFallback, isTrue);
      expect(filtered.filter, ThreadListFilter.participated);
      expect(filtered.items.map((e) => e.rootEventId), [r'$root1']);
    });

    test('HTTP 404 の /threads もローカルフォールバックする', () async {
      await stubThreadRoots((_) async {
        throw MatrixException(
          http.Response('{"errcode":"M_NOT_FOUND","error":"not found"}', 404),
        );
      });
      final timeline = timelineData([
        realEvent(id: r'$root1', ts: 1000),
        threadReply(rootId: r'$root1', id: r'$rep1', ts: 2000),
      ]);

      final container = makeContainer(timeline: timeline);
      final state = await container.read(threadListProvider(_roomId).future);
      expect(state.usedLocalFallback, isTrue);
      expect(state.items.single.rootEventId, r'$root1');
    });

    test('未対応以外のエラーはローカルデータがなければエラー状態にする', () async {
      await stubThreadRoots((_) async {
        throw MatrixException.fromJson({
          'errcode': 'M_FORBIDDEN',
          'error': 'forbidden',
        });
      });
      final container = makeContainer(timeline: timelineData(const []));

      await expectLater(
        container.read(threadListProvider(_roomId).future),
        throwsA(isA<MatrixException>()),
      );
      expect(container.read(threadListProvider(_roomId)).hasError, isTrue);
    });

    test('タイムラインに届いた新しい返信をライブマージする', () async {
      final serverRoot = threadRoot(
        id: r'$root',
        ts: 1000,
        count: 1,
        latest: latestJson(r'$oldReply', ts: 1000),
      );
      await stubThreadRoots(
        (_) async => GetThreadRootsResponse(chunk: [serverRoot]),
      );
      final initialTimeline = timelineData([
        realEvent(id: r'$root', ts: 1000),
        threadReply(rootId: r'$root', id: r'$oldReply', ts: 1000),
      ]);

      final container = makeContainer(timeline: initialTimeline);
      var state = await container.read(threadListProvider(_roomId).future);
      expect(state.items.single.replyCount, 1);
      expect(state.items.single.latestReply?.eventId, r'$oldReply');
      expect(state.items.single.currentUserParticipated, isFalse);

      final newReply = threadReply(
        rootId: r'$root',
        id: r'$newReply',
        ts: 9000,
        sender: _me,
        body: '新しい返信',
      );
      final timelineNotifier = container.read(
        timelineProvider(_roomId).notifier,
      ) as _FixedTimelineNotifier;
      timelineNotifier.emit(
        timelineData([
          realEvent(id: r'$root', ts: 1000),
          threadReply(rootId: r'$root', id: r'$oldReply', ts: 1000),
          newReply,
        ]),
      );
      await container.pump();

      state = container.read(threadListProvider(_roomId)).requireValue;
      final summary = state.items.single;
      expect(summary.replyCount, 2);
      expect(summary.latestReply?.eventId, r'$newReply');
      expect(summary.lastUpdatedAt.millisecondsSinceEpoch, 9000);
      expect(summary.currentUserParticipated, isTrue);
    });

    test('ライブマージは冪等で、タイムライン再通知・履歴追加・返信削除でもサーバー基準と整合する', () async {
      final serverRoot = threadRoot(
        id: r'$root',
        ts: 1000,
        count: 5,
        latest: latestJson(r'$r5', ts: 5000, body: 'サーバー最新'),
      );
      await stubThreadRoots(
        (_) async => GetThreadRootsResponse(chunk: [serverRoot]),
      );
      final rootEvent = realEvent(id: r'$root', ts: 1000);
      final r6 = threadReply(
        rootId: r'$root',
        id: r'$r6',
        ts: 6000,
        body: 'r6',
      );
      final r7 = threadReply(
        rootId: r'$root',
        id: r'$r7',
        ts: 7000,
        body: 'r7',
      );

      final container = makeContainer(timeline: timelineData([rootEvent, r7]));
      var state = await container.read(threadListProvider(_roomId).future);
      expect(state.items.single.replyCount, 6);
      expect(state.items.single.latestReply?.eventId, r'$r7');

      final timelineNotifier = container.read(
        timelineProvider(_roomId).notifier,
      ) as _FixedTimelineNotifier;

      // 同じタイムラインを再通知しても二重加算されない。
      timelineNotifier.emit(timelineData([rootEvent, r7]));
      await container.pump();
      state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.items.single.replyCount, 6);

      // 履歴読み込みで r5 より新しい r6 が途中に入った場合、サーバー基準から 5 + 2 = 7 件になる。
      timelineNotifier.emit(timelineData([rootEvent, r6, r7]));
      await container.pump();
      state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.items.single.replyCount, 7);
      expect(state.items.single.latestReply?.eventId, r'$r7');

      // ローカル返信が取り消された（タイムラインから消えた）場合はサーバー基準へ戻る。
      timelineNotifier.emit(timelineData([rootEvent]));
      await container.pump();
      state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.items.single.replyCount, 5);
      expect(state.items.single.latestReply?.eventId, r'$r5');
    });

    test('build 実行中に setFilter を呼んでも古い応答がローディングや新フィルター結果を上書きしない', () async {
      final firstCompleter = Completer<GetThreadRootsResponse>();
      final secondCompleter = Completer<GetThreadRootsResponse>();
      var callCount = 0;
      await stubThreadRoots((invocation) {
        callCount++;
        return callCount == 1 ? firstCompleter.future : secondCompleter.future;
      });

      final container = makeContainer(timeline: timelineData(const []));
      // build() が最初の getThreadRoots を開始するまで進める。
      await Future<void>.delayed(Duration.zero);

      final setFilterFuture = container
          .read(threadListProvider(_roomId).notifier)
          .setFilter(ThreadListFilter.participated);

      // 古い build() 側のリクエストが先に完了しても AsyncLoading のまま。
      firstCompleter.complete(
        GetThreadRootsResponse(
          chunk: [
            threadRoot(
              id: r'$allOnly',
              ts: 1000,
              count: 1,
              latest: latestJson(r'$l1', ts: 2000),
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(threadListProvider(_roomId)).isLoading, isTrue);

      // 新しい setFilter 側のリクエストが完了したら、その結果が反映される。
      secondCompleter.complete(
        GetThreadRootsResponse(
          chunk: [
            threadRoot(
              id: r'$part',
              ts: 1000,
              count: 2,
              participated: true,
              latest: latestJson(r'$l2', ts: 3000),
            ),
          ],
        ),
      );
      await setFilterFuture;
      final state = await container.read(threadListProvider(_roomId).future);
      expect(state.filter, ThreadListFilter.participated);
      expect(state.items.map((e) => e.rootEventId), [r'$part']);
    });

    test('build 実行中の setFilter が失敗しても古い build 完了でエラーを上書きしない', () async {
      final firstCompleter = Completer<GetThreadRootsResponse>();
      final secondCompleter = Completer<GetThreadRootsResponse>();
      var callCount = 0;
      await stubThreadRoots((_) {
        callCount++;
        return callCount == 1 ? firstCompleter.future : secondCompleter.future;
      });

      final container = makeContainer(timeline: timelineData(const []));
      await Future<void>.delayed(Duration.zero);

      final setFilterFuture = container
          .read(threadListProvider(_roomId).notifier)
          .setFilter(ThreadListFilter.participated);

      secondCompleter.completeError(
        MatrixException.fromJson({
          'errcode': 'M_FORBIDDEN',
          'error': 'forbidden',
        }),
      );
      await setFilterFuture;
      expect(container.read(threadListProvider(_roomId)).hasError, isTrue);

      firstCompleter.complete(GetThreadRootsResponse(chunk: const []));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(threadListProvider(_roomId)).hasError, isTrue);
    });

    test('loadMore 実行中に setFilter されると古い loadMore 応答やエラーを無視する', () async {
      final loadMoreCompleter = Completer<GetThreadRootsResponse>();
      await stubThreadRoots((invocation) async {
        final include = invocation.namedArguments[#include] as Include?;
        final from = invocation.namedArguments[#from] as String?;
        if (include == Include.participated) {
          return GetThreadRootsResponse(
            chunk: [
              threadRoot(
                id: r'$part',
                ts: 1000,
                count: 1,
                participated: true,
                latest: latestJson(r'$lp', ts: 4000),
              ),
            ],
          );
        }
        if (from == 'p2') return loadMoreCompleter.future;
        return GetThreadRootsResponse(
          chunk: [
            threadRoot(
              id: r'$first',
              ts: 1000,
              count: 1,
              latest: latestJson(r'$l1', ts: 2000),
            ),
          ],
          nextBatch: 'p2',
        );
      });

      final container = makeContainer(timeline: timelineData(const []));
      await container.read(threadListProvider(_roomId).future);

      final loadMoreFuture = container
          .read(threadListProvider(_roomId).notifier)
          .loadMore();
      await container
          .read(threadListProvider(_roomId).notifier)
          .setFilter(ThreadListFilter.participated);

      loadMoreCompleter.completeError(StateError('stale loadMore failure'));
      await loadMoreFuture;

      final state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.filter, ThreadListFilter.participated);
      expect(state.items.map((e) => e.rootEventId), [r'$part']);
      expect(state.loadMoreError, isNull);
    });

    test('loadMore で空文字や同一の nextBatch が返ったら hasMore を false にする', () async {
      await stubThreadRoots((invocation) async {
        final from = invocation.namedArguments[#from] as String?;
        if (from == null) {
          return GetThreadRootsResponse(
            chunk: [
              threadRoot(
                id: r'$a',
                ts: 1000,
                count: 1,
                latest: latestJson(r'$la', ts: 2000),
              ),
            ],
            nextBatch: 'same-token',
          );
        }
        return GetThreadRootsResponse(chunk: const [], nextBatch: 'same-token');
      });

      final container = makeContainer(timeline: timelineData(const []));
      var state = await container.read(threadListProvider(_roomId).future);
      expect(state.hasMore, isTrue);

      await container.read(threadListProvider(_roomId).notifier).loadMore();
      state = container.read(threadListProvider(_roomId)).requireValue;
      expect(state.hasMore, isFalse);
      expect(state.nextBatch, isNull);
    });
  });

  group('mergeThreadSummariesWithTimeline', () {
    test('更新日時が同じなら rootEventId 昇順に並べ、参加中で絞り込む', () {
      final at = DateTime.fromMillisecondsSinceEpoch(5000, isUtc: true);
      ThreadSummary item(String id, {bool participated = false}) =>
          ThreadSummary(
            rootEventId: id,
            rootEvent: null,
            replyCount: 1,
            latestReply: null,
            lastUpdatedAt: at,
            currentUserParticipated: participated,
          );

      final merged = mergeThreadSummariesWithTimeline([
        item(r'$b'),
        item(r'$a'),
        item(r'$c', participated: true),
      ], const {});
      expect(merged.map((e) => e.rootEventId), [r'$a', r'$b', r'$c']);

      final participated = mergeThreadSummariesWithTimeline(
        [item(r'$b'), item(r'$a'), item(r'$c', participated: true)],
        const {},
        filter: ThreadListFilter.participated,
      );
      expect(participated.map((e) => e.rootEventId), [r'$c']);
    });

    test('タイムラインだけにあるスレッドの root を timelineEvents から補う', () {
      final root = realEvent(id: r'$root', ts: 1000, body: 'ルート');
      final reply = threadReply(
        rootId: r'$root',
        id: r'$reply',
        ts: 4000,
        sender: _me,
      );
      final merged = mergeThreadSummariesWithTimeline(
        const [],
        {
          r'$root': [reply],
        },
        timelineEvents: [root],
        currentUserId: _me,
      );

      final summary = merged.single;
      expect(summary.rootEvent?.eventId, r'$root');
      expect(summary.replyCount, 1);
      expect(summary.latestReply?.eventId, r'$reply');
      expect(summary.currentUserParticipated, isTrue);
      expect(summary.lastUpdatedAt.millisecondsSinceEpoch, 4000);
    });

    test('サーバー最新返信と同一タイムスタンプの新しい返信を正確にカウント・更新する', () {
      final serverLatest = threadReply(
        rootId: r'$root',
        id: r'$r5',
        ts: 5000,
        body: 'r5',
      );
      final server = ThreadSummary(
        rootEventId: r'$root',
        rootEvent: realEvent(id: r'$root', ts: 1000),
        replyCount: 5,
        latestReply: serverLatest,
        lastUpdatedAt: serverLatest.originServerTs,
        currentUserParticipated: false,
      );
      final olderSameTs = threadReply(
        rootId: r'$root',
        id: r'$r4',
        ts: 5000,
        body: 'r4',
      );
      final newerSameTs = threadReply(
        rootId: r'$root',
        id: r'$r6',
        ts: 5000,
        sender: _me,
        body: 'r6',
      );

      // serverLatest が含まれる場合はそれより後ろの返信だけを新規として数える。
      final mergedWithBase = mergeThreadSummariesWithTimeline(
        [server],
        {
          r'$root': [olderSameTs, serverLatest, newerSameTs],
        },
        currentUserId: _me,
      );
      expect(mergedWithBase.single.replyCount, 6);
      expect(mergedWithBase.single.latestReply?.eventId, r'$r6');
      expect(mergedWithBase.single.currentUserParticipated, isTrue);

      // serverLatest がローカルに無くても同一タイムスタンプ別 eventId を反映する。
      final mergedWithoutBase = mergeThreadSummariesWithTimeline(
        [server],
        {
          r'$root': [newerSameTs],
        },
        currentUserId: _me,
      );
      expect(mergedWithoutBase.single.replyCount, 6);
      expect(mergedWithoutBase.single.latestReply?.eventId, r'$r6');
    });

    test('redacted なローカル返信は除外し、未復号返信はスレッド返信として保持する', () {
      final redactedReply = Event.fromJson({
        'event_id': r'$redacted',
        'type': EventTypes.Message,
        'sender': _bob,
        'origin_server_ts': 4000,
        'content': {
          'm.relates_to': {
            'rel_type': RelationshipTypes.thread,
            'event_id': r'$onlyRedacted',
          },
        },
        'unsigned': {
          'redacted_because': {
            'event_id': r'$redactEv',
            'type': EventTypes.Message,
            'sender': _bob,
            'origin_server_ts': 4100,
            'content': <String, Object?>{},
          },
        },
      }, room);
      final encryptedReply = realEvent(
        id: r'$encReply',
        ts: 5000,
        sender: _bob,
        type: EventTypes.Encrypted,
        content: {
          'algorithm': 'm.megolm.v1.aes-sha2',
          'ciphertext': 'cipher',
          'sender_key': 'key',
          'device_id': 'DEV',
          'session_id': 'sess',
          'm.relates_to': {
            'rel_type': RelationshipTypes.thread,
            'event_id': r'$encThread',
          },
        },
      );

      final merged = mergeThreadSummariesWithTimeline(const [], {
        r'$onlyRedacted': [redactedReply],
        r'$encThread': [encryptedReply],
      }, currentUserId: _me);

      expect(merged.map((e) => e.rootEventId), [r'$encThread']);
      expect(merged.single.replyCount, 1);
      expect(merged.single.latestReply?.eventId, r'$encReply');
    });
  });
}
