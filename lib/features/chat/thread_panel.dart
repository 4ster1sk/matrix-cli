// スレッド（m.thread）の右パネル。
//
// SDK にはスレッド用のタイムラインがないので、
// 1) /relations/{root}/m.thread で過去の返信を取得し、
// 2) メインタイムラインに届いた新しい返信（TimelineData.threadReplies）と合わせて表示する。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/client_manager.dart';
import '../../core/logging.dart';
import 'composer.dart';
import 'message_grouping.dart';
import 'message_tile.dart';
import 'timeline_controller.dart';

/// スレッドの過去の返信（サーバーから取得したもの）。
final threadHistoryProvider = FutureProvider.autoDispose
    .family<List<Event>, ({String roomId, String rootId})>((ref, key) async {
      // timelineProvider を watch すると、タイムラインが更新されるたびに作り直されて
      // /relations を取り直してしまう。ルームはクライアントから直接引く
      // （新しい返信は ThreadPanel 側で TimelineData.threadReplies から合流させる）。
      final client = ref.watch(clientProvider);
      final room = client.getRoomById(RoomId(key.roomId));
      if (room == null) throw StateError('ルームが見つかりません: ${key.roomId}');
      final result = <Event>[];
      String? from;
      // 1 スレッドあたり最大 5 ページ（250 件）まで。
      for (var page = 0; page < 5; page++) {
        final res = await client.getRelatingEventsWithRelType(
          RoomId(room.id),
          EventId(key.rootId),
          RelationshipTypes.thread,
          from: from,
          limit: 50,
          dir: Direction.b,
        );
        for (final m in res.chunk) {
          var e = Event.fromMatrixEvent(m, room);
          if (e.type == EventTypes.Encrypted && client.encryption != null) {
            try {
              e = await client.encryption!.decryptRoomEvent(e);
            } catch (err) {
              log('chat').fine('スレッドのイベントを復号できません: $err');
            }
          }
          result.add(e);
        }
        from = res.nextBatch;
        if (from == null) break;
      }
      return result.reversed.toList();
    });

class ThreadPanel extends ConsumerStatefulWidget {
  const ThreadPanel({
    super.key,
    required this.roomId,
    required this.rootId,
    this.focusEventId,
    this.showHeader = true,
  });
  final String roomId;
  final String rootId;

  /// 開いたときにスクロールして表示する返信のイベント ID。
  final String? focusEventId;

  /// 自前の「スレッド」ヘッダーを表示するか（サイドペイン側で統合ヘッダーを出す場合は false）。
  final bool showHeader;

  @override
  ConsumerState<ThreadPanel> createState() => _ThreadPanelState();
}

class _ThreadPanelState extends ConsumerState<ThreadPanel> {
  final _itemScrollController = ItemScrollController();
  final _itemPositionsListener = ItemPositionsListener.create();
  String? _handledFocusEventId;

  /// 直前に描画したメッセージ行のイベント ID（reverse 順）。
  List<String> _rowIds = const [];
  int _listGeneration = 0;

