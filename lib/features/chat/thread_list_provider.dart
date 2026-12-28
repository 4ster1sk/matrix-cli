// ルーム内のスレッド一覧（/threads エンドポイント + ローカルタイムラインの返信）。

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';

import '../../core/client_manager.dart';
import '../../core/logging.dart';
import 'timeline_controller.dart';

/// スレッド一覧の絞り込み条件。
enum ThreadListFilter { all, participated }

/// スレッド一覧の 1 件分。
@immutable
class ThreadSummary {
  const ThreadSummary({
    required this.rootEventId,
    required this.rootEvent,
    required this.replyCount,
    required this.latestReply,
    required this.lastUpdatedAt,
    required this.currentUserParticipated,
  });

  final String rootEventId;
  final Event? rootEvent;
  final int replyCount;
  final Event? latestReply;
  final DateTime lastUpdatedAt;
  final bool currentUserParticipated;
}

/// スレッド一覧の読み込み状態。
@immutable
class ThreadListState {
  const ThreadListState({
    required this.items,
    required this.filter,
    this.nextBatch,
    this.loadingMore = false,
    this.usedLocalFallback = false,
    this.loadMoreError,
  });

  final List<ThreadSummary> items;
  final ThreadListFilter filter;
  final String? nextBatch;
  final bool loadingMore;

  /// /threads が使えないときにタイムラインの返信から組み立てたか。
  final bool usedLocalFallback;
  final String? loadMoreError;

  bool get hasMore => nextBatch != null;

  static const _unset = Object();

  ThreadListState copyWith({
    List<ThreadSummary>? items,
    ThreadListFilter? filter,
    Object? nextBatch = _unset,
    bool? loadingMore,
    bool? usedLocalFallback,
    Object? loadMoreError = _unset,
  }) => ThreadListState(
    items: items ?? this.items,
    filter: filter ?? this.filter,
    nextBatch: identical(nextBatch, _unset)
        ? this.nextBatch
        : nextBatch as String?,
    loadingMore: loadingMore ?? this.loadingMore,
    usedLocalFallback: usedLocalFallback ?? this.usedLocalFallback,
    loadMoreError: identical(loadMoreError, _unset)
        ? this.loadMoreError
        : loadMoreError as String?,
  );
}

const _pageSize = 30;

bool _isUnsupportedThreadsError(Object error) {
  if (error is UnsupportedError || error is UnimplementedError) return true;
  if (error is! MatrixException) return false;
  final status = error.response?.statusCode;
  if (status == 404 || status == 405 || status == 501) return true;
  return error.errcode == 'M_UNRECOGNIZED';
}

bool _participated(Event? root, List<Event> replies, String? currentUserId) {
  if (currentUserId == null) return false;
  if (root?.senderId == currentUserId) return true;
  return replies.any((e) => e.senderId == currentUserId);
}

