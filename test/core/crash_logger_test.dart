// sardry 固有のクラッシュログ統合テスト。
//
// Matrix 固有マスクルール・既定有効の設定永続化・書き出し／フォルダオープンの
// アダプタ・ログ連携を検証する。プラグイン本体の詳細は sardry_crash_logger 側で
// テストする。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/core/app_config.dart';
import 'package:sardry/core/crash_log_config.dart';
import 'package:sardry/core/crash_log_settings.dart';
import 'package:sardry/core/crash_log_store.dart';
import 'package:sardry/core/logging.dart';
import 'package:sardry/features/update/build_info.dart';
import 'package:sardry/main.dart' show initializeStartupCrashLogging;
import 'package:sardry_crash_logger/sardry_crash_logger.dart' as crash_logger;
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingInitCrashLogger extends crash_logger.CrashLogger {
  @override
  Future<void> initialize({
    required crash_logger.CrashLoggerConfig config,
    required bool enabled,
  }) async {
    throw StateError('init failed');
  }
}

class _RecordingFilePicker implements CrashLogFilePicker {
  String? dialogTitle;
  String? fileName;
  String? mimeType;
  Uint8List? bytes;
  bool result = true;

  @override
  Future<bool> saveFile({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    this.dialogTitle = dialogTitle;
    this.fileName = fileName;
    this.bytes = bytes;
    this.mimeType = mimeType;
    return result;
  }
}

class _RecordingDirectoryOpener implements CrashLogDirectoryOpener {
  Directory? opened;
  bool result = true;