  @override
  void didUpdateWidget(covariant ThreadPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rootId != widget.rootId) {
      _handledFocusEventId = null;
      _rowIds = const [];
      _listGeneration++;
    } else if (widget.focusEventId == null) {
      _handledFocusEventId = null;
    }
  }

  void _clearFocusIfCurrent(String focusEventId) {
    final nav = ref.read(navProvider);
    if (nav.threadRootId == widget.rootId &&
        nav.threadFocusEventId == focusEventId) {
      ref.read(navProvider.notifier).clearThreadFocus();
    }
  }

  static bool _sameRowIds(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 新着返信の先頭挿入などで既存行の index がずれたとき、閲覧位置を維持する。
  ///
  /// 最下部付近（最新行が見えている状態）なら新着が見えるよう最下部へ戻し、
  /// それ以外は表示中のアンカー行を同じ位置に保つ。
  void _preserveAnchorOnRowShift(
    List<String> previousIds,
    List<String> currentIds,
  ) {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty || previousIds.isEmpty) return;
    final visibleRows = positions
        .where((p) => p.index >= 0 && p.index < previousIds.length)
        .toList();
    if (visibleRows.isEmpty) return;

    final shifted = visibleRows.any((p) {
      final newIndex = currentIds.indexOf(previousIds[p.index]);
      return newIndex != p.index;
    });
    // 過去履歴の末尾追加など、既存行の index が変わらない場合は何もしない。
    if (!shifted) return;

    int targetIndex;
    double alignment;
    if (positions.any((p) => p.index == 0) && currentIds.isNotEmpty) {
      // 最下部付近にいる場合は新着が見えるよう最下部を維持する。
      targetIndex = 0;
      alignment = 0;
    } else {
      final onScreen = visibleRows
          .where((p) => p.itemLeadingEdge >= 0 && p.itemLeadingEdge <= 1)
          .toList();
      final candidates = onScreen.isNotEmpty ? onScreen : visibleRows;
      final anchor = candidates.reduce(
        (a, b) => a.itemLeadingEdge <= b.itemLeadingEdge ? a : b,
      );
      final anchorEventId = previousIds[anchor.index];
      final newIndex = currentIds.indexOf(anchorEventId);
      if (newIndex < 0) return;
      targetIndex = newIndex;
      alignment = anchor.itemLeadingEdge.clamp(0.0, 1.0);
    }

    final generation = _listGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _listGeneration) return;
      if (!_itemScrollController.isAttached) return;
      _itemScrollController.jumpTo(index: targetIndex, alignment: alignment);
    });
  }

  void _scheduleFocusJump(String focusEventId, String rootId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.rootId != rootId) return;
      final nav = ref.read(navProvider);
      if (nav.threadRootId != rootId ||
          nav.threadFocusEventId != focusEventId) {
        return;
      }
      final targetIndex = _rowIds.indexOf(focusEventId);
      if (targetIndex < 0) {
        // 対象が一覧から消えた。次のビルドで見つからない場合の処理に任せる。
        if (_handledFocusEventId == focusEventId) {
          _handledFocusEventId = null;
          setState(() {});
        }
        return;
      }
      if (!_itemScrollController.isAttached) {
        // まだリストがアタッチされていない。フォーカスを消費せず次のフレームで再試行する。
        if (_handledFocusEventId == focusEventId) {
          _handledFocusEventId = null;
          setState(() {});
        }
        return;
      }
      _itemScrollController.jumpTo(index: targetIndex, alignment: 0.5);
      _clearFocusIfCurrent(focusEventId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;

    final l10n = context.l10n;
    final data = ref.watch(timelineProvider(widget.roomId)).value;
    final history = ref.watch(
      threadHistoryProvider((roomId: widget.roomId, rootId: widget.rootId)),
    );
    if (data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final timeline = data.timeline;
    final live = data.threadReplies[widget.rootId] ?? const <Event>[];

    // 過去分とライブ分を ID で重複排除して時系列に並べる。
    final byId = <String, Event>{
      for (final e in history.value ?? const <Event>[]) e.eventId: e,
      for (final e in live) e.eventId: e,
    };
    final replies =
        byId.values
            .where(
              (e) =>
                  e.type == EventTypes.Message ||
                  e.type == EventTypes.Sticker ||
                  e.type == EventTypes.Encrypted,
            )
            .toList()
          ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
    final rows = groupMessages([for (final e in replies) toGroupable(e)]);
    final messageRows = <({Event event, bool isGroupStart})>[];
    for (final row in rows) {
      if (row case MessageRow<Event>(:final item, :final isGroupStart)) {
        messageRows.add((event: item.value, isGroupStart: isGroupStart));
      }
    }
    // reverse: true のリストなので、index 0 が最下部（最新の返信）になる。
    final displayRows = messageRows.reversed.toList();
    final currentRowIds = <String>[
      for (final row in displayRows) row.event.eventId,
    ];
    if (!_sameRowIds(_rowIds, currentRowIds)) {
      final previousIds = _rowIds;
      _rowIds = currentRowIds;
      _listGeneration++;
      if (previousIds.isNotEmpty) {
        _preserveAnchorOnRowShift(previousIds, currentRowIds);
      }
    }

    final focusEventId = widget.focusEventId;
    if (focusEventId != null && _handledFocusEventId != focusEventId) {
      final targetIndex = currentRowIds.indexOf(focusEventId);
      if (targetIndex >= 0) {
        _handledFocusEventId = focusEventId;
        _scheduleFocusJump(focusEventId, widget.rootId);
      } else if (!history.isLoading) {
        // 履歴の読み込みが終わっても対象が見つからない場合は最新位置のままにする。
        _handledFocusEventId = focusEventId;
        final rootId = widget.rootId;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.rootId != rootId) return;
          _clearFocusIfCurrent(focusEventId);
        });
      }
    }

    final rowCount = displayRows.length;
    final loadingIndex = rowCount;
    final dividerIndex = rowCount + (history.isLoading ? 1 : 0);
    final rootIndex = dividerIndex + 1;
    final itemCount = rootIndex + 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Icon(
                  Icons.forum_outlined,
                  size: 18,
                  color: colors.accentBright,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(l10n.chatThreads, style: text.header)),
                IconButton(
                  tooltip: l10n.commonClose,
                  onPressed: () => ref.read(navProvider.notifier).closeThread(),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
          const Divider(),
        ],
        Expanded(
          child: ScrollablePositionedList.builder(
            itemScrollController: _itemScrollController,
            itemPositionsListener: _itemPositionsListener,
            reverse: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: itemCount,
            itemBuilder: (context, index) {
              if (index < rowCount) {
                final row = displayRows[index];
                return MessageTile(
                  event: row.event,
                  timeline: timeline,
                  isGroupStart: row.isGroupStart,
                  threadRootId: widget.rootId,
                );
              }
              if (index == loadingIndex && history.isLoading) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              if (index == dividerIndex) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        l10n.chatThreadReplyCount(replies.length),
                        style: text.dim,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(child: Divider()),
                    ],
                  ),
                );
              }
              return TimelineEventBuilder(
                timeline: timeline,
                eventId: EventId(widget.rootId),
                builder: (context, root) => root == null
                    ? const SizedBox(height: 40)
                    : MessageTile(
                        event: root,
                        timeline: timeline,
                        isGroupStart: true,
                        threadRootId: widget.rootId,
                      ),
              );
            },
          ),
        ),
        Padding(
          padding: Composer.outerPadding,
          child: Composer(
            key: ValueKey('composer:${data.room.id}:${widget.rootId}'),
            room: data.room,
            threadRootId: widget.rootId,
            threadLastEventId: () =>
                replies.isEmpty ? null : replies.last.eventId,
            hint: l10n.chatThreadReplyHint,
          ),
        ),
      ],
    );
  }
}
