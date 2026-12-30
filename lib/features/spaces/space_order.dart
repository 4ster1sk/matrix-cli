// トップレベルスペースの並び順（MSC3230）の楽観的状態管理。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';

import '../../core/app_config.dart';
import '../../core/client_manager.dart';
import 'space_order_lex.dart';

export 'space_order_lex.dart';

class _PendingWrite {
  const _PendingWrite({
    required this.roomId,
    required this.order,
    required this.session,
    required this.gen,
  });

  final String roomId;
  final String order;
  final int session;
  final int gen;
}

/// トップレベルスペースの楽観的順序オーバーライドを管理する。
class SpaceOrderNotifier extends Notifier<Map<String, String>> {
  StreamSubscription<SyncUpdate>? _syncSubscription;
  Future<void> _tail = Future<void>.value();
  int _sessionGeneration = 0;
  final Map<String, int> _writeGen = {};
  final Map<String, int> _inFlightCount = {};
  final Set<String> _syncedWhileInFlight = {};

  @override
  Map<String, String> build() {
    _sessionGeneration++;
    _writeGen.clear();
    _inFlightCount.clear();
    _syncedWhileInFlight.clear();
    final client = ref.watch(clientProvider);
    final subscription = _subscribeToSync(client);
    if (subscription != null) {
      _syncSubscription = subscription;
      ref.onDispose(() {
        if (identical(_syncSubscription, subscription)) {
          _syncSubscription = null;
        }
        unawaited(subscription.cancel());
      });
    }
    return const {};
  }

  StreamSubscription<SyncUpdate>? _subscribeToSync(Client client) {
    try {
      return client.onSync.stream.listen(
        _onSync,
        onError: (Object _, StackTrace _) {},
      );
    } catch (_) {
      // テスト用モックなどで onSync が提供されない場合でも UI を動かす。
      return null;
    }
  }

  /// [ReorderableListView.onReorderItem] と同じく、削除後の最終挿入位置。
  Future<void> reorder(List<Room> currentSpaces, int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= currentSpaces.length) {
      return Future<void>.value();
    }
    if (newIndex < 0 || newIndex >= currentSpaces.length) {
      return Future<void>.value();
    }
    if (oldIndex == newIndex) return Future<void>.value();