  @override
  Future<bool> openDirectory(Directory directory) async {
    opened = directory;
    return result;
  }
}

Future<Directory> _tempDir() async {
  final dir = await Directory.systemTemp.createTemp('sardry_crash_test_');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

String _recoveryKey() =>
    'EsTc 8mQ2 9xLp 3aVb 7nKd 2fGh 5rTy 6uJk 4wZx 1cMn 8pQr 9sTv';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final channelCalls = <MethodCall>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    crash_logger.CrashLogSanitizer.instance.resetForTest();
    resetLoggingForTest();
    channelCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(crash_logger.crashLoggerChannelName),
          (call) async {
            channelCalls.add(call);
            return null;
          },
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(crash_logger.crashLoggerChannelName),
          null,
        );
    crash_logger.CrashLogSanitizer.instance.resetForTest();
    resetLoggingForTest();
  });

  group('Matrix 固有マスクルール', () {
    test('既知トークン接頭辞と % 付きトークン・リカバリーキーをマスクする', () {
      registerMatrixCrashLogPatterns();
      final spaced = _recoveryKey();
      final unspaced = spaced.replaceAll(' ', '');
      final input = [
        'syt_abcdef123456',
        'syr_abcdef123456',
        'mat_abcdef123456',
        'mar_abcdef123456',
        'mda_abcdef123456',
        'mct_abcdef123456',
        'syg_abc%2Fdef123',
        'key $spaced',
        'compact $unspaced',
        'hs=matrix.example.org user=@alice:matrix.example.org '
            'room=!room123:matrix.example.org',
      ].join('\n');
      final out = crash_logger.CrashLogSanitizer.instance.sanitize(input);
      for (final token in [
        'syt_abcdef123456',
        'syr_abcdef123456',
        'mat_abcdef123456',
        'mar_abcdef123456',
        'mda_abcdef123456',
        'mct_abcdef123456',
        'syg_abc%2Fdef123',
        spaced,
        unspaced,
      ]) {
        expect(out, isNot(contains(token)), reason: token);
      }
      expect(out, contains('[REDACTED]'));
      expect(out, contains('hs=matrix.example.org'));
      expect(out, contains('user=@alice:matrix.example.org'));
      expect(out, contains('room=!room123:matrix.example.org'));
    });

    test('recovery_key / recoveryKey の key-value・JSON 形式でも全体をマスクする', () {
      registerMatrixCrashLogPatterns();
      final spaced = _recoveryKey();
      final groups = spaced.split(' ');
      expect(groups, hasLength(12));

      final cases = <String, String>{
        'recovery_key: $spaced': 'recovery_key: [REDACTED]',
        'recovery_key=$spaced': 'recovery_key=[REDACTED]',
        'recoveryKey=$spaced': 'recoveryKey=[REDACTED]',
        '{"recovery_key":"$spaced"}': '{"recovery_key":"[REDACTED]"}',
      };
      for (final entry in cases.entries) {
        final out = crash_logger.CrashLogSanitizer.instance.sanitize(entry.key);
        expect(out, entry.value, reason: entry.key);
        for (final group in groups) {
          expect(out, isNot(contains(group)), reason: '$group in ${entry.key}');
        }
      }
    });

    test('登録パターンは initialize より前に登録するとネイティブへ同期される', () async {
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);

      registerMatrixCrashLogPatterns();
      // 重複登録しても増えない。
      registerMatrixCrashLogPatterns();
      final expected =
          crash_logger.CrashLogSanitizer.instance.customPatternSources;
      expect(
        expected,
        containsAll([
          matrixTokenPattern.pattern,
          matrixRecoveryKeyPattern.pattern,
        ]),
      );
      expect(expected, hasLength(2));

      final config = crashLoggerConfigFor(const BuildInfo());
      await logger.initialize(config: config, enabled: false);
      expect(channelCalls.last.method, 'configure');
      final args = channelCalls.last.arguments as Map<Object?, Object?>;
      expect(args['appName'], AppConfig.appName);
      expect(args['appInfo'], isA<String>());
      expect(args['maxFiles'], 20);
      expect(args['extraPatterns'], expected);
    });

    test('crashLoggerConfigFor はアプリ名・ビルド情報・上限 20 件を設定する', () {
      const info = BuildInfo(
        channel: BuildChannel.nightly,
        versionName: '2026.12.27+5',
        buildNumber: 5,
        commitSha: 'abcdef123456',
        repository: 'sardry-dev/sardry',
      );
      final config = crashLoggerConfigFor(info);
      expect(config.appName, AppConfig.appName);
      expect(config.maxFiles, 20);
      expect(config.appInfo, contains('2026.12.27+5'));
      expect(config.appInfo, contains('channel=nightly'));
      expect(config.appInfo, contains('build=5'));
      expect(config.appInfo, contains('sha=abcdef1'));
      expect(config.appInfo, contains('repo=sardry-dev/sardry'));
    });
  });

  group('CrashLogSettings', () {
    test('既定は有効で、JSON の欠落・型不正も有効として読み込む', () async {
      expect(const CrashLogSettings().enabled, isTrue);
      expect(CrashLogSettings.fromJson(const {}).enabled, isTrue);
      expect(
        CrashLogSettings.fromJson(const {'enabled': 'yes'}).enabled,
        isTrue,
      );
      expect((await loadCrashLogSettings()).enabled, isTrue);
      SharedPreferences.setMockInitialValues({crashLogSettingsPrefsKey: 123});
      expect((await loadCrashLogSettings()).enabled, isTrue);
    });

    test('setEnabled で永続化し、ロガー・マーカー・ネイティブ設定へ反映する', () async {
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(
        config: crashLoggerConfigFor(const BuildInfo()),
        enabled: true,
      );

      final container = ProviderContainer(
        overrides: [crashLoggerProvider.overrideWithValue(logger)],
      );
      addTearDown(container.dispose);
      expect(
        (await container.read(crashLogSettingsProvider.future)).enabled,
        isTrue,
      );

      final crashDir = Directory('${support.path}/crash_logs');
      final notifier = container.read(crashLogSettingsProvider.notifier);
      await notifier.setEnabled(false);
      expect(container.read(crashLogSettingsProvider).value?.enabled, isFalse);
      expect(logger.enabled, isFalse);
      expect(File('${crashDir.path}/.enabled').existsSync(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(crashLogSettingsPrefsKey)!), {
        'enabled': false,
      });
      expect((await loadCrashLogSettings()).enabled, isFalse);
      expect(channelCalls.last.method, 'configure');
      final configureArgs =
          channelCalls.last.arguments as Map<Object?, Object?>;
      expect(configureArgs['enabled'], isFalse);
      expect(configureArgs['directory'], crashDir.path);
      expect(configureArgs['appInfo'], isA<String>());

      await notifier.change((s) => s.copyWith(enabled: true));
      expect(container.read(crashLogSettingsProvider).value?.enabled, isTrue);
      expect(logger.enabled, isTrue);
      expect(File('${crashDir.path}/.enabled').existsSync(), isTrue);
      expect(channelCalls.last.arguments['enabled'], isTrue);
    });

    test('無効時はディレクトリもマーカーもバッファも作られない', () async {
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(
        config: crashLoggerConfigFor(const BuildInfo()),
        enabled: false,
      );
      setupLogging();
      log('test').info('hidden line');
      expect(recentLogLines(), isEmpty);
      logger.handleZoneError(StateError('disabled boom'), StackTrace.current);
      final crashDir = Directory('${support.path}/crash_logs');
      expect(crashDir.existsSync(), isFalse);
      expect(File('${crashDir.path}/.enabled').existsSync(), isFalse);

      // ディレクトリが未作成のまま無効へ切り替えても作らない。
      await logger.setEnabled(false);
      expect(crashDir.existsSync(), isFalse);
    });

    test('notifier の連続 setEnabled は最終状態・prefs・ロガーが一致する', () async {
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(
        config: crashLoggerConfigFor(const BuildInfo()),
        enabled: false,
      );
      final container = ProviderContainer(
        overrides: [crashLoggerProvider.overrideWithValue(logger)],
      );
      addTearDown(container.dispose);
      await container.read(crashLogSettingsProvider.future);
      final notifier = container.read(crashLogSettingsProvider.notifier);
      await Future.wait([
        notifier.setEnabled(true),
        notifier.setEnabled(false),
      ]);
      expect(container.read(crashLogSettingsProvider).value?.enabled, isFalse);
      expect(logger.enabled, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(crashLogSettingsPrefsKey)!), {
        'enabled': false,
      });
      expect(File('${support.path}/crash_logs/.enabled').existsSync(), isFalse);
      expect((channelCalls.last.arguments as Map)['enabled'], isFalse);
    });

    test('保存に失敗した（false / 例外）ときは state をロールバックしロガーへ反映しない', () async {
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(
        config: crashLoggerConfigFor(const BuildInfo()),
        enabled: true,
      );
      channelCalls.clear();

      var mode = 'false';
      final container = ProviderContainer(
        overrides: [
          crashLoggerProvider.overrideWithValue(logger),
          crashLogSettingsPersisterProvider.overrideWithValue((
            key,
            value,
          ) async {
            if (mode == 'false') return false;
            if (mode == 'throw') throw StateError('disk full');
            return true;
          }),
        ],
      );
      addTearDown(container.dispose);
      expect(
        (await container.read(crashLogSettingsProvider.future)).enabled,
        isTrue,
      );

      final notifier = container.read(crashLogSettingsProvider.notifier);
      expect(await notifier.setEnabled(false), isFalse);
      expect(container.read(crashLogSettingsProvider).value?.enabled, isTrue);
      expect(logger.enabled, isTrue);
      expect(channelCalls, isEmpty);

      mode = 'throw';
      expect(await notifier.setEnabled(false), isFalse);
      expect(container.read(crashLogSettingsProvider).value?.enabled, isTrue);
      expect(logger.enabled, isTrue);
      expect(channelCalls, isEmpty);
    });

    test('initializeStartupCrashLogging は initialize 失敗時も例外を外へ漏らさない', () async {
      final logger = _ThrowingInitCrashLogger();
      addTearDown(logger.resetForTest);
      await expectLater(
        initializeStartupCrashLogging(
          logger: logger,
          buildInfo: const BuildInfo(),
          loadSettings: () async => const CrashLogSettings(enabled: true),
        ),
        completes,
      );
    });

    test('未ログイン時（accessToken が null）の動的シークレット登録でも sanitize が壊れない', () {
      crash_logger.CrashLogSanitizer.instance.registerSecretProvider(
        () => [null],
      );
      expect(
        crash_logger.CrashLogSanitizer.instance.sanitize('normal crash line'),
        'normal crash line',
      );
    });
  });

  group('logging.dart 連携', () {
    test('setupLogging を複数回呼んでもリスナーが重複しない', () {
      setupLogging();
      setupLogging();
      setRecentLogBufferingEnabled(true);
      log('dup').info('one line');
      expect(recentLogLines(), hasLength(1));
      setRecentLogBufferingEnabled(false);
      log('dup').info('not buffered');
      expect(recentLogLines(), isEmpty);
    });

    test('直近ログとクラッシュレポートから Matrix トークン・動的シークレットを伏せる', () async {
      const accessToken = 'RawAccessToken_1234567890';
      crash_logger.CrashLogSanitizer.instance.registerSecretProvider(
        () => [accessToken],
      );
      registerMatrixCrashLogPatterns();
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(
        config: crashLoggerConfigFor(const BuildInfo()),
        enabled: true,
      );

      setupLogging();
      log('matrix')
          .warning('token=$accessToken syt_matrixToken12345 password=hunter2');
      expect(recentLogLines(), hasLength(1));
      final buffered = recentLogLines().single;
      expect(buffered, isNot(contains(accessToken)));
      expect(buffered, isNot(contains('syt_matrixToken12345')));
      expect(buffered, isNot(contains('hunter2')));
      expect(buffered, contains('[REDACTED]'));

      logger.handleZoneError(
        StateError('zone failed token=$accessToken'),
        StackTrace.current,
      );
      final crashDir = Directory('${support.path}/crash_logs');
      final files = crashDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .toList();
      expect(files, hasLength(1));
      final written = files.single.readAsStringSync();
      expect(written, isNot(contains(accessToken)));
      expect(written, isNot(contains('syt_matrixToken12345')));
      expect(written, isNot(contains('hunter2')));
      expect(written, contains('Source: zone'));
      expect(written, contains('Recent Logs (1):'));
    });

    test('RecentLogBuffer.instance の有効状態とロガーの有効化が連動する', () async {
      final support = await _tempDir();
      final logger = crash_logger.CrashLogger(
        supportDirectoryProvider: () async => support,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(
        config: crashLoggerConfigFor(const BuildInfo()),
        enabled: true,
      );
      expect(crash_logger.RecentLogBuffer.instance.enabled, isTrue);
      setupLogging();
      log('test').info('hello');
      expect(recentLogLines(), hasLength(1));
      await logger.setEnabled(false);
      expect(crash_logger.RecentLogBuffer.instance.enabled, isFalse);
      expect(recentLogLines(), isEmpty);
    });
  });

  group('CrashLogStore アダプタ', () {
    Future<Directory> prepareStoreDir() async {
      final support = await _tempDir();
      final crashDir = Directory('${support.path}/crash_logs');
      await crashDir.create(recursive: true);
      return support;
    }

    test('sardry_crash_logger の一覧・読み込み・削除を利用できる', () async {
      final support = await prepareStoreDir();
      final crashDir = Directory('${support.path}/crash_logs');
      final file = File('${crashDir.path}/crash_20260102_010203_004_zone.log')
        ..writeAsStringSync('Authorization: Bearer SecretToken123456');
      File('${crashDir.path}/keep.txt').writeAsStringSync('keep');
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final entries = await store.listLogs();
      expect(entries, hasLength(1));
      expect(entries.single.fileName, file.uri.pathSegments.last);
      expect(entries.single.source, 'zone');
      final text = await store.readLog(entries.single);
      expect(text, isNot(contains('SecretToken123456')));
      expect(text, contains('[REDACTED]'));
      await store.deleteLog(entries.single);
      expect(file.existsSync(), isFalse);
      expect(File('${crashDir.path}/keep.txt').existsSync(), isTrue);
    });

    test('exportLog と openDirectory は注入した抽象へ委譲する', () async {
      final support = await prepareStoreDir();
      final crashDir = Directory('${support.path}/crash_logs');
      registerMatrixCrashLogPatterns();
      File('${crashDir.path}/crash_20260101_000000_000_flutter.log')
          .writeAsStringSync('token=Abcdefgh123456 syt_matrixSecret123');
      final picker = _RecordingFilePicker();
      final opener = _RecordingDirectoryOpener();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
        filePicker: picker,
        directoryOpener: opener,
      );
      final entry = (await store.listLogs()).single;

      expect(await store.exportLog(entry, dialogTitle: '保存'), isTrue);
      expect(picker.dialogTitle, '保存');
      expect(picker.fileName, entry.fileName);
      expect(picker.mimeType, 'text/plain');
      final exportedText = utf8.decode(picker.bytes!);
      expect(exportedText, isNot(contains('Abcdefgh123456')));
      expect(exportedText, isNot(contains('syt_matrixSecret123')));
      expect(exportedText, contains('[REDACTED]'));

      picker.result = false;
      expect(await store.exportLog(entry, dialogTitle: 'x'), isFalse);

      expect(await store.openDirectory(), isTrue);
      expect(opener.opened?.path, crashDir.path);

      final missing = await _tempDir();
      final missingStore = CrashLogStore(
        supportDirectoryProvider: () async => missing,
        directoryOpener: opener,
      );
      opener.opened = null;
      expect(await missingStore.openDirectory(), isFalse);
      expect(Directory('${missing.path}/crash_logs').existsSync(), isFalse);
      expect(opener.opened, isNull);
    });
  });
}
