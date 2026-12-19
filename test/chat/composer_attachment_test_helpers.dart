// Composer 添付テスト用の共通モック・ヘルパー。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sardry/app/app.dart';
import 'package:sardry/features/chat/composer.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

/// sardry_image_tools パッケージのテスト用フィクスチャを読み込む。
///
/// フィクスチャはライブラリ側の `test/fixtures/` にあり、git 依存でも
/// パッケージのチェックアウトに含まれるため、package_config.json から
/// パッケージルートを解決して読み込む。
Uint8List fixtureBytes(String name) {
  final packageConfigFile = File('.dart_tool/package_config.json');
  final config =
      jsonDecode(packageConfigFile.readAsStringSync()) as Map<String, dynamic>;
  final packages = (config['packages'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
  final package = packages.firstWhere((p) => p['name'] == 'sardry_image_tools');
  final rootUri = package['rootUri'] as String;
  final normalizedRoot = rootUri.endsWith('/') ? rootUri : '$rootUri/';
  final packageRoot = packageConfigFile.absolute.uri.resolve(normalizedRoot);
  final fixtureUri = packageRoot.resolve('test/fixtures/$name');
  return File.fromUri(fixtureUri).readAsBytesSync();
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
  when(() => room.getParticipants()).thenReturn([]);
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