DateTime _fallbackTime(Event? root, List<Event> replies) {
  if (replies.isNotEmpty) return replies.last.originServerTs;
  if (root != null) return root.originServerTs;
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

List<Event> _normalizeLocalReplies(List<Event> localReplies) {
  final byId = <String, ({int index, Event event})>{};
  for (var i = 0; i < localReplies.length; i++) {
    final e = localReplies[i];
    if (e.redacted) continue;
    byId[e.eventId] = (index: i, event: e);
  }
  final entries = byId.values.toList()
    ..sort((a, b) {
      final byTime = a.event.originServerTs.compareTo(b.event.originServerTs);
      if (byTime != 0) return byTime;
      return a.index.compareTo(b.index);
    });
  return [for (final entry in entries) entry.event];
}

ThreadSummary _mergeOne(
  ThreadSummary server,
  List<Event> localReplies,
  String? currentUserId,
) {
  final sorted = _normalizeLocalReplies(localReplies);
  if (sorted.isEmpty) return server;
  final serverLatest = server.latestReply;
  final List<Event> newer;
  if (serverLatest == null) {
    newer = sorted;
  } else {
    final serverLatestIndex = sorted.indexWhere(
      (e) => e.eventId == serverLatest.eventId,
    );
    if (serverLatestIndex >= 0) {
      newer = sorted.sublist(serverLatestIndex + 1);
    } else {
      newer = sorted
          .where(
            (e) =>
                e.originServerTs.isAfter(serverLatest.originServerTs) ||
                (e.originServerTs.isAtSameMomentAs(
                      serverLatest.originServerTs,
                    ) &&
                    e.eventId != serverLatest.eventId),
          )
          .toList();
    }
  }
  final latest = newer.isNotEmpty ? newer.last : (serverLatest ?? sorted.last);
  final replyCount = [
    server.replyCount + newer.length,
    sorted.length,
  ].reduce((a, b) => a > b ? a : b);
  final lastUpdatedAt = latest.originServerTs.isAfter(server.lastUpdatedAt)
      ? latest.originServerTs
      : server.lastUpdatedAt;
  final participated =
      server.currentUserParticipated ||
      _participated(server.rootEvent, sorted, currentUserId);
  return ThreadSummary(
    rootEventId: server.rootEventId,
    rootEvent: server.rootEvent,
    replyCount: replyCount,
    latestReply: latest,
    lastUpdatedAt: lastUpdatedAt,
    currentUserParticipated: participated,
  );
}

/// サーバーから取得したスレッド一覧と、タイムラインに届いている返信を統合する。
///
/// 新しい返信を反映し、`lastUpdatedAt` の降順（同時刻は `rootEventId` 昇順）で並べる。
/// タイムラインにだけ存在するスレッドも一覧へ追加する。
List<ThreadSummary> mergeThreadSummariesWithTimeline(
  List<ThreadSummary> summaries,
  Map<String, List<Event>> threadReplies, {
  Iterable<Event> timelineEvents = const [],
  String? currentUserId,
  ThreadListFilter filter = ThreadListFilter.all,
}) {
  final byRoot = <String, ThreadSummary>{};
  for (final summary in summaries) {
    byRoot[summary.rootEventId] = _mergeOne(
      summary,
      threadReplies[summary.rootEventId] ?? const [],
      currentUserId,
    );
  }
  final eventList = timelineEvents.toList(growable: false);
  for (final entry in threadReplies.entries) {
    if (byRoot.containsKey(entry.key)) continue;
    final sorted = _normalizeLocalReplies(entry.value);
    if (sorted.isEmpty) continue;
    Event? root;
    for (final e in eventList) {
      if (e.eventId == entry.key) {
        root = e;
        break;
      }
    }
    final latest = sorted.last;
    byRoot[entry.key] = ThreadSummary(
      rootEventId: entry.key,
      rootEvent: root,
      replyCount: sorted.length,
      latestReply: latest,
      lastUpdatedAt: _fallbackTime(root, sorted),
      currentUserParticipated: _participated(root, sorted, currentUserId),
    );
  }
  final items =
      byRoot.values
          .where(
            (s) => filter == ThreadListFilter.all || s.currentUserParticipated,
          )
          .toList()
        ..sort((a, b) {
          final byTime = b.lastUpdatedAt.compareTo(a.lastUpdatedAt);
          if (byTime != 0) return byTime;
          return a.rootEventId.compareTo(b.rootEventId);
        });
  return List<ThreadSummary>.unmodifiable(items);
}

class ThreadListNotifier extends AsyncNotifier<ThreadListState> {
  ThreadListNotifier(this.roomId);
  final String roomId;

  ThreadListFilter _filter = ThreadListFilter.all;
  int _generation = 0;

  /// サーバーから取得済みの未マージのスレッド概要（ライブマージを冪等にするため保持）。
  final Map<String, ThreadSummary> _serverSummaries = <String, ThreadSummary>{};

  /// 現在進行中の先頭ページ取得（`build()` 実行中の `setFilter` / `refresh` 競合を解決する）。
  Future<ThreadListState?>? _activeFetch;

  @override
  Future<ThreadListState> build() async {
    final client = ref.watch(clientProvider);
    final generation = ++_generation;
    _serverSummaries.clear();
    ref.listen<AsyncValue<TimelineData>>(timelineProvider(roomId), (
      prev,
      next,
    ) {
      _onTimelineChanged(next.value);
    });
    final initial = _fetchFirstPage(
      client: client,
      filter: _filter,
      generation: generation,
    );
    _activeFetch = initial;
    var result = await initial;
    while (ref.mounted && result == null) {
      final active = _activeFetch;
      if (active == null) break;
      final activeGen = _generation;
      try {
        result = await active;
      } catch (_) {
        if (!ref.mounted || activeGen != _generation) continue;
        rethrow;
      }
      if (result == null && identical(active, _activeFetch)) break;
    }
    if (!ref.mounted) {
      return ThreadListState(items: const [], filter: _filter);
    }
    return result ??
        state.value ??
        ThreadListState(items: const [], filter: _filter);
  }

  void _onTimelineChanged(TimelineData? data) {
    if (!ref.mounted) return;
    final current = state.value;
    if (data == null || current == null) return;
    final client = ref.read(clientProvider);
    final merged = mergeThreadSummariesWithTimeline(
      _serverSummaries.values.toList(growable: false),
      data.threadReplies,
      timelineEvents: data.timeline.events,
      currentUserId: client.userID,
      filter: current.filter,
    );
    state = AsyncData(current.copyWith(items: merged));
  }

  Include _includeFor(ThreadListFilter filter) => switch (filter) {
    ThreadListFilter.all => Include.all,
    ThreadListFilter.participated => Include.participated,
  };

  Future<Event?> _decodeEvent(
    Client client,
    Room room,
    MatrixEvent m, {
    required int generation,
  }) async {
    try {
      var e = Event.fromMatrixEvent(m, room);
      if (e.type == EventTypes.Encrypted && client.encryption != null) {
        try {
          e = await client.encryption!.decryptRoomEvent(e);
        } catch (err) {
          log('chat').fine('スレッドのイベントを復号できません: $err');
        }
        if (!ref.mounted || generation != _generation) return null;
      }
      return e;
    } catch (err) {
      log('chat').fine('スレッドのイベントを解釈できません: $err');
      return null;
    }
  }

  Future<Event?> _decodeLatestEvent(
    Client client,
    Room room,
    Map<String, Object?> json, {
    required int generation,
  }) async {
    try {
      final m = MatrixEvent.fromJson(json);
      return await _decodeEvent(client, room, m, generation: generation);
    } catch (err) {
      log('chat').fine('スレッドの最新返信を解釈できません: $err');
      return null;
    }
  }

  Future<ThreadSummary?> _summaryFromRoot(
    Client client,
    Room room,
    MatrixEvent m, {
    required int generation,
  }) async {
    final rootEventId = m.eventId;
    final rootEvent = await _decodeEvent(
      client,
      room,
      m,
      generation: generation,
    );
    if (!ref.mounted || generation != _generation) return null;
    final thread = m.unsigned
        ?.tryGetMap<String, Object?>('m.relations')
        ?.tryGetMap<String, Object?>(RelationshipTypes.thread);
    final replyCount = thread?.tryGet<int>('count') ?? 0;
    final currentUserParticipated =
        thread?.tryGet<bool>('current_user_participated') ?? false;
    final latestJson = thread?.tryGetMap<String, Object?>('latest_event');
    Event? latestReply;
    if (latestJson != null) {
      latestReply = await _decodeLatestEvent(
        client,
        room,
        latestJson,
        generation: generation,
      );
      if (!ref.mounted || generation != _generation) return null;
    }
    final lastUpdatedAt =
        latestReply?.originServerTs ??
        rootEvent?.originServerTs ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return ThreadSummary(
      rootEventId: rootEventId,
      rootEvent: rootEvent,
      replyCount: replyCount,
      latestReply: latestReply,
      lastUpdatedAt: lastUpdatedAt,
      currentUserParticipated: currentUserParticipated,
    );
  }

  ThreadListState _localFallbackState(
    Client client, {
    required ThreadListFilter filter,
    required TimelineData? timeline,
  }) {
    final items = mergeThreadSummariesWithTimeline(
      const [],
      timeline?.threadReplies ?? const <String, List<Event>>{},
      timelineEvents: timeline?.timeline.events ?? const [],
      currentUserId: client.userID,
      filter: filter,
    );
    return ThreadListState(
      items: items,
      filter: filter,
      usedLocalFallback: true,
    );
  }

  Future<ThreadListState?> _fetchFirstPage({
    required Client client,
    required ThreadListFilter filter,
    required int generation,
  }) async {
    final room = client.getRoomById(RoomId(roomId));
    if (room == null) throw StateError('ルームが見つかりません: $roomId');
    try {
      final res = await client.getThreadRoots(
        RoomId(roomId),
        include: _includeFor(filter),
        limit: _pageSize,
      );
      if (!ref.mounted || generation != _generation) return null;
      final summaries = <ThreadSummary>[];
      for (final m in res.chunk) {
        final summary = await _summaryFromRoot(
          client,
          room,
          m,
          generation: generation,
        );
        if (!ref.mounted || generation != _generation) return null;
        if (summary != null) summaries.add(summary);
      }
      _serverSummaries
        ..clear()
        ..addEntries(summaries.map((s) => MapEntry(s.rootEventId, s)));
      final timeline = ref.read(timelineProvider(roomId)).value;
      final items = mergeThreadSummariesWithTimeline(
        _serverSummaries.values.toList(growable: false),
        timeline?.threadReplies ?? const <String, List<Event>>{},
        timelineEvents: timeline?.timeline.events ?? const [],
        currentUserId: client.userID,
        filter: filter,
      );
      final nextBatch = (res.nextBatch == null || res.nextBatch!.isEmpty)
          ? null
          : res.nextBatch;
      return ThreadListState(
        items: items,
        filter: filter,
        nextBatch: nextBatch,
      );
    } catch (e, s) {
      if (!ref.mounted || generation != _generation) return null;
      final timeline = ref.read(timelineProvider(roomId)).value;
      final localReplies =
          timeline?.threadReplies ?? const <String, List<Event>>{};
      if (_isUnsupportedThreadsError(e) || localReplies.isNotEmpty) {
        log('chat').fine('スレッド一覧を取得できないためローカルから表示します: $e');
        _serverSummaries.clear();
        return _localFallbackState(client, filter: filter, timeline: timeline);
      }
      log('chat').warning('スレッド一覧を取得できません', e, s);
      rethrow;
    }
  }

  /// 絞り込み条件を変えて最初のページから読み込み直す。
  Future<void> setFilter(ThreadListFilter filter) async {
    if (_filter == filter) return;
    _filter = filter;
    final generation = ++_generation;
    _serverSummaries.clear();
    state = const AsyncLoading<ThreadListState>();
    final client = ref.read(clientProvider);
    final fetch = _fetchFirstPage(
      client: client,
      filter: filter,
      generation: generation,
    );
    _activeFetch = fetch;
    try {
      final result = await fetch;
      if (!ref.mounted || generation != _generation) return;
      if (result != null) state = AsyncData(result);
    } catch (e, s) {
      if (!ref.mounted || generation != _generation) return;
      state = AsyncError(e, s);
    }
  }

  /// 最初のページから再取得する。
  Future<void> refresh() async {
    final generation = ++_generation;
    _serverSummaries.clear();
    state = const AsyncLoading<ThreadListState>();
    final client = ref.read(clientProvider);
    final fetch = _fetchFirstPage(
      client: client,
      filter: _filter,
      generation: generation,
    );
    _activeFetch = fetch;
    try {
      final result = await fetch;
      if (!ref.mounted || generation != _generation) return;
      if (result != null) state = AsyncData(result);
    } catch (e, s) {
      if (!ref.mounted || generation != _generation) return;
      state = AsyncError(e, s);
    }
  }

  /// 次のページを読み込む。
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        current.loadingMore ||
        current.usedLocalFallback ||
        !current.hasMore) {
      return;
    }
    final generation = _generation;
    final filter = current.filter;
    final from = current.nextBatch;
    final client = ref.read(clientProvider);
    state = AsyncData(current.copyWith(loadingMore: true, loadMoreError: null));
    try {
      final room = client.getRoomById(RoomId(roomId));
      if (room == null) throw StateError('ルームが見つかりません: $roomId');
      final res = await client.getThreadRoots(
        RoomId(roomId),
        include: _includeFor(filter),
        limit: _pageSize,
        from: from,
      );
      if (!ref.mounted || generation != _generation) return;
      final fresh = <ThreadSummary>[];
      for (final m in res.chunk) {
        final summary = await _summaryFromRoot(
          client,
          room,
          m,
          generation: generation,
        );
        if (!ref.mounted || generation != _generation) return;
        if (summary != null) fresh.add(summary);
      }
      for (final item in fresh) {
        _serverSummaries[item.rootEventId] = item;
      }
      final latest = state.value;
      if (latest == null) return;
      final timeline = ref.read(timelineProvider(roomId)).value;
      final items = mergeThreadSummariesWithTimeline(
        _serverSummaries.values.toList(growable: false),
        timeline?.threadReplies ?? const <String, List<Event>>{},
        timelineEvents: timeline?.timeline.events ?? const [],
        currentUserId: client.userID,
        filter: latest.filter,
      );
      final rawNext = res.nextBatch;
      final nextBatch = (rawNext == null || rawNext.isEmpty || rawNext == from)
          ? null
          : rawNext;
      state = AsyncData(
        latest.copyWith(
          items: items,
          nextBatch: nextBatch,
          loadingMore: false,
          loadMoreError: null,
        ),
      );
    } catch (e, s) {
      if (!ref.mounted || generation != _generation) return;
      log('chat').warning('スレッド一覧の続きを読み込めません', e, s);
      final latest = state.value;
      if (latest == null) return;
      state = AsyncData(
        latest.copyWith(loadingMore: false, loadMoreError: '$e'),
      );
    }
  }
}

final threadListProvider = AsyncNotifierProvider.autoDispose
    .family<ThreadListNotifier, ThreadListState, String>(
      ThreadListNotifier.new,
    );
