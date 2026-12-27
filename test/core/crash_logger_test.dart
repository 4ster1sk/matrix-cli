// クラッシュログ設定・サニタイズ・リングバッファ・保存・ローテーション・ストアのテスト。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/core/crash_log_sanitizer.dart';
import 'package:sardry/core/crash_log_settings.dart';
import 'package:sardry/core/crash_log_store.dart';
import 'package:sardry/core/crash_logger.dart';
import 'package:sardry/core/logging.dart';
import 'package:sardry/features/update/build_info.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    CrashLogSanitizer.instance.resetForTest();
    resetLoggingForTest();
    channelCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(crashLoggerChannelName), (
          call,
        ) async {
          channelCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(crashLoggerChannelName),
          null,
        );
    CrashLogSanitizer.instance.resetForTest();
    resetLoggingForTest();
  });

  group('CrashLogSettings', () {
    test('既定は無効で、JSON の欠落・型不正も無効として読み込む', () async {
      expect(const CrashLogSettings().enabled, isFalse);
      expect(CrashLogSettings.fromJson(const {}).enabled, isFalse);
      expect(
        CrashLogSettings.fromJson(const {'enabled': 'yes'}).enabled,
        isFalse,
      );
      expect((await loadCrashLogSettings()).enabled, isFalse);
      SharedPreferences.setMockInitialValues({crashLogSettingsPrefsKey: 123});
      expect((await loadCrashLogSettings()).enabled, isFalse);
    });

    test('setEnabled で永続化し、ロガー・マーカー・ネイティブ設定へ反映する', () async {
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: false);

      final container = ProviderContainer(
        overrides: [crashLoggerProvider.overrideWithValue(logger)],
      );
      addTearDown(container.dispose);
      expect(
        (await container.read(crashLogSettingsProvider.future)).enabled,
        isFalse,
      );

      final notifier = container.read(crashLogSettingsProvider.notifier);
      await notifier.setEnabled(true);
      expect(container.read(crashLogSettingsProvider).value?.enabled, isTrue);
      expect(logger.enabled, isTrue);

      final crashDir = Directory('${support.path}/crash_logs');
      expect(File('${crashDir.path}/.enabled').existsSync(), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(crashLogSettingsPrefsKey)!), {
        'enabled': true,
      });
      expect((await loadCrashLogSettings()).enabled, isTrue);
      expect(channelCalls.last.method, 'configure');
      final configureArgs =
          channelCalls.last.arguments as Map<Object?, Object?>;
      expect(configureArgs['enabled'], isTrue);
      expect(configureArgs['directory'], crashDir.path);
      expect(configureArgs['appInfo'], isA<String>());

      await notifier.change((s) => s.copyWith(enabled: false));
      expect(container.read(crashLogSettingsProvider).value?.enabled, isFalse);
      expect(logger.enabled, isFalse);
      expect(File('${crashDir.path}/.enabled').existsSync(), isFalse);
      expect(channelCalls.last.arguments['enabled'], isFalse);
    });

    test('無効時はディレクトリもマーカーもバッファも作られない', () async {
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: false);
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
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: false);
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
  });

  group('CrashLogSanitizer', () {
    test('動的シークレットの生文字列と URL エンコード版を置換する', () {
      const token = 'AbCd+Ef/Gh=123456';
      CrashLogSanitizer.instance.registerSecretProvider(() => [token]);
      final encoded = Uri.encodeQueryComponent(token);
      final result = CrashLogSanitizer.instance.sanitize(
        'raw=$token encoded=$encoded',
      );
      expect(result, isNot(contains(token)));
      expect(result, isNot(contains(encoded)));
      expect(result, contains('[REDACTED]'));
    });

    test('直近に見かけた旧トークンを保持し、最大 8 件を超えると古いものから捨てる', () {
      String? current = 'TokenOld000001';
      CrashLogSanitizer.instance.registerSecretProvider(() => [current]);
      expect(
        CrashLogSanitizer.instance.sanitize(current),
        isNot(contains(current)),
      );
      current = 'TokenNew000002';
      expect(
        CrashLogSanitizer.instance.sanitize(
          'old TokenOld000001 new TokenNew000002',
        ),
        isNot(contains('TokenOld000001')),
      );
      // 8 件を超えて新しいトークンを見せる。
      for (var i = 0; i < 8; i++) {
        current = 'TokenMore00000$i';
        CrashLogSanitizer.instance.sanitize(current);
      }
      // 最初のトークンは保持上限から外れている。
      expect(
        CrashLogSanitizer.instance.sanitize('TokenOld000001'),
        'TokenOld000001',
      );
    });

    test('8 文字未満はスキップし、プロバイダー例外でも落ちない', () {
      CrashLogSanitizer.instance.registerSecretProvider(() => ['short12']);
      CrashLogSanitizer.instance.registerSecretProvider(
        () => throw StateError('x'),
      );
      expect(
        CrashLogSanitizer.instance.sanitize('short12 stays'),
        'short12 stays',
      );
    });

    test('HTTP ヘッダ・Matrix トークン・JWT・URL 資格情報・クエリをマスクする', () {
      final input = [
        'Authorization: Bearer headerSecret123',
        'Proxy-Authorization: Basic dXNlcjpwYXNz',
        'standalone Bearer standaloneSecret123',
        'Cookie: session=cookieSecret123; other=1',
        'Set-Cookie: sid=setCookieSecret123',
        'X-Api-Key: apiSecret123',
        'matrix syt_abcdef123456 syr_abcdef123456 mat_abcdef123456 '
            'mar_abcdef123456 mda_abcdef123456 mct_abcdef123456',
        'jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.signature12345',
        'https://user:pass@example.com/path?access_token=qAccess123&'
            'refresh_token=qRefresh123&id_token=qId123&loginToken=qLogin123&'
            'login_token=qLogin123&token=qToken123&code=qCode123&'
            'code_verifier=qVerifier123&client_secret=qClient123&'
            'secret=qSecret123&password=qPassword123&jwt=qJwt123&api_key=qApi123',
      ].join('\n');
      final out = sanitizeCrashLogText(input);
      for (final secret in [
        'headerSecret123',
        'dXNlcjpwYXNz',
        'standaloneSecret123',
        'cookieSecret123',
        'setCookieSecret123',
        'apiSecret123',
        'syt_abcdef123456',
        'syr_abcdef123456',
        'mat_abcdef123456',
        'mar_abcdef123456',
        'mda_abcdef123456',
        'mct_abcdef123456',
        'eyJhbGciOiJIUzI1NiJ9',
        'user:pass',
        'qAccess123',
        'qRefresh123',
        'qId123',
        'qLogin123',
        'qToken123',
        'qCode123',
        'qVerifier123',
        'qClient123',
        'qSecret123',
        'qPassword123',
        'qJwt123',
        'qApi123',
      ]) {
        expect(out, isNot(contains(secret)), reason: secret);
      }
      expect(out, contains('Authorization: Bearer [REDACTED]'));
      expect(out, contains('https://[REDACTED]@example.com/path'));
      expect(out, contains('access_token=[REDACTED]'));
      // 2 回適用しても壊れない。
      expect(sanitizeCrashLogText(out), out);
    });

    test('JSON / Map / key=value / key: value の機密キーをマスクする', () {
      const keys = [
        'access_token',
        'accessToken',
        'refresh_token',
        'refreshToken',
        'id_token',
        'idToken',
        'loginToken',
        'login_token',
        'jwt',
        'token',
        'auth_token',
        'authToken',
        'session_token',
        'sessionToken',
        'password',
        'passphrase',
        'passwd',
        'secret',
        'client_secret',
        'clientSecret',
        'recovery_key',
        'recoveryKey',
        'private_key',
        'privateKey',
        'code_verifier',
        'codeVerifier',
        'authorization',
        'cookie',
        'set-cookie',
        'session_key',
        'sessionKey',
        'key_material',
        'keyMaterial',
      ];
      for (final key in keys) {
        final value = 'SecretValue_$key';
        final json = sanitizeCrashLogText('{"$key": "$value"}');
        expect(json, isNot(contains(value)), reason: 'json $key: $json');
        expect(json, contains('[REDACTED]'));

        final map = sanitizeCrashLogText('{$key: $value}');
        expect(map, isNot(contains(value)), reason: 'map $key: $map');

        final kv = sanitizeCrashLogText('$key=$value');
        expect(kv, isNot(contains(value)), reason: 'kv $key: $kv');

        final colon = sanitizeCrashLogText('$key: $value');
        expect(colon, isNot(contains(value)), reason: 'colon $key: $colon');
      }
    });

    test('非機密キー token_type / expires_in / token_endpoint は誤爆しない', () {
      const input =
          '{"token_type": "Bearer", "expires_in": 3600, '
          '"token_endpoint": "https://example.com/token", '
          '"access_token": "realToken12345"}';
      final out = sanitizeCrashLogText(input);
      expect(out, contains('"token_type": "Bearer"'));
      expect(out, contains('"expires_in": 3600'));
      expect(out, contains('"token_endpoint": "https://example.com/token"'));
      expect(out, isNot(contains('realToken12345')));
    });

    test('Matrix リカバリーキーと PEM 秘密鍵をマスクする', () {
      final key = _recoveryKey();
      final pem =
          '-----BEGIN PRIVATE KEY-----\nABCdef123\n-----END PRIVATE KEY-----';
      final out = sanitizeCrashLogText('key: $key\n$pem');
      expect(out, isNot(contains('EsTc')));
      expect(out, isNot(contains('ABCdef123')));
      expect(out, isNot(contains('BEGIN PRIVATE KEY')));
      expect(out, contains('[REDACTED]'));
    });

    test('ホームサーバー・Matrix ユーザー ID・ルーム ID は残す', () {
      const input =
          'hs=matrix.example.org user=@alice:matrix.example.org room=!room123:matrix.example.org';
      expect(sanitizeCrashLogText(input), input);
    });

    test('リングバッファ・書き出しファイル・エクスポートに生トークンが残らない', () async {
      const token = 'RawAccessToken_1234567890';
      CrashLogSanitizer.instance.registerSecretProvider(() => [token]);
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);

      setupLogging();
      log('test').warning('log token=$token');
      expect(recentLogLines(), isNotEmpty);
      expect(recentLogLines().join('\n'), isNot(contains(token)));
      expect(recentLogLines().join('\n'), contains('[REDACTED]'));

      logger.handleZoneError(
        StateError('zone failed with $token'),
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
      expect(written, isNot(contains(token)));
      expect(written, contains('[REDACTED]'));
      expect(written, contains('Source: zone'));
      expect(written, contains('Recent Logs'));

      final picker = _RecordingFilePicker();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
        filePicker: picker,
      );
      final entries = await store.listLogs();
      expect(entries, hasLength(1));
      // ファイルに生トークンが混入していた場合でも読み込み・書き出しでマスクする。
      files.single.writeAsStringSync('leak $token here', flush: true);
      final exported = await store.exportLog(entries.single, dialogTitle: '保存');
      expect(exported, isTrue);
      expect(picker.mimeType, 'text/plain');
      expect(picker.fileName, entries.single.fileName);
      final exportedText = utf8.decode(picker.bytes!);
      expect(exportedText, isNot(contains(token)));
      expect(exportedText, contains('[REDACTED]'));
    });
    test('追加の機密キー・X-* ヘッダ・非 Bearer 認証・URL フラグメント・JSON 変種をマスクする', () {
      const keys =
          'api_key apiKey api_token apiToken secret_key secretKey '
          'access_key accessKey signing_key signingKey passcode';
      for (final key in keys.split(' ')) {
        final value = 'ExtraSecret_$key';
        expect(
          sanitizeCrashLogText('{"$key": "$value"}'),
          isNot(contains(value)),
          reason: key,
        );
      }
      final input = [
        'X-Auth-Token: hdrAuth123',
        'X-Access-Token: hdrAccess123',
        'X-Session-Token: hdrSession123',
        'X-Matrix-Access-Token: hdrMatrix123',
        'X-Csrf-Token: hdrCsrf123',
        'X-Api-Key: hdrApi123',
        'Authorization: Token schemeSecret123',
        'Authorization: Bearer spacedBearerSecret extra',
        'Proxy-Authorization: Digest username="u", response="digestSecret123"',
        '{"X-Api-Key": "jsonXApiKeySecret"}',
        '{"X-Auth-Token": "jsonXAuthTokenSecret"}',
        'https://example.com/cb#access_token=fragSecret123&token_type=Bearer',
        'https://example.com/?api_key=urlApiSecret123&token_type=Bearer',
        'https://tokenOnly123@example.com/path',
        '"password"="eqSecret123"',
        "'token'='eqSingleSecret123'",
        '"password": "esc\\"DoubleSecret123"',
        "'token': 'esc\\'SingleSecret123'",
        '"password": ["arrSecret1", "arrSecret2"]',
        '{"token": {"nested": "objSecret123"}}',
      ].join('\n');
      final out = sanitizeCrashLogText(input);
      const secretNames =
          'hdrAuth123 hdrAccess123 hdrSession123 hdrMatrix123 hdrCsrf123 '
          'hdrApi123 schemeSecret123 spacedBearerSecret digestSecret123 '
          'jsonXApiKeySecret jsonXAuthTokenSecret fragSecret123 '
          'urlApiSecret123 tokenOnly123 eqSecret123 eqSingleSecret123 '
          'DoubleSecret123 SingleSecret123 arrSecret1 arrSecret2 objSecret123';
      for (final secret in secretNames.split(' ')) {
        expect(out, isNot(contains(secret)), reason: secret);
      }
      expect(out, contains('Authorization: [REDACTED]'));
      expect(out, contains('Authorization: Bearer [REDACTED]'));
      expect(out, contains('#access_token=[REDACTED]'));
      expect(out, contains('?api_key=[REDACTED]'));
      expect(out, contains('token_type=Bearer'));
      expect(out, contains('https://[REDACTED]@example.com/path'));
      expect(out, contains('"password"="[REDACTED]"'));
      expect(sanitizeCrashLogText(out), out);
    });
    test('途中で切れた PEM・空白なしリカバリーキー・syg_ トークンをマスクする', () {
      final truncated = sanitizeCrashLogText(
        '-----BEGIN PRIVATE KEY-----\nABCdef123',
      );
      expect(truncated, '[REDACTED]');
      final recovery = _recoveryKey().replaceAll(' ', '');
      final input =
          'prefix $recovery suffix\nsyg_abc%def123\nBearer tok:en%2Fabc';
      final out = sanitizeCrashLogText(input);
      expect(out, isNot(contains(recovery)));
      expect(out, isNot(contains('syg_abc')));
      expect(out, isNot(contains('tok:en%2Fabc')));
      expect(sanitizeCrashLogText(out), out);
    });
    test('動的シークレットは encodeComponent と小文字 %xx も置換し、8 文字境界と null/例外を扱う', () {
      final sanitizer = CrashLogSanitizer.instance;
      const secret = 'Ab Cd+Ef';
      sanitizer.registerSecretProvider(() => [null, secret]);
      sanitizer.registerSecretProvider(() => throw StateError('boom'));
      final encodedComponent = Uri.encodeComponent(secret);
      const lower = 'Ab%20Cd%2bEf';
      final result = sanitizer.sanitize(
        'raw=$secret comp=$encodedComponent lower=$lower',
      );
      expect(result, isNot(contains(secret)));
      expect(result, isNot(contains(encodedComponent)));
      expect(result, isNot(contains(lower)));
      expect(result, contains('[REDACTED]'));
      sanitizer.clearSecretProviders();
      sanitizer.registerSecretProvider(() => ['1234567', '12345678']);
      expect(
        sanitizer.sanitize('short=1234567 long=12345678'),
        'short=1234567 long=[REDACTED]',
      );
    });
  });
  group('RecentLogBuffer', () {
    test('上限 200 件で古い行から捨て、1 行の長さをクランプする', () {
      final buffer = RecentLogBuffer();
      expect(buffer.enabled, isFalse);
      buffer.add('ignored');
      expect(buffer.snapshot(), isEmpty);
      buffer.setEnabled(true);
      for (var i = 0; i < 205; i++) {
        buffer.add('line $i');
      }
      final lines = buffer.snapshot();
      expect(lines, hasLength(200));
      expect(lines.first, 'line 5');
      expect(lines.last, 'line 204');
      buffer.add('x' * 5000);
      expect(buffer.snapshot().last.length, lessThan(5000));
      buffer.setEnabled(false);
      expect(buffer.snapshot(), isEmpty);
      expect(buffer.enabled, isFalse);
    });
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
  });

  group('CrashLogger', () {
    test('有効化でマーカーを作成し、無効化で削除する', () async {
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);
      final crashDir = Directory('${support.path}/crash_logs');
      expect(crashDir.existsSync(), isTrue);
      expect(File('${crashDir.path}/.enabled').existsSync(), isTrue);

      await logger.setEnabled(false);
      expect(File('${crashDir.path}/.enabled').existsSync(), isFalse);
      expect(crashDir.existsSync(), isTrue);
    });

    test('毎回別ファイルを排他作成し、同一ミリ秒は連番になる', () async {
      final support = await _tempDir();
      final fixed = DateTime.utc(2026, 1, 2, 3, 4, 5, 678);
      final logger = CrashLogger(
        supportDirectoryProvider: () async => support,
        clock: () => fixed,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);

      logger.handleZoneError(StateError('first'), StackTrace.current);
      logger.handleZoneError(StateError('second'), StackTrace.current);
      final crashDir = Directory('${support.path}/crash_logs');
      final names =
          crashDir
              .listSync()
              .whereType<File>()
              .map((f) => f.uri.pathSegments.last)
              .where((n) => n.endsWith('.log'))
              .toList()
            ..sort();
      expect(names, [
        'crash_20260102_030405_678_zone.log',
        'crash_20260102_030405_678_zone_1.log',
      ]);
      expect(
        File('${crashDir.path}/${names[0]}').readAsStringSync(),
        contains('first'),
      );
      expect(
        File('${crashDir.path}/${names[1]}').readAsStringSync(),
        contains('second'),
      );
    });

    test('1 秒以内の同一シグネチャだけバースト抑止し、別エラーや 1 秒後は書き出す', () async {
      final support = await _tempDir();
      var now = DateTime.utc(2026, 2, 3, 4, 5, 6, 789);
      final logger = CrashLogger(
        supportDirectoryProvider: () async => support,
        clock: () => now,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);
      final crashDir = Directory('${support.path}/crash_logs');
      int countLogs() => crashDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .length;

      final stack = StackTrace.current;
      logger.handleZoneError(StateError('same'), stack);
      now = now.add(const Duration(milliseconds: 500));
      logger.handleZoneError(StateError('same'), stack);
      expect(countLogs(), 1);

      logger.handleZoneError(StateError('different'), stack);
      expect(countLogs(), 2);

      now = now.add(const Duration(seconds: 2));
      logger.handleZoneError(StateError('same'), stack);
      expect(countLogs(), 3);
    });

    test('最新 20 件へローテーションし、.enabled・対象外・シンボリックリンクは残す', () async {
      final support = await _tempDir();
      var now = DateTime.utc(2026, 3, 4, 5, 6, 7, 0);
      final logger = CrashLogger(
        supportDirectoryProvider: () async => support,
        clock: () => now,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);
      final crashDir = Directory('${support.path}/crash_logs');
      final keepFile = File('${crashDir.path}/keep.txt')
        ..writeAsStringSync('keep');
      final marker = File('${crashDir.path}/.enabled');
      File? linkTarget;
      Link? link;
      if (!Platform.isWindows) {
        linkTarget = File('${support.path}/outside.log')
          ..writeAsStringSync('x');
        link = Link('${crashDir.path}/crash_00000000_000000_000_zone.log');
        link.createSync(linkTarget.path);
      }

      for (var i = 0; i < 25; i++) {
        now = now.add(const Duration(seconds: 2));
        logger.handleZoneError(StateError('error $i'), StackTrace.current);
      }
      final logs =
          crashDir
              .listSync(followLinks: false)
              .whereType<File>()
              .where((f) => f.path.endsWith('.log'))
              .map((f) => f.uri.pathSegments.last)
              .toList()
            ..sort();
      expect(logs, hasLength(maxCrashLogFiles));
      // 最新のエラーが残っている。
      final allContent = logs
          .map((n) => File('${crashDir.path}/$n').readAsStringSync())
          .join('\n');
      expect(allContent, contains('error 24'));
      expect(allContent, isNot(contains('error 0')));
      expect(marker.existsSync(), isTrue);
      expect(keepFile.existsSync(), isTrue);
      if (link != null) {
        expect(link.existsSync(), isTrue);
        expect(linkTarget!.existsSync(), isTrue);
      }
    });

    test('再入防止ガードにより書き込み中の再帰呼び出しで無限ループしない', () async {
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);
      CrashLogSanitizer.instance.registerSecretProvider(() {
        logger.handleZoneError(StateError('reentrant'), StackTrace.current);
        return ['ReentrantSecret123'];
      });
      logger.handleZoneError(
        StateError('outer ReentrantSecret123'),
        StackTrace.current,
      );
      final crashDir = Directory('${support.path}/crash_logs');
      final logs = crashDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .toList();
      expect(logs, hasLength(1));
      expect(
        logs.single.readAsStringSync(),
        isNot(contains('ReentrantSecret123')),
      );
    });

    test('FlutterError と PlatformDispatcher を捕捉し、元のハンドラへ委譲する', () async {
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);

      final originalFlutter = FlutterError.onError;
      final originalPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        logger.uninstallHandlersForTest();
        FlutterError.onError = originalFlutter;
        PlatformDispatcher.instance.onError = originalPlatform;
      });

      var flutterDelegated = 0;
      FlutterError.onError = (details) => flutterDelegated++;
      var platformDelegated = 0;
      PlatformDispatcher.instance.onError = (error, stack) {
        platformDelegated++;
        return true;
      };

      logger.installHandlers(buildInfo: const BuildInfo());
      FlutterError.onError!(
        FlutterErrorDetails(
          exception: StateError('flutter boom'),
          library: 'test library',
          context: ErrorDescription('test context'),
          stack: StackTrace.current,
        ),
      );
      expect(flutterDelegated, 1);
      final handled = PlatformDispatcher.instance.onError!(
        StateError('platform boom'),
        StackTrace.current,
      );
      expect(handled, isTrue);
      expect(platformDelegated, 1);

      final crashDir = Directory('${support.path}/crash_logs');
      final contents = crashDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .map((f) => f.readAsStringSync())
          .join('\n');
      expect(contents, contains('Source: flutter'));
      expect(contents, contains('test library'));
      expect(contents, contains('test context'));
      expect(contents, contains('Source: platform'));
    });

    test('無効時は元のハンドラへ委譲するだけでファイルを作らない', () async {
      final support = await _tempDir();
      final logger = CrashLogger(supportDirectoryProvider: () async => support);
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: false);
      final originalFlutter = FlutterError.onError;
      addTearDown(() {
        logger.uninstallHandlersForTest();
        FlutterError.onError = originalFlutter;
      });
      var delegated = 0;
      FlutterError.onError = (details) => delegated++;
      logger.installHandlers(buildInfo: const BuildInfo());
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));
      expect(delegated, 1);
      expect(Directory('${support.path}/crash_logs').existsSync(), isFalse);
    });

    test('runWithCrashLogging は Zone のエラーを捕捉する', () async {
      final support = await _tempDir();
      await CrashLogger.instance.initializeForTest(
        supportDirectory: support,
        enabled: true,
      );
      addTearDown(CrashLogger.instance.resetForTest);
      await runWithCrashLogging(() async {
        throw StateError('zone boom');
      });
      final crashDir = Directory('${support.path}/crash_logs');
      final logs = crashDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.log'))
          .toList();
      expect(logs, hasLength(1));
      expect(logs.single.readAsStringSync(), contains('zone boom'));
      expect(logs.single.readAsStringSync(), contains('Source: zone'));
    });

    test('ローテーションは連番を数値で並べ、非対象の crash_notes.log を残す', () async {
      final support = await _tempDir();
      final fixed = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final logger = CrashLogger(
        supportDirectoryProvider: () async => support,
        clock: () => fixed,
      );
      addTearDown(logger.resetForTest);
      await logger.initialize(buildInfo: const BuildInfo(), enabled: true);
      final crashDir = Directory('${support.path}/crash_logs');
      const base = 'crash_20260101_000000_000_zone';
      for (var i = 0; i < 25; i++) {
        final suffix = i == 0 ? '' : '_$i';
        File('${crashDir.path}/$base$suffix.log').writeAsStringSync('old $i');
      }
      final notes = File('${crashDir.path}/crash_notes.log')
        ..writeAsStringSync('notes');
      logger.handleZoneError(StateError('latest'), StackTrace.current);
      expect(File('${crashDir.path}/${base}_2.log').existsSync(), isFalse);
      expect(File('${crashDir.path}/${base}_10.log').existsSync(), isTrue);
      expect(File('${crashDir.path}/${base}_25.log').existsSync(), isTrue);
      expect(notes.existsSync(), isTrue);
      final names = crashDir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toList();
      expect(names.where((n) => n.startsWith(base)).length, maxCrashLogFiles);
    });

    test('setEnabled の連続呼び出しは最新の状態へ収束する', () async {
      final support = await _tempDir();
      final gate = Completer<Directory>();
      final logger = CrashLogger(supportDirectoryProvider: () => gate.future);
      addTearDown(logger.resetForTest);
      final first = logger.setEnabled(true);
      await Future<void>.value();
      final second = logger.setEnabled(false);
      gate.complete(support);
      await Future.wait([first, second]);
      final crashDir = Directory('${support.path}/crash_logs');
      expect(logger.enabled, isFalse);
      expect(File('${crashDir.path}/.enabled').existsSync(), isFalse);
      expect((channelCalls.last.arguments as Map)['enabled'], isFalse);
    });
  });

  group('CrashLogStore', () {
    Future<Directory> prepareStoreDir() async {
      final support = await _tempDir();
      final crashDir = Directory('${support.path}/crash_logs');
      await crashDir.create(recursive: true);
      return support;
    }

    test('listLogs は crash_*.log のみを新しい順に返し、シンボリックリンクを除外する', () async {
      final support = await prepareStoreDir();
      final crashDir = Directory('${support.path}/crash_logs');
      File('${crashDir.path}/crash_20260101_010203_004_flutter.log')
          .writeAsStringSync('old');
      File('${crashDir.path}/crash_20260102_010203_004_zone.log')
          .writeAsStringSync('new');
      File('${crashDir.path}/.enabled').writeAsStringSync('1');
      File('${crashDir.path}/other.log').writeAsStringSync('other');
      if (!Platform.isWindows) {
        final target = File('${support.path}/target.log')
          ..writeAsStringSync('link target');
        Link('${crashDir.path}/crash_20260103_010203_004_platform.log')
            .createSync(target.path);
      }

      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final logs = await store.listLogs();
      expect(logs.map((e) => e.fileName).toList(), [
        'crash_20260102_010203_004_zone.log',
        'crash_20260101_010203_004_flutter.log',
      ]);
      expect(logs.first.source, 'zone');
      expect(logs.first.timestamp, DateTime.utc(2026, 1, 2, 1, 2, 3, 4));
      expect(logs.first.sizeBytes, 3);
    });

    test('readLog は 2 MiB 上限を守り、本文をサニタイズする', () async {
      final support = await prepareStoreDir();
      final crashDir = Directory('${support.path}/crash_logs');
      final small = File('${crashDir.path}/crash_20260101_000000_000_zone.log')
        ..writeAsStringSync(
          'Authorization: Bearer SuperSecretToken123456 password=hunter2',
        );
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final entries = await store.listLogs();
      final text = await store.readLog(entries.single);
      expect(text, isNot(contains('SuperSecretToken123456')));
      expect(text, isNot(contains('hunter2')));
      expect(text, contains('[REDACTED]'));

      small.writeAsBytesSync(
        List<int>.filled(maxCrashLogReadBytes + 1, 0x61),
        flush: true,
      );
      await expectLater(
        store.readLog(entries.single),
        throwsA(isA<FileSystemException>()),
      );
      small.writeAsBytesSync(
        List<int>.filled(maxCrashLogReadBytes, 0x61),
        flush: true,
      );
      expect(
        (await store.readLog(entries.single)).length,
        maxCrashLogReadBytes,
      );
      small.writeAsBytesSync([0x41, 0xff, 0xfe, 0x42], flush: true);
      final malformed = await store.readLog(entries.single);
      expect(malformed, startsWith('A'));
      expect(malformed, endsWith('B'));
      expect(malformed, contains('\uFFFD'));
    });

    test(
      'deleteLog / deleteAllLogs は crash_*.log のみ削除し .enabled を残す',
      () async {
        final support = await prepareStoreDir();
        final crashDir = Directory('${support.path}/crash_logs');
        final log1 = File('${crashDir.path}/crash_20260101_000000_000_zone.log')
          ..writeAsStringSync('a');
        final log2 = File('${crashDir.path}/crash_20260102_000000_000_zone.log')
          ..writeAsStringSync('b');
        final marker = File('${crashDir.path}/.enabled')
          ..writeAsStringSync('1');
        final keep = File('${crashDir.path}/keep.txt')..writeAsStringSync('k');
        final store = CrashLogStore(
          supportDirectoryProvider: () async => support,
        );
        final entries = await store.listLogs();
        await store.deleteLog(entries.firstWhere((e) => e.path == log1.path));
        expect(log1.existsSync(), isFalse);
        expect(log2.existsSync(), isTrue);

        await store.deleteAllLogs();
        expect(log2.existsSync(), isFalse);
        expect(marker.existsSync(), isTrue);
        expect(keep.existsSync(), isTrue);
      },
    );

    test('exportLog と openDirectory は注入した抽象へ委譲する', () async {
      final support = await prepareStoreDir();
      final crashDir = Directory('${support.path}/crash_logs');
      File('${crashDir.path}/crash_20260101_000000_000_flutter.log')
          .writeAsStringSync('token=Abcdefgh123456');
      final picker = _RecordingFilePicker();
      final opener = _RecordingDirectoryOpener();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
        filePicker: picker,
        directoryOpener: opener,
      );
      final entry = (await store.listLogs()).single;
      expect(await store.exportLog(entry, dialogTitle: '書き出す'), isTrue);
      expect(picker.dialogTitle, '書き出す');
      expect(picker.fileName, entry.fileName);
      expect(picker.mimeType, 'text/plain');
      expect(utf8.decode(picker.bytes!), isNot(contains('Abcdefgh123456')));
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

    test('listLogs / deleteAllLogs は厳密なファイル名のみ対象にし、連番を数値で並べる', () async {
      final support = await prepareStoreDir();
      final crashDir = Directory('${support.path}/crash_logs');
      const stamp = '20260101_000000_000';
      final seq2 = File('${crashDir.path}/crash_${stamp}_zone_2.log')
        ..writeAsStringSync('2');
      final seq10 = File('${crashDir.path}/crash_${stamp}_zone_10.log')
        ..writeAsStringSync('10');
      final notes = File('${crashDir.path}/crash_notes.log')
        ..writeAsStringSync('notes');
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final logs = await store.listLogs();
      expect(logs.map((e) => e.fileName).toList(), [
        'crash_${stamp}_zone_10.log',
        'crash_${stamp}_zone_2.log',
      ]);
      await store.deleteAllLogs();
      expect(seq2.existsSync(), isFalse);
      expect(seq10.existsSync(), isFalse);
      expect(notes.existsSync(), isTrue);
    });
  });
}
