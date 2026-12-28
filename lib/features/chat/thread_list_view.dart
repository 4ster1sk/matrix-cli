// ルーム内のスレッド一覧（メイン領域に表示する）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../app/widgets/mv_card.dart';
import '../../l10n/generated/app_localizations.dart';
import 'message_body.dart';
import 'message_grouping.dart';
import 'thread_list_provider.dart';

class ThreadListView extends ConsumerStatefulWidget {
  const ThreadListView({super.key, required this.roomId});
  final String roomId;

  @override
  ConsumerState<ThreadListView> createState() => _ThreadListViewState();
}

class _ThreadListViewState extends ConsumerState<ThreadListView> {
  final _scroll = ScrollController();
  ThreadListFilter _filter = ThreadListFilter.all;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ThreadListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) {
      _filter =
          ref.read(threadListProvider(widget.roomId)).value?.filter ??
          ThreadListFilter.all;
      if (_scroll.hasClients) {
        _scroll.jumpTo(0);
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.maxScrollExtent - position.pixels <= 200) {
      unawaited(
        ref.read(threadListProvider(widget.roomId).notifier).loadMore(),
      );
    }
  }

  void _setFilter(ThreadListFilter filter, ThreadListFilter current) {
    if (current == filter) return;
    setState(() => _filter = filter);
    unawaited(
      ref.read(threadListProvider(widget.roomId).notifier).setFilter(filter),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(threadListProvider(widget.roomId));
    final state = async.value;
    final activeFilter = state?.filter ?? _filter;
    final count = state?.items.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ThreadListHeader(
          filter: activeFilter,
          count: count,
          onFilterChanged: (filter) => _setFilter(filter, activeFilter),
          onRefresh: () => unawaited(
            ref.read(threadListProvider(widget.roomId).notifier).refresh(),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: switch (async) {
            AsyncData(:final value) => _buildBody(value),
            AsyncError() => _ErrorView(
              onRetry: () => unawaited(
                ref.read(threadListProvider(widget.roomId).notifier).refresh(),
              ),
            ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ],
    );
  }

  Widget _buildBody(ThreadListState state) {
    if (state.items.isEmpty) {
      return _EmptyView(filter: state.filter);
    }
    final hasFooter = state.loadingMore || state.loadMoreError != null;
    final itemCount = state.items.length + (hasFooter ? 1 : 0);
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index >= state.items.length) {
          return _Footer(state: state, roomId: widget.roomId);
        }
        final summary = state.items[index];
        return _ThreadCard(
          key: ValueKey('thread-card:${summary.rootEventId}'),
          summary: summary,
        );
      },
    );
  }
}

class _ThreadListHeader extends StatelessWidget {
  const _ThreadListHeader({
    required this.filter,
    required this.count,
    required this.onFilterChanged,
    required this.onRefresh,
  });

