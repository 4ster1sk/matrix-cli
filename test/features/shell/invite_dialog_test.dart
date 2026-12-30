// スペース・ルームへのユーザー招待ダイアログとメニュー導線のウィジェットテスト。

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/spaces/invite_actions.dart';
import 'package:sardry/features/spaces/invite_candidate_tile.dart';
import 'package:sardry/features/spaces/invite_dialog.dart';
import 'package:sardry/features/spaces/invite_dialog_controller.dart';
import 'package:sardry/features/spaces/space_tree.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

import 'room_sidebar_test_helpers.dart';

class _InviteHarness extends StatelessWidget {
  const _InviteHarness({required this.room});
  final Room room;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => unawaited(showInviteUserDialog(context, room: room)),
          child: const Text('open-invite'),
        ),
      ),
    );
  }
}

void _stubClient(MockClient client) {
  when(() => client.userID).thenReturn(const UserId('@me:example.org'));
  when(() => client.inviteUser(any(), any())).thenAnswer((_) async {});
  when(() => client.searchUserDirectory(any(), limit: any(named: 'limit')))
      .thenAnswer(
        (_) async =>
            SearchUserDirectoryResponse(limited: false, results: const []),
      );
  when(() => client.getProfileFromUserId(any())).thenAnswer(
    (inv) async => Profile(userId: inv.positionalArguments.first as UserId),
  );
}

Future<void> _pumpInviteDialog(
  WidgetTester tester, {
  required MockClient client,
  required MockRoom room,
  Size? physicalSize,
  double keyboardInset = 0,
}) async {
  if (physicalSize != null) {
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  if (keyboardInset > 0) {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset);
    addTearDown(tester.view.resetViewInsets);
  }
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        clientProvider.overrideWithValue(client),
        inviteSearchDebounceProvider.overrideWithValue(Duration.zero),
      ],
      child: MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: _InviteHarness(room: room),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('open-invite'));
  await tester.pumpAndSettle();
}

