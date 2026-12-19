// Composer の添付選択・送信失敗時の復元（Issue #7 / #39）の Widget テスト。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sardry/app/app.dart';
import 'package:sardry/features/chat/composer.dart';
import 'package:sardry/features/chat/composer_state.dart';
import 'package:sardry/features/chat/composer_ui_state.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:sardry/platform/heic_converter.dart';

Uint8List _fixture(String name) =>
    File('test/chat/fixtures/$name').readAsBytesSync();

/// Isolate を使う前処理が完了するまで実時間を進めながら pump する。
Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  String? reason,
}) async {
  final sw = Stopwatch()..start();
  while (sw.elapsed < const Duration(seconds: 10)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    if (condition()) return;
  }
  fail('timed out waiting for ${reason ?? 'condition'}');
}

class _MockRoom extends Mock implements Room {}

class _MockClient extends Mock implements Client {}

class _MockEvent extends Mock implements Event {}

class _MockUser extends Mock implements User {}

class _FakeMatrixFile extends Fake implements MatrixFile {}

class _FakeMatrixLocalizations extends Fake implements MatrixLocalizations {}

final class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile({required this.name, this.bytes, this.readError});

  @override
  final String name;
  final Uint8List? bytes;
  final Object? readError;

  @override
  Uri get uri => Uri.file('/tmp/$name');

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => bytes?.length;

  @override
  Future<int?> length() async => bytes?.length;

  @override
  Future<Uint8List> readAsBytes() async {
    if (readError != null) throw readError!;
    return bytes!;
  }

  @override
  Stream<Uint8List> readAsByteStream() async* {
    yield await readAsBytes();
  }
}

