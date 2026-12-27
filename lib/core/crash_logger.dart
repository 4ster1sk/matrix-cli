// クラッシュ捕捉・クラッシュレポートの保存・ネイティブ層への設定同期。

import 'dart:async';
import 'dart:io';
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../features/update/build_info.dart';
import 'app_config.dart';
import 'crash_log_sanitizer.dart';
import 'logging.dart';

/// クラッシュログの保持件数上限。
const int maxCrashLogFiles = 20;

/// Dart とネイティブ層で設定を同期する MethodChannel 名。
const String crashLoggerChannelName = 'com.tomadoi.app.sardry/crash_logger';

const String _crashLogsDirName = 'crash_logs';
const String _enabledMarkerName = '.enabled';
const Duration _burstSuppressWindow = Duration(seconds: 1);

/// クラッシュログの発生源。
abstract final class CrashLogSource {
  static const flutter = 'flutter';
  static const platform = 'platform';
  static const zone = 'zone';
  static const android = 'android';
  static const linux = 'linux';
  static const windows = 'windows';
}

String _twoDigits(int v) => v.toString().padLeft(2, '0');
String _threeDigits(int v) => v.toString().padLeft(3, '0');

/// UTC の `YYYYMMDD` / `HHMMSS` / `mmm` を返す。
({String date, String time, String millis}) _utcFileStamp(DateTime now) {
  final utc = now.toUtc();
  return (
    date:
        '${utc.year.toString().padLeft(4, '0')}${_twoDigits(utc.month)}'
        '${_twoDigits(utc.day)}',
    time:
        '${_twoDigits(utc.hour)}${_twoDigits(utc.minute)}'
        '${_twoDigits(utc.second)}',
    millis: _threeDigits(utc.millisecond),
  );
}

/// テスト用に差し替え可能なクラッシュロガー。
class CrashLogger {
  CrashLogger({
    Future<Directory> Function()? supportDirectoryProvider,
    MethodChannel? channel,
    DateTime Function()? clock,
  }) : _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _channel = channel ?? const MethodChannel(crashLoggerChannelName),
       _clock = clock ?? DateTime.now;

  /// アプリ全体で使うクラッシュロガー。
  static final CrashLogger instance = CrashLogger();

  final Future<Directory> Function() _supportDirectoryProvider;
  final MethodChannel _channel;
  final DateTime Function() _clock;

  bool _enabled = false;
  bool _writing = false;
  int _enableGeneration = 0;
  Future<void> _enableQueue = Future<void>.value();
  Directory? _crashDirectory;
  String? _appInfo;
  BuildInfo _buildInfo = currentBuild;
  String? _lastSignature;
  DateTime? _lastWriteAt;

  bool _handlersInstalled = false;
  FlutterExceptionHandler? _originalFlutterOnError;
  ErrorCallback? _originalPlatformOnError;

  bool get enabled => _enabled;

  String _formatAppInfo(BuildInfo info) {
    final version = info.versionName ?? 'dev';
    final build = info.buildNumber == null ? '-' : '${info.buildNumber}';
    final sha = info.shortSha ?? '-';
    final repo = info.repository ?? '-';
    return '${AppConfig.appName} $version (channel=${info.channel.name}, '
        'build=$build, sha=$sha, repo=$repo)';
  }

  /// クラッシュハンドラをインストールする。元のハンドラへは常に委譲する。
  void installHandlers({required BuildInfo buildInfo}) {
    _buildInfo = buildInfo;
    if (_handlersInstalled) return;
    _handlersInstalled = true;

    _originalFlutterOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      handleFlutterError(details);
      _originalFlutterOnError?.call(details);
    };

