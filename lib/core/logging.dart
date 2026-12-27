// ログ出力。matrix SDK のログ（Logs）と package:logging を同じ出力先にまとめる。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart' as lg;
import 'package:matrix/matrix.dart';

import 'crash_log_sanitizer.dart';

final Map<String, lg.Logger> _loggers = {};

/// 機能ごとのロガー。`log('voice').info('...')` のように使う。
lg.Logger log(String name) => _loggers.putIfAbsent(name, () => lg.Logger(name));

StreamSubscription<lg.LogRecord>? _rootSubscription;

/// クラッシュレポートに添える直近のログを保持するリングバッファ。
class RecentLogBuffer {
  RecentLogBuffer({this.maxLines = 200, this.maxLineLength = 2000});

  /// 保持する最大行数。
  final int maxLines;

  /// 1 行あたりの最大文字数。超過分は切り詰める。
  final int maxLineLength;

  final List<String> _lines = [];
  bool _enabled = false;

  bool get enabled => _enabled;

  void setEnabled(bool enabled) {
    _enabled = enabled;
    if (!enabled) _lines.clear();
  }

  void add(String line) {
    if (!_enabled) return;
    final clamped = line.length <= maxLineLength
        ? line
        : '${line.substring(0, maxLineLength)}…';
    _lines.add(clamped);
    while (_lines.length > maxLines) {
      _lines.removeAt(0);
    }
  }

  List<String> snapshot() => List<String>.unmodifiable(_lines);

  void clear() => _lines.clear();
}

final RecentLogBuffer _recentLogBuffer = RecentLogBuffer();

/// 直近ログのバッファリングを有効／無効にする。無効にすると保持中の行も消す。
void setRecentLogBufferingEnabled(bool enabled) {
  _recentLogBuffer.setEnabled(enabled);
}

/// 保持中の直近ログ（古い順）のコピー。
List<String> recentLogLines() => _recentLogBuffer.snapshot();

/// テスト用にログリスナーとバッファを初期化する。
@visibleForTesting
void resetLoggingForTest() {
  final sub = _rootSubscription;
  _rootSubscription = null;
  if (sub != null) unawaited(sub.cancel());
  _recentLogBuffer.setEnabled(false);
  _recentLogBuffer.clear();
}

void setupLogging() {
  lg.hierarchicalLoggingEnabled = true;
  lg.Logger.root.level = kDebugMode ? lg.Level.ALL : lg.Level.INFO;
  final previous = _rootSubscription;
  if (previous != null) unawaited(previous.cancel());
  _rootSubscription = lg.Logger.root.onRecord.listen((r) {
    final err = r.error == null ? '' : ' ${r.error}';
    debugPrint('[${r.level.name}] ${r.loggerName}: ${r.message}$err');
    if (r.stackTrace != null && r.level >= lg.Level.SEVERE) {
      debugPrint(r.stackTrace.toString());
    }
    if (_recentLogBuffer.enabled) {
      final timestamp = DateTime.now().toUtc().toIso8601String();
      final stack = r.stackTrace == null ? '' : '\n${r.stackTrace.toString()}';
      final raw =
          '$timestamp [${r.level.name}] ${r.loggerName}: ${r.message}$err$stack';
      _recentLogBuffer.add(CrashLogSanitizer.instance.sanitize(raw));
    }
  });
  Logs().level = kDebugMode ? Level.info : Level.warning;
}