  final ThreadListFilter filter;
  final int count;
  final ValueChanged<ThreadListFilter> onFilterChanged;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    return Container(
      height: 48,
      color: colors.base,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(Icons.forum_outlined, size: 18, color: colors.info),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.chatThreads,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.header,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colors.input,
                      borderRadius: MvRadius.brPill,
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          _FilterSegment(
            key: const ValueKey('threads-filter:all'),
            label: l10n.chatThreadsFilterAll,
            selected: filter == ThreadListFilter.all,
            onTap: () => onFilterChanged(ThreadListFilter.all),
          ),
          const SizedBox(width: 4),
          _FilterSegment(
            key: const ValueKey('threads-filter:participated'),
            label: l10n.chatThreadsFilterParticipated,
            selected: filter == ThreadListFilter.participated,
            onTap: () => onFilterChanged(ThreadListFilter.participated),
          ),
          const SizedBox(width: 6),
          MvRoundButton(
            icon: Icons.refresh,
            size: 30,
            iconSize: 16,
            tooltip: l10n.chatThreadsRefresh,
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }
}

class _FilterSegment extends StatelessWidget {
  const _FilterSegment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      color: selected ? colors.accentSurface : colors.input,
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brPill,
        side: BorderSide(
          color: selected
              ? colors.accentBright.withValues(alpha: 0.6)
              : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? colors.accentBright : colors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

bool _isSpecialPreview(Event? event) =>
    event == null ||
    event.redacted ||
    event.type == EventTypes.Encrypted ||
    event.isUnableToDecrypt;

String _previewOf(Event? event, AppLocalizations l10n) {
  if (event == null) return '';
  if (event.redacted) return l10n.chatMessageRedacted;
  if (event.type == EventTypes.Encrypted || event.isUnableToDecrypt) {
    return l10n.chatMessageUndecryptable;
  }
  if (event.hasAttachment) {
    final body = event.text.trim();
    return body.isNotEmpty ? body : l10n.chatThreadAttachment;
  }
  return messageBodyOf(event).trim();
}

class _ThreadCard extends ConsumerWidget {
  const _ThreadCard({super.key, required this.summary});
  final ThreadSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    final compact = isCompactLayout(context);
    final highlighted = ref.watch(
      navProvider.select(
        (s) =>
            s.threadRootId == summary.rootEventId &&
            s.rightPanel == RightPanel.thread &&
            (compact || s.showRightPanel),
      ),
    );
    final root = summary.rootEvent;
    final rootSender = root?.senderFromMemoryOrFallback;
    final rootName = root == null
        ? '?'
        : (rootSender?.calcDisplayname() ?? root.senderId);
    final rootPreview = _previewOf(root, l10n);
    final rootSpecial = _isSpecialPreview(root);
    final previewStyle = rootSpecial
        ? text.dim.copyWith(fontSize: 12.5, fontStyle: FontStyle.italic)
        : text.message.copyWith(fontSize: 13, height: 1.4);

    final latest = summary.latestReply;
    final latestSender = latest?.senderFromMemoryOrFallback;
    final latestName = latest == null
        ? ''
        : (latestSender?.calcDisplayname() ?? latest.senderId);
    final latestPreview = _previewOf(latest, l10n);
    final latestSpecial = _isSpecialPreview(latest);
    final latestPreviewStyle = latestSpecial
        ? text.dim.copyWith(fontSize: 11.5, fontStyle: FontStyle.italic)
        : text.dim.copyWith(fontSize: 11.5, color: colors.textSoft);

    return Material(
      color: highlighted ? colors.accentSurface : colors.cardRaised,
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brLg,
        side: BorderSide(
          color: highlighted ? colors.accentBright : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            ref.read(navProvider.notifier).openThread(summary.rootEventId),
        child: Container(
          foregroundDecoration: highlighted
              ? BoxDecoration(
                  border: Border(
                    left: BorderSide(color: colors.accentBright, width: 3),
                  ),
                )
              : null,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MvAvatar(
                    name: rootName,
                    seed: root?.senderId ?? summary.rootEventId,
                    mxc: rootSender?.avatarUrl,
                    size: 32,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                rootName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.user.copyWith(fontSize: 13),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatRelativeTime(summary.lastUpdatedAt, l10n),
                              style: text.time,
                            ),
                          ],
                        ),
                        if (rootPreview.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            rootPreview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: previewStyle,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              Container(
                margin: const EdgeInsets.only(top: 9),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.base,
                  borderRadius: MvRadius.brMd,
                  border: Border.all(
                    color: colors.border.withValues(alpha: 0.6),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.forum_outlined, size: 14, color: colors.info),
                    const SizedBox(width: 5),
                    Flexible(
                      flex: 2,
                      child: Text(
                        l10n.chatThreadReplyCount(summary.replyCount),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.info,
                        ),
                      ),
                    ),
                    if (latest != null) ...[
                      const SizedBox(width: 8),
                      MvAvatar(
                        name: latestName,
                        seed: latest.senderId,
                        mxc: latestSender?.avatarUrl,
                        size: 18,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          latestName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.user.copyWith(fontSize: 11.5),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        flex: 3,
                        child: Text(
                          latestPreview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: latestPreviewStyle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 2,
                        child: Text(
                          formatRelativeTime(latest.originServerTs, l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.time.copyWith(fontSize: 10),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.filter});
  final ThreadListFilter filter;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    final message = filter == ThreadListFilter.all
        ? l10n.chatThreadsEmptyAll
        : l10n.chatThreadsEmptyParticipated;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined, size: 44, color: colors.textDim),
            const SizedBox(height: 12),
            Text(message, style: text.dim, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 40, color: colors.textDim),
            const SizedBox(height: 12),
            Text(
              l10n.chatThreadsLoadFailed,
              style: text.dim,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            TextButton(onPressed: onRetry, child: Text(l10n.chatThreadsRetry)),
          ],
        ),
      ),
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer({required this.state, required this.roomId});
  final ThreadListState state;
  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.appText;
    final l10n = context.l10n;
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Text(l10n.chatThreadsLoadMoreFailed, style: text.dim),
          TextButton(
            onPressed: () => unawaited(
              ref.read(threadListProvider(roomId).notifier).loadMore(),
            ),
            child: Text(l10n.chatThreadsRetry),
          ),
        ],
      ),
    );
  }
}
