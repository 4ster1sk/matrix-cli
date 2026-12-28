// チャットヘッダーのボタン表示に関するウィジェットテスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/responsive.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/features/chat/chat_header.dart';
import 'package:sardry/features/chat/chat_settings.dart';
import 'package:sardry/features/chat/chat_settings_button.dart';
import 'package:sardry/features/chat/members_toggle.dart';
import 'package:sardry/features/chat/threads_toggle.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockRoom extends Mock implements Room {}

_MockRoom _room() {
  final room = _MockRoom();
  when(() => room.isDirectChat).thenReturn(false);
  when(() => room.getLocalizedDisplayname()).thenReturn('general');
  when(() => room.topic).thenReturn('');
  when(() => room.encrypted).thenReturn(false);
  when(() => room.getState(EventTypes.RoomCreate)).thenReturn(null);
  return room;
}

Future<ProviderContainer> _pumpChatHeader(
  WidgetTester tester, {
  required Room room,
  required Size size,
  bool showRightPanel = true,
  bool isDesktop = true,
  VoidCallback? onOpenMembers,
}) async {
  final container = ProviderContainer(
    overrides: [isDesktopPlatformProvider.overrideWithValue(isDesktop)],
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
    expect(find.byTooltip(l10n.chatDisplaySettings), findsOneWidget);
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
    expect(find.byTooltip(l10n.chatDisplaySettings), findsOneWidget);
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

  testWidgets('表示設定メニューからスレッド表示・スレッド返信のインライン表示を切り替えられる', (tester) async {
    final container = await _pumpChatHeader(
      tester,
      room: _room(),
      size: const Size(1200, 700),
    );
    expect(
      container.read(chatSettingsProvider).value?.showThreadsInTimeline,
      isTrue,
    );
    expect(
      container.read(chatSettingsProvider).value?.showThreadRepliesInTimeline,
      isFalse,
    );

    await tester.tap(find.byType(ChatSettingsButton));
    await tester.pumpAndSettle();
    expect(find.text(l10n.chatThreadsShowInTimeline), findsOneWidget);
    expect(find.text(l10n.chatThreadRepliesShowInTimeline), findsOneWidget);

    final summaryMenuFinder = find.ancestor(
      of: find.text(l10n.chatThreadsShowInTimeline),
      matching: find.byType(CheckedPopupMenuItem<String>),
    );
    final summaryItem = tester.widget<CheckedPopupMenuItem<String>>(
      summaryMenuFinder,
    );
    expect(summaryItem.checked, isTrue);
    final repliesMenuFinder = find.ancestor(
      of: find.text(l10n.chatThreadRepliesShowInTimeline),
      matching: find.byType(CheckedPopupMenuItem<String>),
    );
    final repliesItem = tester.widget<CheckedPopupMenuItem<String>>(
      repliesMenuFinder,
    );
    expect(repliesItem.checked, isFalse);

    await tester.tap(summaryMenuFinder);
    await tester.pumpAndSettle();
    expect(
      container.read(chatSettingsProvider).value?.showThreadsInTimeline,
      isFalse,
    );
    expect(
      container.read(chatSettingsProvider).value?.showThreadRepliesInTimeline,
      isFalse,
    );

    await tester.tap(find.byType(ChatSettingsButton));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text(l10n.chatThreadRepliesShowInTimeline),
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(chatSettingsProvider).value?.showThreadsInTimeline,
      isFalse,
    );
    expect(
      container.read(chatSettingsProvider).value?.showThreadRepliesInTimeline,
      isTrue,
    );
  });
}
