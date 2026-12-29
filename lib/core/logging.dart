// ログ出力。matrix SDK のログ（Logs）と package:logging を同じ出力先にまとめる。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart' as lg;
import 'package:matrix/matrix.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart';

export 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show RecentLogBuffer;

final Map<String, lg.Logger> _loggers = {};

/// 機能ごとのロガー。`log('voice').info('...')` のように使う。
lg.Logger log(String name) => _loggers.putIfAbsent(name, () => lg.Logger(name));

StreamSubscription<lg.LogRecord>? _rootSubscription;

/// 直近ログのバッファリングを有効／無効にする。無効にすると保持中の行も消す。
void setRecentLogBufferingEnabled(bool enabled) {
  RecentLogBuffer.instance.setEnabled(enabled);
}

/// 保持中の直近ログ（古い順）のコピー。
List<String> recentLogLines() => RecentLogBuffer.instance.lines;

/// テスト用にログリスナーとバッファを初期化する。
@visibleForTesting
void resetLoggingForTest() {
  final sub = _rootSubscription;
  _rootSubscription = null;
  if (sub != null) unawaited(sub.cancel());
  RecentLogBuffer.instance
    ..setEnabled(false)
    ..clear();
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
    if (RecentLogBuffer.instance.enabled) {
      final timestamp = DateTime.now().toUtc().toIso8601String();
      final stack = r.stackTrace == null ? '' : '\n${r.stackTrace.toString()}';
      final raw =
          '$timestamp [${r.level.name}] ${r.loggerName}: ${r.message}$err$stack';
      RecentLogBuffer.instance.add(raw);
    }
  });
  Logs().level = kDebugMode ? Level.info : Level.warning;
}