    final reorderedRooms = List<Room>.of(currentSpaces);
    final moved = reorderedRooms.removeAt(oldIndex);
    reorderedRooms.insert(newIndex, moved);
    final items = <({String id, String? order})>[
      for (final room in reorderedRooms)
        (id: room.id, order: readSpaceOrder(room, overrides: state)),
    ];
    final updates = computeSpaceOrderUpdates(items, movedIndex: newIndex);
    return _applyUpdates(updates);
  }

  /// [spaceId] を現在位置から [delta] 個だけ移動する。
  Future<void> moveBy(List<Room> currentSpaces, String spaceId, int delta) {
    final index = currentSpaces.indexWhere((room) => room.id == spaceId);
    if (index < 0) return Future<void>.value();
    final target = index + delta;
    if (target < 0 || target >= currentSpaces.length || target == index) {
      return Future<void>.value();
    }
    return reorder(currentSpaces, index, target);
  }

  /// ログアウト時に楽観的状態と保留中の書き込みを破棄する。
  void resetForLogout() {
    _sessionGeneration++;
    _inFlightCount.clear();
    _writeGen.clear();
    _syncedWhileInFlight.clear();
    if (ref.mounted) state = const {};
  }

  Future<void> _applyUpdates(Map<String, String> updates) {
    if (updates.isEmpty || !ref.mounted) return Future<void>.value();
    final client = ref.read(clientProvider);
    final session = _sessionGeneration;
    final writes = <_PendingWrite>[];
    final optimistic = <String, String>{};
    for (final entry in updates.entries) {
      final gen = (_writeGen[entry.key] ?? 0) + 1;
      _writeGen[entry.key] = gen;
      _inFlightCount[entry.key] = (_inFlightCount[entry.key] ?? 0) + 1;
      _syncedWhileInFlight.remove(entry.key);
      writes.add(
        _PendingWrite(
          roomId: entry.key,
          order: entry.value,
          session: session,
          gen: gen,
        ),
      );
      optimistic[entry.key] = entry.value;
    }
    state = {...state, ...optimistic};
    return _enqueue(() => _runWrites(writes, client));
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.catchError((Object _, StackTrace _) {});
    return result;
  }

  Future<void> _runWrites(List<_PendingWrite> writes, Client client) async {
    for (var i = 0; i < writes.length; i++) {
      final write = writes[i];
      if (_isStale(write)) {
        _decrementInFlight(write);
        continue;
      }
      try {
        final userId = client.userID;
        if (userId == null) {
          throw StateError('ログインしていないためスペースの並び順を保存できません');
        }
        final room = client.getRoomById(RoomId(write.roomId));
        final prevUnstable = room
            ?.roomAccountData[AppConfig.unstableSpaceOrderAccountDataType]
            ?.content;
        final prevUnstableContent = prevUnstable == null
            ? null
            : Map<String, Object?>.of(prevUnstable);
        await client.setAccountDataPerRoom(
          userId,
          RoomId(write.roomId),
          AppConfig.unstableSpaceOrderAccountDataType,
          {'order': write.order},
        );
        if (_isStale(write)) continue;
        if (room?.roomAccountData.containsKey(
              AppConfig.spaceOrderAccountDataType,
            ) ==
            true) {
          try {
            await client.setAccountDataPerRoom(
              userId,
              RoomId(write.roomId),
              AppConfig.spaceOrderAccountDataType,
              {'order': write.order},
            );
          } catch (_) {
            if (!_isStale(write) && client.userID != null) {
              try {
                await client.setAccountDataPerRoom(
                  userId,
                  RoomId(write.roomId),
                  AppConfig.unstableSpaceOrderAccountDataType,
                  prevUnstableContent ?? const <String, Object?>{},
                );
              } catch (_) {}
            }
            rethrow;
          }
          if (_isStale(write)) continue;
        }
      } catch (_) {
        _rollback(write);
        _rollbackRemaining(writes, i + 1);
        rethrow;
      } finally {
        _decrementInFlight(write);
      }
      _removeIfSynced(write, client);
    }
  }

  bool _isStale(_PendingWrite write) =>
      write.session != _sessionGeneration ||
      _writeGen[write.roomId] != write.gen;

  void _decrementInFlight(_PendingWrite write) {
    if (write.session != _sessionGeneration) return;
    final current = _inFlightCount[write.roomId];
    if (current == null) return;
    if (current <= 1) {
      _inFlightCount.remove(write.roomId);
    } else {
      _inFlightCount[write.roomId] = current - 1;
    }
  }

  void _rollback(_PendingWrite write) {
    if (write.session != _sessionGeneration) return;
    if (_writeGen[write.roomId] != write.gen) return;
    if (!ref.mounted || !state.containsKey(write.roomId)) return;
    final next = Map<String, String>.of(state)..remove(write.roomId);
    state = next;
  }

  void _rollbackRemaining(List<_PendingWrite> writes, int start) {
    for (var i = start; i < writes.length; i++) {
      final write = writes[i];
      _decrementInFlight(write);
      _rollback(write);
    }
  }

  void _removeIfSynced(_PendingWrite write, Client client) {
    if (write.session != _sessionGeneration) return;
    if (_writeGen[write.roomId] != write.gen) return;
    if ((_inFlightCount[write.roomId] ?? 0) != 0) return;
    final syncedDuringWrite = _syncedWhileInFlight.remove(write.roomId) == true;
    if (!ref.mounted || !state.containsKey(write.roomId)) return;
    final room = client.getRoomById(RoomId(write.roomId));
    if (!syncedDuringWrite &&
        (room == null || readSpaceOrder(room) != write.order)) {
      return;
    }
    final next = Map<String, String>.of(state)..remove(write.roomId);
    state = next;
  }

  void _onSync(SyncUpdate sync) {
    if (!ref.mounted) return;
    final rooms = sync.rooms;
    if (rooms == null) return;
    final next = Map<String, String>.of(state);
    var changed = false;
    final join = rooms.join;
    if (join != null) {
      for (final entry in join.entries) {
        final roomId = entry.key;
        final accountData = entry.value.accountData;
        if (accountData == null) continue;
        final touchesOrder = accountData.any(
          (event) =>
              event.type == AppConfig.spaceOrderAccountDataType ||
              event.type == AppConfig.unstableSpaceOrderAccountDataType,
        );
        if (!touchesOrder) continue;
        if ((_inFlightCount[roomId] ?? 0) != 0) {
          _syncedWhileInFlight.add(roomId);
          continue;
        }
        if (!next.containsKey(roomId)) continue;
        next.remove(roomId);
        changed = true;
      }
    }
    final leave = rooms.leave;
    if (leave != null) {
      for (final roomId in leave.keys) {
        _syncedWhileInFlight.remove(roomId);
        if (next.remove(roomId) != null) changed = true;
      }
    }
    if (changed) state = next;
  }
}

final spaceOrderProvider =
    NotifierProvider<SpaceOrderNotifier, Map<String, String>>(
      SpaceOrderNotifier.new,
    );
