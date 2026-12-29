// ルームサイドバーのテスト用ヘルパー。

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// `SpaceChild` は SDK の公開 API から export されていないが、
// `Room.spaceChildren` の要素型として組み立てる必要がある。
// ignore: implementation_imports
import 'package:matrix/src/utils/space_child.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/core/app_config.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/shell/room_sidebar.dart';
import 'package:sardry/features/spaces/space_actions.dart';
import 'package:sardry/features/spaces/space_tree.dart';
import 'package:sardry/features/voice/voice_controller.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

class MockClient extends Mock implements Client {}

class MockRoom extends Mock implements Room {}

class MockStrippedStateEvent extends Mock implements StrippedStateEvent {}

class MockVoiceController extends Mock implements VoiceController {}

const spaceAId = '!space-a:example.org';
const spaceBId = '!space-b:example.org';
const categoryBId = '!category-b:example.org';
const categoryCId = '!category-c:example.org';
const roomAId = '!room-a:example.org';
const roomBId = '!room-b:example.org';
const roomCId = '!room-c:example.org';
const hiddenChildSpaceId = '!hidden-child:example.org';

/// スペースの `m.space.child` 1 件分。子ルームの情報自体は
/// `spaceHierarchyProvider` の override から供給する。
SpaceChild spaceChild(String roomId, String order) {
  final event = MockStrippedStateEvent();
  when(() => event.type).thenReturn(EventTypes.SpaceChild);
  when(() => event.stateKey).thenReturn(roomId);
  when(() => event.content).thenReturn({'order': order});
  return SpaceChild.fromState(event);
}

/// スペースの [Room]。`buildSpaceTree` と `_SpaceHeader` が読むものだけを返す。
MockRoom spaceRoom(String id, String name, List<SpaceChild> children) {
  final room = MockRoom();
  when(() => room.id).thenReturn(RoomId(id));
  when(() => room.membership).thenReturn(Membership.join);
  when(() => room.isSpace).thenReturn(true);
  when(() => room.getLocalizedDisplayname()).thenReturn(name);
  when(() => room.spaceChildren).thenReturn(children);
  when(() => room.notificationCount).thenReturn(0);
  when(() => room.highlightCount).thenReturn(0);
  when(() => room.encrypted).thenReturn(false);
  when(() => room.topic).thenReturn('');
  when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));
  when(() => room.canChangeStateEvent(EventTypes.SpaceChild)).thenReturn(true);
  return room;
}

/// 参加済みの通常ルーム。
MockRoom joinedRoom(String id, String name, {bool voice = false}) {
  final room = MockRoom();
  when(() => room.id).thenReturn(RoomId(id));
  when(() => room.membership).thenReturn(Membership.join);
  when(() => room.isSpace).thenReturn(false);
  when(() => room.isDirectChat).thenReturn(false);
  when(() => room.getLocalizedDisplayname()).thenReturn(name);
  when(() => room.spaceChildren).thenReturn(const []);
  when(() => room.notificationCount).thenReturn(0);
  when(() => room.highlightCount).thenReturn(0);
  when(() => room.encrypted).thenReturn(false);
  when(() => room.topic).thenReturn('');
  when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));
  when(() => room.leave()).thenAnswer((_) async {});
  if (voice) {
    final event = MockStrippedStateEvent();
    when(() => event.content).thenReturn({'type': AppConfig.voiceRoomType});
    when(() => room.getState(EventTypes.RoomCreate)).thenReturn(event);
  } else {
    when(() => room.getState(EventTypes.RoomCreate)).thenReturn(null);
  }
  return room;
}

/// ホーム一覧に表示する参加済みルーム。
MockRoom homeRoom(String id, String name, {bool direct = false}) {
  final room = MockRoom();
  when(() => room.id).thenReturn(RoomId(id));
  when(() => room.membership).thenReturn(Membership.join);
  when(() => room.isSpace).thenReturn(false);
  when(() => room.isDirectChat).thenReturn(direct);
  when(() => room.directChatMatrixID).thenReturn(null);
  when(() => room.getLocalizedDisplayname()).thenReturn(name);
  when(() => room.avatar).thenReturn(null);
  when(() => room.isUnread).thenReturn(false);
  when(() => room.hasNewMessages).thenReturn(false);
  when(() => room.notificationCount).thenReturn(0);
  when(() => room.highlightCount).thenReturn(0);
  when(() => room.spaceParents).thenReturn(const []);
  when(() => room.getState(EventTypes.RoomCreate)).thenReturn(null);
  when(() => room.leave()).thenAnswer((_) async {});
  return room;
}

/// スペースの Room だけを返し、子ルームは階層プロバイダに任せる Client。
MockClient clientWith(Map<String, Room> rooms) {
  final client = MockClient();
  when(() => client.getRoomById(any())).thenAnswer((invocation) {
    final id = invocation.positionalArguments.first as RoomId;
    return rooms[id];
  });
  return client;
}

Future<ProviderContainer> pumpSidebar(
  WidgetTester tester, {
  required Client client,
  required Map<String, Map<String, SpaceRoomInfo>> hierarchies,
  String? spaceId,
  Future<Map<String, SpaceRoomInfo>> Function(String spaceId)? loadHierarchy,
  bool settle = true,
  VoiceCallState callState = const VoiceCallState(),
  List<Override> overrides = const [],
  void Function(ProviderContainer container)? prepare,
}) async {
  final container = ProviderContainer(
    overrides: [
      clientProvider.overrideWithValue(client),
      syncTickProvider.overrideWithValue(const AsyncData(0)),
      voiceCallStateProvider.overrideWithValue(AsyncData(callState)),
      // 毎回新しい Map を返し、invalidate のたびに確実に再描画させる。
      spaceHierarchyProvider.overrideWith((ref, id) async {
        if (loadHierarchy != null) return loadHierarchy(id);
        return Map<String, SpaceRoomInfo>.of(hierarchies[id] ?? {});
      }),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  if (spaceId != null) {
    container.read(navProvider.notifier).selectSpace(spaceId);
  }
  prepare?.call(container);

  await tester.binding.setSurfaceSize(const Size(1000, 700));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: RoomSidebar()),
      ),
    ),
  );
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
  return container;
}

/// 右クリックでルーム退出メニューを開き、確認ダイアログまで進める。
Future<void> openRoomLeaveDialog(
  WidgetTester tester,
  String label,
  AppLocalizations l10n,
) async {
  await tester.tap(find.text(label), buttons: kSecondaryMouseButton);
  await tester.pumpAndSettle();
  expect(find.text(l10n.roomLeave), findsOneWidget);
  await tester.tap(find.text(l10n.roomLeave));
  await tester.pumpAndSettle();
  expect(find.text(l10n.roomLeaveConfirmTitle), findsOneWidget);
}

/// 確認ダイアログの退出ボタンを押す。
Future<void> confirmRoomLeave(
  WidgetTester tester,
  AppLocalizations l10n,
) async {
  await tester.tap(find.text(l10n.roomLeaveAction));
  await tester.pumpAndSettle();
}
