// 送信待ち添付画像プレビューのロジックと Widget のテスト。

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry/app/responsive.dart';
import 'package:sardry/features/chat/composer_ui_state.dart';
import 'package:sardry/features/chat/pending_attachment_preview.dart';
import 'package:sardry/features/chat/pending_attachment_preview_logic.dart';
import 'package:sardry/features/chat/pending_attachment_strip.dart';
import 'package:sardry/features/chat/pending_file.dart';
import 'package:sardry/features/chat/scale_gated_interactive_viewer.dart';
import 'package:sardry/features/chat/zoomable_attachment_image.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

import 'composer_attachment_test_helpers.dart';

PendingFile _imageFile(String name) =>
    PendingFile(name, fixtureBytes('sample_exif_orient3.png'));

Future<void> _pumpComposerWithPendingFiles(
  WidgetTester tester,
  ProviderContainer container,
  MockRoom room,
  List<PendingFile> files,
) async {
  await tester.pumpWidget(buildComposerApp(container, room));
  container
      .read(composerUiProvider('!room:example.org').notifier)
      .addPendingFiles(files);
  await tester.pump();
}

Future<void> _openPreviewFromTile(WidgetTester tester, int index) async {
  await tester.tap(find.byKey(Key('composer.pendingAttachment.tile.$index')));
  await tester.pumpAndSettle();
}

