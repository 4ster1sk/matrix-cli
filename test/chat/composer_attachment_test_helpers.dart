// Composer 添付テスト用の共通モック・ヘルパー。

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sardry/app/app.dart';
import 'package:sardry/features/chat/composer.dart';
import 'package:sardry/features/chat/composer_ui_state.dart';
import 'package:sardry/features/chat/zoomable_attachment_image.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

final _fixtureBytesCache = <String, Uint8List>{};

/// アプリ側のテスト用フィクスチャを読み込む。
Uint8List fixtureBytes(String name) {
  final path = 'test/chat/fixtures/$name';
  final cached = _fixtureBytesCache[path] ??= File(path).readAsBytesSync();
  return Uint8List.fromList(cached);
}

/// Isolate を使う前処理が完了するまで実時間を進めながら pump する。
Future<void> waitForPump(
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

class MockRoom extends Mock implements Room {}

class MockClient extends Mock implements Client {}

class MockEvent extends Mock implements Event {}

class MockUser extends Mock implements User {}

class FakeMatrixFile extends Fake implements MatrixFile {}

class FakeMatrixLocalizations extends Fake implements MatrixLocalizations {}

final class FakePlatformFile extends PlatformFile {
  FakePlatformFile({required this.name, this.bytes, this.readError});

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

class FakeFilePicker extends Fake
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

/// Composer テスト用のモック Room / Client と FakeFilePicker を管理する。
class ComposerTestHarness {
  ComposerTestHarness() {
    configureMockRoom(room, client);
    originalPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = fakePicker;
  }

  final MockRoom room = MockRoom();
  final MockClient client = MockClient();
  final FakeFilePicker fakePicker = FakeFilePicker();
  late final FilePickerPlatform originalPicker;

  void restore() {
    FilePickerPlatform.instance = originalPicker;
  }
}

void registerComposerTestFallbacks() {
  registerFallbackValue(FakeMatrixFile());
  registerFallbackValue(FakeMatrixLocalizations());
}

void configureMockRoom(MockRoom room, MockClient client) {
  when(() => room.id).thenReturn(const RoomId('!room:example.org'));
  when(() => room.client).thenReturn(client);
  when(() => room.canSendDefaultMessages).thenReturn(true);
  when(() => room.encrypted).thenReturn(false);
  when(() => room.getLocalizedDisplayname()).thenReturn('general');
  when(() => room.getParticipants(any())).thenReturn([]);
  when(() => room.requestParticipants(any(), any()))
      .thenAnswer((_) async => []);
  when(
    () => room.canSendNotification(
      any(),
      notificationType: any(named: 'notificationType'),
    ),
  ).thenReturn(false);
  when(() => client.userID).thenReturn(const UserId('@me:example.org'));
  when(() => client.encryptionEnabled).thenReturn(true);
}

Widget buildComposerApp(ProviderContainer container, MockRoom room) {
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

/// Composer を表示し、送信待ち添付ファイルを設定して描画する。
Future<void> pumpComposerWithPendingFiles(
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

/// コンポーザの添付タイルをタップしてプレビューを開く。
Future<void> openPendingPreviewFromTile(
  WidgetTester tester,
  int tileIndex,
) async {
  await tester.tap(
    find.byKey(Key('composer.pendingAttachment.tile.$tileIndex')),
  );
  await tester.pumpAndSettle();
}

/// マウスホイールのスクロールイベントを [position] に送る。
Future<void> scrollAt(
  WidgetTester tester,
  Offset position,
  Offset delta,
) async {
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

/// デスクトップ幅のテストビューポートを設定する。
Future<void> setDesktopTestViewport(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 指定位置をダブルタップしてプレビューのズームを切り替える。
Future<void> doubleTapPreviewAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(position);
  await tester.pumpAndSettle();
}

/// プレビューのメニューを開いて現在の添付を削除する。
Future<void> removeCurrentPreviewFromMenu(WidgetTester tester) async {
  final l10n = lookupAppLocalizations(const Locale('ja'));
  await tester.tap(find.byKey(const Key('pendingAttachmentPreview.menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.chatPendingPreviewRemove));
  await tester.pump();
}

/// プレビューの PageView が現在表示しているページ番号を返す。
double previewPageViewPage(WidgetTester tester) =>
    tester.widget<PageView>(find.byType(PageView)).controller!.page!;

/// 指定したファイル名の [ZoomableAttachmentImage] を探す。
Finder zoomableAttachmentNamed(String name) => find.byWidgetPredicate(
  (widget) => widget is ZoomableAttachmentImage && widget.file.name == name,
);
