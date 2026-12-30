import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/core/app_config.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/spaces/space_order.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

const _roomA = '!a:example.org';
const _roomB = '!b:example.org';
const _roomC = '!c:example.org';
const _userId = UserId('@alice:example.org');

_MockRoom _room(
  String id, {
  String? stable,
  String? unstable,
  Map<String, BasicEvent>? accountData,
}) {
  final room = _MockRoom();
  when(() => room.id).thenReturn(RoomId(id));
  final data =
      accountData ??
      <String, BasicEvent>{
        if (stable != null)
          AppConfig.spaceOrderAccountDataType: BasicEvent(
            type: AppConfig.spaceOrderAccountDataType,
            content: {'order': stable},
          ),
        if (unstable != null)
          AppConfig.unstableSpaceOrderAccountDataType: BasicEvent(
            type: AppConfig.unstableSpaceOrderAccountDataType,
            content: {'order': unstable},
          ),
      };
  when(() => room.roomAccountData).thenReturn(data);
  return room;
}

List<({String id, String? order})> _applyUpdates(
  List<({String id, String? order})> items,
  Map<String, String> updates,
) => [
  for (final item in items)
    (id: item.id, order: updates[item.id] ?? item.order),
];

void _expectStrictlyIncreasing(
  List<({String id, String? order})> items, {
  required int lastOrderedIndex,
}) {
  for (var i = 0; i <= lastOrderedIndex; i++) {
    final order = items[i].order;
    expect(isValidSpaceOrder(order), isTrue, reason: 'index $i: $order');
    if (i > 0) {
      expect(
        items[i - 1].order!.compareTo(order!),
        lessThan(0),
        reason: 'index ${i - 1} -> $i',
      );
    }
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(const UserId('@fallback:example.org'));
    registerFallbackValue(const RoomId('!fallback:example.org'));
    registerFallbackValue(<String, Object?>{});
  });

  group('isValidSpaceOrder', () {
    test('印字可能 ASCII の 1〜50 文字だけを有効とする', () {
      expect(isValidSpaceOrder(null), isFalse);
      expect(isValidSpaceOrder(''), isFalse);
      expect(isValidSpaceOrder(' '), isTrue);
      expect(isValidSpaceOrder('~'), isTrue);
      expect(isValidSpaceOrder('\x1f'), isFalse);
      expect(isValidSpaceOrder('\x7f'), isFalse);
      expect(isValidSpaceOrder('a' * 50), isTrue);
      expect(isValidSpaceOrder('a' * 51), isFalse);
      expect(isValidSpaceOrder('あ'), isFalse);
    });
  });

  group('readSpaceOrder', () {
    test('overrides → stable → unstable の順に有効値を読む', () {
      final both = _room(_roomA, stable: 'b', unstable: 'a');
      expect(readSpaceOrder(both), 'b');
      expect(readSpaceOrder(both, overrides: {_roomA: 'c'}), 'c');
      expect(readSpaceOrder(both, overrides: {_roomA: '\n'}), 'b');

      final invalidStable = _room(_roomA, stable: 'x' * 51, unstable: 'a');
      expect(readSpaceOrder(invalidStable), 'a');

      final none = _room(_roomA);
      expect(readSpaceOrder(none), isNull);
    });
  });

  group('lexBetween', () {
    void expectBetween(String? prev, String? next) {
      final mid = lexBetween(prev, next);
      expect(mid, isNotNull, reason: '$prev < ? < $next');
      expect(isValidSpaceOrder(mid), isTrue);
      if (prev != null) {
        expect(prev.compareTo(mid!), lessThan(0), reason: '$prev < $mid');
      }
      if (next != null) {
        expect(mid!.compareTo(next), lessThan(0), reason: '$mid < $next');
      }
    }

    test('境界値で有効かつ prev < mid < next を満たす', () {
      expectBetween(null, null);
      expectBetween(null, '!');
      expectBetween(null, '  ');
      expectBetween(' ', '!');
      expectBetween('a', 'b');
      expectBetween('~', null);
      expectBetween('~ ', null);
      expectBetween(' ' * 50, null);
      expectBetween('~' * 49, null);
      for (var code = 0x20; code < 0x7e; code++) {
        expectBetween(String.fromCharCode(code), String.fromCharCode(code + 1));
      }
    });

    test('数学的に中間文字列が作れない場合は null を返す', () {
      expect(lexBetween(null, ' '), isNull);
      expect(lexBetween(' ', '  '), isNull);
      expect(lexBetween('a', 'a '), isNull);
      expect(lexBetween('a', 'a'), isNull);
      expect(lexBetween('b', 'a'), isNull);
      expect(lexBetween(' ' * 50, '${' ' * 49}!'), isNull);
      expect(lexBetween('~' * 50, null), isNull);
      expect(lexBetween('bad\n', null), isNull);
    });

    test('前後に余白を残す中央付近のキーを返す', () {
      final mid = lexBetween(null, 'O');
      expect(mid, isNotNull);
      expect(mid!.compareTo(' '), greaterThan(0));
      expect(mid.compareTo('O'), lessThan(0));
    });
  });

  group('generateBalancedSpaceOrders', () {
    test('固定幅の base-62 キーを ASCII 順に均等配置し、前後に余白を残す', () {
      expect(generateBalancedSpaceOrders(0), isEmpty);
      expect(generateBalancedSpaceOrders(-1), isEmpty);
      for (final count in [1, 2, 10, 100]) {
        final keys = generateBalancedSpaceOrders(count);
        expect(keys, hasLength(count));
        expect(keys.every(isValidSpaceOrder), isTrue);
        expect(keys.toSet(), hasLength(count));
        final width = keys.first.length;
        expect(keys.every((key) => key.length == width), isTrue);
        expect(keys.first, isNot('0' * width));
        expect(keys.last, isNot('z' * width));
        for (var i = 1; i < count; i++) {
          expect(keys[i - 1].compareTo(keys[i]), lessThan(0));
        }
      }
    });

    test('2000 件程度でも重複なしの厳密単調増加キーを生成する', () {
      final keys = generateBalancedSpaceOrders(2000);
      expect(keys, hasLength(2000));
      expect(keys.every(isValidSpaceOrder), isTrue);
      expect(keys.toSet(), hasLength(2000));
      for (var i = 1; i < keys.length; i++) {
        expect(keys[i - 1].compareTo(keys[i]), lessThan(0));
      }
    });
  });

  group('computeSpaceOrderUpdates', () {
    test('高速パスでは移動要素だけを 1 件更新する', () {
      final items = <({String id, String? order})>[
        (id: _roomA, order: 'a'),
        (id: _roomC, order: 'c'),
        (id: _roomB, order: 'b'),
      ];
      final updates = computeSpaceOrderUpdates(items, movedIndex: 1);
      expect(updates.keys, [_roomC]);
      final mid = updates[_roomC]!;
      expect('a'.compareTo(mid), lessThan(0));
      expect(mid.compareTo('b'), lessThan(0));
      _expectStrictlyIncreasing(
        _applyUpdates(items, updates),
        lastOrderedIndex: 2,
      );
    });

    test('移動要素の order が既に適切なら空マップを返す', () {
      final items = <({String id, String? order})>[
        (id: _roomA, order: 'a'),
        (id: _roomB, order: 'b'),
        (id: _roomC, order: 'c'),
      ];
      expect(computeSpaceOrderUpdates(items, movedIndex: 1), isEmpty);
    });

    test('末尾拡張パスでは未設定要素から movedIndex までだけに連番生成する', () {
      final items = <({String id, String? order})>[
        (id: _roomA, order: 'a'),
        (id: _roomC, order: null),
        (id: _roomB, order: null),
      ];
      final updates = computeSpaceOrderUpdates(items, movedIndex: 1);
      expect(updates.keys, [_roomC]);
      final order = updates[_roomC]!;
      expect(isValidSpaceOrder(order), isTrue);
      expect('a'.compareTo(order), lessThan(0));

      final frontItems = <({String id, String? order})>[
        (id: _roomC, order: null),
        (id: _roomA, order: null),
        (id: _roomB, order: null),
      ];
      final frontUpdates = computeSpaceOrderUpdates(frontItems, movedIndex: 0);
      expect(frontUpdates.keys, [_roomC]);
      expect(isValidSpaceOrder(frontUpdates[_roomC]), isTrue);
    });

    test('重複キーはリバランスで全件を有効な厳密単調増加へ回復する', () {
      final items = <({String id, String? order})>[
        (id: _roomA, order: 'm'),
        (id: _roomB, order: 'm'),
        (id: _roomC, order: 'z'),
      ];
      final updates = computeSpaceOrderUpdates(items, movedIndex: 2);
      expect(updates, isNotEmpty);
      final updated = _applyUpdates(items, updates);
      _expectStrictlyIncreasing(updated, lastOrderedIndex: 2);
      expect(updated.map((item) => item.id), [_roomA, _roomB, _roomC]);
    });

    test('100 回連続で同じ隙間へ挿入しても常に有効な順序を保つ', () {
      var items = <({String id, String? order})>[(id: '!0', order: null)];
      var sawRebalance = false;
      void apply(List<({String id, String? order})> target) {
        final updates = computeSpaceOrderUpdates(target, movedIndex: 1);
        if (updates.length > 1) sawRebalance = true;
        items = _applyUpdates(target, updates);
      }

      final seedUpdates = computeSpaceOrderUpdates(items, movedIndex: 0);
      items = _applyUpdates(items, seedUpdates);
      for (var i = 1; i <= 100; i++) {
        final target = <({String id, String? order})>[
          items.first,
          (id: '!$i', order: null),
          ...items.skip(1),
        ];
        apply(target);
        _expectStrictlyIncreasing(items, lastOrderedIndex: items.length - 1);
      }
      expect(sawRebalance, isTrue);
      expect(items, hasLength(101));
    });

    test('先頭へ 4 回連続で未設定要素を挿入しても毎回 1 件だけで済む', () {
      var items = <({String id, String? order})>[(id: '!base', order: 'O')];
      for (var i = 0; i < 4; i++) {
        final target = <({String id, String? order})>[
          (id: '!$i', order: null),
          ...items,
        ];
        final updates = computeSpaceOrderUpdates(target, movedIndex: 0);
        expect(updates.keys, ['!$i']);
        expect(updates, hasLength(1));
        items = _applyUpdates(target, updates);
        _expectStrictlyIncreasing(items, lastOrderedIndex: items.length - 1);
      }
    });

    test('空リストと範囲外の movedIndex では空マップを返す', () {
      expect(computeSpaceOrderUpdates(const [], movedIndex: 0), isEmpty);
      final items = <({String id, String? order})>[
        (id: _roomA, order: 'a'),
        (id: _roomB, order: 'b'),
      ];
      expect(computeSpaceOrderUpdates(items, movedIndex: -1), isEmpty);
      expect(computeSpaceOrderUpdates(items, movedIndex: 2), isEmpty);
    });

    test('逆転キーや未設定混在でもリバランスで厳密単調増加へ回復する', () {
      final reversed = <({String id, String? order})>[
        (id: _roomA, order: 'c'),
        (id: _roomB, order: 'b'),
        (id: _roomC, order: 'a'),
      ];
      final reversedUpdates = computeSpaceOrderUpdates(reversed, movedIndex: 1);
      expect(reversedUpdates, isNotEmpty);
      final reversedUpdated = _applyUpdates(reversed, reversedUpdates);
      _expectStrictlyIncreasing(reversedUpdated, lastOrderedIndex: 2);
      expect(reversedUpdated.map((item) => item.id), [_roomA, _roomB, _roomC]);

      final mixed = <({String id, String? order})>[
        (id: _roomA, order: 'c'),
        (id: _roomB, order: null),
        (id: _roomC, order: 'a'),
      ];
      final mixedUpdates = computeSpaceOrderUpdates(mixed, movedIndex: 1);
      expect(mixedUpdates, isNotEmpty);
      final mixedUpdated = _applyUpdates(mixed, mixedUpdates);
      _expectStrictlyIncreasing(mixedUpdated, lastOrderedIndex: 2);
      expect(mixedUpdated.map((item) => item.id), [_roomA, _roomB, _roomC]);
    });
  });

  group('SpaceOrderNotifier', () {
    late _MockClient client;
    late CachedStreamController<SyncUpdate> sync;

    setUp(() {
      client = _MockClient();
      sync = CachedStreamController<SyncUpdate>();
      when(() => client.onSync).thenReturn(sync);
      when(() => client.userID).thenReturn(_userId);
      when(() => client.getRoomById(any())).thenReturn(null);
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((_) async {});
    });

    tearDown(() async {
      await sync.close();
    });

    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [clientProvider.overrideWithValue(client)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('楽観的更新を即時反映し、setAccountDataPerRoom を呼ぶ', () async {
      final completer = Completer<void>();
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((_) => completer.future);
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'z');
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);

      final future = notifier.reorder([a, b], 1, 0);
      final optimistic = c.read(spaceOrderProvider)[_roomB];
      expect(isValidSpaceOrder(optimistic), isTrue);
      expect(optimistic!.compareTo('a'), lessThan(0));

      await Future<void>.delayed(Duration.zero);
      verify(
        () => client.setAccountDataPerRoom(
          _userId,
          const RoomId(_roomB),
          AppConfig.unstableSpaceOrderAccountDataType,
          {'order': optimistic},
        ),
      ).called(1);
      completer.complete();
      await future;
      expect(c.read(spaceOrderProvider)[_roomB], optimistic);
    });

    test('m.space_order が併存する場合は stable も同じ order で更新する', () async {
      final accountData = <String, BasicEvent>{
        AppConfig.spaceOrderAccountDataType: BasicEvent(
          type: AppConfig.spaceOrderAccountDataType,
          content: {'order': 'old'},
        ),
      };
      final a = _room(_roomA, accountData: accountData);
      final b = _room(_roomB, unstable: 'a');
      when(() => client.getRoomById(const RoomId(_roomA))).thenReturn(a);
      final calls =
          <({String roomId, String type, Map<String, Object?> body})>[];
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((inv) async {
            calls.add((
              roomId: (inv.positionalArguments[1] as RoomId).value,
              type: inv.positionalArguments[2] as String,
              body: Map<String, Object?>.of(
                inv.positionalArguments[3] as Map<String, Object?>,
              ),
            ));
          });
      final c = container();

      await c.read(spaceOrderProvider.notifier).reorder([b, a], 1, 0);

      expect(calls, hasLength(2));
      expect(calls[0].roomId, _roomA);
      expect(calls[0].type, AppConfig.unstableSpaceOrderAccountDataType);
      expect(calls[1].roomId, _roomA);
      expect(calls[1].type, AppConfig.spaceOrderAccountDataType);
      expect(calls[0].body, calls[1].body);
      expect(isValidSpaceOrder(calls[0].body['order'] as String?), isTrue);
    });

    test('書き込み成功時に /sync が同じ order を返していたら解除する', () async {
      final accountData = <String, BasicEvent>{};
      final a = _room(_roomA, accountData: accountData);
      final b = _room(_roomB, unstable: 'a');
      when(() => client.getRoomById(const RoomId(_roomA))).thenReturn(a);
      when(
        () => client.setAccountDataPerRoom(any(), any(), any(), any()),
      ).thenAnswer((inv) async {
        final body = inv.positionalArguments[3] as Map<String, Object?>;
        accountData[AppConfig.unstableSpaceOrderAccountDataType] = BasicEvent(
          type: AppConfig.unstableSpaceOrderAccountDataType,
          content: {'order': body['order']},
        );
      });
      final c = container();

      await c.read(spaceOrderProvider.notifier).reorder([b, a], 1, 0);

      expect(c.read(spaceOrderProvider), isEmpty);
    });

    test('/sync の他端末更新と leave でオーバーライドを解除する', () async {
      final a = _room(_roomA, unstable: 'z');
      final b = _room(_roomB, unstable: 'a');
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);
      await notifier.reorder([b, a], 0, 1);
      expect(c.read(spaceOrderProvider), contains(_roomB));

      sync.add(
        SyncUpdate(
          nextBatch: 's1',
          rooms: RoomsUpdate(
            join: {
              _roomB: JoinedRoomUpdate(
                accountData: [
                  BasicEvent(
                    type: AppConfig.unstableSpaceOrderAccountDataType,
                    content: {'order': 'b'},
                  ),
                ],
              ),
            },
          ),
        ),
      );
      await pumpEventQueue();
      expect(c.read(spaceOrderProvider), isEmpty);

      await notifier.reorder([b, a], 0, 1);
      expect(c.read(spaceOrderProvider), contains(_roomB));
      sync.add(
        SyncUpdate(
          nextBatch: 's2',
          rooms: RoomsUpdate(leave: {_roomB: LeftRoomUpdate()}),
        ),
      );
      await pumpEventQueue();
      expect(c.read(spaceOrderProvider), isEmpty);
    });

    test('複数の書き込みは直列に実行される', () async {
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'c');
      final cRoom = _room(_roomC, unstable: 'e');
      final started1 = Completer<void>();
      final complete1 = Completer<void>();
      final started2 = Completer<void>();
      final complete2 = Completer<void>();
      final calls = <String>[];
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((inv) async {
            final roomId = (inv.positionalArguments[1] as RoomId).value;
            calls.add(roomId);
            if (calls.length == 1) {
              started1.complete();
              await complete1.future;
            } else {
              started2.complete();
              await complete2.future;
            }
          });
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);

      final f1 = notifier.moveBy([a, b, cRoom], _roomB, 1);
      await started1.future;
      final f2 = notifier.moveBy([a, cRoom, b], _roomC, -1);
      await Future<void>.delayed(Duration.zero);
      expect(calls, [_roomB]);
      complete1.complete();
      await started2.future;
      expect(calls, [_roomB, _roomC]);
      complete2.complete();
      await Future.wait([f1, f2]);
    });

    test('同じルームへの古い書き込みは newer ならスキップする', () async {
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'z');
      final cRoom = _room(_roomC, unstable: 'm');
      final calls = <({String roomId, String? order})>[];
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((inv) async {
            final roomId = (inv.positionalArguments[1] as RoomId).value;
            final body = inv.positionalArguments[3] as Map<String, Object?>;
            calls.add((roomId: roomId, order: body['order'] as String?));
          });
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);

      final f1 = notifier.reorder([a, cRoom, b], 2, 0);
      final f2 = notifier.reorder([b, a, cRoom], 0, 1);
      await Future.wait([f1, f2]);

      final expected = lexBetween('a', 'm')!;
      expect(calls, [(roomId: _roomB, order: expected)]);
      expect(c.read(spaceOrderProvider)[_roomB], expected);
    });

    test('複数更新の後続失敗では失敗分と未実行分を戻し、成功済みは残す', () async {
      final a = _room(_roomA, unstable: 'm');
      final b = _room(_roomB, unstable: 'm');
      final cRoom = _room(_roomC, unstable: 'z');
      final calls = <String>[];
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((inv) async {
            final roomId = (inv.positionalArguments[1] as RoomId).value;
            calls.add(roomId);
            if (calls.length == 2) throw Exception('network');
          });
      final c = container();

      await expectLater(
        c.read(spaceOrderProvider.notifier).reorder([a, b, cRoom], 2, 0),
        throwsException,
      );

      expect(calls, [_roomC, _roomA]);
      final state = c.read(spaceOrderProvider);
      expect(state.keys.toList(), [_roomC]);
      expect(isValidSpaceOrder(state[_roomC]), isTrue);
    });

    test('書き込み失敗時にロールバックして例外を再送出する', () async {
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'z');
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenThrow(Exception('failed'));
      final c = container();

      await expectLater(
        c.read(spaceOrderProvider.notifier).reorder([a, b], 1, 0),
        throwsException,
      );
      expect(c.read(spaceOrderProvider), isEmpty);
    });

    test('userID が null ならロールバックして StateError を投げる', () async {
      when(() => client.userID).thenReturn(null);
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'z');
      final c = container();

      await expectLater(
        c.read(spaceOrderProvider.notifier).reorder([a, b], 1, 0),
        throwsA(isA<StateError>()),
      );
      expect(c.read(spaceOrderProvider), isEmpty);
      verifyNever(
        () => client.setAccountDataPerRoom(any(), any(), any(), any()),
      );
    });

    test('resetForLogout は保留中の状態を破棄し、旧書き込みで復活しない', () async {
      final completer = Completer<void>();
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((_) => completer.future);
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'z');
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);

      final future = notifier.reorder([a, b], 1, 0);
      expect(c.read(spaceOrderProvider), isNotEmpty);
      notifier.resetForLogout();
      expect(c.read(spaceOrderProvider), isEmpty);

      completer.complete();
      await future;
      expect(c.read(spaceOrderProvider), isEmpty);
    });

    test('dispose 後の resetForLogout でも例外にならない', () {
      final c = ProviderContainer(
        overrides: [clientProvider.overrideWithValue(client)],
      );
      final notifier = c.read(spaceOrderProvider.notifier);
      c.dispose();
      expect(notifier.resetForLogout, returnsNormally);
    });

    test('resetForLogout 中の書き込み失敗は state を空のまま保ち例外を伝播する', () async {
      final started = Completer<void>();
      final completer = Completer<void>();
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((_) {
            started.complete();
            return completer.future;
          });
      final a = _room(_roomA, unstable: 'a');
      final b = _room(_roomB, unstable: 'z');
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);

      final future = notifier.reorder([a, b], 1, 0);
      await started.future;
      expect(c.read(spaceOrderProvider), isNotEmpty);
      notifier.resetForLogout();
      expect(c.read(spaceOrderProvider), isEmpty);

      completer.completeError(Exception('failed'));
      await expectLater(future, throwsException);
      expect(c.read(spaceOrderProvider), isEmpty);
    });

    test('部分失敗後に同じルームを再操作でき、in-flight カウントが残らない', () async {
      final a = _room(_roomA, unstable: 'c');
      final b = _room(_roomB, unstable: 'b');
      final cRoom = _room(_roomC, unstable: 'a');
      var calls = 0;
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((_) async {
            calls++;
            if (calls == 2) throw Exception('network');
          });
      final c = container();
      final notifier = c.read(spaceOrderProvider.notifier);

      await expectLater(notifier.reorder([a, b, cRoom], 0, 1), throwsException);
      expect(c.read(spaceOrderProvider).containsKey(_roomA), isFalse);

      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((_) async {});
      await notifier.reorder([a, cRoom], 0, 1);
      expect(c.read(spaceOrderProvider), contains(_roomA));

      sync.add(
        SyncUpdate(
          nextBatch: 's1',
          rooms: RoomsUpdate(
            join: {
              _roomA: JoinedRoomUpdate(
                accountData: [
                  BasicEvent(
                    type: AppConfig.unstableSpaceOrderAccountDataType,
                    content: {'order': 'z'},
                  ),
                ],
              ),
            },
          ),
        ),
      );
      await pumpEventQueue();
      expect(c.read(spaceOrderProvider).containsKey(_roomA), isFalse);
      expect(c.read(spaceOrderProvider).keys, [_roomB]);
    });

    test(
      'in-flight 中の order 以外の /sync と通常完了ではオーバーライドを維持し、エコー到着で解除する',
      () async {
        final completer = Completer<void>();
        when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
            .thenAnswer((_) => completer.future);
        final a = _room(_roomA, unstable: 'a');
        final b = _room(_roomB, unstable: 'z');
        final c = container();
        final notifier = c.read(spaceOrderProvider.notifier);

        final future = notifier.reorder([a, b], 1, 0);
        final optimistic = c.read(spaceOrderProvider)[_roomB];
        expect(isValidSpaceOrder(optimistic), isTrue);

        SyncUpdate orderSync() => SyncUpdate(
          nextBatch: 's',
          rooms: RoomsUpdate(
            join: {
              _roomB: JoinedRoomUpdate(
                accountData: [
                  BasicEvent(
                    type: AppConfig.unstableSpaceOrderAccountDataType,
                    content: {'order': 'b'},
                  ),
                ],
              ),
            },
          ),
        );

        sync.add(
          SyncUpdate(
            nextBatch: 's0',
            rooms: RoomsUpdate(
              join: {
                _roomB: JoinedRoomUpdate(
                  accountData: [
                    BasicEvent(type: 'm.room.name', content: {'name': 'x'}),
                  ],
                ),
              },
            ),
          ),
        );
        await pumpEventQueue();
        expect(c.read(spaceOrderProvider)[_roomB], optimistic);

        completer.complete();
        await future;
        expect(c.read(spaceOrderProvider)[_roomB], optimistic);

        sync.add(
          SyncUpdate(
            nextBatch: 's2',
            rooms: RoomsUpdate(
              join: {
                _roomB: JoinedRoomUpdate(
                  accountData: [
                    BasicEvent(type: 'm.room.name', content: {'name': 'x'}),
                  ],
                ),
              },
            ),
          ),
        );
        await pumpEventQueue();
        expect(c.read(spaceOrderProvider)[_roomB], optimistic);

        sync.add(orderSync());
        await pumpEventQueue();
        expect(c.read(spaceOrderProvider), isEmpty);
      },
    );

    test(
      'in-flight 中に別端末の order 更新が /sync で届いたら書き込み完了後にオーバーライドを解除する',
      () async {
        final completer = Completer<void>();
        when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
            .thenAnswer((_) => completer.future);
        final a = _room(_roomA, unstable: 'm');
        final b = _room(_roomB, unstable: 'x');
        when(() => client.getRoomById(const RoomId(_roomB))).thenReturn(b);
        final c = container();
        final notifier = c.read(spaceOrderProvider.notifier);

        final future = notifier.reorder([a, b], 1, 0);
        final optimistic = c.read(spaceOrderProvider)[_roomB];
        expect(optimistic, isNotNull);
        expect(optimistic!.compareTo('m'), lessThan(0));

        sync.add(
          SyncUpdate(
            nextBatch: 's1',
            rooms: RoomsUpdate(
              join: {
                _roomB: JoinedRoomUpdate(
                  accountData: [
                    BasicEvent(
                      type: AppConfig.unstableSpaceOrderAccountDataType,
                      content: {'order': 'x'},
                    ),
                  ],
                ),
              },
            ),
          ),
        );
        await pumpEventQueue();
        expect(c.read(spaceOrderProvider)[_roomB], optimistic);

        completer.complete();
        await future;

        final overrides = c.read(spaceOrderProvider);
        expect(overrides, isEmpty);
        expect(readSpaceOrder(b, overrides: overrides), 'x');
      },
    );

    test('m.space_order の書き込み失敗時に unstable を旧値へ補償してロールバックする', () async {
      final accountData = <String, BasicEvent>{
        AppConfig.spaceOrderAccountDataType: BasicEvent(
          type: AppConfig.spaceOrderAccountDataType,
          content: {'order': 'old'},
        ),
        AppConfig.unstableSpaceOrderAccountDataType: BasicEvent(
          type: AppConfig.unstableSpaceOrderAccountDataType,
          content: {'order': 'old-unstable'},
        ),
      };
      final a = _room(_roomA, accountData: accountData);
      final b = _room(_roomB, unstable: 'a');
      when(() => client.getRoomById(const RoomId(_roomA))).thenReturn(a);
      final calls =
          <({String roomId, String type, Map<String, Object?> body})>[];
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((inv) async {
            final type = inv.positionalArguments[2] as String;
            final body = Map<String, Object?>.of(
              inv.positionalArguments[3] as Map<String, Object?>,
            );
            calls.add((
              roomId: (inv.positionalArguments[1] as RoomId).value,
              type: type,
              body: body,
            ));
            if (type == AppConfig.spaceOrderAccountDataType) {
              throw Exception('stable failed');
            }
          });
      final c = container();

      await expectLater(
        c.read(spaceOrderProvider.notifier).reorder([b, a], 1, 0),
        throwsException,
      );

      expect(c.read(spaceOrderProvider), isEmpty);
      expect(calls, hasLength(3));
      expect(calls[0].type, AppConfig.unstableSpaceOrderAccountDataType);
      expect(calls[1].type, AppConfig.spaceOrderAccountDataType);
      expect(calls[2].roomId, _roomA);
      expect(calls[2].type, AppConfig.unstableSpaceOrderAccountDataType);
      expect(calls[2].body, {'order': 'old-unstable'});
    });

    test('m.space_order の書き込み失敗時、unstable 未設定なら空の内容へ補償する', () async {
      final accountData = <String, BasicEvent>{
        AppConfig.spaceOrderAccountDataType: BasicEvent(
          type: AppConfig.spaceOrderAccountDataType,
          content: {'order': 'old'},
        ),
      };
      final a = _room(_roomA, accountData: accountData);
      final b = _room(_roomB, unstable: 'a');
      when(() => client.getRoomById(const RoomId(_roomA))).thenReturn(a);
      final calls =
          <({String roomId, String type, Map<String, Object?> body})>[];
      when(() => client.setAccountDataPerRoom(any(), any(), any(), any()))
          .thenAnswer((inv) async {
            final type = inv.positionalArguments[2] as String;
            final body = Map<String, Object?>.of(
              inv.positionalArguments[3] as Map<String, Object?>,
            );
            calls.add((
              roomId: (inv.positionalArguments[1] as RoomId).value,
              type: type,
              body: body,
            ));
            if (type == AppConfig.spaceOrderAccountDataType) {
              throw Exception('stable failed');
            }
          });
      final c = container();

      await expectLater(
        c.read(spaceOrderProvider.notifier).reorder([b, a], 1, 0),
        throwsException,
      );

      expect(c.read(spaceOrderProvider), isEmpty);
      expect(calls, hasLength(3));
      expect(calls[2].type, AppConfig.unstableSpaceOrderAccountDataType);
      expect(calls[2].body, isEmpty);
    });
  });
}
