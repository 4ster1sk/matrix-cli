// ログ出力。matrix SDK のログ（Logs）と package:logging を同じ出力先にまとめる。

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart' as lg;
import 'package:matrix/matrix.dart';

final Map<String, lg.Logger> _loggers = {};

/// 機能ごとのロガー。`log('voice').info('...')` のように使う。
lg.Logger log(String name) => _loggers.putIfAbsent(name, () => lg.Logger(name));

void setupLogging() {
  lg.hierarchicalLoggingEnabled = true;
  lg.Logger.root.level = kDebugMode ? lg.Level.ALL : lg.Level.INFO;
  lg.Logger.root.onRecord.listen((r) {
    final err = r.error == null ? '' : ' ${r.error}';
    debugPrint('[${r.level.name}] ${r.loggerName}: ${r.message}$err');
    if (r.stackTrace != null && r.level >= lg.Level.SEVERE) {
      debugPrint(r.stackTrace.toString());
    }
  });
  Logs().level = kDebugMode ? Level.info : Level.warning;
}
