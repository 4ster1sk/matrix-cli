// ルームから退出する共通アクションとコンテキストメニュー。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../app/ui_action.dart';
import '../../core/client_manager.dart';
import '../voice/voice_models.dart';
import '../voice/voice_providers.dart';
import 'space_actions.dart';
import 'space_hierarchy_cache.dart';

/// 退出処理中のルーム ID（同一ルームの二重実行を防ぐ）。
final Set<String> _leavingRoomIds = {};

/// 確認ダイアログを表示し、確定したら [room] から退出する。
Future<void> confirmAndLeaveRoom(BuildContext context, Room room) async {
  final roomId = room.id;
  if (!_leavingRoomIds.add(roomId)) return;
  try {
    final l10n = context.l10n;
    final colors = context.appColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.roomLeaveConfirmTitle),
        content: Text(
          l10n.roomLeaveConfirmBody(room.getLocalizedDisplayname()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.roomLeaveAction),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!context.mounted) return;

    // 退出すると呼び出し元の Widget が破棄されても安全なよう、await 前に読む。
    final container = ProviderScope.containerOf(context, listen: false);
    final nav = container.read(navProvider.notifier);
    final currentSpaceId = container.read(navProvider).spaceId;
    final containingSpaceIds = findContainingSpaceIds(
      container.read(clientProvider),
      roomId,
      cachedHierarchies: container.read(spaceHierarchyCacheProvider),
      currentSpaceId: currentSpaceId,
    );
    final cacheGeneration = container
        .read(spaceHierarchyCacheProvider.notifier)
        .generation;
    final call = container.read(voiceCallStateProvider).value;
    final shouldLeaveCall =
        call != null &&
        call.roomId == roomId &&
        (call.isActive || call.status == VoiceConnectionStatus.failed);

    await runUiAction(context, () async {
      if (shouldLeaveCall) {
        await container.read(voiceControllerProvider).leave();
      }
      await room.leave();
      nav.onRoomLeft(roomId);
      // 退出中に画面が切り替わっている場合があるため、現在のスペースは
      // 退出処理後に読み直す。
      final activeSpaceId = container.read(navProvider).spaceId;
      final cache = container.read(spaceHierarchyCacheProvider.notifier);
      for (final spaceId in containingSpaceIds) {
        final provider = spaceHierarchyProvider(spaceId);
        final isWatched =
            spaceId == activeSpaceId && container.read(provider.exists);
        if (!isWatched) {
          container.invalidate(provider);
          cache.remove(spaceId, generation: cacheGeneration);
          continue;
        }
        final expectedRevision = cache.revisionOf(spaceId);
        container.invalidate(provider);
        void removeStale() {
          cache.remove(
            spaceId,
            generation: cacheGeneration,
            expectedRevision: expectedRevision,
          );
        }

        ProviderSubscription<bool>? existsSub;
        var existsSubClosed = false;
        void closeExistsSub() {
          if (existsSubClosed) return;
          existsSubClosed = true;
          existsSub?.close();
          existsSub = null;
        }

        // 再取得完了前に購読者が外れてプロバイダが破棄された場合も、
        // 完了を待たずに古いキャッシュを削除する。
        existsSub = container.listen(provider.exists, (_, exists) {
          if (!exists) {
            removeStale();
            closeExistsSub();
          }
        });
        unawaited(
          container
              .read(provider.future)
              .then<void>(
                (_) {
                  // 途中ページ失敗などで再取得がキャッシュを更新しなかった場合も
                  // 退出済みルームを含む古いキャッシュを残さない。
                  if (cache.revisionOf(spaceId) == expectedRevision) {
                    removeStale();
                  }
                  closeExistsSub();
                },
                onError: (Object _, StackTrace _) {
                  removeStale();
                  closeExistsSub();
                },
              ),
        );
      }
    }, errorMessage: l10n.roomLeaveFailed);
  } finally {
    _leavingRoomIds.remove(roomId);
  }
}

/// [position] の位置にルームのコンテキストメニューを表示する。
Future<void> showRoomContextMenu(
  BuildContext context, {
  required Room room,
  required Offset position,
}) async {
  final colors = context.appColors;
  final l10n = context.l10n;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final localPosition = overlay.globalToLocal(position);
  final rect = RelativeRect.fromRect(
    Rect.fromPoints(localPosition, localPosition),
    Offset.zero & overlay.size,
  );
  final selected = await showMenu<String>(
    context: context,
    position: rect,
    items: [
      PopupMenuItem(
        value: 'leave',
        child: Text(l10n.roomLeave, style: TextStyle(color: colors.danger)),
      ),
    ],
  );
  if (selected == 'leave' && context.mounted) {
    await confirmAndLeaveRoom(context, room);
  }
}
