// トップレベルスペースの並び順（MSC3230）の純粋ロジック。

import 'package:matrix/matrix.dart';

import '../../core/app_config.dart';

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
