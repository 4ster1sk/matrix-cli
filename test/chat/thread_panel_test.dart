// ThreadPanel の最新表示・フォーカススクロール・新着追加時の位置維持テスト。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/features/chat/thread_panel.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'thread_panel_test_support.dart';

void main() {
  setUpAll(() {
    registerFallbackValue(const UserId(threadPanelTestAlice));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ThreadPanel の最新表示とフォーカススクロール', () {
    testWidgets('初期表示で最新の返信が見え、過去履歴を追加しても最新位置を維持する', (tester) async {
      final harness = ThreadPanelTestHarness();
      final root = harness.rootEvent();
      final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
      // Timeline.events は新しい順（index 0 が最新）。
      final liveEvents = [for (var i = 29; i >= 20; i--) replies[i], root];
      final olderHistory = Completer<List<Event>>();
      await harness.pumpPanel(
        tester,
        events: liveEvents,
        history: () => olderHistory.future,
        settle: false,
      );

      expect(find.text('返信 29'), findsOneWidget);
      expect(find.text('返信 0'), findsNothing);

      olderHistory.complete([for (var i = 0; i < 20; i++) replies[i]]);
      await tester.pumpAndSettle();

      expect(find.text('返信 29'), findsOneWidget);
      expect(find.text('返信 0'), findsNothing);
    });

    testWidgets('focusEventId の返信までスクロールし、クリア後に同じ返信へ再度スクロールできる', (
      tester,
    ) async {
      final harness = ThreadPanelTestHarness();
      final root = harness.rootEvent();
      final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
      final events = [for (var i = 29; i >= 0; i--) replies[i], root];
      final container = await harness.pumpPanel(
        tester,
        events: events,
        history: () async => const <Event>[],
      );

      expect(find.text('返信 29'), findsOneWidget);
      expect(find.text('返信 5'), findsNothing);

      container
          .read(navProvider.notifier)
          .openThread(harness.rootId, focusEventId: r'$reply5');
      await tester.pumpAndSettle();

      expect(find.text('返信 5'), findsOneWidget);
      expect(find.text('返信 29'), findsNothing);
      expect(container.read(navProvider).threadFocusEventId, isNull);

      // 最下部（最新）へ戻してから、同じ返信をもう一度フォーカスする。
      await tester.drag(
        find.byType(ScrollablePositionedList),
        const Offset(0, -5000),
      );
      await tester.pumpAndSettle();
      expect(find.text('返信 29'), findsOneWidget);
      expect(find.text('返信 5'), findsNothing);

      container
          .read(navProvider.notifier)
          .openThread(harness.rootId, focusEventId: r'$reply5');
      await tester.pumpAndSettle();

      expect(find.text('返信 5'), findsOneWidget);
      expect(container.read(navProvider).threadFocusEventId, isNull);
    });

    testWidgets('履歴の読み込み完了後に対象が現れたらその返信へスクロールする', (tester) async {
      final harness = ThreadPanelTestHarness();
      final root = harness.rootEvent();
      final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
      final liveEvents = [for (var i = 29; i >= 20; i--) replies[i], root];
      final olderHistory = Completer<List<Event>>();
      final container = await harness.pumpPanel(
        tester,
        events: liveEvents,
        history: () => olderHistory.future,
        settle: false,
      );

      container
          .read(navProvider.notifier)
          .openThread(harness.rootId, focusEventId: r'$reply5');
      await tester.pump();
      expect(container.read(navProvider).threadFocusEventId, r'$reply5');

      olderHistory.complete([for (var i = 0; i < 20; i++) replies[i]]);
      await tester.pumpAndSettle();

      expect(find.text('返信 5'), findsOneWidget);
      expect(container.read(navProvider).threadFocusEventId, isNull);
    });

    testWidgets('対象が見つからないときは最新位置のままフォーカスをクリアする', (tester) async {
      final harness = ThreadPanelTestHarness();
      final root = harness.rootEvent();
      final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
      final events = [for (var i = 29; i >= 0; i--) replies[i], root];
      final container = await harness.pumpPanel(
        tester,
        events: events,
        history: () async => const <Event>[],
      );

      container
          .read(navProvider.notifier)
          .openThread(harness.rootId, focusEventId: r'$missing');
      await tester.pumpAndSettle();

      expect(find.text('返信 29'), findsOneWidget);
      expect(container.read(navProvider).threadFocusEventId, isNull);
    });

    testWidgets('途中までスクロールした状態で新着返信が追加されても閲覧位置を維持する', (tester) async {
      final harness = ThreadPanelTestHarness();
      final root = harness.rootEvent();
      final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
      final events = [for (var i = 29; i >= 0; i--) replies[i], root];
      final container = await harness.pumpPanel(
        tester,
        events: events,
        history: () async => const <Event>[],
      );

      container
          .read(navProvider.notifier)
          .openThread(harness.rootId, focusEventId: r'$reply15');
      await tester.pumpAndSettle();
      expect(find.text('返信 15'), findsOneWidget);
      expect(find.text('返信 30'), findsNothing);
      final before15 = tester.getTopLeft(find.text('返信 15')).dy;
      final before14 = tester.getTopLeft(find.text('返信 14')).dy;

      final newReply = harness.replyEvent(30);
      harness.updateEvents([newReply, ...events]);
      await tester.pumpAndSettle();

      expect(find.text('返信 15'), findsOneWidget);
      expect(find.text('返信 14'), findsOneWidget);
      expect(tester.getTopLeft(find.text('返信 15')).dy, closeTo(before15, 1.0));
      expect(tester.getTopLeft(find.text('返信 14')).dy, closeTo(before14, 1.0));
      expect(find.text('返信 30'), findsNothing);
    });

    testWidgets('最下部付近で新着返信が追加されたら最新の返信が見える', (tester) async {
      final harness = ThreadPanelTestHarness();
      final root = harness.rootEvent();
      final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
      final events = [for (var i = 29; i >= 0; i--) replies[i], root];
      await harness.pumpPanel(
        tester,
        events: events,
        history: () async => const <Event>[],
      );

      expect(find.text('返信 29'), findsOneWidget);
      expect(find.text('返信 30'), findsNothing);

      final newReply = harness.replyEvent(30);
      harness.updateEvents([newReply, ...events]);
      await tester.pumpAndSettle();

      expect(find.text('返信 30'), findsOneWidget);
      expect(find.text('返信 29'), findsOneWidget);
    });

    testWidgets(
      'RightColumn 経由で threadFocusEventId が ThreadPanel に渡り対象へスクロールする',
      (tester) async {
        final harness = ThreadPanelTestHarness();
        final root = harness.rootEvent();
        final replies = [for (var i = 0; i < 30; i++) harness.replyEvent(i)];
        final events = [for (var i = 29; i >= 0; i--) replies[i], root];
        final container = await harness.pumpRightColumn(
          tester,
          events: events,
          history: () async => const <Event>[],
          focusEventId: r'$reply5',
        );

        expect(find.byType(ThreadPanel), findsOneWidget);
        expect(find.text('返信 5'), findsOneWidget);
        expect(find.text('返信 29'), findsNothing);
        expect(container.read(navProvider).threadFocusEventId, isNull);
      },
    );
  });
}
