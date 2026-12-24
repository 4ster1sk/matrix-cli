// 送信待ち添付画像プレビューのロジックと Widget のテスト。

import 'dart:async';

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

void main() {
  setUpAll(registerComposerTestFallbacks);

  group('pending attachment preview logic', () {
    test('keepHiddenUntilPageChange は 1.0x 復帰でも非表示を維持する', () {
      var visible = true;
      visible = nextThumbnailStripVisibility(
        currentlyVisible: visible,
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
      // ページ切替では現在の表示状態が true にリセットされてから呼ばれる。
      visible = nextThumbnailStripVisibility(
        currentlyVisible: true,
        isZoomed: false,
        behavior: PreviewThumbnailZoomBehavior.keepHiddenUntilPageChange,
      );
      expect(visible, isTrue);
    });

    test('reshowAtMinZoom は 1.0x 復帰で再表示する', () {
      var visible = true;
      visible = nextThumbnailStripVisibility(
        currentlyVisible: visible,
        isZoomed: true,
        behavior: PreviewThumbnailZoomBehavior.reshowAtMinZoom,
      );
      expect(visible, isFalse);
      visible = nextThumbnailStripVisibility(
        currentlyVisible: visible,
        isZoomed: false,
        behavior: PreviewThumbnailZoomBehavior.reshowAtMinZoom,
      );
      expect(visible, isTrue);
    });

    test('isPreviewZoomed は許容誤差を超えたときだけ拡大とみなす', () {
      expect(isPreviewZoomed(1.0), isFalse);
      expect(isPreviewZoomed(1.01), isFalse);
      expect(isPreviewZoomed(1.02), isTrue);
      expect(isPreviewZoomed(0.5), isFalse);
    });

    test('computeDoubleTapSwipeScale は 1.0〜8.0 にクランプされる', () {
      expect(computeDoubleTapSwipeScale(startScale: 1.0, deltaDy: 0), 1.0);
      expect(
        computeDoubleTapSwipeScale(startScale: 1.0, deltaDy: 75.0),
        closeTo(2.0, 1e-9),
      );
      expect(
        computeDoubleTapSwipeScale(startScale: 2.0, deltaDy: -1000.0),
        kPreviewMinScale,
      );
      expect(
        computeDoubleTapSwipeScale(startScale: 7.0, deltaDy: 1000.0),
        kPreviewMaxScale,
      );
    });

    test('computeClampedZoomMatrix は不動点を維持し境界でクランプする', () {
      const viewport = Size(100, 100);
      final centered = computeClampedZoomMatrix(
        current: Matrix4.identity(),
        focalPoint: const Offset(50, 50),
        viewportSize: viewport,
        targetScale: 2.0,
      );
      expect(centered.getMaxScaleOnAxis(), closeTo(2.0, 1e-9));
      expect(centered.storage[12], closeTo(-50.0, 1e-9));
      expect(centered.storage[13], closeTo(-50.0, 1e-9));

      final corner = computeClampedZoomMatrix(
        current: Matrix4.identity(),
        focalPoint: const Offset(100, 100),
        viewportSize: viewport,
        targetScale: 2.0,
      );
      expect(corner.storage[12], closeTo(-100.0, 1e-9));
      expect(corner.storage[13], closeTo(-100.0, 1e-9));

      final maxScale = computeClampedZoomMatrix(
        current: Matrix4.identity(),
        focalPoint: const Offset(50, 50),
        viewportSize: viewport,
        targetScale: 100.0,
      );
      expect(maxScale.getMaxScaleOnAxis(), closeTo(kPreviewMaxScale, 1e-9));

      final reset = computeClampedZoomMatrix(
        current: centered,
        focalPoint: const Offset(50, 50),
        viewportSize: viewport,
        targetScale: 1.0,
      );
      expect(reset, equals(Matrix4.identity()));
    });

    test('computeClampedTranslateMatrix は倍率を維持して境界でクランプする', () {
      const viewport = Size(100, 100);
      final zoomed = Matrix4.diagonal3Values(2.0, 2.0, 1.0)
        ..setTranslationRaw(-50.0, -50.0, 0.0);
      final moved = computeClampedTranslateMatrix(
        current: zoomed,
        delta: const Offset(100, 100),
        viewportSize: viewport,
      );
      expect(moved.getMaxScaleOnAxis(), closeTo(2.0, 1e-9));
      expect(moved.storage[12], closeTo(0.0, 1e-9));
      expect(moved.storage[13], closeTo(0.0, 1e-9));

      final edge = computeClampedTranslateMatrix(
        current: zoomed,
        delta: const Offset(-1000, -1000),
        viewportSize: viewport,
      );
      expect(edge.storage[12], closeTo(-100.0, 1e-9));
      expect(edge.storage[13], closeTo(-100.0, 1e-9));

      final identity = computeClampedTranslateMatrix(
        current: Matrix4.identity(),
        delta: const Offset(30, 30),
        viewportSize: viewport,
      );
      expect(identity, equals(Matrix4.identity()));
    });

    test('extractPreviewableImages は画像だけを元順序で抽出する', () {
      final image1 = PendingFile(
        'a.png',
        fixtureBytes('sample_exif_orient3.png'),
      );
      final pdf = PendingFile('b.pdf', fixtureBytes('sample_exif_orient3.png'));
      final image2 = PendingFile(
        'c.JPG',
        fixtureBytes('sample_exif_orient3.png'),
      );
      expect(extractPreviewableImages([image1, pdf, image2]), [image1, image2]);
    });

    test('indexOfPendingFile は同一インスタンス優先・見つからなければ 0', () {
      final image1 = PendingFile(
        'a.png',
        fixtureBytes('sample_exif_orient3.png'),
      );
      final image2 = PendingFile(
        'b.png',
        fixtureBytes('sample_exif_orient3.png'),
      );
      final images = [image1, image2];
      expect(indexOfPendingFile(images, image2), 1);
      expect(indexOfPendingFile(images, PendingFile('z.png', image1.bytes)), 0);
    });

    test('nextPreviewIndexAfterRemoval は残件数に応じて次の位置を返す', () {
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 0, remainingCount: 2),
        0,
      );
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 1, remainingCount: 2),
        1,
      );
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 2, remainingCount: 2),
        1,
      );
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 0, remainingCount: 1),
        0,
      );
      expect(
        nextPreviewIndexAfterRemoval(currentIndex: 0, remainingCount: 0),
        isNull,
      );
    });

    test('canSwipePreviewPage は等倍・非ダブルタップ・1 本指以下でのみ true', () {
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
  });

  group('pending attachment preview widget', () {
    late ComposerTestHarness harness;
    late MockRoom room;

    setUp(() {
      harness = ComposerTestHarness();
      room = harness.room;
    });

    tearDown(() {
      harness.restore();
    });

    final l10n = lookupAppLocalizations(const Locale('ja'));

    PendingFile imageFile(String name) =>
        PendingFile(name, fixtureBytes('sample_exif_orient3.png'));

    testWidgets('画像タイルタップでプレビューが開き、非画像タイルでは開かない', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
        PendingFile('doc.pdf', fixtureBytes('sample_exif_orient3.png')),
      ]);

      await openPendingPreviewFromTile(tester, 0);
      expect(find.byType(PendingAttachmentPreview), findsOneWidget);
      expect(find.text('photo.png'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.close')));
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);

      expect(
        find.byKey(const Key('composer.pendingAttachment.tile.1')),
        findsNothing,
      );
      await tester.tap(find.byType(PendingAttachmentTile).at(1));
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });

    testWidgets('タイル右上の × はプレビューを開かず削除だけ行う', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);

      await tester.tap(
        find.byKey(const Key('composer.pendingAttachment.remove.0')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
      expect(find.byType(PendingAttachmentTile), findsNothing);
    });

    testWidgets('タイルと削除ボタンに button/label の Semantics がある', (tester) async {
      final handle = tester.ensureSemantics();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      final tileData = tester
          .getSemantics(
            find.byKey(const Key('composer.pendingAttachment.tile.0')),
          )
          .getSemanticsData();
      expect(tileData.flagsCollection.isButton, isTrue);
      expect(tileData.label, contains('photo.png'));
      final removeData = tester
          .getSemantics(
            find.byKey(const Key('composer.pendingAttachment.remove.0')),
          )
          .getSemanticsData();
      expect(removeData.flagsCollection.isButton, isTrue);
      expect(removeData.label, isNotEmpty);
      handle.dispose();
    });

    testWidgets('モバイルの × ボタンは左側にありタップで閉じる', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);
      final closeFinder = find.byKey(
        const Key('pendingAttachmentPreview.close'),
      );
      final width =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(tester.getCenter(closeFinder).dx, lessThan(width / 2));
      await tester.tap(closeFinder);
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });

    testWidgets('デスクトップの × ボタンは左側にあり Esc で閉じる', (tester) async {
      await setDesktopTestViewport(tester);
      final container = ProviderContainer(
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);
      final closeFinder = find.byKey(
        const Key('pendingAttachmentPreview.close'),
      );
      expect(tester.getCenter(closeFinder).dx, lessThan(600));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });

    testWidgets('メニューから削除するとコンポーザと連動し、最後の 1 枚で閉じる', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
        imageFile('c.png'),
      ]);
      await openPendingPreviewFromTile(tester, 1);
      expect(find.text('b.png'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.menu')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.chatPendingPreviewRemove), findsOneWidget);
      await tester.tap(find.text(l10n.chatPendingPreviewRemove));
      await tester.pumpAndSettle();
      expect(
        container
            .read(composerUiProvider('!room:example.org'))
            .pending
            .map((f) => f.name),
        ['a.png', 'c.png'],
      );
      expect(find.text('c.png'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.chatPendingPreviewRemove));
      await tester.pumpAndSettle();
      expect(
        container
            .read(composerUiProvider('!room:example.org'))
            .pending
            .map((f) => f.name),
        ['a.png'],
      );
      expect(find.text('a.png'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.chatPendingPreviewRemove));
      await tester.pumpAndSettle();
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });

    testWidgets('先頭削除でページ位置と表示が同期される', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
        imageFile('c.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      await removeCurrentPreviewFromMenu(tester);
      expect(find.text('b.png'), findsOneWidget);
      expect(previewPageViewPage(tester), closeTo(0, 1e-6));
      expect(zoomableAttachmentNamed('b.png'), findsWidgets);
      await tester.pumpAndSettle();
    });

    testWidgets('中間削除でページ位置と表示が同期される', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
        imageFile('c.png'),
      ]);
      await openPendingPreviewFromTile(tester, 1);

      await removeCurrentPreviewFromMenu(tester);
      expect(find.text('c.png'), findsOneWidget);
      expect(previewPageViewPage(tester), closeTo(1, 1e-6));
      expect(zoomableAttachmentNamed('c.png'), findsWidgets);
      await tester.pumpAndSettle();
    });

    testWidgets('末尾から連続削除してもページ位置が同期され最後に閉じる', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
        imageFile('c.png'),
      ]);
      await openPendingPreviewFromTile(tester, 2);

      await removeCurrentPreviewFromMenu(tester);
      expect(find.text('b.png'), findsOneWidget);
      expect(previewPageViewPage(tester), closeTo(1, 1e-6));
      expect(zoomableAttachmentNamed('b.png'), findsWidgets);
      await tester.pumpAndSettle();

      await removeCurrentPreviewFromMenu(tester);
      expect(find.text('a.png'), findsOneWidget);
      expect(previewPageViewPage(tester), closeTo(0, 1e-6));
      expect(zoomableAttachmentNamed('a.png'), findsWidgets);
      await tester.pumpAndSettle();

      await removeCurrentPreviewFromMenu(tester);
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });

    testWidgets('同一バイト列の別 PendingFile 2 枚を順に削除できる', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final bytes = fixtureBytes('sample_exif_orient3.png');
      final first = PendingFile('same1.png', bytes);
      final second = PendingFile('same2.png', bytes);
      await pumpComposerWithPendingFiles(tester, container, room, [
        first,
        second,
      ]);
      await openPendingPreviewFromTile(tester, 0);
      expect(find.text('same1.png'), findsOneWidget);

      await removeCurrentPreviewFromMenu(tester);
      expect(find.text('same2.png'), findsOneWidget);
      expect(zoomableAttachmentNamed('same2.png'), findsWidgets);
      await tester.pumpAndSettle();

      await removeCurrentPreviewFromMenu(tester);
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
    });

    testWidgets('ズームで下部サムネイルが非表示になり、1.0x 復帰後もページ切替まで維持される', (tester) async {
      await setDesktopTestViewport(tester);
      final container = ProviderContainer(
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
        imageFile('c.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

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
      await scrollAt(tester, center, const Offset(0, -120));
      await tester.pump();
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.0));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isTrue);
      expect(find.textContaining(RegExp(r'\d+(\.\d+)?x')), findsNothing);

      await scrollAt(tester, center, const Offset(0, 400));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('b.png'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isFalse);

      await scrollAt(tester, center, const Offset(0, -120));
      await tester.pump();
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      await tester.tap(find.byKey(const Key('pendingAttachmentPreview.next')));
      await tester.pumpAndSettle();
      expect(find.text('c.png'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
      expect(tester.widget<IgnorePointer>(ignoreFinder).ignoring, isFalse);
    });

    testWidgets('モバイルで 1.0x 復帰後にフリック切替するとサムネイルが再表示される', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      final opacityFinder = find.byKey(
        const Key('pendingAttachmentPreview.thumbnails.opacity'),
      );
      final viewerFinder = find.byType(ScaleGatedInteractiveViewer).first;
      await scrollAt(
        tester,
        tester.getCenter(viewerFinder),
        const Offset(0, -120),
      );
      await tester.pump();
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);
      await scrollAt(
        tester,
        tester.getCenter(viewerFinder),
        const Offset(0, 400),
      );
      await tester.pump();
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 0.0);

      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('b.png'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(opacityFinder).opacity, 1.0);
    });

    testWidgets('デスクトップ等倍時はスケールジェスチャーが無効で、ホイール拡大で有効になる', (tester) async {
      await setDesktopTestViewport(tester);
      final container = ProviderContainer(
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      GestureDetector innerGestureDetector() => tester.widget<GestureDetector>(
        find.descendant(
          of: viewerFinder,
          matching: find.byType(GestureDetector),
        ),
      );
      expect(innerGestureDetector().onScaleStart, isNull);
      expect(innerGestureDetector().onScaleUpdate, isNull);
      expect(innerGestureDetector().onScaleEnd, isNull);

      final center = tester.getCenter(viewerFinder);
      await scrollAt(tester, center, const Offset(0, -120));
      await tester.pump();
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.0));
      expect(innerGestureDetector().onScaleStart, isNotNull);
      expect(innerGestureDetector().onScaleUpdate, isNotNull);
      expect(innerGestureDetector().onScaleEnd, isNotNull);

      final beforePan = controller.value.storage[12];
      await tester.drag(viewerFinder, const Offset(80, 40));
      await tester.pump();
      expect(controller.value.storage[12], greaterThan(beforePan));

      await tester.drag(viewerFinder, const Offset(2000, 2000));
      await tester.pump();
      expect(controller.value.storage[12], closeTo(0.0, 1e-6));
      expect(controller.value.storage[13], closeTo(0.0, 1e-6));

      await scrollAt(tester, center, const Offset(0, 100));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.0));
      expect(controller.value.storage[12], closeTo(0.0, 1e-6));

      await scrollAt(tester, center, const Offset(0, 1000));
      await tester.pump();
      expect(controller.value, equals(Matrix4.identity()));
      expect(innerGestureDetector().onScaleStart, isNull);
      expect(innerGestureDetector().onScaleUpdate, isNull);
      expect(innerGestureDetector().onScaleEnd, isNull);
      // ダブルタップ認識器のタイマーを消化してテスト終了時の保留を防ぐ。
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('外部 controller リセットで慣性が止まり再ズーム後も移動しない', (tester) async {
      await setDesktopTestViewport(tester);
      final container = ProviderContainer(
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final center = tester.getCenter(viewerFinder);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      for (var i = 0; i < 3; i++) {
        await scrollAt(tester, center, const Offset(0, -120));
      }
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.5));

      await tester.fling(viewerFinder, const Offset(-60, 0), 800);
      await tester.pump(const Duration(milliseconds: 16));
      final t1 = controller.value.storage[12];
      await tester.pump(const Duration(milliseconds: 100));
      final t2 = controller.value.storage[12];
      expect(t2, isNot(closeTo(t1, 1e-6)));

      controller.value = Matrix4.identity();
      await tester.pump();
      expect(controller.value, equals(Matrix4.identity()));

      await scrollAt(tester, center, const Offset(0, -120));
      await tester.pump();
      final zoomedTx = controller.value.storage[12];
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value.storage[12], closeTo(zoomedTx, 1e-6));
    });

    testWidgets('ダブルタップで 3.0x ⇔ 1.0x とダブルタップ後の上下ドラッグで倍率が変化する', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      final center = tester.getCenter(find.byType(ZoomableAttachmentImage));

      await doubleTapPreviewAt(tester, center);
      expect(
        controller.value.getMaxScaleOnAxis(),
        closeTo(kPreviewDoubleTapScale, 0.01),
      );

      await doubleTapPreviewAt(tester, center);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));

      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3.0, 0.05));
      await gesture.moveBy(const Offset(0, 75));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(4.0, 0.05));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(4.0, 0.05));
    });

    testWidgets('ダブルタップスワイプで拡大後に元の高さへ戻すと 1.0x に戻る', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      final center = tester.getCenter(find.byType(ZoomableAttachmentImage));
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

    testWidgets('ダブルタップスワイプで端にクランプ後も開始行列基準で位置が戻る', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('photo.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);

      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      final size = tester.getSize(find.byType(ZoomableAttachmentImage));
      final left = Offset(2, size.height / 2);
      final right = Offset(size.width - 2, size.height / 2);
      await doubleTapPreviewAt(tester, left);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3.0, 0.01));
      final startTx = controller.value.storage[12];
      final startTy = controller.value.storage[13];

      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 50));
      final gesture = await tester.startGesture(right);
      await tester.pump(const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(2.6, 0.02));
      expect(controller.value.storage[12], closeTo(0.0, 0.5));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3.0, 0.02));
      expect(controller.value.storage[12], closeTo(startTx, 0.5));
      expect(controller.value.storage[13], closeTo(startTy, 0.5));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('ダブルタップキャンセルでポインタ数が二重に減らない', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);
      final center = tester.getCenter(find.byType(ZoomableAttachmentImage));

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
    });

    testWidgets('ダブルタップスワイプ中の 2 本指目で状態破綻しない', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);
      final viewerFinder = find.byType(ScaleGatedInteractiveViewer);
      final controller = tester
          .widget<ScaleGatedInteractiveViewer>(viewerFinder)
          .controller;
      final center = tester.getCenter(find.byType(ZoomableAttachmentImage));

      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      final first = await tester.startGesture(center, pointer: 1);
      await tester.pump(const Duration(milliseconds: 20));
      await first.moveBy(const Offset(0, 150));
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3.0, 0.05));

      final second = await tester.startGesture(
        center + const Offset(0, 60),
        pointer: 2,
      );
      await tester.pump();
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<NeverScrollableScrollPhysics>(),
      );
      expect(
        tester.widget<ScaleGatedInteractiveViewer>(viewerFinder).canChangeScale,
        isTrue,
      );
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (var i = 0; i < 3; i++) {
        await scrollAt(tester, center, const Offset(0, 600));
      }
      await tester.pump();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 1e-6));
      expect(
        tester.widget<PageView>(find.byType(PageView)).physics,
        isA<PageScrollPhysics>(),
      );
    });

    testWidgets('旧ページの resetZoom がアクティブページの状態を上書きしない', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await pumpComposerWithPendingFiles(tester, container, room, [
        imageFile('a.png'),
        imageFile('b.png'),
      ]);
      await openPendingPreviewFromTile(tester, 0);
      final size = tester.getSize(find.byType(PageView));
      final oldState = tester
          .stateList<ZoomableAttachmentImageState>(
            find.byType(ZoomableAttachmentImage),
          )
          .firstWhere((state) => state.widget.file.name == 'a.png');

      // ページ切替の途中で旧ページと新ページを同時に描画したままにする。
      final gesture = await tester.startGesture(
        Offset(size.width / 2, size.height / 2),
        pointer: 5,
      );
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(Offset(-size.width * 0.7 + 20, 0));
      await tester.pump();
      expect(find.text('b.png'), findsOneWidget);
      expect(oldState.mounted, isTrue);

      final page1Finder = zoomableAttachmentNamed('b.png');
      final page1ViewerFinder = find.descendant(
        of: page1Finder,
        matching: find.byType(ScaleGatedInteractiveViewer),
      );
      final page1Controller = tester
          .widget<ScaleGatedInteractiveViewer>(page1ViewerFinder)
          .controller;
      page1Controller.value = Matrix4.diagonal3Values(2.0, 2.0, 1.0)
        ..setTranslationRaw(-100.0, -100.0, 0.0);
      await tester.pump();
      expect(page1Controller.value.getMaxScaleOnAxis(), closeTo(2.0, 1e-6));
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

    testWidgets('別ダイアログ表示中はプレビューを開かない', (tester) async {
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
      final image = imageFile('photo.png');
      unawaited(
        showDialog<void>(
          context: hostContext,
          builder: (_) => const AlertDialog(content: Text('dialog')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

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

    testWidgets('非画像の initialFile ではプレビューを開かない', (tester) async {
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
      final image = imageFile('photo.png');
      final pdf = PendingFile(
        'doc.pdf',
        fixtureBytes('sample_exif_orient3.png'),
      );
      await showPendingAttachmentPreview(
        hostContext,
        files: [image, pdf],
        initialFile: pdf,
        onRemove: (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);

      await showPendingAttachmentPreview(
        hostContext,
        files: [pdf],
        initialFile: pdf,
        onRemove: (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.byType(PendingAttachmentPreview), findsNothing);
    });
  });
}
