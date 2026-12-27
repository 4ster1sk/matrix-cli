// クラッシュログ保存の有効／無効設定（端末ローカル・既定は無効）。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'logging.dart';

part 'crash_log_settings.freezed.dart';

const String crashLogSettingsPrefsKey = 'crash_log_settings.v1';

@freezed
class CrashLogSettings with _$CrashLogSettings {
  const CrashLogSettings({this.enabled = false});

  factory CrashLogSettings.fromJson(Map<String, Object?> j) => CrashLogSettings(
    enabled: j['enabled'] is bool ? j['enabled']! as bool : false,
  );

  /// クラッシュログを保存するか。既定は無効。
  final bool enabled;

  Map<String, Object?> toJson() => {'enabled': enabled};
}

/// 起動時に SharedPreferences から設定を読み込む。
Future<CrashLogSettings> loadCrashLogSettings() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(crashLogSettingsPrefsKey);
    if (raw == null) return const CrashLogSettings();
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const CrashLogSettings();
    return CrashLogSettings.fromJson(decoded.cast<String, Object?>());
  } catch (_) {
    return const CrashLogSettings();
  }
}

class CrashLogSettingsNotifier extends AsyncNotifier<CrashLogSettings> {
  Future<void> _queue = Future<void>.value();

  @override
  Future<CrashLogSettings> build() => loadCrashLogSettings();

  Future<void> setEnabled(bool enabled) =>
      change((s) => s.copyWith(enabled: enabled));

  Future<void> change(CrashLogSettings Function(CrashLogSettings) f) {
    final result = _queue.then((_) => _applyChange(f));
    _queue = result.catchError((Object _) {});
    return result;
  }

  Future<void> _applyChange(
    CrashLogSettings Function(CrashLogSettings) f,
  ) async {
    if (!ref.mounted) return;
    final current = state.hasValue
        ? state.requireValue
        : await future.catchError((Object _) => const CrashLogSettings());
    if (!ref.mounted) return;
    final next = f(current);
    state = AsyncData(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      await prefs.setString(
        crashLogSettingsPrefsKey,
        jsonEncode(next.toJson()),
      );
    } catch (e, s) {
      log('crash').warning('クラッシュログ設定を保存できませんでした', e, s);
    }
    if (!ref.mounted) return;
    try {
      await ref.read(crashLoggerProvider).setEnabled(next.enabled);
    } catch (e, s) {
      log('crash').warning('クラッシュログの有効状態を反映できませんでした', e, s);
    }
  }
}

final crashLogSettingsProvider =
    AsyncNotifierProvider<CrashLogSettingsNotifier, CrashLogSettings>(
      CrashLogSettingsNotifier.new,
    );

final crashLoggerProvider = Provider<CrashLogger>(
  (ref) => CrashLogger.instance,
);
