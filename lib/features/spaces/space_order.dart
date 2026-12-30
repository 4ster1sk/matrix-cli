// トップレベルスペースの並び順（MSC3230）の純粋ロジックと楽観的状態管理。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';

import '../../core/app_config.dart';
import '../../core/client_manager.dart';

const _maxOrderLength = 50;
const _minPrintable = 0x20;
const _maxPrintable = 0x7E;
const _base62Digits =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
final _orderBase = BigInt.from(96);
final _orderPow = List<BigInt>.unmodifiable([
  for (var i = 0; i <= _maxOrderLength; i++) _orderBase.pow(i),
]);

/// m.space_order / MSC3230 の order として有効か（印字可能 ASCII 1〜50 文字）。
bool isValidSpaceOrder(String? order) =>
    order != null &&
    order.isNotEmpty &&
    order.length <= _maxOrderLength &&
    order.codeUnits.every((c) => c >= _minPrintable && c <= _maxPrintable);

/// ルームのスペース順序を読む。楽観的オーバーライド → stable → unstable の順。
String? readSpaceOrder(Room room, {Map<String, String> overrides = const {}}) {
  final override = overrides[room.id];
  if (isValidSpaceOrder(override)) return override;
  final stable = room
      .roomAccountData[AppConfig.spaceOrderAccountDataType]
      ?.content
      .tryGet<String>('order');
  if (isValidSpaceOrder(stable)) return stable;
  final unstable = room
      .roomAccountData[AppConfig.unstableSpaceOrderAccountDataType]
      ?.content
      .tryGet<String>('order');
  if (isValidSpaceOrder(unstable)) return unstable;
  return null;
}

BigInt _scaledOrderValue(String order) {
  var value = BigInt.zero;
  for (var i = 0; i < order.length; i++) {
    final digit = order.codeUnitAt(i) - _minPrintable + 1;
    value = value * _orderBase + BigInt.from(digit);
  }
  return value * _orderPow[_maxOrderLength - order.length];
}

List<int>? _toBase96Digits(BigInt value, int length) {
  final digits = List<int>.filled(length, 0);
  var remaining = value;
  for (var i = length - 1; i >= 0; i--) {
    digits[i] = (remaining % _orderBase).toInt();
    remaining = remaining ~/ _orderBase;
  }
  return remaining == BigInt.zero ? digits : null;
}

/// [low] 以上の、各桁が 1〜95 の [length] 桁 base-96 数値の最小値。
List<int>? _smallestValidDigits(BigInt low, int length) {
  final digits = _toBase96Digits(low, length);
  if (digits == null) return null;
  final i = digits.indexOf(0);
  if (i >= 0) digits.fillRange(i, length, 1);
  return digits;
}

/// [value] 以下の、各桁が 1〜95 の [length] 桁 base-96 数値の最大値。
List<int>? _largestValidDigits(BigInt value, int length) {
  final digits = _toBase96Digits(value, length);
  if (digits == null) return null;
  final i = digits.indexOf(0);
  if (i < 0) return digits;
  var j = i - 1;
  while (j >= 0 && digits[j] <= 1) {
    j--;
  }
  if (j < 0) return null;
  digits[j]--;
  digits.fillRange(j + 1, length, 95);
  return digits;
}

BigInt _digitsValue(List<int> digits) {
  var value = BigInt.zero;
  for (final digit in digits) {
    value = value * _orderBase + BigInt.from(digit);
  }
  return value;
}

String _encodeDigits(List<int> digits) => String.fromCharCodes([
  for (final digit in digits) _minPrintable + digit - 1,
]);

/// prev < mid < next を満たす有効な order を返す。作れなければ null。
String? lexBetween(String? prev, String? next) {
  if (prev != null && !isValidSpaceOrder(prev)) return null;
  if (next != null && !isValidSpaceOrder(next)) return null;
  if (prev != null && next != null && prev.compareTo(next) >= 0) return null;
  if (prev == null && next == null) return 'O';

  final lower = prev == null ? BigInt.zero : _scaledOrderValue(prev);
  final upper = next == null
      ? _orderPow[_maxOrderLength]
      : _scaledOrderValue(next);
  if (lower >= upper) return null;

  for (var length = 1; length <= _maxOrderLength; length++) {
    final scale = _orderPow[_maxOrderLength - length];
    final low = lower ~/ scale + BigInt.one;
    final high = (upper + scale - BigInt.one) ~/ scale - BigInt.one;
    if (low > high) continue;
    final mid = (low + high) ~/ BigInt.two;
    var digits = _smallestValidDigits(mid, length);
    if (digits == null || _digitsValue(digits) > high) {
      digits = _largestValidDigits(mid, length);
    }
    if (digits == null || _digitsValue(digits) < low) {
      digits = _smallestValidDigits(low, length);
    }
    if (digits == null) continue;
    final value = _digitsValue(digits);
    if (value < low || value > high) continue;
    return _encodeDigits(digits);
  }
  return null;
}

String _encodeBase62(BigInt value, int width) {
  final chars = List<String>.filled(width, '0');
  var remaining = value;
  final base = BigInt.from(62);
  for (var i = width - 1; i >= 0; i--) {
    final digit = (remaining % base).toInt();
    chars[i] = _base62Digits[digit];
    remaining ~/= base;
  }
  return chars.join();
}

