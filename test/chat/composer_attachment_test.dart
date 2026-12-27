// Composer の添付前処理（EXIF 除去・HEIC 変換・確認ダイアログ）の Widget テスト。

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/responsive.dart';
import 'package:sardry/features/chat/attachment_preprocessor.dart';
import 'package:sardry/features/chat/composer_ui_state.dart';
import 'package:sardry/features/chat/pending_attachment_strip.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:sardry/platform/heic_converter.dart';

import 'composer_attachment_test_helpers.dart';

void main() {
  setUpAll(registerComposerTestFallbacks);

  late ComposerTestHarness harness;
  late MockRoom room;
  late FakeFilePicker fakePicker;

  setUp(() {
    harness = ComposerTestHarness();
    room = harness.room;
    fakePicker = harness.fakePicker;
  });

  tearDown(() {
    harness.restore();
  });

  Widget buildApp(ProviderContainer container) =>
      buildComposerApp(container, room);

  testWidgets('実 JPEG 添付時に GPS 等の EXIF が消え Orientation=6 のみ残る', (tester) async {
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'photo.jpg',
        bytes: fixtureBytes('sample_exif_gps_orient6.jpg'),
      ),
    ];

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
      reason: 'PendingAttachmentTile',
    );

    expect(find.byType(AlertDialog), findsNothing);
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, 'photo.jpg');
    expect(img.decodeJpg(pending.single.bytes), isNotNull);
    final exif = img.decodeJpgExif(pending.single.bytes);
    expect(exif, isNotNull);
    expect(exif!.imageIfd.orientation, 6);
    expect(exif.imageIfd.keys.toList(), [0x0112]);
    expect(exif.hasTag(0x8825), isFalse);
    final text = latin1.decode(pending.single.bytes, allowInvalid: true);
    expect(text, isNot(contains('SardryCam')));
    expect(text, isNot(contains('Sardry Secret')));
  });

  testWidgets('HEIC を OS 変換できた場合は確認なしで .jpg にリネームし EXIF 除去する', (tester) async {
    var converterCalls = 0;
    Uint8List? received;
    int? receivedQuality;
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async {
      converterCalls++;
      received = bytes;
      receivedQuality = quality;
      return fixtureBytes('sample_exif_gps_orient6.jpg');
    }

    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
      reason: 'PendingAttachmentTile',
    );

    expect(find.byType(AlertDialog), findsNothing);
    expect(converterCalls, 1);
    expect(receivedQuality, 90);
    expect(received, fixtureBytes('sample_with_gps.heic'));
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, 'sample_with_gps.jpg');
    final exif = img.decodeJpgExif(pending.single.bytes);
    expect(exif, isNotNull);
    expect(exif!.imageIfd.orientation, 6);
    expect(exif.imageIfd.keys.toList(), [0x0112]);
    final text = latin1.decode(pending.single.bytes, allowInvalid: true);
    expect(text, isNot(contains('SardryCam')));
  });

  testWidgets('HEIC 変換不可時は確認ダイアログを出しキャンセルで添付しない', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();

    expect(find.text('HEIC 画像をそのまま添付しますか？'), findsOneWidget);
    expect(
      find.textContaining('「sample_with_gps.heic」を JPEG に変換できない'),
      findsOneWidget,
    );
    expect(find.textContaining('位置情報（GPS）'), findsOneWidget);
    expect(find.text('キャンセル'), findsOneWidget);
    expect(find.text('HEIC を除外'), findsNothing);
    expect(find.text('そのまま添付'), findsOneWidget);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      container.read(composerUiProvider('!room:example.org')).pending,
      isEmpty,
    );
    expect(find.byType(PendingAttachmentTile), findsNothing);
  });

  testWidgets('HEIC 変換不可時は「そのまま添付」で元ファイルのまま添付される', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    final heic = fixtureBytes('sample_with_gps.heic');
    fakePicker.nextFiles = [
      FakePlatformFile(name: 'sample_with_gps.heic', bytes: heic),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('そのまま添付'));
    await tester.pumpAndSettle();
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, 'sample_with_gps.heic');
    expect(pending.single.bytes, heic);
  });

  testWidgets('確認ダイアログを外側タップで閉じた場合は HEIC を添付しない', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      container.read(composerUiProvider('!room:example.org')).pending,
      isEmpty,
    );
  });

  testWidgets('複数ファイルで確認は 1 回だけ表示され「HEIC を除外」で通常ファイルのみ残る', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'photo.jpg',
        bytes: fixtureBytes('sample_exif_gps_orient6.jpg'),
      ),
      FakePlatformFile(
        name: 'a.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
      FakePlatformFile(
        name: 'b.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('HEIC 画像が 2 件含まれています'), findsOneWidget);
    expect(find.textContaining('a.heic、b.heic'), findsOneWidget);
    expect(find.text('HEIC を除外'), findsOneWidget);
    expect(find.text('キャンセル'), findsNothing);

    await tester.tap(find.text('HEIC を除外'));
    await tester.pumpAndSettle();
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, 'photo.jpg');
    final exif = img.decodeJpgExif(pending.single.bytes);
    expect(exif, isNotNull);
    expect(exif!.imageIfd.orientation, 6);
    expect(exif.hasTag(0x8825), isFalse);
    expect(
      latin1.decode(pending.single.bytes, allowInvalid: true),
      isNot(contains('SardryCam')),
    );
  });

  testWidgets('複数ファイルで「そのまま添付」を選ぶと元順序で全件添付される', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    final heic = fixtureBytes('sample_with_gps.heic');
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'photo.jpg',
        bytes: fixtureBytes('sample_exif_gps_orient6.jpg'),
      ),
      FakePlatformFile(name: 'a.heic', bytes: heic),
      FakePlatformFile(name: 'b.heic', bytes: heic),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('そのまま添付'));
    await tester.pumpAndSettle();
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending.map((f) => f.name).toList(), [
      'photo.jpg',
      'a.heic',
      'b.heic',
    ]);
    expect(pending[1].bytes, heic);
    expect(pending[2].bytes, heic);
    expect(
      latin1.decode(pending[0].bytes, allowInvalid: true),
      isNot(contains('SardryCam')),
    );
  });

  testWidgets('未変換 HEIC が 4 件以上ならファイル名を省略表示する', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    final heic = fixtureBytes('sample_with_gps.heic');
    fakePicker.nextFiles = [
      for (var i = 0; i < 4; i++)
        FakePlatformFile(name: 'h$i.heic', bytes: heic),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('HEIC 画像が 4 件含まれています'), findsOneWidget);
    expect(
      find.textContaining('h0.heic、h1.heic、h2.heic ほか 1 件'),
      findsOneWidget,
    );
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(
      container.read(composerUiProvider('!room:example.org')).pending,
      isEmpty,
    );
  });

  testWidgets('heicConverter が例外を投げても確認ダイアログへフォールバックする', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async {
      throw PlatformException(code: 'decode_failed');
    }

    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('heicConverter が空バイト列を返しても確認ダイアログへフォールバックする', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        Uint8List(0);
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('heicConverter が JPEG 以外のバイト列を返したら確認ダイアログへフォールバックする', (
    tester,
  ) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        fixtureBytes('sample_exif_orient3.png');
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();
    expect(find.text('HEIC 画像をそのまま添付しますか？'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, isEmpty);
  });

  testWidgets('heicConverter がテキストを返しても .jpg として添付しない', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        Uint8List.fromList(utf8.encode('not a jpeg'));
    fakePicker.nextFiles = [
      FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: fixtureBytes('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await waitForPump(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('そのまま添付'));
    await tester.pumpAndSettle();
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, 'sample_with_gps.heic');
    expect(pending.single.bytes, fixtureBytes('sample_with_gps.heic'));
  });

  group('添付種別の選択（モバイル／デスクトップ）', () {
    final l10n = lookupAppLocalizations(const Locale('ja'));

    ProviderContainer createContainer({
      required bool mobile,
      List<Override> overrides = const [],
    }) {
      final container = ProviderContainer(
        overrides: [
          isMobilePlatformProvider.overrideWithValue(mobile),
          ...overrides,
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> openAttachSheet(
      WidgetTester tester,
      ProviderContainer container,
    ) async {
      await tester.pumpWidget(buildApp(container));
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
    }

    testWidgets('デスクトップではボトムシートを出さず FileType.any で直接選択する', (tester) async {
      fakePicker.nextFiles = [
        FakePlatformFile(name: 'doc.pdf', bytes: Uint8List.fromList([1, 2, 3])),
      ];
      final container = createContainer(mobile: false);
      await tester.pumpWidget(buildApp(container));
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await waitForPump(
        tester,
        () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
        reason: 'PendingAttachmentTile',
      );

      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickedTypes, [FileType.any]);
      expect(fakePicker.pickedDialogTitles, [l10n.chatChooseAttachFile]);
      final pending = container
          .read(composerUiProvider('!room:example.org'))
          .pending;
      expect(pending, hasLength(1));
      expect(pending.single.name, 'doc.pdf');
    });

    testWidgets('モバイルの写真選択は FileType.image で実 JPEG の EXIF 除去を通る', (
      tester,
    ) async {
      fakePicker.nextFiles = [
        FakePlatformFile(
          name: 'photo.jpg',
          bytes: fixtureBytes('sample_exif_gps_orient6.jpg'),
        ),
      ];
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);

      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('composer.attachSource.video')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('composer.attachSource.file')),
        findsOneWidget,
      );
      expect(fakePicker.pickedTypes, isEmpty);

      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await waitForPump(
        tester,
        () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
        reason: 'PendingAttachmentTile',
      );

      expect(fakePicker.pickedTypes, [FileType.image]);
      expect(fakePicker.pickedDialogTitles, [l10n.chatChooseAttachPhoto]);
      final pending = container
          .read(composerUiProvider('!room:example.org'))
          .pending;
      expect(pending, hasLength(1));
      expect(pending.single.name, 'photo.jpg');
      final exif = img.decodeJpgExif(pending.single.bytes);
      expect(exif, isNotNull);
      expect(exif!.imageIfd.orientation, 6);
      expect(exif.imageIfd.keys.toList(), [0x0112]);
      expect(exif.hasTag(0x8825), isFalse);
      final text = latin1.decode(pending.single.bytes, allowInvalid: true);
      expect(text, isNot(contains('SardryCam')));
      expect(text, isNot(contains('Sardry Secret')));
    });

    testWidgets('モバイルの動画選択は FileType.video で .mp4 を動画アイコン付きで追加する', (
      tester,
    ) async {
      fakePicker.nextFiles = [
        FakePlatformFile(
          name: 'clip.mp4',
          bytes: Uint8List.fromList([0, 0, 0, 24]),
        ),
      ];
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);

      await tester.tap(find.byKey(const Key('composer.attachSource.video')));
      await waitForPump(
        tester,
        () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
        reason: 'PendingAttachmentTile',
      );

      expect(fakePicker.pickedTypes, [FileType.video]);
      expect(fakePicker.pickedDialogTitles, [l10n.chatChooseAttachVideo]);
      final pending = container
          .read(composerUiProvider('!room:example.org'))
          .pending;
      expect(pending, hasLength(1));
      expect(pending.single.name, 'clip.mp4');
      expect(
        find.descendant(
          of: find.byType(PendingAttachmentTile),
          matching: find.byIcon(Icons.movie_outlined),
        ),
        findsOneWidget,
      );
    });

    testWidgets('モバイルのファイル選択は FileType.any で .pdf を追加する', (tester) async {
      fakePicker.nextFiles = [
        FakePlatformFile(name: 'doc.pdf', bytes: Uint8List.fromList([1, 2, 3])),
      ];
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);

      await tester.tap(find.byKey(const Key('composer.attachSource.file')));
      await waitForPump(
        tester,
        () => find.byType(PendingAttachmentTile).evaluate().isNotEmpty,
        reason: 'PendingAttachmentTile',
      );

      expect(fakePicker.pickedTypes, [FileType.any]);
      expect(fakePicker.pickedDialogTitles, [l10n.chatChooseAttachFile]);
      final pending = container
          .read(composerUiProvider('!room:example.org'))
          .pending;
      expect(pending, hasLength(1));
      expect(pending.single.name, 'doc.pdf');
    });

    testWidgets('モバイルでシートを外側タップでキャンセルすると pickFiles を呼ばず開き直せる', (tester) async {
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickedTypes, isEmpty);

      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );
      expect(fakePicker.pickedTypes, isEmpty);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    });

    testWidgets('モバイルで入力欄フォーカス中に添付ボタンを押すとフォーカス解除してシートを開く', (tester) async {
      final container = createContainer(mobile: true);
      await tester.pumpWidget(buildApp(container));
      final input = find.byKey(const Key('composer.input'));
      await tester.tap(input);
      await tester.pump();
      final focusNode = tester.widget<TextField>(input).focusNode!;
      expect(focusNode.hasFocus, isTrue);

      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
      expect(focusNode.hasFocus, isFalse);
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    });

    testWidgets('FilePicker.pickFiles 実行中は添付ボタンを再タップしても二重起動しない', (
      tester,
    ) async {
      fakePicker.pendingPick = Completer<List<PlatformFile>>();
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);

      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await tester.pumpAndSettle();
      expect(fakePicker.pickedTypes, [FileType.image]);
      expect(fakePicker.pickCount, 1);

      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pump();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickCount, 1);

      fakePicker.pendingPick!.complete(const []);
      await tester.pumpAndSettle();
      expect(fakePicker.pickCount, 1);

      fakePicker.pendingPick = null;
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    });

    testWidgets('モバイルで投稿不可のときは添付ボタンが無効でシートも開かない', (tester) async {
      when(() => room.canSendDefaultMessages).thenReturn(false);
      final container = createContainer(mobile: true);
      await tester.pumpWidget(buildApp(container));
      final attachButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.add_photo_alternate_outlined),
          matching: find.byType(IconButton),
        ),
      );
      expect(attachButton.onPressed, isNull);

      await tester.tap(
        find.byTooltip(l10n.chatAttachFile),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickedTypes, isEmpty);
    });

    testWidgets('モバイルでシートを開いたまま別ルームへ切り替えるとシートが閉じ添付されない', (tester) async {
      final container = createContainer(mobile: true);
      final room2 = createMockRoom(
        client: harness.client,
        id: '!room2:example.org',
        displayName: 'random',
      );
      await tester.pumpWidget(
        buildComposerApp(container, room, composerKey: const ValueKey('room1')),
      );
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        buildComposerApp(
          container,
          room2,
          composerKey: const ValueKey('room2'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickedTypes, isEmpty);
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
      expect(
        container.read(composerUiProvider('!room2:example.org')).pending,
        isEmpty,
      );
    });

    testWidgets('State 再利用時にルームを差し替えると開いていたシートを閉じる', (tester) async {
      final container = createContainer(mobile: true);
      final room2 = createMockRoom(
        client: harness.client,
        id: '!room2:example.org',
        displayName: 'random',
      );
      await tester.pumpWidget(buildApp(container));
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsOneWidget,
      );

      await tester.pumpWidget(buildComposerApp(container, room2));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickedTypes, isEmpty);
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
      expect(
        container.read(composerUiProvider('!room2:example.org')).pending,
        isEmpty,
      );
    });

    testWidgets('picker 完了待ち中のルーム切替では添付されず新しい操作の二重起動防止も維持される', (tester) async {
      final oldPick = Completer<List<PlatformFile>>();
      fakePicker.pendingPick = oldPick;
      final container = createContainer(mobile: true);
      final room2 = createMockRoom(
        client: harness.client,
        id: '!room2:example.org',
        displayName: 'random',
      );
      await openAttachSheet(tester, container);
      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await tester.pumpAndSettle();
      expect(fakePicker.pickedTypes, [FileType.image]);

      await tester.pumpWidget(buildComposerApp(container, room2));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );

      final newPick = Completer<List<PlatformFile>>();
      fakePicker.pendingPick = newPick;
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await tester.pumpAndSettle();
      expect(fakePicker.pickCount, 2);

      oldPick.complete([
        FakePlatformFile(name: 'old.pdf', bytes: Uint8List.fromList([1, 2, 3])),
      ]);
      await tester.pumpAndSettle();
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );

      // 旧ルームの操作完了後も新ルームの操作中はシートを開き直さない。
      await tester.tap(find.byTooltip(l10n.chatAttachFile));
      await tester.pump();
      expect(
        find.byKey(const Key('composer.attachSource.image')),
        findsNothing,
      );
      expect(fakePicker.pickCount, 2);

      newPick.complete([
        FakePlatformFile(name: 'new.pdf', bytes: Uint8List.fromList([4, 5, 6])),
      ]);
      await waitForPump(
        tester,
        () => container
            .read(composerUiProvider('!room2:example.org'))
            .pending
            .isNotEmpty,
        reason: 'room2 pending',
      );
      expect(
        container
            .read(composerUiProvider('!room2:example.org'))
            .pending
            .single
            .name,
        'new.pdf',
      );
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
    });

    testWidgets('シート表示中に投稿不可になると項目をタップしても選択せず添付しない', (tester) async {
      fakePicker.nextFiles = [
        FakePlatformFile(name: 'doc.pdf', bytes: Uint8List.fromList([1, 2, 3])),
      ];
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);
      when(() => room.canSendDefaultMessages).thenReturn(false);

      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await tester.pumpAndSettle();

      expect(fakePicker.pickedTypes, isEmpty);
      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
    });

    testWidgets('FilePicker 待機中に投稿不可になると完了しても添付しない', (tester) async {
      fakePicker.pendingPick = Completer<List<PlatformFile>>();
      final container = createContainer(mobile: true);
      await openAttachSheet(tester, container);
      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await tester.pumpAndSettle();
      expect(fakePicker.pickedTypes, [FileType.image]);

      when(() => room.canSendDefaultMessages).thenReturn(false);
      fakePicker.pendingPick!.complete([
        FakePlatformFile(name: 'doc.pdf', bytes: Uint8List.fromList([1, 2, 3])),
      ]);
      await tester.pumpAndSettle();

      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
      expect(find.byType(PendingAttachmentTile), findsNothing);
    });

    testWidgets('前処理待機中に投稿不可になると完了しても添付しない', (tester) async {
      final preprocess = Completer<List<PreparedAttachment>>();
      var preprocessStarted = false;
      fakePicker.nextFiles = [
        FakePlatformFile(name: 'doc.pdf', bytes: Uint8List.fromList([1, 2, 3])),
      ];
      final container = createContainer(
        mobile: true,
        overrides: [
          attachmentPreprocessorProvider.overrideWithValue((
            files, {
            required context,
            required heicConverter,
          }) {
            preprocessStarted = true;
            return preprocess.future;
          }),
        ],
      );
      await openAttachSheet(tester, container);
      await tester.tap(find.byKey(const Key('composer.attachSource.image')));
      await waitForPump(
        tester,
        () => preprocessStarted,
        reason: 'preprocess start',
      );
      expect(fakePicker.pickedTypes, [FileType.image]);

      when(() => room.canSendDefaultMessages).thenReturn(false);
      preprocess.complete([
        PreparedAttachment('doc.pdf', Uint8List.fromList([1, 2, 3])),
      ]);
      await tester.pumpAndSettle();

      expect(
        container.read(composerUiProvider('!room:example.org')).pending,
        isEmpty,
      );
      expect(find.byType(PendingAttachmentTile), findsNothing);
    });
  });
}
