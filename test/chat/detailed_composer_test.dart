// 詳細入力画面モードの Widget テスト。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/chat/chat_settings.dart';
import 'package:sardry/features/chat/composer_state.dart';
import 'package:sardry/features/chat/composer_ui_state.dart';
import 'package:sardry/features/chat/detailed_composer_view.dart';
import 'package:sardry/features/chat/mention_list.dart';
import 'package:sardry/features/chat/pending_attachment_list.dart';
import 'package:sardry/features/chat/pending_attachment_strip.dart';
import 'package:sardry/features/chat/target_bar.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'composer_attachment_test_helpers.dart';

void main() {
  setUpAll(registerComposerTestFallbacks);

  const roomKey = '!room:example.org';
  final l10n = lookupAppLocalizations(const Locale('ja'));
  Finder inDetailed(Finder matching) => find.descendant(
    of: find.byType(DetailedComposerView),
    matching: matching,
  );

  late ComposerTestHarness harness;
  late MockRoom room;
  late FakeFilePicker fakePicker;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = ComposerTestHarness();
    room = harness.room;
    fakePicker = harness.fakePicker;
  });

  tearDown(() {
    harness.restore();
  });

  MockEvent mockEvent(String id, String body, {String senderName = 'Alice'}) {
    final ev = MockEvent();
    final user = MockUser();
    when(() => user.calcDisplayname()).thenReturn(senderName);
    when(() => ev.eventId).thenReturn(EventId(id));
    when(() => ev.body).thenReturn(body);
    when(() => ev.content).thenReturn({'body': body});
    when(
      () => ev.calcLocalizedBody(
        any(),
        hideReply: any(named: 'hideReply'),
        hideEdit: any(named: 'hideEdit'),
      ),
    ).thenReturn(body);
    when(() => ev.senderFromMemoryOrFallback).thenReturn(user);
    return ev;
  }

  Widget buildApp(ProviderContainer container) =>
      buildComposerApp(container, room);

  Future<void> openDetailed(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('composer.expand')));
    await tester.pumpAndSettle();
  }

  testWidgets('詳細入力の開閉で本文・添付・返信先を共有し、閉じると通常入力へフォーカスが戻る', (tester) async {
    fakePicker.nextFiles = [
      FakePlatformFile(name: 'note.txt', bytes: Uint8List.fromList([1, 2])),
    ];
    final replyEvent = mockEvent(r'$reply1', '元のメッセージ');
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    container.read(composerTargetProvider(roomKey).notifier).reply(replyEvent);
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('composer.input')),
      '通常モードの下書き',
    );
    await tester.tap(find.byTooltip(l10n.chatAttachFile));
    await waitForPump(
      tester,
      () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
      reason: 'PendingAttachmentTile',
    );

    await openDetailed(tester);

    final normalTf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    final detailedTf = tester.widget<TextField>(
      find.byKey(const Key('detailedComposer.input')),
    );
    expect(detailedTf.controller, same(normalTf.controller));
    expect(detailedTf.controller!.text, '通常モードの下書き');
    expect(detailedTf.focusNode!.hasFocus, isTrue);
    expect(normalTf.focusNode!.hasFocus, isFalse);
    expect(inDetailed(find.byType(TargetBar)), findsOneWidget);
    expect(find.byType(PendingAttachmentList), findsOneWidget);
    expect(
      inDetailed(find.text(l10n.chatPendingAttachmentsCount(1))),
      findsOneWidget,
    );
    expect(find.byKey(const Key('detailedComposer.close')), findsOneWidget);
    expect(find.byKey(const Key('detailedComposer.send')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('detailedComposer.input')),
      '詳細モードで編集',
    );
    await tester.pump();
    expect(normalTf.controller!.text, '詳細モードで編集');

    await tester.tap(find.byKey(const Key('detailedComposer.close')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('detailedComposer.input')), findsNothing);
    final normalAfter = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(normalAfter.controller!.text, '詳細モードで編集');
    expect(normalAfter.focusNode!.hasFocus, isTrue);
    expect(
      container.read(composerUiProvider(roomKey)).pending.single.name,
      'note.txt',
    );
    expect(container.read(composerTargetProvider(roomKey)).replyTo, replyEvent);
  });

  testWidgets('投稿不可ルームでは展開ボタンが無効で詳細入力画面を開けない', (tester) async {
    when(() => room.canSendDefaultMessages).thenReturn(false);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    final expand = find.byKey(const Key('composer.expand'));
    expect(tester.widget<IconButton>(expand).onPressed, isNull);

    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.byType(DetailedComposerView), findsNothing);
  });

  testWidgets('詳細入力画面を開いたまま背面 Composer が破棄されると詳細画面が安全に閉じる', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      buildComposerApp(
        container,
        room,
        composerKey: const ValueKey('composer-before'),
      ),
    );
    await openDetailed(tester);
    expect(find.byType(DetailedComposerView), findsOneWidget);

    await tester.pumpWidget(
      buildComposerApp(
        container,
        room,
        composerKey: const ValueKey('composer-after'),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(DetailedComposerView), findsNothing);
  });

  testWidgets('上部右側の送信ボタンは送信中に無効化され、送信成功で詳細入力が自動で閉じる', (tester) async {
    final completer = Completer<EventId?>();
    when(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenAnswer((_) => completer.future);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await openDetailed(tester);

    final sendFinder = find.byKey(const Key('detailedComposer.send'));
    final sendRect = tester.getRect(sendFinder);
    final inputRect = tester.getRect(
      find.byKey(const Key('detailedComposer.input')),
    );
    final viewRect = tester.getRect(find.byType(DetailedComposerView));
    expect(sendRect.top, lessThan(inputRect.top));
    expect(sendRect.center.dx, greaterThan(viewRect.center.dx));

    await tester.enterText(
      find.byKey(const Key('detailedComposer.input')),
      '送信成功する本文',
    );
    await tester.tap(sendFinder);
    await tester.pump();

    expect(tester.widget<FilledButton>(sendFinder).onPressed, isNull);

    completer.complete(const EventId(r'$sent'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('detailedComposer.input')), findsNothing);
    verify(
      () => room.sendTextEvent(
        '送信成功する本文',
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).called(1);
  });

  testWidgets('編集時は保存ボタンになり、送信失敗時は詳細入力を閉じず本文・添付・編集対象を復元する', (tester) async {
    final editEvent = mockEvent(r'$edit1', '編集前の本文');
    fakePicker.nextFiles = [
      FakePlatformFile(name: 'draft.txt', bytes: Uint8List.fromList([1])),
    ];
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenThrow(Exception('upload failed'));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    container.read(composerTargetProvider(roomKey).notifier).edit(editEvent);
    await tester.pump();
    await tester.tap(find.byTooltip(l10n.chatAttachFile));
    await waitForPump(
      tester,
      () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
      reason: 'PendingAttachmentTile',
    );
    await tester.enterText(find.byKey(const Key('composer.input')), '編集後の下書き');

    await openDetailed(tester);
    final sendFinder = find.byKey(const Key('detailedComposer.send'));
    expect(inDetailed(find.text(l10n.commonSave)), findsOneWidget);

    await tester.tap(sendFinder);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('detailedComposer.input')), findsOneWidget);
    final detailedTf = tester.widget<TextField>(
      find.byKey(const Key('detailedComposer.input')),
    );
    expect(detailedTf.controller!.text, '編集後の下書き');
    expect(detailedTf.focusNode!.hasFocus, isTrue);
    expect(find.byType(PendingAttachmentList), findsOneWidget);
    expect(
      container.read(composerUiProvider(roomKey)).pending.single.name,
      'draft.txt',
    );
    expect(container.read(composerTargetProvider(roomKey)).editing, editEvent);
    expect(inDetailed(find.text(l10n.commonSave)), findsOneWidget);
  });

  testWidgets('添付を長押しドラッグで並び替えた順のまま送信される', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    fakePicker.nextFiles = [
      FakePlatformFile(name: 'first.txt', bytes: Uint8List.fromList([1])),
      FakePlatformFile(name: 'second.txt', bytes: Uint8List.fromList([2])),
      FakePlatformFile(name: 'third.txt', bytes: Uint8List.fromList([3])),
    ];
    final sentNames = <String>[];
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenAnswer((invocation) async {
      final file = invocation.positionalArguments.first as MatrixFile;
      sentNames.add(file.name);
      return EventId('$file${sentNames.length}');
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip(l10n.chatAttachFile));
    await waitForPump(
      tester,
      () => find.byType(PendingAttachmentTile).evaluate().length == 3,
      reason: 'PendingAttachmentTile x3',
    );

    await openDetailed(tester);
    expect(find.byType(PendingAttachmentList), findsOneWidget);

    // 先頭の行を長押しして 3 行目の下までドラッグし、末尾へ移動する。
    final start = tester.getCenter(find.text('first.txt'));
    final end = tester.getCenter(find.text('third.txt')) + const Offset(0, 30);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 1; i <= 5; i++) {
      await gesture.moveTo(Offset.lerp(start, end, i / 5)!);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      container.read(composerUiProvider(roomKey)).pending.map((f) => f.name),
      ['second.txt', 'third.txt', 'first.txt'],
    );

    await tester.tap(find.byKey(const Key('detailedComposer.send')));
    await tester.pumpAndSettle();

    expect(sentNames, ['second.txt', 'third.txt', 'first.txt']);
    expect(find.byKey(const Key('detailedComposer.input')), findsNothing);
  });

  testWidgets('モバイルでは全画面、デスクトップでは中央モーダルで表示される', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await openDetailed(tester);

    final mobileScaffold = find.descendant(
      of: find.byType(DetailedComposerView),
      matching: find.byType(Scaffold),
    );
    expect(mobileScaffold, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DetailedComposerView),
        matching: find.byType(SafeArea),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('detailedComposer.modal')), findsNothing);
    expect(tester.getRect(mobileScaffold), Offset.zero & const Size(800, 900));

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(DetailedComposerView),
        matching: find.byType(Scaffold),
      ),
      findsNothing,
    );
    final modalFinder = find.byKey(const Key('detailedComposer.modal'));
    expect(modalFinder, findsOneWidget);
    expect(
      find.ancestor(of: modalFinder, matching: find.byType(Center)),
      findsWidgets,
    );
    final modalRect = tester.getRect(modalFinder);
    const screenRect = Rect.fromLTWH(0, 0, 1200, 900);
    expect(screenRect.contains(modalRect.topLeft), isTrue);
    expect(screenRect.contains(modalRect.bottomRight), isTrue);
    expect(modalRect.width, lessThanOrEqualTo(720));
    expect(modalRect.height, lessThan(screenRect.height));
  });

  testWidgets('詳細入力でもメンション補完でき、Esc で下書きを保持して通常モードへ戻る', (tester) async {
    final alice = MockUser();
    when(() => alice.id).thenReturn(const UserId('@alice:example.org'));
    when(() => alice.calcDisplayname()).thenReturn('Alice');
    when(() => alice.avatarUrl).thenReturn(null);
    when(() => room.getParticipants(const [Membership.join]))
        .thenReturn([alice]);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await openDetailed(tester);

    final inputFinder = find.byKey(const Key('detailedComposer.input'));
    await tester.enterText(inputFinder, '@al');
    await tester.pump();
    expect(inDetailed(find.byType(MentionList)), findsOneWidget);
    expect(inDetailed(find.text('Alice')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final detailedTf = tester.widget<TextField>(inputFinder);
    expect(detailedTf.controller!.text, '@alice:example.org ');
    expect(find.byType(MentionList), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('detailedComposer.input')), findsNothing);
    final normalTf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(normalTf.controller!.text, '@alice:example.org ');
  });

  testWidgets('詳細入力でも設定された送信キーで送信できる', (tester) async {
    when(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenAnswer((_) async => const EventId(r'$sent'));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await container
        .read(chatSettingsProvider.notifier)
        .change((s) => s.copyWith(sendKeyMode: SendKeyMode.ctrlEnter));
    await tester.pumpAndSettle();
    await openDetailed(tester);

    await tester.enterText(
      find.byKey(const Key('detailedComposer.input')),
      '送信キーの本文',
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    verifyNever(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    verify(
      () => room.sendTextEvent(
        '送信キーの本文',
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).called(1);
    expect(find.byKey(const Key('detailedComposer.input')), findsNothing);
  });
}