    _originalPlatformOnError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      handlePlatformError(error, stack);
      return _originalPlatformOnError?.call(error, stack) ?? false;
    };
  }

  /// 保存先を確定し、有効／無効を反映する。
  Future<void> initialize({
    required BuildInfo buildInfo,
    required bool enabled,
  }) async {
    _buildInfo = buildInfo;
    _appInfo = _formatAppInfo(buildInfo);
    try {
      final support = await _supportDirectoryProvider();
      _crashDirectory = Directory(p.join(support.path, _crashLogsDirName));
    } catch (e, s) {
      log('crash').warning('クラッシュログの保存先を取得できませんでした', e, s);
    }
    await setEnabled(enabled);
  }

  Future<Directory?> _resolveCrashDirectory() async {
    final cached = _crashDirectory;
    if (cached != null) return cached;
    try {
      final support = await _supportDirectoryProvider();
      final dir = Directory(p.join(support.path, _crashLogsDirName));
      _crashDirectory = dir;
      return dir;
    } catch (e, s) {
      log('crash').warning('クラッシュログの保存先を取得できませんでした', e, s);
      return null;
    }
  }

  /// 有効／無効を切り替え、バッファ・マーカー・ネイティブ層へ即時反映する。
  Future<void> setEnabled(bool enabled) {
    final generation = ++_enableGeneration;
    _enabled = enabled;
    setRecentLogBufferingEnabled(enabled);
    final result = _enableQueue.then((_) => _applyEnabled(enabled, generation));
    _enableQueue = result.catchError((Object _) {});
    return result;
  }

  Future<void> _applyEnabled(bool enabled, int generation) async {
    if (generation != _enableGeneration) return;
    final dir = await _resolveCrashDirectory();
    if (generation != _enableGeneration) return;
    if (dir != null) {
      try {
        final marker = File(p.join(dir.path, _enabledMarkerName));
        if (enabled) {
          dir.createSync(recursive: true);
          if (!marker.existsSync()) {
            marker.writeAsStringSync('1', flush: true);
          }
        } else if (marker.existsSync()) {
          marker.deleteSync();
        }
      } catch (e, s) {
        log('crash').warning('クラッシュログの有効状態を保存できませんでした', e, s);
      }
    }
    if (generation != _enableGeneration) return;
    await _configureNative(enabled, dir);
  }

  Future<void> _configureNative(bool enabled, Directory? dir) async {
    try {
      await _channel.invokeMethod<void>('configure', {
        'enabled': enabled,
        'directory': dir?.path,
        'appInfo': _appInfo ?? _formatAppInfo(_buildInfo),
      });
    } on MissingPluginException catch (e) {
      log('crash').warning('クラッシュログのネイティブ連携が利用できません', e);
    } catch (e, s) {
      log('crash').warning('クラッシュログのネイティブ設定を同期できませんでした', e, s);
    }
  }

  String _buildMode() {
    if (kDebugMode) return 'debug';
    if (kProfileMode) return 'profile';
    if (kReleaseMode) return 'release';
    return 'unknown';
  }

  String _errorStringFor({
    required Object error,
    FlutterErrorDetails? details,
  }) {
    if (details != null) {
      try {
        return details.exceptionAsString();
      } catch (_) {
        return details.exception.toString();
      }
    }
    return error.toString();
  }

  String _firstStackLine(StackTrace? stack) {
    if (stack == null) return '';
    final text = stack.toString();
    final index = text.indexOf('\n');
    return (index == -1 ? text : text.substring(0, index)).trim();
  }

  String _buildReport({
    required String source,
    required Object error,
    required StackTrace? stackTrace,
    required FlutterErrorDetails? details,
  }) {
    final now = _clock();
    final b = StringBuffer();
    b.writeln('Sardry Crash Report');
    b.writeln('Time (UTC): ${now.toUtc().toIso8601String()}');
    b.writeln('Time (Local): ${now.toIso8601String()}');
    b.writeln('Source: $source');
    b.writeln('App: ${AppConfig.appName}');
    b.writeln('BuildInfo: ${_formatAppInfo(_buildInfo)}');
    b.writeln(
      'OS: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    );
    b.writeln('BuildMode: ${_buildMode()}');
    b.writeln('PID: $pid');
    b.writeln('Error:');
    if (details != null) {
      if (details.library != null) {
        b.writeln('  Library: ${details.library}');
      }
      if (details.context != null) {
        b.writeln('  Context: ${details.context}');
      }
      b.writeln('  ${_errorStringFor(error: error, details: details)}');
      final collector = details.informationCollector;
      if (collector != null) {
        try {
          for (final node in collector()) {
            b.writeln('  Info: $node');
          }
        } catch (_) {
          // 診断情報の収集に失敗してもレポートは書き出す。
        }
      }
    } else {
      b.writeln('  $error');
    }
    b.writeln('Stack Trace:');
    final stack = details?.stack ?? stackTrace;
    b.writeln(stack?.toString() ?? '(no stack trace)');
    final lines = recentLogLines();
    final tail = lines.length > 200 ? lines.sublist(lines.length - 200) : lines;
    b.writeln('Recent Logs (${tail.length}):');
    for (final line in tail) {
      b.writeln(line);
    }
    return CrashLogSanitizer.instance.sanitize(b.toString());
  }

  /// 1 秒以内の完全同一シグネチャの連続発火だけを抑止する。
  bool _shouldSuppress({
    required String source,
    required String errorString,
    required StackTrace? stack,
    required DateTime now,
  }) {
    final signature =
        '$source\u0000$errorString\u0000${_firstStackLine(stack)}';
    final lastAt = _lastWriteAt;
    if (signature == _lastSignature &&
        lastAt != null &&
        now.difference(lastAt).abs() <= _burstSuppressWindow) {
      return true;
    }
    return false;
  }

  void _writeCrashSync({
    required String source,
    required Object error,
    required StackTrace? stackTrace,
    FlutterErrorDetails? details,
  }) {
    if (!_enabled) return;
    if (_writing) return;
    _writing = true;
    try {
      final dir = _crashDirectory;
      if (dir == null) return;
      final now = _clock();
      final errorString = _errorStringFor(error: error, details: details);
      if (_shouldSuppress(
        source: source,
        errorString: errorString,
        stack: details?.stack ?? stackTrace,
        now: now,
      )) {
        return;
      }

      final report = _buildReport(
        source: source,
        error: error,
        stackTrace: stackTrace,
        details: details,
      );
      dir.createSync(recursive: true);
      try {
        final marker = File(p.join(dir.path, _enabledMarkerName));
        if (!marker.existsSync()) marker.writeAsStringSync('1', flush: true);
      } catch (e, s) {
        try {
          log('crash').warning('クラッシュログの有効状態を保存できませんでした', e, s);
        } catch (_) {
          // ログ出力側の失敗で書き出しを止めない。
        }
      }
      final stamp = _utcFileStamp(now);
      final baseName =
          'crash_${stamp.date}_${stamp.time}_${stamp.millis}_$source';
      File? created;
      for (var seq = 0; seq < 1000; seq++) {
        final suffix = seq == 0 ? '' : '_$seq';
        final candidate = File(p.join(dir.path, '$baseName$suffix.log'));
        try {
          candidate.createSync(exclusive: true);
          created = candidate;
          break;
        } on FileSystemException {
          if (candidate.existsSync()) continue;
          rethrow;
        }
      }
      if (created == null) return;
      try {
        created.writeAsStringSync(report, flush: true);
      } catch (_) {
        try {
          created.deleteSync();
        } catch (_) {
          // 破損ファイルの削除に失敗しても元の例外を優先する。
        }
        rethrow;
      }
      _lastSignature =
          '$source\u0000$errorString\u0000'
          '${_firstStackLine(details?.stack ?? stackTrace)}';
      _lastWriteAt = now;
      _rotate(dir);
    } catch (e, s) {
      try {
        log('crash').warning('クラッシュログを書き出せませんでした', e, s);
      } catch (_) {
        // ログ出力側の失敗で無限再帰しない。
      }
    } finally {
      _writing = false;
    }
  }

  static final _fileNamePattern = RegExp(
    r'^crash_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})_(\d{3})_([a-z]+)(?:_(\d+))?\.log$',
  );

  void _rotate(Directory dir) {
    try {
      final files = <({File file, DateTime timestamp, int seq, String name})>[];
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final match = _fileNamePattern.firstMatch(name);
        if (match == null) continue;
        final timestamp = DateTime.utc(
          int.parse(match[1]!),
          int.parse(match[2]!),
          int.parse(match[3]!),
          int.parse(match[4]!),
          int.parse(match[5]!),
          int.parse(match[6]!),
          int.parse(match[7]!),
        );
        final seq = int.tryParse(match[9] ?? '') ?? 0;
        files.add((file: entity, timestamp: timestamp, seq: seq, name: name));
      }
      files.sort((a, b) {
        final byTime = a.timestamp.compareTo(b.timestamp);
        if (byTime != 0) return byTime;
        final bySeq = a.seq.compareTo(b.seq);
        return bySeq != 0 ? bySeq : a.name.compareTo(b.name);
      });
      while (files.length > maxCrashLogFiles) {
        final oldest = files.removeAt(0);
        try {
          oldest.file.deleteSync();
        } on FileSystemException {
          // 走査中に消えていた場合は無視する。
        }
      }
    } catch (e, s) {
      log('crash').warning('古いクラッシュログを削除できませんでした', e, s);
    }
  }

  /// [FlutterError.onError] から呼ばれる。
  void handleFlutterError(FlutterErrorDetails details) {
    _writeCrashSync(
      source: CrashLogSource.flutter,
      error: details.exception,
      stackTrace: details.stack,
      details: details,
    );
  }

  /// [PlatformDispatcher.onError] から呼ばれる。
  void handlePlatformError(Object error, StackTrace stackTrace) {
    _writeCrashSync(
      source: CrashLogSource.platform,
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// `runZonedGuarded` のエラーハンドラから呼ばれる。
  void handleZoneError(Object error, StackTrace stackTrace) {
    _writeCrashSync(
      source: CrashLogSource.zone,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @visibleForTesting
  Future<void> initializeForTest({
    required Directory supportDirectory,
    required bool enabled,
    BuildInfo buildInfo = const BuildInfo(),
  }) {
    _buildInfo = buildInfo;
    _appInfo = _formatAppInfo(buildInfo);
    _crashDirectory = Directory(
      p.join(supportDirectory.path, _crashLogsDirName),
    );
    return setEnabled(enabled);
  }

  @visibleForTesting
  void resetForTest() {
    _enabled = false;
    _writing = false;
    _enableGeneration++;
    _enableQueue = Future<void>.value();
    setRecentLogBufferingEnabled(false);
    _crashDirectory = null;
    _appInfo = null;
    _lastSignature = null;
    _lastWriteAt = null;
    uninstallHandlersForTest();
  }

  @visibleForTesting
  void uninstallHandlersForTest() {
    if (!_handlersInstalled) return;
    FlutterError.onError = _originalFlutterOnError;
    PlatformDispatcher.instance.onError = _originalPlatformOnError;
    _originalFlutterOnError = null;
    _originalPlatformOnError = null;
    _handlersInstalled = false;
  }
}

/// main() 全体を `runZonedGuarded` で包む。
Future<void> runWithCrashLogging(Future<void> Function() body) async {
  final completer = Completer<void>();
  runZonedGuarded<void>(
    () {
      Future<void>.sync(body).then(
        (_) {
          if (!completer.isCompleted) completer.complete();
        },
        onError: (Object error, StackTrace stack) {
          CrashLogger.instance.handleZoneError(error, stack);
          if (!completer.isCompleted) completer.complete();
        },
      );
    },
    (error, stack) {
      CrashLogger.instance.handleZoneError(error, stack);
    },
  );
  await completer.future;
}
