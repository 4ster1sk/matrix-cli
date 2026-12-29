// ルームサイドバーのカテゴリ折りたたみ状態に関する回帰テスト。
//
// カテゴリの並び順が変わったときや、別のスペースへ切り替えたときに、
// 折りたたみ状態が別のカテゴリへ移らないことを確認する（Issue #27）。

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// `SpaceChild` は SDK の公開 API から export されていないが、
// `Room.spaceChildren` の要素型として組み立てる必要がある。
// ignore: implementation_imports
import 'package:matrix/src/utils/space_child.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/features/shell/room_sidebar.dart';
import 'package:sardry/features/spaces/space_actions.dart';
import 'package:sardry/features/spaces/space_hierarchy_cache.dart';
import 'package:sardry/features/spaces/space_tree.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'room_sidebar_test_helpers.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));
  final defaultText = l10n.spacesDefaultTextCategory;

  setUpAll(() {
    registerFallbackValue(const RoomId('!fallback:example.org'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('カテゴリの並び順が変わっても折りたたみ状態は同じカテゴリに残る', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', [
      spaceChild(categoryBId, 'a'),
      spaceChild(categoryCId, 'b'),
    ]);
    final client = clientWith({spaceAId: space});
    final hierarchies = <String, Map<String, SpaceRoomInfo>>{
      spaceAId: {
        categoryBId: const SpaceRoomInfo(
          id: categoryBId,
          name: 'B',
          isSpace: true,
          children: [SpaceChildRef(roomBId)],
        ),
        categoryCId: const SpaceRoomInfo(
          id: categoryCId,
          name: 'C',
          isSpace: true,
          children: [SpaceChildRef(roomCId)],
        ),
        roomBId: const SpaceRoomInfo(id: roomBId, name: 'B のルーム'),
        roomCId: const SpaceRoomInfo(id: roomCId, name: 'C のルーム'),
      },
    };

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: hierarchies,
      spaceId: spaceAId,
    );

    // 初期状態は 展開: B → 展開: C の順。
    expect(find.text('▼ B'), findsOneWidget);
    expect(find.text('▼ C'), findsOneWidget);
    expect(find.text('B のルーム'), findsOneWidget);
    expect(find.text('C のルーム'), findsOneWidget);

    // C を折りたたむ。
    await tester.tap(find.text('▼ C'));
    await tester.pumpAndSettle();
    expect(find.text('▶ C'), findsOneWidget);
    expect(find.text('C のルーム'), findsNothing);
    expect(find.text('B のルーム'), findsOneWidget);

    // 同期で order が入れ替わった（B: 'b', C: 'a'）状態を作る。
    final reordered = [
      spaceChild(categoryCId, 'a'),
      spaceChild(categoryBId, 'b'),
    ];
    when(() => space.spaceChildren).thenReturn(reordered);
    container.invalidate(spaceHierarchyProvider(spaceAId));
    await tester.pumpAndSettle();

    // 折りたたんだ C は折りたたまれたまま、B は展開されたまま。
    expect(find.text('▶ C'), findsOneWidget);
    expect(find.text('C のルーム'), findsNothing);
    expect(find.text('▼ B'), findsOneWidget);
    expect(find.text('B のルーム'), findsOneWidget);

    // 実際に並び順が C → B に入れ替わっている。
    expect(
      tester.getTopLeft(find.text('▶ C')).dy,
      lessThan(tester.getTopLeft(find.text('▼ B')).dy),
    );
  });

  testWidgets('スペースヘッダーに m.space タグを表示しない', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', const []);
    final client = clientWith({spaceAId: space});

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
    );

    expect(find.text('スペース A'), findsOneWidget);
    expect(find.text('m.space'), findsNothing);
  });

  testWidgets('別のスペースに切り替えると折りたたみ状態は引き継がれない', (tester) async {
    final spaceA = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
    final spaceB = spaceRoom(spaceBId, 'スペース B', [spaceChild(roomBId, 'a')]);
    final client = clientWith({spaceAId: spaceA, spaceBId: spaceB});
    final hierarchies = <String, Map<String, SpaceRoomInfo>>{
      spaceAId: {roomAId: const SpaceRoomInfo(id: roomAId, name: 'A のルーム')},
      spaceBId: {roomBId: const SpaceRoomInfo(id: roomBId, name: 'B のルーム')},
    };

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: hierarchies,
      spaceId: spaceAId,
    );

    expect(find.text('スペース A'), findsOneWidget);
    expect(find.text('A のルーム'), findsOneWidget);

    // スペース A の既定テキストカテゴリを折りたたむ。
    await tester.tap(find.text('▼ $defaultText'));
    await tester.pumpAndSettle();
    expect(find.text('▶ $defaultText'), findsOneWidget);
    expect(find.text('A のルーム'), findsNothing);

    // スペース B へ切り替える。
    container.read(navProvider.notifier).selectSpace(spaceBId);
    await tester.pumpAndSettle();

    expect(find.text('スペース B'), findsOneWidget);
    // スペース B の既定テキストカテゴリは展開されている。
    expect(find.text('▼ $defaultText'), findsOneWidget);
    expect(find.text('B のルーム'), findsOneWidget);
    expect(find.text('A のルーム'), findsNothing);
  });

  testWidgets('スペースを切り替えるとスクロール位置は先頭に戻る', (tester) async {
    // どちらのスペースもサイドバーより縦に長くし、切り替え時に
    // コンテンツが短いせいで 0 にクランプされる偽陽性を避ける。
    const count = 18;
    String categoryId(String space, int i) => '!$space-category-$i:example.org';
    String roomId(String space, int i) => '!$space-room-$i:example.org';

    List<SpaceChild> spaceChildren(String space) => [
      for (var i = 0; i < count; i++) spaceChild(categoryId(space, i), 'o$i'),
    ];

    Map<String, SpaceRoomInfo> hierarchyOf(String space) => {
      for (var i = 0; i < count; i++)
        categoryId(space, i): SpaceRoomInfo(
          id: categoryId(space, i),
          name: '$space カテゴリ $i',
          isSpace: true,
          children: [SpaceChildRef(roomId(space, i))],
        ),
      for (var i = 0; i < count; i++)
        roomId(space, i): SpaceRoomInfo(
          id: roomId(space, i),
          name: '$space ルーム $i',
        ),
    };

    final spaceA = spaceRoom(spaceAId, 'スペース A', spaceChildren('a'));
    final spaceB = spaceRoom(spaceBId, 'スペース B', spaceChildren('b'));
    final client = clientWith({spaceAId: spaceA, spaceBId: spaceB});
    final hierarchies = <String, Map<String, SpaceRoomInfo>>{
      spaceAId: hierarchyOf('a'),
      spaceBId: hierarchyOf('b'),
    };

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: hierarchies,
      spaceId: spaceAId,
    );

    expect(find.text('スペース A'), findsOneWidget);
    final scrollable = find.descendant(
      of: find.byType(RoomSidebar),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);

    // スペース B の階層を先に読み込んでおき、切り替え直後にツリーが
    // 一瞬空になってスクロール位置が 0 にクランプされるのを避ける。
    final keepB = container.listen(
      spaceHierarchyProvider(spaceBId),
      (previous, next) {},
      fireImmediately: true,
    );
    addTearDown(keepB.close);
    await tester.pumpAndSettle();

    // 下方向へスクロールしておく。
    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );

    // スペース B へ切り替えると、スクロール位置は先頭に戻る。
    container.read(navProvider.notifier).selectSpace(spaceBId);
    await tester.pumpAndSettle();

    expect(find.text('スペース B'), findsOneWidget);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
  });

  testWidgets('初回取得中は参加済みルームを描画せず、完了後に同時に描画する', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', [
      // 参加済みを order 'b'、未参加を order 'a' にして、参加済みだけを
      // 先に描画した場合に並び順が崩れる状態を作る。
      spaceChild(roomAId, 'b'),
      spaceChild(roomBId, 'a'),
    ]);
    final client = clientWith({
      spaceAId: space,
      roomAId: joinedRoom(roomAId, '参加済みルーム'),
    });
    final completer = Completer<Map<String, SpaceRoomInfo>>();

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (_) => completer.future,
      settle: false,
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('スペース A'), findsOneWidget);
    expect(find.text('参加済みルーム'), findsNothing);

    completer.complete({
      roomBId: const SpaceRoomInfo(id: roomBId, name: '未参加ルーム'),
    });
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('参加済みルーム'), findsOneWidget);
    expect(find.text('未参加ルーム'), findsOneWidget);
    // 取得完了後は order 順どおり未参加ルームが上に来る。
    expect(
      tester.getTopLeft(find.text('未参加ルーム')).dy,
      lessThan(tester.getTopLeft(find.text('参加済みルーム')).dy),
    );
  });

  testWidgets('キャッシュがある場合は取得完了を待たずに描画し、取得後に最新データへ更新する', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', [
      spaceChild(roomAId, 'a'),
      spaceChild(roomBId, 'b'),
    ]);
    final client = clientWith({spaceAId: space});
    final completer = Completer<Map<String, SpaceRoomInfo>>();

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (_) => completer.future,
      prepare: (container) {
        container.read(spaceHierarchyCacheProvider.notifier).put(spaceAId, {
          roomAId: const SpaceRoomInfo(id: roomAId, name: 'キャッシュ A'),
          roomBId: const SpaceRoomInfo(id: roomBId, name: 'キャッシュ B'),
        });
      },
      settle: false,
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('キャッシュ A'), findsOneWidget);
    expect(find.text('キャッシュ B'), findsOneWidget);

    completer.complete({
      roomAId: const SpaceRoomInfo(id: roomAId, name: '最新 A'),
      roomBId: const SpaceRoomInfo(id: roomBId, name: '最新 B'),
    });
    await tester.pumpAndSettle();

    expect(find.text('最新 A'), findsOneWidget);
    expect(find.text('最新 B'), findsOneWidget);
    expect(find.text('キャッシュ A'), findsNothing);
    expect(find.text('キャッシュ B'), findsNothing);
  });

  testWidgets('全ルーム参加済みのスペースはキャッシュが無くても取得完了を待たずに描画する', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', [
      spaceChild(roomAId, 'a'),
      spaceChild(roomBId, 'b'),
    ]);
    final client = clientWith({
      spaceAId: space,
      roomAId: joinedRoom(roomAId, '参加済み A'),
      roomBId: joinedRoom(roomBId, '参加済み B'),
    });
    final completer = Completer<Map<String, SpaceRoomInfo>>();

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (_) => completer.future,
      settle: false,
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('参加済み A'), findsOneWidget);
    expect(find.text('参加済み B'), findsOneWidget);

    completer.complete(const {});
    await tester.pumpAndSettle();
  });

  testWidgets('別スペースへの切り替え時も取得完了まで参加済みルームを描画しない', (tester) async {
    final spaceA = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
    final spaceB = spaceRoom(spaceBId, 'スペース B', [
      spaceChild(roomBId, 'a'),
      spaceChild(roomCId, 'b'),
    ]);
    final client = clientWith({
      spaceAId: spaceA,
      spaceBId: spaceB,
      roomBId: joinedRoom(roomBId, 'B の参加済み'),
    });
    final completerB = Completer<Map<String, SpaceRoomInfo>>();

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (id) {
        if (id == spaceAId) {
          return Future.value({
            roomAId: const SpaceRoomInfo(id: roomAId, name: 'A の未参加'),
          });
        }
        return completerB.future;
      },
    );

    expect(find.text('A の未参加'), findsOneWidget);

    container.read(navProvider.notifier).selectSpace(spaceBId);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('スペース B'), findsOneWidget);
    expect(find.text('B の参加済み'), findsNothing);
    expect(find.text('A の未参加'), findsNothing);

    completerB.complete({
      roomCId: const SpaceRoomInfo(id: roomCId, name: 'B の未参加'),
    });
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('B の参加済み'), findsOneWidget);
    expect(find.text('B の未参加'), findsOneWidget);
  });

  testWidgets('再取得中は直前のルーム一覧を維持する', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', [
      spaceChild(roomAId, 'a'),
      spaceChild(roomBId, 'b'),
    ]);
    final client = clientWith({
      spaceAId: space,
      roomAId: joinedRoom(roomAId, '参加済みルーム'),
    });
    var calls = 0;
    final refreshCompleter = Completer<Map<String, SpaceRoomInfo>>();

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (_) {
        calls++;
        if (calls == 1) {
          return Future.value({
            roomBId: const SpaceRoomInfo(id: roomBId, name: '未参加・旧名'),
          });
        }
        return refreshCompleter.future;
      },
    );

    expect(find.text('参加済みルーム'), findsOneWidget);
    expect(find.text('未参加・旧名'), findsOneWidget);

    container.invalidate(spaceHierarchyProvider(spaceAId));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('参加済みルーム'), findsOneWidget);
    expect(find.text('未参加・旧名'), findsOneWidget);

    refreshCompleter.complete({
      roomBId: const SpaceRoomInfo(id: roomBId, name: '未参加・新名'),
    });
    await tester.pumpAndSettle();

    expect(find.text('未参加・新名'), findsOneWidget);
    expect(find.text('未参加・旧名'), findsNothing);
  });

  testWidgets('初回取得に失敗した場合は参加済みルームでフォールバックする', (tester) async {
    final space = spaceRoom(spaceAId, 'スペース A', [
      spaceChild(roomAId, 'a'),
      spaceChild(roomBId, 'b'),
    ]);
    final client = clientWith({
      spaceAId: space,
      roomAId: joinedRoom(roomAId, '参加済みルーム'),
    });
    var calls = 0;
    final retryCompleter = Completer<Map<String, SpaceRoomInfo>>();

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (_) async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return retryCompleter.future;
      },
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.text('参加済みルーム'), findsOneWidget);
    expect(find.text('未参加ルーム'), findsNothing);

    // Pull-to-Refresh で再取得を開始し、完了を保留する。
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // 再試行中もフォールバック表示と RefreshIndicator を維持する。
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('参加済みルーム'), findsOneWidget);
    expect(find.text('未参加ルーム'), findsNothing);

    retryCompleter.complete({
      roomBId: const SpaceRoomInfo(id: roomBId, name: '未参加ルーム'),
    });
    await tester.pumpAndSettle();

    expect(find.text('参加済みルーム'), findsOneWidget);
    expect(find.text('未参加ルーム'), findsOneWidget);
  });

  testWidgets('スペース A の更新中にスペース B へ切り替えると B 側に更新表示が残らない', (tester) async {
    final spaceA = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
    final spaceB = spaceRoom(spaceBId, 'スペース B', [spaceChild(roomBId, 'a')]);
    final client = clientWith({spaceAId: spaceA, spaceBId: spaceB});
    var aCalls = 0;
    final refreshCompleter = Completer<Map<String, SpaceRoomInfo>>();

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      loadHierarchy: (id) {
        if (id == spaceAId) {
          aCalls++;
          if (aCalls == 1) {
            return Future.value({
              roomAId: const SpaceRoomInfo(id: roomAId, name: 'A の未参加'),
            });
          }
          return refreshCompleter.future;
        }
        return Future.value({
          roomBId: const SpaceRoomInfo(id: roomBId, name: 'B の未参加'),
        });
      },
    );

    expect(find.text('A の未参加'), findsOneWidget);

    // B の階層を先に読み込んでおき、切り替え時に初回ローディングを挟まず
    // RefreshIndicator の State が再利用される状況を作る。
    final keepB = container.listen(
      spaceHierarchyProvider(spaceBId),
      (previous, next) {},
      fireImmediately: true,
    );
    addTearDown(keepB.close);
    await tester.pumpAndSettle();
    expect(find.text('A の未参加'), findsOneWidget);

    // A で Pull-to-Refresh を開始し、完了を保留する。
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(aCalls, 2);

    // B へ切り替えると、A の更新状態を引き継がず refresh 表示が消える。
    container.read(navProvider.notifier).selectSpace(spaceBId);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('スペース B'), findsOneWidget);
    expect(find.text('B の未参加'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    refreshCompleter.complete(const {});
    await tester.pumpAndSettle();
  });

  testWidgets('スペース退出時にそのスペースのキャッシュだけをメモリと保存先から削除する', (tester) async {
    final spaceA = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
    final spaceB = spaceRoom(spaceBId, 'スペース B', [spaceChild(roomBId, 'a')]);
    when(() => spaceA.leave()).thenAnswer((_) async {});
    final client = clientWith({spaceAId: spaceA, spaceBId: spaceB});
    when(() => client.rooms).thenReturn(const []);

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      prepare: (container) {
        final cache = container.read(spaceHierarchyCacheProvider.notifier);
        cache.put(spaceAId, {
          roomAId: const SpaceRoomInfo(id: roomAId, name: 'A キャッシュ'),
        });
        cache.put(spaceBId, {
          roomBId: const SpaceRoomInfo(id: roomBId, name: 'B キャッシュ'),
        });
      },
    );
    await tester.pumpAndSettle();
    final store = container.read(spaceHierarchyCacheStoreProvider);
    await store.idle;
    expect((await store.load()).keys.toSet(), {spaceAId, spaceBId});

    await tester.tap(find.byTooltip(l10n.shellSpaceMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.shellLeaveSpace));
    await tester.pumpAndSettle();
    await store.idle;

    verify(() => spaceA.leave()).called(1);
    final memory = container.read(spaceHierarchyCacheProvider);
    expect(memory.containsKey(spaceAId), isFalse);
    expect(memory.containsKey(spaceBId), isTrue);
    final disk = await store.load();
    expect(disk.containsKey(spaceAId), isFalse);
    expect(disk.containsKey(spaceBId), isTrue);
  });

  testWidgets('スペース退出に失敗した場合はキャッシュを残す', (tester) async {
    final spaceA = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
    final spaceB = spaceRoom(spaceBId, 'スペース B', [spaceChild(roomBId, 'a')]);
    when(() => spaceA.leave())
        .thenAnswer((_) async => throw Exception('leave failed'));
    final client = clientWith({spaceAId: spaceA, spaceBId: spaceB});

    final container = await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceAId,
      prepare: (container) {
        final cache = container.read(spaceHierarchyCacheProvider.notifier);
        cache.put(spaceAId, {
          roomAId: const SpaceRoomInfo(id: roomAId, name: 'A キャッシュ'),
        });
        cache.put(spaceBId, {
          roomBId: const SpaceRoomInfo(id: roomBId, name: 'B キャッシュ'),
        });
      },
    );
    await tester.pumpAndSettle();
    final store = container.read(spaceHierarchyCacheStoreProvider);
    await store.idle;

    await tester.tap(find.byTooltip(l10n.shellSpaceMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.shellLeaveSpace));
    await tester.pumpAndSettle();
    await store.idle;

    verify(() => spaceA.leave()).called(1);
    final memory = container.read(spaceHierarchyCacheProvider);
    expect(memory.containsKey(spaceAId), isTrue);
    expect(memory.containsKey(spaceBId), isTrue);
    final disk = await store.load();
    expect(disk.containsKey(spaceAId), isTrue);
    expect(disk.containsKey(spaceBId), isTrue);
  });

  group('ルーム退出', () {
    testWidgets('スペース内の参加済みテキストルームを右クリックして退出できる', (tester) async {
      final roomA = joinedRoom(roomAId, 'ルーム A');
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
      final client = clientWith({spaceAId: space, roomAId: roomA});
      when(() => client.rooms).thenReturn([space, roomA]);
      final container = await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
      );
      container.read(navProvider.notifier).openRoom(roomAId, spaceId: spaceAId);
      await tester.pumpAndSettle();

      await openRoomLeaveDialog(tester, 'ルーム A', l10n);
      await confirmRoomLeave(tester, l10n);

      verify(() => roomA.leave()).called(1);
      expect(container.read(navProvider).roomId, isNull);
    });

    testWidgets('スペース内の参加済みボイスルームを右クリックして退出できる', (tester) async {
      final roomB = joinedRoom(roomBId, '通話ボイス', voice: true);
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomBId, 'a')]);
      final client = clientWith({spaceAId: space, roomBId: roomB});
      when(() => client.rooms).thenReturn([space, roomB]);
      final container = await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
        overrides: [
          roomVoiceParticipantsProvider(roomBId)
              .overrideWith((ref) => Stream.value(const [])),
        ],
      );
      container
          .read(navProvider.notifier)
          .openRoom(roomBId, view: MainView.voice, spaceId: spaceAId);
      await tester.pumpAndSettle();

      await openRoomLeaveDialog(tester, '通話ボイス', l10n);
      await confirmRoomLeave(tester, l10n);

      verify(() => roomB.leave()).called(1);
      expect(container.read(navProvider).roomId, isNull);
    });

    testWidgets('未参加ルームを右クリックしても退出メニューは出ない', (tester) async {
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomBId, 'a')]);
      final client = clientWith({spaceAId: space});
      when(() => client.rooms).thenReturn([space]);
      await pumpSidebar(
        tester,
        client: client,
        hierarchies: {
          spaceAId: {
            roomBId: const SpaceRoomInfo(
              id: roomBId,
              name: '未参加ルーム',
              joined: false,
            ),
          },
        },
        spaceId: spaceAId,
      );

      await tester.tap(find.text('未参加ルーム'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();

      expect(find.text(l10n.roomLeave), findsNothing);
    });

    testWidgets('右クリック時に最新の Room を参照し退出済みならメニューを出さない', (tester) async {
      final roomA = joinedRoom(roomAId, 'ルーム A');
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
      final client = clientWith({spaceAId: space, roomAId: roomA});
      when(() => client.rooms).thenReturn([space, roomA]);
      await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
      );

      // build 後にメンバーシップが変わっても最新の Room を参照する。
      when(() => roomA.membership).thenReturn(Membership.leave);
      await tester.tap(find.text('ルーム A'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();

      expect(find.text(l10n.roomLeave), findsNothing);
    });

    testWidgets('長押しでもルーム退出メニューが開く', (tester) async {
      final roomA = joinedRoom(roomAId, 'ルーム A');
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
      final client = clientWith({spaceAId: space, roomAId: roomA});
      when(() => client.rooms).thenReturn([space, roomA]);
      await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
      );

      await tester.longPress(find.text('ルーム A'));
      await tester.pumpAndSettle();

      expect(find.text(l10n.roomLeave), findsOneWidget);
    });

    testWidgets('別ルーム退出時は現在の選択を維持し履歴だけ消す', (tester) async {
      final roomA = joinedRoom(roomAId, 'ルーム A');
      final roomB = joinedRoom(roomBId, 'ルーム B');
      final spaceA = spaceRoom(spaceAId, 'スペース A', [
        spaceChild(roomAId, 'a'),
        spaceChild(roomBId, 'b'),
      ]);
      final spaceB = spaceRoom(spaceBId, 'スペース B', [spaceChild(roomAId, 'a')]);
      final client = clientWith({
        spaceAId: spaceA,
        spaceBId: spaceB,
        roomAId: roomA,
        roomBId: roomB,
      });
      when(() => client.rooms).thenReturn([spaceA, spaceB, roomA, roomB]);
      final container = await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
      );
      final nav = container.read(navProvider.notifier);
      nav.openRoom(roomAId, spaceId: spaceBId);
      nav.selectSpace(spaceAId);
      nav.openRoom(roomBId, spaceId: spaceAId);
      nav.openThread(r'$root');
      nav.toggleThreadList();
      await tester.pumpAndSettle();

      await openRoomLeaveDialog(tester, 'ルーム A', l10n);
      await confirmRoomLeave(tester, l10n);

      verify(() => roomA.leave()).called(1);
      final state = container.read(navProvider);
      expect(state.spaceId, spaceAId);
      expect(state.roomId, roomBId);
      expect(state.threadRootId, r'$root');
      expect(state.rightPanel, RightPanel.thread);
      expect(state.showThreadList, isTrue);
      expect(state.lastRoomBySpace.containsKey(spaceBId), isFalse);
      expect(state.lastViewBySpace.containsKey(spaceBId), isFalse);
      expect(state.lastRoomBySpace[spaceAId], roomBId);
    });

    testWidgets('ホーム一覧の DM・その他のルームを右クリックして退出できる', (tester) async {
      final dm = homeRoom('!dm:example.org', 'DM ルーム', direct: true);
      final other = homeRoom('!other:example.org', 'その他ルーム');
      final client = clientWith({dm.id: dm, other.id: other});
      when(() => client.rooms).thenReturn([dm, other]);
      await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: null,
      );

      await openRoomLeaveDialog(tester, 'DM ルーム', l10n);
      await confirmRoomLeave(tester, l10n);
      verify(() => dm.leave()).called(1);

      await openRoomLeaveDialog(tester, 'その他ルーム', l10n);
      await confirmRoomLeave(tester, l10n);
      verify(() => other.leave()).called(1);
    });

    testWidgets('通話中のボイスルーム退出時は先に VoiceController.leave を呼ぶ', (tester) async {
      final voiceRoom = joinedRoom(roomBId, '通話ボイス', voice: true);
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomBId, 'a')]);
      final client = clientWith({spaceAId: space, roomBId: voiceRoom});
      when(() => client.rooms).thenReturn([space, voiceRoom]);
      final voiceController = MockVoiceController();
      when(() => voiceController.leave()).thenAnswer((_) async {});
      await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
        callState: const VoiceCallState(
          roomId: roomBId,
          status: VoiceConnectionStatus.connected,
        ),
        overrides: [
          voiceControllerProvider.overrideWithValue(voiceController),
          roomVoiceParticipantsProvider(roomBId)
              .overrideWith((ref) => Stream.value(const [])),
        ],
      );

      await openRoomLeaveDialog(tester, '通話ボイス', l10n);
      await confirmRoomLeave(tester, l10n);

      verifyInOrder([() => voiceController.leave(), () => voiceRoom.leave()]);
    });

    testWidgets('接続失敗状態の通話でも先に VoiceController.leave を呼ぶ', (tester) async {
      final voiceRoom = joinedRoom(roomBId, '通話ボイス', voice: true);
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomBId, 'a')]);
      final client = clientWith({spaceAId: space, roomBId: voiceRoom});
      when(() => client.rooms).thenReturn([space, voiceRoom]);
      final voiceController = MockVoiceController();
      when(() => voiceController.leave()).thenAnswer((_) async {});
      await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
        callState: const VoiceCallState(
          roomId: roomBId,
          status: VoiceConnectionStatus.failed,
        ),
        overrides: [
          voiceControllerProvider.overrideWithValue(voiceController),
          roomVoiceParticipantsProvider(roomBId)
              .overrideWith((ref) => Stream.value(const [])),
        ],
      );

      await openRoomLeaveDialog(tester, '通話ボイス', l10n);
      await confirmRoomLeave(tester, l10n);

      verifyInOrder([() => voiceController.leave(), () => voiceRoom.leave()]);
    });

    testWidgets('通話退出に失敗するとエラー表示し退出せず再度ダイアログを開ける', (tester) async {
      final voiceRoom = joinedRoom(roomBId, '通話ボイス', voice: true);
      final space = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomBId, 'a')]);
      final client = clientWith({spaceAId: space, roomBId: voiceRoom});
      when(() => client.rooms).thenReturn([space, voiceRoom]);
      final voiceController = MockVoiceController();
      when(() => voiceController.leave())
          .thenAnswer((_) async => throw Exception('failed'));
      final container = await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
        callState: const VoiceCallState(
          roomId: roomBId,
          status: VoiceConnectionStatus.connected,
        ),
        overrides: [
          voiceControllerProvider.overrideWithValue(voiceController),
          roomVoiceParticipantsProvider(roomBId)
              .overrideWith((ref) => Stream.value(const [])),
        ],
      );
      container
          .read(navProvider.notifier)
          .openRoom(roomBId, view: MainView.voice, spaceId: spaceAId);
      await tester.pumpAndSettle();

      await openRoomLeaveDialog(tester, '通話ボイス', l10n);
      await confirmRoomLeave(tester, l10n);

      expect(find.text(l10n.roomLeaveFailed), findsOneWidget);
      verifyNever(() => voiceRoom.leave());
      expect(container.read(navProvider).roomId, roomBId);

      // 退出処理中フラグが解除され、再度ダイアログを開ける。
      await openRoomLeaveDialog(tester, '通話ボイス', l10n);
      await tester.tap(find.text(l10n.commonCancel));
      await tester.pumpAndSettle();
    });

    testWidgets('退出後に対象スペースを再取得し非表示スペースのキャッシュを破棄する', (tester) async {
      final roomA = joinedRoom(roomAId, 'ルーム A');
      final spaceA = spaceRoom(spaceAId, 'スペース A', [spaceChild(roomAId, 'a')]);
      final spaceB = spaceRoom(spaceBId, 'スペース B', [spaceChild(roomAId, 'a')]);
      final client = clientWith({
        spaceAId: spaceA,
        spaceBId: spaceB,
        roomAId: roomA,
      });
      when(() => client.rooms).thenReturn([spaceA, spaceB, roomA]);
      var callsA = 0;
      final container = await pumpSidebar(
        tester,
        client: client,
        hierarchies: const {},
        spaceId: spaceAId,
        loadHierarchy: (id) async {
          if (id == spaceAId) callsA++;
          return const {};
        },
        prepare: (container) {
          final cache = container.read(spaceHierarchyCacheProvider.notifier);
          cache.put(spaceAId, {
            roomAId: const SpaceRoomInfo(id: roomAId, name: 'A キャッシュ'),
          });
          cache.put(spaceBId, {
            roomAId: const SpaceRoomInfo(id: roomAId, name: 'B キャッシュ'),
          });
          // トップレベル一覧にも現在スペースにも含まれない子スペース。
          cache.put(hiddenChildSpaceId, {
            roomAId: const SpaceRoomInfo(id: roomAId, name: '子スペース キャッシュ'),
          });
        },
      );
      await tester.pumpAndSettle();
      final store = container.read(spaceHierarchyCacheStoreProvider);
      await store.idle;
      expect(callsA, 1);
      final memory = container.read(spaceHierarchyCacheProvider);
      expect(memory.containsKey(spaceBId), isTrue);
      expect(memory.containsKey(hiddenChildSpaceId), isTrue);

      await openRoomLeaveDialog(tester, 'ルーム A', l10n);
      await confirmRoomLeave(tester, l10n);
      await store.idle;

      expect(callsA, greaterThanOrEqualTo(2));
      final after = container.read(spaceHierarchyCacheProvider);
      expect(after.containsKey(spaceBId), isFalse);
      expect(after.containsKey(hiddenChildSpaceId), isFalse);
      final disk = await store.load();
      expect(disk.containsKey(spaceBId), isFalse);
      expect(disk.containsKey(hiddenChildSpaceId), isFalse);
    });
  });
}