/// ASCII 順と数値順が一致する固定幅 base-62 の均等配置キーを生成する。
List<String> generateBalancedSpaceOrders(int count) {
  if (count <= 0) return const [];
  var width = 1;
  var total = BigInt.from(62);
  final minimumTotal = BigInt.from(2 * (count + 1));
  while (total <= minimumTotal && width < _maxOrderLength) {
    width++;
    total *= BigInt.from(62);
  }
  final divisor = BigInt.from(count + 1);
  return [
    for (var i = 0; i < count; i++)
      _encodeBase62(BigInt.from(i + 1) * total ~/ divisor, width),
  ];
}

/// 移動後の目標順序から、更新が必要な roomId -> order の差分を計算する。
Map<String, String> computeSpaceOrderUpdates(
  List<({String id, String? order})> reordered, {
  required int movedIndex,
}) {
  if (reordered.isEmpty || movedIndex < 0 || movedIndex >= reordered.length) {
    return const {};
  }
  final orders = <String?>[
    for (final item in reordered)
      isValidSpaceOrder(item.order) ? item.order : null,
  ];
  var lastOrderedIndex = movedIndex;
  for (var i = 0; i < orders.length; i++) {
    if (orders[i] != null && i > lastOrderedIndex) lastOrderedIndex = i;
  }

  bool strictlyIncreasing(int start, int end) {
    for (var i = start; i <= end; i++) {
      if (orders[i] == null) return false;
      if (i > start && orders[i - 1]!.compareTo(orders[i]!) >= 0) {
        return false;
      }
    }
    return true;
  }

  // 高速パス: 移動要素だけを prev と next の間に入れ替える。
  final leftOk = movedIndex == 0 || strictlyIncreasing(0, movedIndex - 1);
  final rightOk =
      movedIndex == lastOrderedIndex ||
      strictlyIncreasing(movedIndex + 1, lastOrderedIndex);
  if (leftOk && rightOk) {
    final prev = movedIndex > 0 ? orders[movedIndex - 1] : null;
    final next = movedIndex < lastOrderedIndex ? orders[movedIndex + 1] : null;
    final mid = lexBetween(prev, next);
    if (mid != null) {
      if (reordered[movedIndex].order == mid) return const {};
      return {reordered[movedIndex].id: mid};
    }
  }

  // 末尾拡張パス: 有効な接頭辞の後ろに未設定要素が続く場合に連番生成する。
  var prefixLength = 0;
  while (prefixLength < orders.length &&
      orders[prefixLength] != null &&
      (prefixLength == 0 ||
          orders[prefixLength - 1]!.compareTo(orders[prefixLength]!) < 0)) {
    prefixLength++;
  }
  final hasUnsetAfterPrefix =
      prefixLength < orders.length && orders[prefixLength] == null;
  var noOrderAfterMoved = true;
  for (var i = movedIndex + 1; i < orders.length; i++) {
    if (orders[i] != null) {
      noOrderAfterMoved = false;
      break;
    }
  }
  if (hasUnsetAfterPrefix && movedIndex >= prefixLength && noOrderAfterMoved) {
    String? prev = prefixLength > 0 ? orders[prefixLength - 1] : null;
    final updates = <String, String>{};
    var ok = true;
    for (var i = prefixLength; i <= movedIndex; i++) {
      final next = lexBetween(prev, null);
      if (next == null) {
        ok = false;
        break;
      }
      if (reordered[i].order != next) {
        updates[reordered[i].id] = next;
      }
      prev = next;
    }
    if (ok) return updates;
  }

  // リバランスパス: 0..lastOrderedIndex を均等に再採番する。
  final balanced = generateBalancedSpaceOrders(lastOrderedIndex + 1);
  final updates = <String, String>{};
  for (var i = 0; i <= lastOrderedIndex; i++) {
    final order = balanced[i];
    if (reordered[i].order != order) {
      updates[reordered[i].id] = order;
    }
  }
  return updates;
}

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

  @override
  Map<String, String> build() {
    _sessionGeneration++;
    _writeGen.clear();
    _inFlightCount.clear();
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
        await client.setAccountDataPerRoom(
          userId,
          RoomId(write.roomId),
          AppConfig.unstableSpaceOrderAccountDataType,
          {'order': write.order},
        );
        if (_isStale(write)) continue;
        final room = client.getRoomById(RoomId(write.roomId));
        if (room?.roomAccountData.containsKey(
              AppConfig.spaceOrderAccountDataType,
            ) ==
            true) {
          await client.setAccountDataPerRoom(
            userId,
            RoomId(write.roomId),
            AppConfig.spaceOrderAccountDataType,
            {'order': write.order},
          );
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
    if (!ref.mounted || !state.containsKey(write.roomId)) return;
    final room = client.getRoomById(RoomId(write.roomId));
    if (room == null || readSpaceOrder(room) != write.order) return;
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
        if ((_inFlightCount[roomId] ?? 0) != 0) continue;
        if (!next.containsKey(roomId)) continue;
        final accountData = entry.value.accountData;
        if (accountData == null) continue;
        final touchesOrder = accountData.any(
          (event) =>
              event.type == AppConfig.spaceOrderAccountDataType ||
              event.type == AppConfig.unstableSpaceOrderAccountDataType,
        );
        if (!touchesOrder) continue;
        next.remove(roomId);
        changed = true;
      }
    }
    final leave = rooms.leave;
    if (leave != null) {
      for (final roomId in leave.keys) {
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