/// プレビュー本体だけを直接マウントする（配線テスト以外の高速化）。
Future<void> _pumpDirectPreview(
  WidgetTester tester, {
  required List<PendingFile> files,
  int initialIndex = 0,
  ValueChanged<PendingFile>? onRemove,
  bool isDesktop = false,
}) async {
  if (isDesktop) {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  final container = ProviderContainer(
    overrides: [isDesktopPlatformProvider.overrideWithValue(isDesktop)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PendingAttachmentPreview(
          initialFiles: files,
          initialIndex: initialIndex,
          onRemove: onRemove ?? (_) {},
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _scrollAt(
  WidgetTester tester,
  Offset position,
  Offset delta,
) async {
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

Future<void> _doubleTapAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(position);
  await tester.pumpAndSettle();
}

Future<void> _removeFromMenu(WidgetTester tester) async {
  final l10n = lookupAppLocalizations(const Locale('ja'));
  await tester.tap(find.byKey(const Key('pendingAttachmentPreview.menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.chatPendingPreviewRemove));
  await tester.pump();
}

double _currentPage(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page!;

Finder _zoomableNamed(String name) => find.byWidgetPredicate(
  (widget) => widget is ZoomableAttachmentImage && widget.file.name == name,
);

void main() {
  setUpAll(registerComposerTestFallbacks);

  group('pending attachment preview logic', () {
    test('keepHiddenUntilPageChange / reshowAtMinZoom の表示遷移', () {
      var visible = nextThumbnailStripVisibility(
        currentlyVisible: true,
        isZoomed: true,
        behavior: PreviewThumbnailZoomBehavior.keepHiddenUntilPageChange,
      );
      expect(visible, isFalse);
      visible = nextThumbnailStripVisibility(
        currentlyVisible: visible,
        isZoomed: false,
        behavior: PreviewThumbnailZoomBehavior.keepHiddenUntilPageChange,
      );
      expect(visible, isFalse);

      expect(
        nextThumbnailStripVisibility(
          currentlyVisible: false,
          isZoomed: false,
          behavior: PreviewThumbnailZoomBehavior.reshowAtMinZoom,
        ),
        isTrue,
      );
    });

    test('isPreviewZoomed / canSwipePreviewPage の境界判定', () {
      expect(isPreviewZoomed(1.0), isFalse);
      expect(isPreviewZoomed(1.01), isFalse);
      expect(isPreviewZoomed(1.02), isTrue);
      expect(
        canSwipePreviewPage(isDoubleTap: false, scale: 1.0, pointersCount: 1),
        isTrue,
      );
      expect(
        canSwipePreviewPage(isDoubleTap: true, scale: 1.0, pointersCount: 1),
        isFalse,
      );
      expect(
        canSwipePreviewPage(isDoubleTap: false, scale: 1.02, pointersCount: 1),
        isFalse,
      );
      expect(
        canSwipePreviewPage(isDoubleTap: false, scale: 1.0, pointersCount: 2),
        isFalse,
      );
    });

    test('ズーム倍率・クランプ行列の計算', () {
      expect(computeDoubleTapSwipeScale(startScale: 1.0, deltaDy: 75.0), 2.0);
      expect(
        computeDoubleTapSwipeScale(startScale: 2.0, deltaDy: -1000.0),
        kPreviewMinScale,
      );
      expect(
        computeDoubleTapSwipeScale(startScale: 7.0, deltaDy: 1000.0),
        kPreviewMaxScale,
      );

      const viewport = Size(100, 100);
      final zoomed = computeClampedZoomMatrix(
        current: Matrix4.identity(),
        focalPoint: const Offset(50, 50),
        viewportSize: viewport,
        targetScale: 2.0,
      );
      expect(zoomed.getMaxScaleOnAxis(), closeTo(2.0, 1e-9));
      expect(zoomed.storage[12], closeTo(-50.0, 1e-9));
      expect(zoomed.storage[13], closeTo(-50.0, 1e-9));

      expect(
        computeClampedZoomMatrix(
          current: zoomed,
          focalPoint: const Offset(50, 50),
          viewportSize: viewport,
          targetScale: 1.0,
        ),
        equals(Matrix4.identity()),
      );

      final clamped = computeClampedTranslateMatrix(
        current: zoomed,
        delta: const Offset(100, -1000),
        viewportSize: viewport,
      );
      expect(clamped.storage[12], closeTo(0.0, 1e-9));
      expect(clamped.storage[13], closeTo(-100.0, 1e-9));
      expect(
        computeClampedTranslateMatrix(
          current: Matrix4.identity(),
          delta: const Offset(30, 30),
          viewportSize: viewport,
        ),
        equals(Matrix4.identity()),
      );
    });

    test('画像抽出・インデックス検索・削除後の次位置算出', () {
      final a = _imageFile('a.png');
      final pdf = PendingFile('b.pdf', a.bytes);
      final c = _imageFile('c.JPG');
      expect(extractPreviewableImages([a, pdf, c]), [a, c]);
      expect(indexOfPendingFile([a, c], c), 1);
      expect(indexOfPendingFile([a, c], PendingFile('z.png', a.bytes)), 0);
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 0, remainingCount: 2),
        0,
      );
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 2, remainingCount: 2),
        1,
      );
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 0, remainingCount: 0),
        isNull,
      );
    });
  });

  group('composer attachment preview wiring', () {
    late ComposerTestHarness harness;
    late MockRoom room;

    setUp(() {
      harness = ComposerTestHarness();
      room = harness.room;
    });

    tearDown(() {
      harness.restore();
    });

    testWidgets('画像タイルタップで開き、非画像と右上 × では開かない', (tester) async {
      final handle = tester.ensureSemantics();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final image = _imageFile('photo.png');
      await _pumpComposerWithPendingFiles(tester, container, room, [
        image,
        PendingFile('doc.pdf', image.bytes),
      ]);

      final tileSemantics = tester
          .getSemantics(
            find.byKey(const Key('composer.pendingAttachment.tile.0')),
          )
          .getSemanticsData();
      expect(tileSemantics.flagsCollection.isButton, isTrue);
      expect(tileSemantics.label, contains('photo.png'));
      handle.dispose();

      await _openPreviewFromTile(tester, 0);
      expect(find.byType(PendingAttachmentPreview), findsOneWidget);
      expect(find.text('photo.png'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.close')));
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);

      // 非画像タイルはプレビューを開かない。
      expect(
        find.byKey(const Key('composer.pendingAttachment.tile.1')),
        findsNothing,
      );
      await tester.tap(find.byType(PendingAttachmentTile).at(1));
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);

      // 右上 × はプレビューを開かず削除のみ行う。
      await tester.tap(
        find.byKey(const Key('composer.pendingAttachment.remove.0')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
      expect(
        container
            .read(composerUiProvider('!room:example.org'))
            .pending
            .map((f) => f.name),
        ['doc.pdf'],
      );
    });

    testWidgets('メニューから先頭・中間・末尾を削除するとコンポーザとページ位置が同期し最後で閉じる', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final bytes = fixtureBytes('sample_exif_orient3.png');
      await _pumpComposerWithPendingFiles(tester, container, room, [
        PendingFile('a.png', bytes),
        PendingFile('b.png', bytes),
        PendingFile('c.png', bytes),
        PendingFile('d.png', bytes),
      ]);

      // 先頭削除 → b.png（index 0）へ同期
      await _openPreviewFromTile(tester, 0);
      await _removeFromMenu(tester);
      expect(find.text('b.png'), findsOneWidget);
      expect(_currentPage(tester), closeTo(0, 1e-6));
      expect(_zoomableNamed('b.png'), findsWidgets);
      await tester.pumpAndSettle();

      // 末尾（d.png）へ移動して削除 → c.png（index 1）へ同期
      await tester.tap(
        find.byKey(const Key('pendingAttachmentPreview.thumbnail.2')),
      );
      await tester.pumpAndSettle();
      expect(find.text('d.png'), findsOneWidget);
      await _removeFromMenu(tester);
      expect(find.text('c.png'), findsOneWidget);
      expect(_currentPage(tester), closeTo(1, 1e-6));
      await tester.pumpAndSettle();

      // 残り 2 枚（c.png → b.png）を連続削除して自動で閉じる
      await _removeFromMenu(tester);
      expect(find.text('b.png'), findsOneWidget);
      expect(_currentPage(tester), closeTo(0, 1e-6));
      await tester.pumpAndSettle();

      await _removeFromMenu(tester);
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
    });

    testWidgets('showPendingAttachmentPreview は別ダイアログ前面時・非画像時は開かない', (
      tester,
    ) async {
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      final image = _imageFile('photo.png');
      final pdf = PendingFile('doc.pdf', image.bytes);

      await showPendingAttachmentPreview(
        hostContext,
        files: [image, pdf],
        initialFile: pdf,
        onRemove: (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);

      unawaited(
        showDialog<void>(
          context: hostContext,
          builder: (_) => const AlertDialog(content: Text('dialog')),
        ),
      );
      await tester.pumpAndSettle();
      await showPendingAttachmentPreview(
        hostContext,
        files: [image],
        initialFile: image,
        onRemove: (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  });

  group('pending attachment preview widget', () {
    testWidgets('Desktop / Mobile ともに × は左側にあり、Desktop は Esc で閉じる', (
      tester,
    ) async {
      await _pumpDirectPreview(tester, files: [_imageFile('photo.png')]);
      final closeFinder = find.byKey(
        const Key('pendingAttachmentPreview.close'),
      );
      final mobileWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(tester.getCenter(closeFinder).dx, lessThan(mobileWidth / 2));

      // Desktop では route 上で開き、左側配置と Esc クローズを確認する。
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      late BuildContext hostContext;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      final image = _imageFile('photo.png');
      unawaited(
        showPendingAttachmentPreview(
          hostContext,
          files: [image],
          initialFile: image,
          onRemove: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(closeFinder).dx, lessThan(600));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });

    testWidgets('拡大で下部サムネイルが非表示になり、1.0x 復帰後も維持されページ切替で再表示される', (tester) async {
      await _pumpDirectPreview(
        tester,
        files: [_imageFile('a.png'), _imageFile('b.png'), _imageFile('c.png')],
        isDesktop: true,
      );
      final opacityFinder = find.byKey(
        const Key('pendingAttachmentPreview.thumbnails.opacity'),
      );
      final ignoreFinder = find.byKey(
        const Key('pendingAttachmentPreview.thumbnails.ignorePointer'),
      );
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isFalse);

      final viewerFinder = find.byType(ScaleGatedInteractiveViewer).first;
      final center = tester.getCenter(viewerFinder);
      await _scrollAt(tester, center, const Offset(0, -120));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isTrue);

      await _scrollAt(tester, center, const Offset(0, 400));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('b.png'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isFalse);

      await _scrollAt(tester, center, const Offset(0, -120));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.next')));
      await tester.pumpAndSettle();
      expect(find.text('c.png'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
    });

    testWidgets('モバイルで 1.0x 復帰後にフリック切替するとサムネイルが再表示される', (tester) async {
      await _pumpDirectPreview(
        tester,
        files: [_imageFile('a.png'), _imageFile('b.png')],
      );
      final opacityFinder = find.byKey(
        const Key('pendingAttachmentPreview.thumbnails.opacity'),
      );
      final center = tester.getCenter(
        find.byType(ScaleGatedInteractiveViewer).first,
      );
      await _scrollAt(tester, center, const Offset(0, -120));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      await _scrollAt(tester, center, const Offset(0, 400));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);

      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('b.png'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
    });

    testWidgets('デスクトップ等倍時はスケールジェスチャーが無効で、ホイール拡大で有効になりパン・縮小できる', (
      tester,
    ) async {
      await _pumpDirectPreview(
        tester,
        files: [_imageFile('photo.png')],
        isDesktop: true,
      );
      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      GestureDetector innerDetector() => tester.widget<GestureDetector>(
        find.descendant(
          of: viewerFinder,
          matching: find.byType(GestureDetector),
        ),
      );
      expect(innerDetector().onScaleStart, isNull);

      final center = tester.getCenter(viewerFinder);
      await _scrollAt(tester, center, const Offset(0, -120));
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.0));
      expect(innerDetector().onScaleStart, isNotNull);

      final beforePan = controller.value.storage[12];
      await tester.drag(viewerFinder, const Offset(80, 40));
      await tester.pump();
      expect(controller.value.storage[12], greaterThan(beforePan));

      await _scrollAt(tester, center, const Offset(0, 1000));
      expect(controller.value, equals(Matrix4.identity()));
      expect(innerDetector().onScaleStart, isNull);
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('外部 controller リセットで慣性が止まり再ズーム後も移動しない', (tester) async {
      await _pumpDirectPreview(
        tester,
        files: [_imageFile('photo.png')],
        isDesktop: true,
      );
      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final center = tester.getCenter(viewerFinder);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      for (var i = 0; i < 3; i++) {
        await _scrollAt(tester, center, const Offset(0, -120));
      }

      await tester.fling(viewerFinder, const Offset(-60, 0), 800);
      await tester.pump(const Duration(milliseconds: 16));
      final t1 = controller.value.storage[12];
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.value.storage[12], isNot(closeTo(t1, 1e-6)));

      controller.value = Matrix4.identity();
      await tester.pump();
      await _scrollAt(tester, center, const Offset(0, -120));
      final zoomedTx = controller.value.storage[12];
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value.storage[12], closeTo(zoomedTx, 1e-6));
    });

    testWidgets('ダブルタップ 3.0x ⇔ 1.0x と上下スワイプ拡大・元の高さへの復帰', (tester) async {
      await _pumpDirectPreview(tester, files: [_imageFile('photo.png')]);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(
            find.byType(ScaleGatedInteractiveViewer),
          )
          .controller;
      final center = tester.getCenter(find.byType(ZoomableAttachmentImage));

      await _doubleTapAt(tester, center);
      expect(
        controller.value.getMaxScaleOnAxis(),
        closeTo(kPreviewDoubleTapScale, 0.01),
      );
      await _doubleTapAt(tester, center);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));

      // ダブルタップ → 下へスワイプで拡大 → 元の高さへ戻して 1.0x 復帰
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3.0, 0.05));
      await gesture.moveBy(const Offset(0, -150));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));
    });

    testWidgets('ダブルタップスワイプで端クランプ後も開始行列基準で位置が戻る', (tester) async {
      await _pumpDirectPreview(tester, files: [_imageFile('photo.png')]);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(
            find.byType(ScaleGatedInteractiveViewer),
          )
          .controller;
      final size = tester.getSize(find.byType(ZoomableAttachmentImage));
      await _doubleTapAt(tester, Offset(2, size.height / 2));
      final startTx = controller.value.storage[12];
      final startTy = controller.value.storage[13];

      final right = Offset(size.width - 2, size.height / 2);
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 50));
      final gesture = await tester.startGesture(right);
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(2.6, 0.02));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(controller.value.storage[12], closeTo(startTx, 0.5));
      expect(controller.value.storage[13], closeTo(startTy, 0.5));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('ダブルタップのキャンセルや 2 本指遷移でポインタ数・PageView が破綻しない', (tester) async {
      await _pumpDirectPreview(
        tester,
        files: [_imageFile('a.png'), _imageFile('b.png')],
      );
      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      final center = tester.getCenter(find.byType(ZoomableAttachmentImage));

      // 横移動でダブルタップがキャンセルされてもポインタ数が二重に減らない。
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      final first = await tester.startGesture(center, pointer: 1);
      await tester.pump(const Duration(milliseconds: 20));
      await first.moveBy(const Offset(30, 0));
      await tester.pump();
      final second = await tester.startGesture(
        center + const Offset(0, 60),
        pointer: 2,
      );
      await tester.pump();
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<NeverScrollableScrollPhysics>(),
      );
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<PageScrollPhysics>(),
      );

      // ダブルタップスワイプ中に 2 本目の指が触れたら canChangeScale に復帰する。
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      final g1 = await tester.startGesture(center, pointer: 3);
      await tester.pump(const Duration(milliseconds: 20));
      await g1.moveBy(const Offset(0, 150));
      await tester.pump();
      final g2 = await tester.startGesture(
        center + const Offset(0, 60),
        pointer: 4,
      );
      await tester.pump();
      expect(
        tester.widget<ScaleGatedInteractiveViewer>(viewerFinder).canChangeScale,
        isTrue,
      );
      await g2.up();
      await g1.up();
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await _scrollAt(tester, center, const Offset(0, 600));
      }
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<PageScrollPhysics>(),
      );
    });

    testWidgets('旧ページの resetZoom がアクティブページの状態を上書きしない', (tester) async {
      await _pumpDirectPreview(
        tester,
        files: [_imageFile('a.png'), _imageFile('b.png')],
      );
      final size = tester.getSize(find.byType(PageView));
      final oldState = tester
          .stateList<ZoomableAttachmentImageState>(
            find.byType(ZoomableAttachmentImage),
          )
          .firstWhere((state) => state.widget.file.name == 'a.png');

      final gesture = await tester.startGesture(
        Offset(size.width / 2, size.height / 2),
        pointer: 5,
      );
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(Offset(-size.width * 0.7 + 20, 0));
      await tester.pump();
      expect(find.text('b.png'), findsOneWidget);
      expect(oldState.mounted, isTrue);

      final page1Controller = tester
          .widget<ScaleGatedInteractiveViewer>(
            find.descendant(
              of: _zoomableNamed('b.png'),
              matching: find.byType(ScaleGatedInteractiveViewer),
            ),
          )
          .controller;
      page1Controller.value = Matrix4.diagonal3Values(2.0, 2.0, 1.0)
        ..setTranslationRaw(-100.0, -100.0, 0.0);
      await tester.pump();
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<NeverScrollableScrollPhysics>(),
      );

      oldState.resetZoom();
      await tester.pump();
      expect(page1Controller.value.getMaxScaleOnAxis(), closeTo(2.0, 1e-6));
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<NeverScrollableScrollPhysics>(),
      );

      page1Controller.value = Matrix4.identity();
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });
}
