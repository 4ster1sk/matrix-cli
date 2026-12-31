// メッセージタイムラインのリスト。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import 'chat_settings.dart';
import 'date_separator.dart';
import 'message_grouping.dart';
import 'message_tile.dart';
import 'room_start.dart';
import 'thread_list_provider.dart';
import 'timeline_controller.dart';
import 'timeline_entrance_tracker.dart';
import 'timeline_row_entrance.dart';

class TimelineList extends ConsumerStatefulWidget {
  const TimelineList({super.key, required this.roomId});
  final String roomId;

  @override
  ConsumerState<TimelineList> createState() => TimelineListState();
}

class TimelineListState extends ConsumerState<TimelineList> {
  static const _footerKey = 'timeline:footer';
  static const double _nearBottomThreshold = 80;

  final _scroll = ScrollController();
  final _tracker = TimelineEntranceTracker();
  Timeline? _lastTimeline;
  int? _lastMarkedVersion;
  bool? _lastShowThreadReplies;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(TimelineList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) {
      _tracker.reset();
      _lastTimeline = null;
      _lastMarkedVersion = null;
      _lastShowThreadReplies = null;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  TimelineNotifier get _notifier =>
      ref.read(timelineProvider(widget.roomId).notifier);

  bool get _isNearBottom =>
      !_scroll.hasClients || _scroll.position.pixels <= _nearBottomThreshold;

  void _onScroll() {
    if (!_scroll.hasClients) return;
    // reverse: true なので maxScrollExtent が一番古い側。
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
      unawaited(_notifier.loadMore());
    }
    if (_scroll.position.pixels < 40) unawaited(_notifier.markRead());
  }

  @override
  Widget build(BuildContext context) {
    final text = context.appText;

    final async = ref.watch(timelineProvider(widget.roomId));
    final showThreadReplies = ref.watch(
      chatSettingsProvider.select(
        (s) => s.value?.showThreadRepliesInTimeline ?? true,
      ),
    );
    final threadSummaries = ref.watch(
      threadListProvider(widget.roomId).select((s) => s.value?.items),
    );
    final summaryByRoot = threadSummaries == null || threadSummaries.isEmpty
        ? const <String, ThreadSummary>{}
        : {for (final s in threadSummaries) s.rootEventId: s};
    return switch (async) {
      AsyncData(:final value) => _buildList(
        value,
        showThreadReplies: showThreadReplies,
        summaryByRoot: summaryByRoot,
      ),
      AsyncError(:final error) => Center(
        child: Text(
          context.l10n.chatTimelineLoadFailed('$error'),
          style: text.dim,
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _buildList(
    TimelineData data, {
    required bool showThreadReplies,
    required Map<String, ThreadSummary> summaryByRoot,
  }) {
    final timelineChanged =
        _lastTimeline != null && !identical(_lastTimeline, data.timeline);
    final showThreadRepliesChanged =
        _lastShowThreadReplies != null &&
        _lastShowThreadReplies != showThreadReplies;
    if (timelineChanged || showThreadRepliesChanged) {
      _tracker.reset();
    }
    if (timelineChanged) {
      _lastMarkedVersion = null;
    }
    _lastTimeline = data.timeline;
    _lastShowThreadReplies = showThreadReplies;
    final rows = data.reversedRowsOf(includeThreadReplies: showThreadReplies);
    final threads = data.threadReplies;
    final callPresence = data.callPresence;
    final snapshot = _tracker.reconcile(
      rows,
      nearBottom: _isNearBottom,
      loadingHistory: data.loadingHistory,
      isHistoryUpdate: data.isHistoryUpdate,
    );
    // 開いたとき・タイムライン更新時に最下部付近なら既読にする。
    if (_lastMarkedVersion != data.version) {
      _lastMarkedVersion = data.version;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (!_scroll.hasClients || _scroll.position.pixels < 40)) {
          unawaited(_notifier.markRead());
        }
      });
    }
    final canLoadMore = data.timeline.canRequestHistory;
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      itemCount: rows.length + 1,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        if (key.value == _footerKey) return rows.length;
        return snapshot.keyToIndex[key.value];
      },
      itemBuilder: (context, i) {
        if (i == rows.length) {
          return Padding(
            key: const ValueKey<String>(_footerKey),
            padding: const EdgeInsets.all(16),
            child: Center(
              child: data.loadingHistory
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : canLoadMore
                  ? TextButton(
                      onPressed: _notifier.loadMore,
                      child: Text(context.l10n.chatLoadOlderMessages),
                    )
                  : RoomStart(room: data.room),
            ),
          );
        }
        final row = rows[i];
        final stableKey = snapshot.rowKeys[i];
        final child = switch (row) {
          DateSeparatorRow(:final date) => DateSeparator(date: date),
          MessageRow(:final item, :final isGroupStart) =>
            item.isMessage
                ? MessageTile(
                    event: item.value,
                    timeline: data.timeline,
                    isGroupStart: isGroupStart,
                    threadReplies: threads[item.value.eventId] ?? const [],
                    threadSummary: summaryByRoot[item.value.eventId],
                    onOpenThread: () => ref
                        .read(navProvider.notifier)
                        .openThread(
                          item.value.relationshipType ==
                                      RelationshipTypes.thread &&
                                  item.value.relationshipEventId != null
                              ? item.value.relationshipEventId!
                              : item.value.eventId,
                        ),
                    onOpenThreadReply: () {
                      final rootId =
                          item.value.relationshipType ==
                                  RelationshipTypes.thread &&
                              item.value.relationshipEventId != null
                          ? item.value.relationshipEventId!
                          : item.value.eventId;
                      ref
                          .read(navProvider.notifier)
                          .openThread(rootId, focusEventId: item.value.eventId);
                    },
                  )
                : SystemEventTile(
                    event: item.value,
                    callPresence: callPresence[item.value.eventId],
                  ),
        };
        return TimelineRowEntrance(
          key: ValueKey<String>(stableKey),
          animate: _tracker.shouldAnimate(stableKey),
          onCompleted: () => _tracker.markCompleted(stableKey),
          child: child,
        );
      },
    );
  }
}
