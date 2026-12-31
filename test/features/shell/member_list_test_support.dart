// 右カラム・メンバー一覧・ルーム情報テスト用の共通フィクスチャと pump ヘルパー。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// `SpaceChild` は SDK の公開 API から export されていないが、
// `Room.spaceChildren` の要素型として組み立てる必要がある。
// ignore: implementation_imports
import 'package:matrix/src/utils/space_child.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/shell/member_list.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

class MockClient extends Mock implements Client {}

class MockRoom extends Mock implements Room {}

class MockUser extends Mock implements User {}

class MockStrippedStateEvent extends Mock implements StrippedStateEvent {}

class MockEvent extends Mock implements Event {}

const kRoomId = '!room:example.org';
const kVoiceRoomId = '!voice:example.org';

SpaceChild spaceChild(String roomId, {String? order}) {
  final event = MockStrippedStateEvent();
  when(() => event.type).thenReturn(EventTypes.SpaceChild);
  when(() => event.stateKey).thenReturn(roomId);
  when(() => event.content).thenReturn({
    'via': <String>['example.org'],
    'order': ?order,
  });
  return SpaceChild.fromState(event);
}

MockRoom mockRoom({
  String id = kRoomId,
  Map<String, PowerLevel> powerLevels = const {},
  bool isSpace = false,
  Membership membership = Membership.join,
  String? displayName,
  List<SpaceChild> spaceChildren = const [],
  String canonicalAlias = '',
  String? createSenderId,
}) {
  final room = MockRoom();
  when(() => room.id).thenReturn(RoomId(id));
  when(() => room.isSpace).thenReturn(isSpace);
  when(() => room.membership).thenReturn(membership);
  when(() => room.spaceChildren).thenReturn(spaceChildren);
  when(() => room.encrypted).thenReturn(true);
  when(() => room.canonicalAlias).thenReturn(RoomAlias(canonicalAlias));
  if (createSenderId != null) {
    final createEvent = MockEvent();
    when(() => createEvent.senderId).thenReturn(UserId(createSenderId));
    when(() => createEvent.content).thenReturn(const <String, Object?>{});
    when(() => room.getState(EventTypes.RoomCreate)).thenReturn(createEvent);
  } else {
    when(() => room.getState(EventTypes.RoomCreate)).thenReturn(null);
  }
  when(() => room.getLocalizedDisplayname()).thenReturn(displayName ?? id);
  when(() => room.getPowerLevelByUserId(any())).thenAnswer((invocation) {
    final userId = invocation.positionalArguments.first as UserId;
    return powerLevels[userId.toString()] ?? PowerLevel.user;
  });
  return room;
}

MockUser mockUser(String id, String displayName) {
  final user = MockUser();
  when(() => user.id).thenReturn(UserId(id));
  when(() => user.calcDisplayname()).thenReturn(displayName);
  when(() => user.avatarUrl).thenReturn(null);
  return user;
}

MockClient mockClient({
  String? userId,
  List<Room> rooms = const <Room>[],
  Map<String, Room> roomById = const {},
}) {
  final client = MockClient();
  when(() => client.userID).thenReturn(userId == null ? null : UserId(userId));
  when(() => client.rooms).thenReturn(rooms);
  when(() => client.getRoomById(any())).thenAnswer((invocation) {
    final id = invocation.positionalArguments.first as RoomId;
    return roomById[id];
  });
  return client;
}

MockClient mockClientForRoom(
  Room? room, {
  String? userId,
  List<Room> rooms = const <Room>[],
}) {
  return mockClient(userId: userId, rooms: rooms, roomById: {kRoomId: ?room});
}

Future<ProviderContainer> pumpRoomInfo(
  WidgetTester tester, {
  required Room room,
}) async {
  final targetRoomId = room.id;
  final container = ProviderContainer(
    overrides: [
      clientProvider.overrideWithValue(
        mockClient(roomById: {targetRoomId: room}),
      ),
      syncTickProvider.overrideWithValue(const AsyncData(0)),
      voiceCallStateProvider.overrideWith(
        (ref) => Stream.value(
          VoiceCallState(
            roomId: targetRoomId,
            status: VoiceConnectionStatus.connected,
            e2ee: true,
          ),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(AppBuiltinThemes.green.dark),
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: RoomInfoWidget(roomId: targetRoomId),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> pumpRightColumn(
  WidgetTester tester, {
  required Room room,
  required Size size,
}) async {
  final container = ProviderContainer(
    overrides: [
      clientProvider.overrideWithValue(mockClientForRoom(room)),
      syncTickProvider.overrideWithValue(const AsyncData(0)),
      roomMembersProvider(kRoomId).overrideWith((ref) async => const <User>[]),
      voiceCallStateProvider.overrideWith(
        (ref) => Stream.value(const VoiceCallState()),
      ),
    ],
  );
  addTearDown(container.dispose);

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(AppBuiltinThemes.green.dark),
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: Center(child: RightColumn(roomId: kRoomId)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<ProviderContainer> pumpMemberList(
  WidgetTester tester, {
  required Room? room,
  required List<User> users,
  String? selfUserId,
  String? spaceId,
  List<Room> rooms = const <Room>[],
  Map<String, List<VoiceParticipant>> voiceParticipants = const {},
  AppPalette? palette,
}) async {
  final roomById = <String, Room>{
    for (final r in [?room, ...rooms]) r.id: r,
  };
  final participants = <String, List<VoiceParticipant>>{
    kRoomId: const <VoiceParticipant>[],
    for (final r in rooms) r.id: const <VoiceParticipant>[],
    ...voiceParticipants,
  };
  final container = ProviderContainer(
    overrides: [
      clientProvider.overrideWithValue(
        mockClient(userId: selfUserId, rooms: rooms, roomById: roomById),
      ),
      syncTickProvider.overrideWithValue(const AsyncData(0)),
      roomMembersProvider(kRoomId).overrideWith((ref) async => users),
      for (final entry in participants.entries)
        roomVoiceParticipantsProvider(entry.key)
            .overrideWith((ref) => Stream.value(entry.value)),
    ],
  );
  addTearDown(container.dispose);
  if (spaceId != null) {
    container.read(navProvider.notifier).selectSpace(spaceId);
  }

  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(palette ?? AppBuiltinThemes.green.dark),
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SizedBox(width: 240, child: MemberList(roomId: kRoomId)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}