List<Profile> _searchResults(ProviderContainer container) {
  final search = container.read(inviteDialogControllerProvider(roomIdA)).search;
  expect(search, isA<InviteSearchResults>());
  return (search as InviteSearchResults).results;
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  setUpAll(() {
    registerFallbackValue(const RoomId('!fallback:example.org'));
    registerFallbackValue(const UserId('@fallback:example.org'));
  });

  testWidgets('スペースのヘッダーメニューから招待ダイアログを開き手入力で招待できる', (tester) async {
    final space = spaceRoom(spaceIdA, 'スペース A', [spaceChild(roomIdA, 'a')]);
    final client = clientWith({spaceIdA: space});
    _stubClient(client);

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceIdA,
      overrides: [
        inviteSearchDebounceProvider.overrideWithValue(Duration.zero),
      ],
    );

    await tester.tap(find.byTooltip(l10n.shellSpaceMenu));
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserMenu), findsOneWidget);
    expect(find.text(l10n.shellInviteLink), findsOneWidget);

    await tester.tap(find.text(l10n.inviteUserMenu));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l10n.inviteUserDialogTitle('スペース A')), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@alice:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();

    verify(
      () => client.inviteUser(
        const RoomId(spaceIdA),
        const UserId('@alice:example.org'),
      ),
    ).called(1);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l10n.inviteUserInvited), findsOneWidget);
  });

  testWidgets('ルームの右クリックメニューから招待ダイアログを開く', (tester) async {
    final room = joinedRoom(roomIdA, '参加済みルーム');
    final space = spaceRoom(spaceIdA, 'スペース A', [spaceChild(roomIdA, 'a')]);
    final client = clientWith({spaceIdA: space, roomIdA: room});
    _stubClient(client);

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceIdA,
    );

    await tester.tap(find.text('参加済みルーム'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserMenu), findsOneWidget);

    await tester.tap(find.text(l10n.inviteUserMenu));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l10n.inviteUserDialogTitle('参加済みルーム')), findsOneWidget);
  });

  testWidgets('検索結果の候補から招待でき、招待済み表示になる', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(
      () => client.searchUserDirectory(any(), limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => SearchUserDirectoryResponse(
        limited: true,
        results: [
          Profile(
            userId: const UserId('@alice:example.org'),
            displayName: 'Alice',
          ),
          Profile(userId: const UserId('@bob:example.org'), displayName: 'Bob'),
        ],
      ),
    );

    await _pumpInviteDialog(tester, client: client, room: room);
    await tester.enterText(find.byType(TextField), 'ali');
    await tester.pumpAndSettle();

    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text(l10n.inviteUserSearchLimited), findsOneWidget);

    final aliceTile = find.ancestor(
      of: find.text('Alice'),
      matching: find.byType(InviteCandidateTile),
    );
    await tester.tap(
      find.descendant(of: aliceTile, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();

    verify(
      () => client.inviteUser(
        const RoomId(roomIdA),
        const UserId('@alice:example.org'),
      ),
    ).called(1);
    expect(
      find.descendant(
        of: aliceTile,
        matching: find.text(l10n.inviteUserInvited),
      ),
      findsOneWidget,
    );
  });

  testWidgets('ユーザー検索が使えなくても手入力で招待できる', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(() => client.searchUserDirectory(any(), limit: any(named: 'limit')))
        .thenAnswer(
          (_) async => throw MatrixException.fromJson({
            'errcode': 'M_UNRECOGNIZED',
            'error': 'user directory disabled',
          }),
        );

    await _pumpInviteDialog(tester, client: client, room: room);
    await tester.enterText(find.byType(TextField), 'alice');
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserSearchUnavailable), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@bob:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();

    verify(
      () => client.inviteUser(
        const RoomId(roomIdA),
        const UserId('@bob:example.org'),
      ),
    ).called(1);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('ユーザー検索のレート制限は理由を表示し手入力は続けられる', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(() => client.searchUserDirectory(any(), limit: any(named: 'limit')))
        .thenAnswer(
          (_) async => throw MatrixException.fromJson({
            'errcode': 'M_LIMIT_EXCEEDED',
            'error': 'slow down',
          }),
        );

    await _pumpInviteDialog(tester, client: client, room: room);
    await tester.enterText(find.byType(TextField), 'alice');
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureRateLimited), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@bob:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();

    verify(
      () => client.inviteUser(
        const RoomId(roomIdA),
        const UserId('@bob:example.org'),
      ),
    ).called(1);
  });

  testWidgets('招待 API のエラー理由を表示する', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);

    await _pumpInviteDialog(tester, client: client, room: room);

    Future<void> tryInvite(String userId, String errcode) async {
      when(() => client.inviteUser(any(), any())).thenAnswer(
        (_) async => throw MatrixException.fromJson({
          'errcode': errcode,
          'error': 'server error',
        }),
      );
      await tester.enterText(find.byType(TextField), userId);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, l10n.inviteUserAction),
      );
      await tester.pumpAndSettle();
    }

    await tryInvite('@a:example.org', 'M_FORBIDDEN');
    expect(find.text(l10n.inviteFailureForbidden), findsOneWidget);

    await tryInvite('@b:example.org', 'M_LIMIT_EXCEEDED');
    expect(find.text(l10n.inviteFailureRateLimited), findsOneWidget);

    await tryInvite('@c:example.org', 'M_INVITE_BLOCKED');
    expect(find.text(l10n.inviteFailureBlocked), findsOneWidget);
  });

  testWidgets('候補行の招待失敗はユーザーごとに保持され他の招待で消えない', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(
      () => client.searchUserDirectory(any(), limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => SearchUserDirectoryResponse(
        limited: false,
        results: [
          Profile(
            userId: const UserId('@alice:example.org'),
            displayName: 'Alice',
          ),
          Profile(userId: const UserId('@bob:example.org'), displayName: 'Bob'),
        ],
      ),
    );
    when(() => client.inviteUser(any(), any())).thenAnswer((inv) async {
      final userId = inv.positionalArguments[1] as UserId;
      if (userId == const UserId('@alice:example.org')) {
        throw MatrixException.fromJson({
          'errcode': 'M_FORBIDDEN',
          'error': 'nope',
        });
      }
    });

    await _pumpInviteDialog(tester, client: client, room: room);
    await tester.enterText(find.byType(TextField), 'al');
    await tester.pumpAndSettle();

    final aliceTile = find.ancestor(
      of: find.text('Alice'),
      matching: find.byType(InviteCandidateTile),
    );
    final bobTile = find.ancestor(
      of: find.text('Bob'),
      matching: find.byType(InviteCandidateTile),
    );
    await tester.tap(
      find.descendant(of: aliceTile, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: aliceTile,
        matching: find.text(l10n.inviteFailureForbidden),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: bobTile, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: bobTile, matching: find.text(l10n.inviteUserInvited)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: aliceTile,
        matching: find.text(l10n.inviteFailureForbidden),
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'bo');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: aliceTile,
        matching: find.text(l10n.inviteFailureForbidden),
      ),
      findsOneWidget,
    );

    when(() => client.inviteUser(any(), any())).thenAnswer((_) async {});
    await tester.tap(
      find.descendant(of: aliceTile, matching: find.byType(FilledButton)),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: aliceTile,
        matching: find.text(l10n.inviteFailureForbidden),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: aliceTile,
        matching: find.text(l10n.inviteUserInvited),
      ),
      findsOneWidget,
    );
  });

  testWidgets('禁止されている候補には招待ボタンを出さない', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    when(
      () => room.getState(
        EventTypes.RoomMember,
        const UserId('@bob:example.org'),
      ),
    ).thenReturn(
      StrippedStateEvent(
        type: EventTypes.RoomMember,
        content: const {'membership': 'ban'},
        senderId: const UserId('@me:example.org'),
      ),
    );
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(
      () => client.searchUserDirectory(any(), limit: any(named: 'limit')),
    ).thenAnswer(
      (_) async => SearchUserDirectoryResponse(
        limited: false,
        results: [
          Profile(userId: const UserId('@bob:example.org'), displayName: 'Bob'),
        ],
      ),
    );

    await _pumpInviteDialog(tester, client: client, room: room);
    await tester.enterText(find.byType(TextField), 'bo');
    await tester.pumpAndSettle();

    final bobTile = find.ancestor(
      of: find.text('Bob'),
      matching: find.byType(InviteCandidateTile),
    );
    expect(
      find.descendant(of: bobTile, matching: find.text(l10n.inviteUserBanned)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bobTile, matching: find.byType(FilledButton)),
      findsNothing,
    );
  });

  testWidgets('不正な ID・自分自身・招待済みユーザーは事前にエラーを表示する', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    when(
      () => room.getState(
        EventTypes.RoomMember,
        const UserId('@invited:example.org'),
      ),
    ).thenReturn(
      StrippedStateEvent(
        type: EventTypes.RoomMember,
        content: const {'membership': 'invite'},
        senderId: const UserId('@me:example.org'),
      ),
    );
    final client = clientWith({roomIdA: room});
    _stubClient(client);

    await _pumpInviteDialog(tester, client: client, room: room);

    await tester.enterText(find.byType(TextField), 'not-an-id');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureInvalidUserId), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@me:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureSelf), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@invited:example.org');
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(FilledButton, l10n.inviteUserInvited),
      findsOneWidget,
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureAlreadyInvited), findsOneWidget);
    verifyNever(() => client.inviteUser(any(), any()));
  });

  testWidgets('招待後もダイアログを閉じずに続けて別のユーザーを招待できる', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);

    await _pumpInviteDialog(tester, client: client, room: room);

    await tester.enterText(find.byType(TextField), '@alice:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l10n.inviteUserInvited), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@bob:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    verify(
      () => client.inviteUser(
        const RoomId(roomIdA),
        const UserId('@alice:example.org'),
      ),
    ).called(1);
    verify(
      () => client.inviteUser(
        const RoomId(roomIdA),
        const UserId('@bob:example.org'),
      ),
    ).called(1);
  });

  testWidgets('招待権限がないスペースではヘッダーにユーザー招待メニューを出さない', (tester) async {
    final space = spaceRoom(spaceIdA, 'スペース A', const []);
    when(() => space.ownPowerLevel).thenReturn(PowerLevel.user);
    when(() => space.getState(EventTypes.RoomPowerLevels)).thenReturn(
      StrippedStateEvent(
        type: EventTypes.RoomPowerLevels,
        content: const {'invite': 50},
        senderId: const UserId('@admin:example.org'),
      ),
    );
    final client = clientWith({spaceIdA: space});
    _stubClient(client);

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceIdA,
    );

    await tester.tap(find.byTooltip(l10n.shellSpaceMenu));
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserMenu), findsNothing);
    expect(find.text(l10n.shellInviteLink), findsOneWidget);
  });

  testWidgets('DM の右クリックメニューにはユーザー招待を出さない', (tester) async {
    final dm = joinedRoom('!dm:example.org', 'ダイレクト');
    when(() => dm.isDirectChat).thenReturn(true);
    final client = clientWith({'!dm:example.org': dm}, allRooms: [dm]);
    _stubClient(client);

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: null,
    );

    await tester.tap(find.text('ダイレクト'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserMenu), findsNothing);
    expect(find.text(l10n.roomLeave), findsOneWidget);
  });

  testWidgets('招待権限がないルームでは右クリックメニューにユーザー招待を出さない', (tester) async {
    final room = joinedRoom(roomIdA, '参加済みルーム');
    when(() => room.ownPowerLevel).thenReturn(PowerLevel.user);
    when(() => room.getState(EventTypes.RoomPowerLevels)).thenReturn(
      StrippedStateEvent(
        type: EventTypes.RoomPowerLevels,
        content: const {'invite': 50},
        senderId: const UserId('@admin:example.org'),
      ),
    );
    final space = spaceRoom(spaceIdA, 'スペース A', [spaceChild(roomIdA, 'a')]);
    final client = clientWith({spaceIdA: space, roomIdA: room});
    _stubClient(client);

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: const {},
      spaceId: spaceIdA,
    );

    await tester.tap(find.text('参加済みルーム'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserMenu), findsNothing);
    expect(find.text(l10n.roomLeave), findsOneWidget);
  });

  testWidgets('未参加ルームの右クリックメニューにはユーザー招待を出さない', (tester) async {
    final space = spaceRoom(spaceIdA, 'スペース A', [spaceChild(roomIdB, 'a')]);
    final client = clientWith({spaceIdA: space});
    _stubClient(client);

    await pumpSidebar(
      tester,
      client: client,
      hierarchies: {
        spaceIdA: {roomIdB: const SpaceRoomInfo(id: roomIdB, name: '未参加ルーム')},
      },
      spaceId: spaceIdA,
    );

    await tester.tap(find.text('未参加ルーム'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteUserMenu), findsNothing);
    expect(find.text(l10n.roomLeave), findsNothing);
  });

  testWidgets('キーボード表示中の小さい画面でも検索結果をスクロールできる', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(() => client.searchUserDirectory(any(), limit: any(named: 'limit')))
        .thenAnswer(
          (_) async => SearchUserDirectoryResponse(
            limited: false,
            results: [
              for (var i = 0; i < 20; i++)
                Profile(
                  userId: UserId('@user$i:example.org'),
                  displayName: 'User $i',
                ),
            ],
          ),
        );

    await _pumpInviteDialog(
      tester,
      client: client,
      room: room,
      physicalSize: const Size(400, 800),
      keyboardInset: 300,
    );
    await tester.enterText(find.byType(TextField), 'user');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('User 19'), findsOneWidget);
  });

  testWidgets('手入力の失敗は対象ユーザーの入力中だけ表示され別ユーザーの成功で消えない', (tester) async {
    final room = joinedRoom(roomIdA, 'テストルーム');
    final client = clientWith({roomIdA: room});
    _stubClient(client);
    when(() => client.inviteUser(any(), any())).thenAnswer((inv) async {
      final userId = inv.positionalArguments[1] as UserId;
      if (userId == const UserId('@a:example.org')) {
        throw MatrixException.fromJson({
          'errcode': 'M_FORBIDDEN',
          'error': 'nope',
        });
      }
    });

    await _pumpInviteDialog(tester, client: client, room: room);

    await tester.enterText(find.byType(TextField), '@a:example.org');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureForbidden), findsOneWidget);

    await tester.enterText(find.byType(TextField), '@b:example.org');
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureForbidden), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, l10n.inviteUserAction));
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureForbidden), findsNothing);

    await tester.enterText(find.byType(TextField), '@a:example.org');
    await tester.pumpAndSettle();
    expect(find.text(l10n.inviteFailureForbidden), findsOneWidget);
  });

  group('InviteDialogController', () {
    ProviderContainer containerWith(MockClient client) => ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        inviteSearchDebounceProvider.overrideWithValue(
          const Duration(milliseconds: 20),
        ),
      ],
    );

    test('デバウンス中に検索語が変わると古い検索をキャンセルする', () {
      fakeAsync((async) {
        final client = MockClient();
        final searches = <String>[];
        when(
          () => client.searchUserDirectory(any(), limit: any(named: 'limit')),
        ).thenAnswer((inv) async {
          searches.add(inv.positionalArguments.first as String);
          return SearchUserDirectoryResponse(limited: false, results: const []);
        });
        final container = containerWith(client);
        final provider = inviteDialogControllerProvider(roomIdA);
        final subscription = container.listen(provider, (_, _) {});
        final controller = container.read(provider.notifier);

        controller.setQuery('ab');
        async.elapse(const Duration(milliseconds: 10));
        controller.setQuery('abc');
        async.elapse(const Duration(milliseconds: 10));
        expect(searches, isEmpty);
        async.elapse(const Duration(milliseconds: 10));
        async.flushMicrotasks();
        expect(searches, ['abc']);
        subscription.close();
        container.dispose();
      });
    });

    test('古い検索結果は新しい検索結果を上書きしない', () {
      fakeAsync((async) {
        final client = MockClient();
        final first = Completer<SearchUserDirectoryResponse>();
        final second = Completer<SearchUserDirectoryResponse>();
        when(
          () => client.searchUserDirectory(any(), limit: any(named: 'limit')),
        ).thenAnswer((inv) {
          final term = inv.positionalArguments.first as String;
          return term == 'ab' ? first.future : second.future;
        });
        final container = containerWith(client);
        final provider = inviteDialogControllerProvider(roomIdA);
        final subscription = container.listen(provider, (_, _) {});
        final controller = container.read(provider.notifier);

        controller.setQuery('ab');
        async.elapse(const Duration(milliseconds: 20));
        controller.setQuery('abc');
        async.elapse(const Duration(milliseconds: 20));

        second.complete(
          SearchUserDirectoryResponse(
            limited: false,
            results: [
              Profile(
                userId: const UserId('@bob:example.org'),
                displayName: 'Bob',
              ),
            ],
          ),
        );
        async.flushMicrotasks();
        expect(
          _searchResults(container).single.userId,
          const UserId('@bob:example.org'),
        );

        first.complete(
          SearchUserDirectoryResponse(
            limited: false,
            results: [
              Profile(
                userId: const UserId('@alice:example.org'),
                displayName: 'Alice',
              ),
            ],
          ),
        );
        async.flushMicrotasks();
        expect(
          _searchResults(container).single.userId,
          const UserId('@bob:example.org'),
        );
        subscription.close();
        container.dispose();
      });
    });

    test('手入力の失敗はユーザーごとに保持され並行招待で干渉しない', () async {
      final room = joinedRoom(roomIdA, 'テストルーム');
      final client = clientWith({roomIdA: room});
      _stubClient(client);
      final first = Completer<void>();
      final second = Completer<void>();
      when(() => client.inviteUser(any(), any())).thenAnswer((inv) {
        final userId = inv.positionalArguments[1] as UserId;
        return userId == const UserId('@a:example.org')
            ? first.future
            : second.future;
      });
      final container = containerWith(client);
      addTearDown(container.dispose);
      final provider = inviteDialogControllerProvider(roomIdA);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      final controller = container.read(provider.notifier);

      final firstFuture = controller.invite('@a:example.org');
      final secondFuture = controller.invite('@b:example.org');
      first.completeError(
        MatrixException.fromJson({'errcode': 'M_FORBIDDEN', 'error': 'no'}),
      );
      await firstFuture;
      second.complete();
      await secondFuture;

      final state = container.read(provider);
      expect(
        state.manualFailuresByUserId['@a:example.org'],
        InviteFailure.forbidden,
      );
      expect(
        state.manualFailuresByUserId.containsKey('@b:example.org'),
        isFalse,
      );
      expect(state.invited, contains('@b:example.org'));
    });

    test('候補行からの招待成功で同じユーザーの手入力エラーも消える', () async {
      final room = joinedRoom(roomIdA, 'テストルーム');
      final client = clientWith({roomIdA: room});
      _stubClient(client);
      var shouldFail = true;
      when(() => client.inviteUser(any(), any())).thenAnswer((_) async {
        if (shouldFail) {
          throw MatrixException.fromJson({
            'errcode': 'M_FORBIDDEN',
            'error': 'no',
          });
        }
      });
      final container = containerWith(client);
      addTearDown(container.dispose);
      final provider = inviteDialogControllerProvider(roomIdA);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      final controller = container.read(provider.notifier);

      await controller.invite('@a:example.org');
      expect(
        container.read(provider).manualFailuresByUserId['@a:example.org'],
        InviteFailure.forbidden,
      );

      shouldFail = false;
      await controller.invite('@a:example.org', fromCandidate: true);
      final state = container.read(provider);
      expect(
        state.manualFailuresByUserId.containsKey('@a:example.org'),
        isFalse,
      );
      expect(state.failuresByUserId.containsKey('@a:example.org'), isFalse);
      expect(state.invited, contains('@a:example.org'));
    });
  });
}
