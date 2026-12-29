// チャットヘッダーのボタン表示に関するウィジェットテスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/responsive.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/chat/chat_header.dart';
import 'package:sardry/features/chat/chat_settings.dart';
import 'package:sardry/features/chat/chat_settings_button.dart';
import 'package:sardry/features/chat/members_toggle.dart';
import 'package:sardry/features/chat/threads_toggle.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

const _roomId = '!room:example.org';

_MockRoom _room() {
  final room = _MockRoom();
  when(() => room.id).thenReturn(const RoomId(_roomId));
  when(() => room.isDirectChat).thenReturn(false);
  when(() => room.membership).thenReturn(Membership.join);
  when(() => room.getLocalizedDisplayname()).thenReturn('general');
  when(() => room.topic).thenReturn('');
  when(() => room.encrypted).thenReturn(false);
  when(() => room.getState(EventTypes.RoomCreate)).thenReturn(null);
  when(() => room.leave()).thenAnswer((_) async {});
  return room;
}

_MockClient _client({List<Room> rooms = const []}) {
  final client = _MockClient();
  when(() => client.rooms).thenReturn(rooms);
  when(() => client.getRoomById(any())).thenReturn(null);
  return client;
}

Future<ProviderContainer> _pumpChatHeader(
  WidgetTester tester, {
  required Room room,
  required Size size,
  bool showRightPanel = true,
  bool isDesktop = true,
  VoidCallback? onOpenMembers,
  Client? client,
  VoiceCallState callState = const VoiceCallState(),
  List<Override> overrides = const [],
}) async {
  final container = ProviderContainer(
    overrides: [
      isDesktopPlatformProvider.overrideWithValue(isDesktop),
      clientProvider.overrideWithValue(client ?? _client()),
      voiceCallStateProvider.overrideWithValue(AsyncData(callState)),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  if (!showRightPanel) {
    container.read(navProvider.notifier).toggleRightPanel();
  }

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
        home: Scaffold(
          body: ChatHeader(room: room, onOpenMembers: onOpenMembers),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  setUpAll(() {
    registerFallbackValue(const RoomId(_roomId));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  void expectRightButtonsInHeader(WidgetTester tester) {
    final headerRect = tester.getRect(find.byType(ChatHeader));
    final settingsRect = tester.getRect(find.byType(ChatSettingsButton));
    final threadsRect = tester.getRect(find.byType(ThreadsToggle));
    expect(headerRect.contains(settingsRect.center), isTrue);
    expect(headerRect.contains(threadsRect.center), isTrue);
    expect(headerRect.right - settingsRect.right, inInclusiveRange(0, 24));
    expect(threadsRect.right, lessThan(settingsRect.left));
  }

  testWidgets('デスクトップではスレッド・メンバー・表示設定ボタンを表示する', (tester) async {
    await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(1200, 700),
      showRightPanel: true,
    );

    expect(find.byType(ThreadsToggle), findsOneWidget);
    expect(find.byType(MembersToggle), findsOneWidget);
    expect(find.byType(ChatSettingsButton), findsOneWidget);
    expect(find.byTooltip(l10n.chatThreads), findsOneWidget);
    expect(find.byTooltip(l10n.chatMembers), findsOneWidget);
    expect(find.byTooltip(l10n.roomSettings), findsOneWidget);
    expectRightButtonsInHeader(tester);

    final membersRect = tester.getRect(find.byType(MembersToggle));
    final settingsRect = tester.getRect(find.byType(ChatSettingsButton));
    expect(membersRect.right, lessThan(settingsRect.left));
  });

  testWidgets('デスクトップで右パネルが閉じているときもメンバーボタンを表示する', (tester) async {
    await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(1200, 700),
      showRightPanel: false,
    );

    expect(find.byType(MembersToggle), findsOneWidget);
    expect(find.byTooltip(l10n.chatMembers), findsOneWidget);
    expectRightButtonsInHeader(tester);
  });

  testWidgets('デスクトップのコンパクトレイアウトではメンバーボタンでドロワーを開く', (tester) async {
    var opened = false;
    await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(800, 700),
      showRightPanel: true,
      onOpenMembers: () => opened = true,
    );

    expect(find.byType(MembersToggle), findsOneWidget);
    expectRightButtonsInHeader(tester);

    await tester.tap(find.byType(MembersToggle));
    expect(opened, isTrue);
  });

  testWidgets('モバイルではメンバーボタンを表示せず、スレッドと表示設定ボタンを表示する', (tester) async {
    await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(400, 700),
      showRightPanel: true,
      isDesktop: false,
    );

    expect(find.byType(MembersToggle), findsNothing);
    expect(find.byIcon(Icons.group_outlined), findsNothing);
    expect(find.byType(ThreadsToggle), findsOneWidget);
    expect(find.byType(ChatSettingsButton), findsOneWidget);
    expect(find.byTooltip(l10n.chatThreads), findsOneWidget);
    expect(find.byTooltip(l10n.roomSettings), findsOneWidget);
    expectRightButtonsInHeader(tester);
  });

  testWidgets('スレッドボタンでスレッド一覧の表示状態を切り替える', (tester) async {
    final container = await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(1200, 700),
    );
    expect(container.read(navProvider).showThreadList, isFalse);

    await tester.tap(find.byType(ThreadsToggle));
    await tester.pump();
    expect(container.read(navProvider).showThreadList, isTrue);
    final context = tester.element(find.byType(ThreadsToggle));
    final activeIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byType(ThreadsToggle),
        matching: find.byIcon(Icons.forum_outlined),
      ),
    );
    expect(activeIcon.color, context.appColors.accentBright);

    await tester.tap(find.byType(ThreadsToggle));
    await tester.pump();
    expect(container.read(navProvider).showThreadList, isFalse);
  });

  testWidgets('表示設定メニューにはスレッド返信のインライン表示のみがあり ON/OFF できる', (tester) async {
    final container = await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(1200, 700),
    );
    expect(
      container.read(chatSettingsProvider).value?.showThreadRepliesInTimeline,
      isTrue,
    );

    await tester.tap(find.byType(ChatSettingsButton));
    await tester.pumpAndSettle();
    expect(find.byType(CheckedPopupMenuItem<String>), findsOneWidget);
    expect(find.text(l10n.chatThreadRepliesShowInTimeline), findsOneWidget);
    expect(find.text(l10n.roomLeave), findsOneWidget);

    final repliesMenuFinder = find.ancestor(
      of: find.text(l10n.chatThreadRepliesShowInTimeline),
      matching: find.byType(CheckedPopupMenuItem<String>),
    );
    final repliesItem = tester.widget<CheckedPopupMenuItem<String>>(
      repliesMenuFinder,
    );
    expect(repliesItem.checked, isTrue);

    await tester.tap(repliesMenuFinder);
    await tester.pumpAndSettle();
    expect(
      container.read(chatSettingsProvider).value?.showThreadRepliesInTimeline,
      isFalse,
    );

    await tester.tap(find.byType(ChatSettingsButton));
    await tester.pumpAndSettle();
    final offItem = tester.widget<CheckedPopupMenuItem<String>>(
      find.ancestor(
        of: find.text(l10n.chatThreadRepliesShowInTimeline),
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    expect(offItem.checked, isFalse);

    await tester.tap(
      find.ancestor(
        of: find.text(l10n.chatThreadRepliesShowInTimeline),
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(chatSettingsProvider).value?.showThreadRepliesInTimeline,
      isTrue,
    );
  });

  group('ルーム退出', () {
    Future<void> openLeaveDialog(WidgetTester tester) async {
      await tester.tap(find.byType(ChatSettingsButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.roomLeave));
      await tester.pumpAndSettle();
    }

    testWidgets('確認ダイアログでキャンセルすると退出しない', (tester) async {
      final room = _room();
      final container = await _pumpChatHeader(
        tester,
        room: room,
        size: const Size(1200, 700),
      );
      container
          .read(navProvider.notifier)
          .openRoom(_roomId, spaceId: '!space:example.org');
      await tester.pump();

      await openLeaveDialog(tester);
      expect(find.text(l10n.roomLeaveConfirmTitle), findsOneWidget);
      expect(find.text(l10n.roomLeaveConfirmBody('general')), findsOneWidget);

      await tester.tap(find.text(l10n.commonCancel));
      await tester.pumpAndSettle();

      verifyNever(() => room.leave());
      expect(container.read(navProvider).roomId, _roomId);
    });

    testWidgets('確認ダイアログで退出するとルームから退出して選択を外す', (tester) async {
      final room = _room();
      final container = await _pumpChatHeader(
        tester,
        room: room,
        size: const Size(1200, 700),
      );
      container
          .read(navProvider.notifier)
          .openRoom(_roomId, spaceId: '!space:example.org');
      await tester.pump();

      await openLeaveDialog(tester);
      await tester.tap(find.text(l10n.roomLeaveAction));
      await tester.pumpAndSettle();

      verify(() => room.leave()).called(1);
      expect(container.read(navProvider).roomId, isNull);
      expect(container.read(navProvider).spaceId, '!space:example.org');
    });

    testWidgets('退出に失敗するとエラーを表示し選択を維持する', (tester) async {
      final room = _room();
      when(() => room.leave())
          .thenAnswer((_) async => throw Exception('failed'));
      final container = await _pumpChatHeader(
        tester,
        room: room,
        size: const Size(1200, 700),
      );
      container
          .read(navProvider.notifier)
          .openRoom(_roomId, spaceId: '!space:example.org');
      await tester.pump();

      await openLeaveDialog(tester);
      await tester.tap(find.text(l10n.roomLeaveAction));
      await tester.pumpAndSettle();

      verify(() => room.leave()).called(1);
      expect(find.text(l10n.roomLeaveFailed), findsOneWidget);
      expect(container.read(navProvider).roomId, _roomId);
    });
  });
}
