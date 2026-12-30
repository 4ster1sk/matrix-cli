// 送信時の添付ファイル名ランダム化（設定・添付ごとの上書き・送信処理）の Widget テスト。

import 'dart:typed_data';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/chat/attachment_preprocessor.dart';
import 'package:sardry/features/chat/composer_ui_state.dart';
import 'package:sardry/features/chat/pending_attachment_strip.dart';
import 'package:sardry/features/settings/general_settings.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'composer_attachment_test_helpers.dart';
import 'image_preview_test_helpers.dart';

class _FixedGeneralSettingsNotifier extends GeneralSettingsNotifier {
  _FixedGeneralSettingsNotifier(this._initial);

  final GeneralSettings _initial;

  @override
  Future<GeneralSettings> build() async => _initial;
}

void main() {
  setUpAll(registerComposerTestFallbacks);

  const roomKey = '!room:example.org';
  final l10n = lookupAppLocalizations(const Locale('ja'));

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

  final pdfBytes = Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]);
  final videoBytes = Uint8List.fromList([
    0,
    0,
    0,
    0x18,
    0x66,
    0x74,
    0x79,
    0x70,
  ]);
  final textBytes = Uint8List.fromList([104, 101, 108, 108, 111]);
  final ebmlBytes = Uint8List.fromList([
    0x1A,
    0x45,
    0xDF,
    0xA3,
    0x9F,
    0x42,
    0x86,
    0x81,
    0x01,
  ]);
  final randomBasePattern = RegExp(r'^[A-Za-z0-9_-]+$');

  ProviderContainer createContainer({
    GeneralSettings settings = const GeneralSettings(),
    bool identityImageProcessor = true,
    bool failingImageProcessor = false,
  }) {
    final container = ProviderContainer(
      overrides: [
        generalSettingsProvider.overrideWith(
          () => _FixedGeneralSettingsNotifier(settings),
        ),
        if (failingImageProcessor)
          uploadImageProcessorProvider.overrideWithValue(
            (
              bytes, {
              required name,
              required maxDimension,
              required convertJpegAndPngToWebp,
            }) async => throw StateError('image preprocessing failed'),
          )
        else if (identityImageProcessor)
          uploadImageProcessorProvider.overrideWithValue(
            (
              bytes, {
              required name,
              required maxDimension,
              required convertJpegAndPngToWebp,
            }) async => (bytes: bytes, name: name),
          ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget buildApp(ProviderContainer container) =>
      buildComposerApp(container, room);

  List<MatrixFile> mockSendFileEvents({int? failAtCall}) {
    final sentFiles = <MatrixFile>[];
    var callCount = 0;
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenAnswer((invocation) async {
      callCount++;
      if (failAtCall != null && callCount == failAtCall) {
        throw Exception('upload failed');
      }
      final file = invocation.positionalArguments.first as MatrixFile;
      sentFiles.add(file);
      return EventId('\$sent${sentFiles.length}');
    });
    return sentFiles;
  }

  Future<void> attachFiles(
    WidgetTester tester,
    List<({String name, Uint8List bytes})> files,
  ) async {
    fakePicker.nextFiles = [
      for (final f in files) FakePlatformFile(name: f.name, bytes: f.bytes),
    ];
    await tester.tap(find.byTooltip(l10n.chatAttachFile));
    await waitForPump(
      tester,
      () =>
          find.byType(PendingAttachmentTile).evaluate().length == files.length,
      reason: 'PendingAttachmentTile x${files.length}',
    );
  }

  Future<void> sendAndWait(
    WidgetTester tester,
    bool Function() done, {
    Finder? sendButton,
  }) async {
    await tester.tap(sendButton ?? find.byKey(const Key('composer.send')));
    await waitForPump(tester, done, reason: 'send complete');
    await tester.pumpAndSettle();
  }

  void expectRandomFileName(
    String name, {
    required String extension,
    List<String> notContaining = const [],
  }) {
    expect(name, endsWith(extension));
    final base = name.substring(0, name.length - extension.length);
    expect(base, isNotEmpty);
    expect(base, matches(randomBasePattern));
    for (final forbidden in notContaining) {
      expect(base, isNot(contains(forbidden)));
    }
  }

  testWidgets('既定（none）では元のファイル名のまま送信される', (tester) async {
    final container = createContainer();
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'clip.mp4', bytes: videoBytes),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);
    expect(
      container.read(composerUiProvider(roomKey)).pending.map((f) => f.name),
      ['photo.jpg', 'clip.mp4', 'doc.pdf'],
    );

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 3);

    expect(sentFiles.map((f) => f.name), ['photo.jpg', 'clip.mp4', 'doc.pdf']);
    expect(sentFiles.map((f) => f.mimeType), [
      'image/jpeg',
      'video/mp4',
      'application/pdf',
    ]);
  });

  testWidgets('all では全添付のファイル名が拡張子を保ったまま一意にランダム化される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(
        autoResizeUploadImages: false,
        randomFileNameMode: RandomFileNameMode.all,
      ),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'clip.mp4', bytes: videoBytes),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);
    expect(
      container.read(composerUiProvider(roomKey)).pending.map((f) => f.name),
      ['photo.jpg', 'clip.mp4', 'doc.pdf'],
    );

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 3);

    expectRandomFileName(
      sentFiles[0].name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    expectRandomFileName(
      sentFiles[1].name,
      extension: '.mp4',
      notContaining: ['clip'],
    );
    expectRandomFileName(
      sentFiles[2].name,
      extension: '.pdf',
      notContaining: ['doc'],
    );
    expect(sentFiles.map((f) => f.name).toSet(), hasLength(3));
    expect(sentFiles.map((f) => f.mimeType), [
      'image/jpeg',
      'video/mp4',
      'application/pdf',
    ]);
  });

  testWidgets('mediaOnly では画像・動画だけランダム化し PDF は元の名前のまま送信される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(
        autoResizeUploadImages: false,
        randomFileNameMode: RandomFileNameMode.mediaOnly,
      ),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'clip.mp4', bytes: videoBytes),
      (name: 'clip.webm', bytes: ebmlBytes),
      (name: 'clip.mkv', bytes: ebmlBytes),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 5);

    expectRandomFileName(
      sentFiles[0].name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    expectRandomFileName(
      sentFiles[1].name,
      extension: '.mp4',
      notContaining: ['clip'],
    );
    expectRandomFileName(
      sentFiles[2].name,
      extension: '.webm',
      notContaining: ['clip'],
    );
    expectRandomFileName(
      sentFiles[3].name,
      extension: '.mkv',
      notContaining: ['clip'],
    );
    expect(sentFiles[4].name, 'doc.pdf');
  });

  testWidgets('通常コンポーザの添付ごとのトグルで上書きでき、設定と同じ値に戻すと上書きが解除される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);

    final toggle = find.byKey(
      const Key('composer.pendingAttachment.randomName.0'),
    );
    expect(toggle, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('composer.pendingAttachment.randomName.0')),
        matching: find.byIcon(Icons.shuffle),
      ),
      findsOneWidget,
    );
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending[0]
          .randomizeFileNameOverride,
      isNull,
    );

    await tester.tap(toggle);
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending[0]
          .randomizeFileNameOverride,
      isTrue,
    );
    final activeTooltip = tester.widget<Tooltip>(
      find.ancestor(of: toggle, matching: find.byType(Tooltip)),
    );
    expect(activeTooltip.message, l10n.chatRandomFileNameOn);

    // もう一度押すとグローバル設定（none）と同じ false になるため上書きを解除する。
    await tester.tap(toggle);
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending[0]
          .randomizeFileNameOverride,
      isNull,
    );

    await tester.tap(toggle);
    await tester.pump();
    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 2);

    expectRandomFileName(
      sentFiles[0].name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    expect(sentFiles[1].name, 'doc.pdf');
  });

  testWidgets('all の設定でも添付ごとのトグルで元のファイル名に戻せる', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(
        autoResizeUploadImages: false,
        randomFileNameMode: RandomFileNameMode.all,
      ),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'doc.pdf', bytes: pdfBytes),
      (name: 'note.txt', bytes: textBytes),
    ]);

    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.randomName.0')),
    );
    await tester.pump();
    final pending = container.read(composerUiProvider(roomKey)).pending;
    expect(pending[0].randomizeFileNameOverride, isFalse);
    expect(pending[1].randomizeFileNameOverride, isNull);

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 2);

    expect(sentFiles[0].name, 'doc.pdf');
    expectRandomFileName(
      sentFiles[1].name,
      extension: '.txt',
      notContaining: ['note'],
    );
  });

  testWidgets('詳細入力画面の添付一覧からも上書きできる', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);

    await tester.tap(find.byKey(const Key('composer.expand')));
    await tester.pumpAndSettle();

    final detailedToggle = find.byKey(
      const Key('detailedComposer.pendingAttachment.randomName.0'),
    );
    expect(detailedToggle, findsOneWidget);
    expect(
      tester.widget<IconButton>(detailedToggle).tooltip,
      l10n.chatRandomFileNameOff,
    );

    await tester.tap(detailedToggle);
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending[0]
          .randomizeFileNameOverride,
      isTrue,
    );
    expect(
      tester.widget<IconButton>(detailedToggle).tooltip,
      l10n.chatRandomFileNameOn,
    );
    final activeIcon = tester.widget<Icon>(
      find.descendant(of: detailedToggle, matching: find.byType(Icon)),
    );
    final inactiveIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(
          const Key('detailedComposer.pendingAttachment.randomName.1'),
        ),
        matching: find.byType(Icon),
      ),
    );
    expect(activeIcon.color, isNot(inactiveIcon.color));

    final sentFiles = mockSendFileEvents();
    await tester.tap(find.byKey(const Key('detailedComposer.send')));
    await waitForPump(tester, () => sentFiles.length == 2);
    await tester.pumpAndSettle();
    expectRandomFileName(
      sentFiles[0].name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    expect(sentFiles[1].name, 'doc.pdf');
  });

  testWidgets('送信中は通常・詳細の添付トグルが無効になる', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [(name: 'doc.pdf', bytes: pdfBytes)]);

    final notifier = container.read(composerUiProvider(roomKey).notifier);
    final sendingFiles = notifier.beginSend();
    notifier.prependPending(sendingFiles);
    await tester.pump();

    final compactInkWell = tester.widget<InkWell>(
      find.byKey(const Key('composer.pendingAttachment.randomName.0')),
    );
    expect(compactInkWell.onTap, isNull);

    await tester.tap(find.byKey(const Key('composer.expand')));
    await tester.pumpAndSettle();
    final detailedButton = tester.widget<IconButton>(
      find.byKey(const Key('detailedComposer.pendingAttachment.randomName.0')),
    );
    expect(detailedButton.onPressed, isNull);
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending
          .single
          .randomizeFileNameOverride,
      isNull,
    );
  });

  testWidgets('WebP 変換後のファイル名はランダムなベース名 + .webp になり元の名前を漏らさない', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(
        autoResizeUploadImages: false,
        convertUploadImagesToWebp: true,
        randomFileNameMode: RandomFileNameMode.all,
      ),
      identityImageProcessor: false,
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'secret.png', bytes: fixtureBytes('sample_exif_orient3.png')),
    ]);
    expect(
      container.read(composerUiProvider(roomKey)).pending.single.name,
      'secret.png',
    );

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 1);

    final sent = sentFiles.single;
    expectRandomFileName(
      sent.name,
      extension: '.webp',
      notContaining: ['secret'],
    );
    expect(sent.mimeType, 'image/webp');
    expect(sent.bytes.length, greaterThanOrEqualTo(16));
    expect(String.fromCharCodes(sent.bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(sent.bytes.sublist(8, 12)), 'WEBP');
  });

  testWidgets('切り抜き・元画像復元後も添付ごとの上書きが保持される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.png', bytes: fixtureBytes('sample_exif_orient3.png')),
    ]);

    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.randomName.0')),
    );
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending
          .single
          .randomizeFileNameOverride,
      isTrue,
    );

    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.tile.0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pendingAttachmentPreview.crop')));
    await tester.pump();
    await applyCropRatio(tester, 'square');
    await tester.tap(find.byKey(const Key('imagePreview.close')));
    await tester.pumpAndSettle();

    final cropped = container.read(composerUiProvider(roomKey)).pending.single;
    expect(cropped.isCropped, isTrue);
    expect(cropped.randomizeFileNameOverride, isTrue);

    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.tile.0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pendingAttachmentPreview.crop')));
    await tester.pump();
    await waitForCropDialogReady(tester);
    await tester.tap(find.byKey(const Key('imageCrop.revertOriginal')));
    await tester.pump();
    await waitForCropDialogClosed(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('imagePreview.close')));
    await tester.pumpAndSettle();

    final restored = container.read(composerUiProvider(roomKey)).pending.single;
    expect(restored.isCropped, isFalse);
    expect(restored.randomizeFileNameOverride, isTrue);
  });

  testWidgets('送信失敗時は未送信の添付と添付ごとの上書きが復元される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);

    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.randomName.0')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.randomName.1')),
    );
    await tester.pump();

    final sentFiles = mockSendFileEvents(failAtCall: 2);
    await tester.tap(find.byKey(const Key('composer.send')));
    await waitForPump(
      tester,
      () =>
          !container.read(composerUiProvider(roomKey)).sending &&
          container.read(composerUiProvider(roomKey)).pending.length == 1,
      reason: 'send failure restoration',
    );
    await tester.pumpAndSettle();

    expectRandomFileName(
      sentFiles.single.name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    final remaining = container.read(composerUiProvider(roomKey)).pending;
    expect(remaining, hasLength(1));
    expect(remaining.single.name, 'doc.pdf');
    expect(remaining.single.randomizeFileNameOverride, isTrue);
    expect(find.byType(PendingAttachmentTile), findsOneWidget);

    // 再送信しても上書きが維持され、ランダム名で送信される。
    final retrySent = mockSendFileEvents();
    await sendAndWait(tester, () => retrySent.length == 1);
    expectRandomFileName(
      retrySent.single.name,
      extension: '.pdf',
      notContaining: ['doc'],
    );
    expect(container.read(composerUiProvider(roomKey)).pending, isEmpty);
  });

  testWidgets('画像前処理が失敗しても元の拡張子を保ってランダム名で送信される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(
        autoResizeUploadImages: true,
        randomFileNameMode: RandomFileNameMode.all,
      ),
      failingImageProcessor: true,
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
    ]);
    final pendingBytes = container
        .read(composerUiProvider(roomKey))
        .pending
        .single
        .bytes;

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 1);

    expectRandomFileName(
      sentFiles.single.name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    expect(sentFiles.single.bytes, orderedEquals(pendingBytes));
  });

  testWidgets('詳細入力画面の切り抜き後も添付ごとの上書きが保持される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.png', bytes: fixtureBytes('sample_exif_orient3.png')),
    ]);
    await tester.tap(find.byKey(const Key('composer.expand')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('detailedComposer.pendingAttachment.randomName.0')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('detailedComposer.pendingAttachment.crop.0')),
    );
    await tester.pump();
    await applyCropRatio(tester, 'square');

    final cropped = container.read(composerUiProvider(roomKey)).pending.single;
    expect(cropped.isCropped, isTrue);
    expect(cropped.randomizeFileNameOverride, isTrue);

    final sentFiles = mockSendFileEvents();
    await tester.tap(find.byKey(const Key('detailedComposer.send')));
    await waitForPump(tester, () => sentFiles.length == 1);
    await tester.pumpAndSettle();
    expectRandomFileName(
      sentFiles.single.name,
      extension: '.png',
      notContaining: ['photo'],
    );
  });

  testWidgets('グローバル設定変更後も上書きのない添付は設定に従い、明示的な上書きは維持される', (tester) async {
    final container = createContainer(
      settings: const GeneralSettings(
        autoResizeUploadImages: false,
        randomFileNameMode: RandomFileNameMode.all,
      ),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [
      (name: 'photo.jpg', bytes: fixtureBytes('sample_exif_gps_orient6.jpg')),
      (name: 'doc.pdf', bytes: pdfBytes),
    ]);

    // doc.pdf だけ OFF にする（明示的な上書き false）。
    await tester.tap(
      find.byKey(const Key('composer.pendingAttachment.randomName.1')),
    );
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending[1]
          .randomizeFileNameOverride,
      isFalse,
    );

    await container
        .read(generalSettingsProvider.notifier)
        .change(
          (_) => const GeneralSettings(
            autoResizeUploadImages: false,
            randomFileNameMode: RandomFileNameMode.mediaOnly,
          ),
        );
    await tester.pumpAndSettle();

    final pending = container.read(composerUiProvider(roomKey)).pending;
    expect(pending[0].randomizeFileNameOverride, isNull);
    expect(pending[1].randomizeFileNameOverride, isFalse);
    final photoTooltip = tester.widget<Tooltip>(
      find.ancestor(
        of: find.byKey(const Key('composer.pendingAttachment.randomName.0')),
        matching: find.byType(Tooltip),
      ),
    );
    final docTooltip = tester.widget<Tooltip>(
      find.ancestor(
        of: find.byKey(const Key('composer.pendingAttachment.randomName.1')),
        matching: find.byType(Tooltip),
      ),
    );
    expect(photoTooltip.message, l10n.chatRandomFileNameOn);
    expect(docTooltip.message, l10n.chatRandomFileNameOff);

    final sentFiles = mockSendFileEvents();
    await sendAndWait(tester, () => sentFiles.length == 2);
    expectRandomFileName(
      sentFiles[0].name,
      extension: '.jpg',
      notContaining: ['photo'],
    );
    expect(sentFiles[1].name, 'doc.pdf');
  });

  testWidgets('添付トグルのセマンティクスにラベルとタップアクションがあり操作できる', (tester) async {
    final handle = tester.ensureSemantics();
    final container = createContainer(
      settings: const GeneralSettings(autoResizeUploadImages: false),
    );
    await tester.pumpWidget(buildApp(container));
    await attachFiles(tester, [(name: 'doc.pdf', bytes: pdfBytes)]);

    final compactNode = tester.getSemantics(
      find.byKey(
        const Key('composer.pendingAttachment.randomName.semantics.0'),
      ),
    );
    expect(compactNode.label, l10n.chatRandomFileNameOff);
    expect(
      compactNode.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    compactNode.owner!.performAction(compactNode.id, SemanticsAction.tap);
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending
          .single
          .randomizeFileNameOverride,
      isTrue,
    );

    await tester.tap(find.byKey(const Key('composer.expand')));
    await tester.pumpAndSettle();
    final detailedNode = tester.getSemantics(
      find.byKey(
        const Key('detailedComposer.pendingAttachment.randomName.semantics.0'),
      ),
    );
    expect(detailedNode.label, l10n.chatRandomFileNameOn);
    expect(
      detailedNode.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
    );
    detailedNode.owner!.performAction(detailedNode.id, SemanticsAction.tap);
    await tester.pump();
    expect(
      container
          .read(composerUiProvider(roomKey))
          .pending
          .single
          .randomizeFileNameOverride,
      isNull,
    );
    handle.dispose();
  });
}