class _FakeFilePicker extends Fake
    with MockPlatformInterfaceMixin
    implements FilePickerPlatform {
  List<PlatformFile> nextFiles = const [];
  Object? pickError;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (pickError != null) throw pickError!;
    return nextFiles;
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeMatrixFile());
    registerFallbackValue(_FakeMatrixLocalizations());
  });

  late _MockRoom room;
  late _MockClient client;
  late _FakeFilePicker fakePicker;
  late FilePickerPlatform originalPicker;

  setUp(() {
    room = _MockRoom();
    client = _MockClient();
    when(() => room.id).thenReturn(const RoomId('!room:example.org'));
    when(() => room.client).thenReturn(client);
    when(() => room.canSendDefaultMessages).thenReturn(true);
    when(() => room.encrypted).thenReturn(false);
    when(() => room.getLocalizedDisplayname()).thenReturn('general');
    when(() => room.getParticipants()).thenReturn([]);
    when(() => client.userID).thenReturn(const UserId('@me:example.org'));
    when(() => client.encryptionEnabled).thenReturn(true);

    originalPicker = FilePickerPlatform.instance;
    fakePicker = _FakeFilePicker();
    FilePickerPlatform.instance = fakePicker;
  });

  tearDown(() {
    FilePickerPlatform.instance = originalPicker;
  });

  _MockEvent mockEvent(String id, String body, {String senderName = 'Alice'}) {
    final ev = _MockEvent();
    final user = _MockUser();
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

  Widget buildApp(ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        scaffoldMessengerKey: rootMessengerKey,
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Composer(room: room)),
      ),
    );
  }

  testWidgets('テキスト送信失敗時に本文と返信先が復元される', (tester) async {
    final replyEvent = mockEvent(r'$reply1', '元のメッセージ');
    when(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenThrow(Exception('network error'));

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    container
        .read(composerTargetProvider('!room:example.org').notifier)
        .reply(replyEvent);
    await tester.pump();

    await tester.enterText(find.byKey(const Key('composer.input')), '送信したい本文');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pumpAndSettle();

    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, '送信したい本文');
    expect(
      container.read(composerTargetProvider('!room:example.org')).replyTo,
      replyEvent,
    );
    expect(find.textContaining('送信できませんでした'), findsOneWidget);
  });

  testWidgets('編集送信失敗時に元本文ではなく編集中の下書きと編集対象が復元される', (tester) async {
    final editEvent = mockEvent(r'$edit1', '編集前の本文');
    when(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenThrow(Exception('edit failed'));

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    container
        .read(composerTargetProvider('!room:example.org').notifier)
        .edit(editEvent);
    await tester.pump();

    await tester.enterText(find.byKey(const Key('composer.input')), '編集後の下書き');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pumpAndSettle();

    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, '編集後の下書き');
    expect(
      container.read(composerTargetProvider('!room:example.org')).editing,
      editEvent,
    );
  });

  testWidgets('複数添付の 2 件目で失敗した場合、未送信の 2 件目と本文のみ復元される', (tester) async {
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'first.png', bytes: Uint8List.fromList([1, 2])),
      _FakePlatformFile(name: 'second.png', bytes: Uint8List.fromList([3, 4])),
    ];

    var callCount = 0;
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
        shrinkImageMaxDimension: any(named: 'shrinkImageMaxDimension'),
      ),
    ).thenAnswer((_) async {
      callCount++;
      if (callCount == 1) return const EventId(r'$sent1');
      throw Exception('upload failed');
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();

    expect(find.textContaining('first.png'), findsOneWidget);
    expect(find.textContaining('second.png'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('composer.input')),
      '画像付きメッセージ',
    );
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pumpAndSettle();

    expect(find.textContaining('first.png'), findsNothing);
    expect(find.textContaining('second.png'), findsOneWidget);
    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, '画像付きメッセージ');
  });

  testWidgets('送信成功時は本文と添付ファイルがクリアされる', (tester) async {
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'ok.txt', bytes: Uint8List.fromList([65, 66])),
    ];
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
        shrinkImageMaxDimension: any(named: 'shrinkImageMaxDimension'),
      ),
    ).thenAnswer((_) async => const EventId(r'$file1'));
    when(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenAnswer((_) async => const EventId(r'$text1'));

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composer.input')), '正常送信');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pumpAndSettle();

    expect(find.textContaining('ok.txt'), findsNothing);
    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, isEmpty);
  });

  testWidgets('ファイル選択時に一部ファイル読込が失敗しても他ファイルは添付されエラー通知される', (tester) async {
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'bad.bin', readError: Exception('read error')),
      _FakePlatformFile(name: 'good.txt', bytes: Uint8List.fromList([7, 8, 9])),
    ];

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();

    expect(find.textContaining('bad.bin'), findsOneWidget); // SnackBar
    expect(find.textContaining('good.txt'), findsOneWidget); // InputChip
    expect(find.textContaining('ファイルを読み込めませんでした'), findsOneWidget);
  });

  testWidgets('送信中に dispose された後に失敗しても FocusNode 例外が起きない', (tester) async {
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
    await tester.enterText(find.byKey(const Key('composer.input')), '送信中テキスト');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pump();

    // 送信完了前に Composer を破棄する。
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          scaffoldMessengerKey: rootMessengerKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );

    completer.completeError(Exception('failed after dispose'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('送信できませんでした'), findsOneWidget);
  });

  testWidgets('送信中に新規入力・新規添付を追加した状態で失敗しても新規入力と返信先を上書きしない', (tester) async {
    final replyEvent = mockEvent(r'$reply1', '元のメッセージ');
    final completer = Completer<EventId?>();
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'old.png', bytes: Uint8List.fromList([1, 2])),
    ];
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
        shrinkImageMaxDimension: any(named: 'shrinkImageMaxDimension'),
      ),
    ).thenAnswer((_) => completer.future);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    container
        .read(composerTargetProvider('!room:example.org').notifier)
        .reply(replyEvent);
    await tester.pump();

    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('composer.input')), '旧本文');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pump();

    // 送信中にユーザーが新しい本文と添付ファイルを追加する。
    await tester.enterText(find.byKey(const Key('composer.input')), '新しい入力');
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'new.png', bytes: Uint8List.fromList([9, 9])),
    ];
    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();

    completer.completeError(Exception('upload failed'));
    await tester.pumpAndSettle();

    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, '新しい入力');
    expect(
      container.read(composerTargetProvider('!room:example.org')).isEmpty,
      isTrue,
    );
    expect(find.textContaining('old.png'), findsOneWidget);
    expect(find.textContaining('new.png'), findsOneWidget);
  });

  testWidgets('添付送信成功後にテキスト送信のみ失敗した場合、送信済み添付は再添付されず本文と返信先のみ復元される', (
    tester,
  ) async {
    final replyEvent = mockEvent(r'$reply2', '返信対象');
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'sent.png', bytes: Uint8List.fromList([1, 2])),
    ];
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
        shrinkImageMaxDimension: any(named: 'shrinkImageMaxDimension'),
      ),
    ).thenAnswer((_) async => const EventId(r'$file_ok'));
    when(
      () => room.sendTextEvent(
        any(),
        inReplyTo: any(named: 'inReplyTo'),
        editEventId: any(named: 'editEventId'),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
      ),
    ).thenThrow(Exception('text failed'));

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    container
        .read(composerTargetProvider('!room:example.org').notifier)
        .reply(replyEvent);
    await tester.pump();

    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('composer.input')), '失敗する本文');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pumpAndSettle();

    expect(find.textContaining('sent.png'), findsNothing);
    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, '失敗する本文');
    expect(
      container.read(composerTargetProvider('!room:example.org')).replyTo,
      replyEvent,
    );
  });

  testWidgets('空白のみの本文＋添付ありで失敗した場合、空白文字列や編集対象は復元されない', (tester) async {
    final editEvent = mockEvent(r'$edit2', '元本文');
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'only_file.png', bytes: Uint8List.fromList([1])),
    ];
    when(
      () => room.sendFileEvent(
        any(),
        threadRootEventId: any(named: 'threadRootEventId'),
        threadLastEventId: any(named: 'threadLastEventId'),
        shrinkImageMaxDimension: any(named: 'shrinkImageMaxDimension'),
      ),
    ).thenThrow(Exception('upload failed'));

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));
    container
        .read(composerTargetProvider('!room:example.org').notifier)
        .edit(editEvent);
    await tester.pump();

    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('composer.input')), '   ');
    await tester.tap(find.byKey(const Key('composer.send')));
    await tester.pumpAndSettle();

    expect(find.textContaining('only_file.png'), findsOneWidget);
    final tf = tester.widget<TextField>(
      find.byKey(const Key('composer.input')),
    );
    expect(tf.controller!.text, isEmpty);
    expect(
      container.read(composerTargetProvider('!room:example.org')).isEmpty,
      isTrue,
    );
  });

  testWidgets('FilePicker キャンセル時および例外送出時にクラッシュせず適切に処理される', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildApp(container));

    // キャンセル（空リスト）
    fakePicker.nextFiles = const [];
    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);

    // 例外送出
    fakePicker.pickError = Exception('picker error');
    await tester.tap(find.byTooltip('ファイルを添付'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ファイルを選択できませんでした'), findsOneWidget);
  });

  testWidgets('実 JPEG 添付時に GPS 等の EXIF が消え Orientation=6 のみ残る', (tester) async {
    fakePicker.nextFiles = [
      _FakePlatformFile(
        name: 'photo.jpg',
        bytes: _fixture('sample_exif_gps_orient6.jpg'),
      ),
    ];

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
      tester,
      () => find.byType(InputChip).evaluate().isNotEmpty,
      reason: 'InputChip',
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
      return _fixture('sample_exif_gps_orient6.jpg');
    }

    fakePicker.nextFiles = [
      _FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
      tester,
      () => find.byType(InputChip).evaluate().isNotEmpty,
      reason: 'InputChip',
    );

    expect(find.byType(AlertDialog), findsNothing);
    expect(converterCalls, 1);
    expect(receivedQuality, 90);
    expect(received, _fixture('sample_with_gps.heic'));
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
      _FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
    expect(find.byType(InputChip), findsNothing);
  });

  testWidgets('HEIC 変換不可時は「そのまま添付」で元ファイルのまま添付される', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    final heic = _fixture('sample_with_gps.heic');
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'sample_with_gps.heic', bytes: heic),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
      _FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
      _FakePlatformFile(
        name: 'photo.jpg',
        bytes: _fixture('sample_exif_gps_orient6.jpg'),
      ),
      _FakePlatformFile(
        name: 'a.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
      _FakePlatformFile(
        name: 'b.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
    final heic = _fixture('sample_with_gps.heic');
    fakePicker.nextFiles = [
      _FakePlatformFile(
        name: 'photo.jpg',
        bytes: _fixture('sample_exif_gps_orient6.jpg'),
      ),
      _FakePlatformFile(name: 'a.heic', bytes: heic),
      _FakePlatformFile(name: 'b.heic', bytes: heic),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
    final heic = _fixture('sample_with_gps.heic');
    fakePicker.nextFiles = [
      for (var i = 0; i < 4; i++)
        _FakePlatformFile(name: 'h$i.heic', bytes: heic),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
      _FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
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
      _FakePlatformFile(
        name: 'sample_with_gps.heic',
        bytes: _fixture('sample_with_gps.heic'),
      ),
    ];
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('壊れた画像バイト列を選択してもクラッシュせず添付処理が継続する', (tester) async {
    final broken = Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xE1,
      0x00,
      0xFF,
      0x45,
      0x78,
      0x69,
      0x66,
    ]);
    fakePicker.nextFiles = [
      _FakePlatformFile(name: 'broken.jpg', bytes: broken),
      _FakePlatformFile(name: 'good.txt', bytes: Uint8List.fromList([1, 2, 3])),
    ];
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byTooltip('ファイルを添付'));
    await _waitFor(
      tester,
      () => find.byType(InputChip).evaluate().length == 2,
      reason: 'two InputChips',
    );

    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending.map((f) => f.name).toList(), ['broken.jpg', 'good.txt']);
    expect(pending[0].bytes, broken);
    expect(pending[1].bytes, Uint8List.fromList([1, 2, 3]));
  });

  testWidgets('貼り付け経路でも EXIF 除去前処理が通る', (tester) async {
    const channel = MethodChannel('pasteboard');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'image') {
        return _fixture('sample_exif_gps_orient6.jpg');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));
    await tester.tap(find.byKey(const Key('composer.input')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _waitFor(
      tester,
      () => find.byType(InputChip).evaluate().isNotEmpty,
      reason: 'InputChip',
    );

    expect(find.byType(AlertDialog), findsNothing);
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, startsWith('pasted_'));
    final exif = img.decodeJpgExif(pending.single.bytes);
    expect(exif, isNotNull);
    expect(exif!.imageIfd.orientation, 6);
    expect(exif.imageIfd.keys.toList(), [0x0112]);
    expect(
      latin1.decode(pending.single.bytes, allowInvalid: true),
      isNot(contains('SardryCam')),
    );
  });

  testWidgets('ドラッグ＆ドロップ経路でも前処理が通り dragging が解除される', (tester) async {
    Future<Uint8List?> converter(Uint8List bytes, {int quality = 90}) async =>
        null;
    final container = ProviderContainer(
      overrides: [heicConverterProvider.overrideWithValue(converter)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(buildApp(container));

    final dropTarget = tester.widget<DropTarget>(find.byType(DropTarget));
    dropTarget.onDragEntered?.call(
      DropEventDetails(localPosition: Offset.zero, globalPosition: Offset.zero),
    );
    await tester.pump();
    expect(
      container.read(composerUiProvider('!room:example.org')).dragging,
      isTrue,
    );

    dropTarget.onDragDone?.call(
      DropDoneDetails(
        files: [
          DropItemFile.fromData(
            _fixture('sample_exif_gps_orient6.jpg'),
            path: 'dropped.jpg',
          ),
          DropItemFile.fromData(
            _fixture('sample_with_gps.heic'),
            path: 'dropped.heic',
          ),
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await _waitFor(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'AlertDialog',
    );
    await tester.pumpAndSettle();
    expect(
      container.read(composerUiProvider('!room:example.org')).dragging,
      isFalse,
    );
    expect(find.text('HEIC を除外'), findsOneWidget);

    await tester.tap(find.text('HEIC を除外'));
    await tester.pumpAndSettle();
    final pending = container
        .read(composerUiProvider('!room:example.org'))
        .pending;
    expect(pending, hasLength(1));
    expect(pending.single.name, 'dropped.jpg');
    final exif = img.decodeJpgExif(pending.single.bytes);
    expect(exif, isNotNull);
    expect(exif!.imageIfd.orientation, 6);
    expect(
      latin1.decode(pending.single.bytes, allowInvalid: true),
      isNot(contains('SardryCam')),
    );
  });
}
