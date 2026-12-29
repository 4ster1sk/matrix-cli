// クラッシュログ保存の有効／無効設定（端末ローカル・既定は有効）。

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
  const CrashLogSettings({this.enabled = true});

  factory CrashLogSettings.fromJson(Map<String, Object?> j) => CrashLogSettings(
    enabled: j['enabled'] is bool ? j['enabled']! as bool : true,
  );

  /// クラッシュログを保存するか。既定は有効。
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

/// SharedPreferences への書き込み関数（テストで差し替え可能）。
final crashLogSettingsPersisterProvider =
    Provider<Future<bool> Function(String key, String value)>(
      (ref) => (key, value) async {
        final prefs = await SharedPreferences.getInstance();
        return prefs.setString(key, value);
      },
    );

class CrashLogSettingsNotifier extends AsyncNotifier<CrashLogSettings> {
  Future<void> _queue = Future<void>.value();

  @override
  Future<CrashLogSettings> build() => loadCrashLogSettings();

  Future<bool> setEnabled(bool enabled) =>
      change((s) => s.copyWith(enabled: enabled));

  Future<bool> change(CrashLogSettings Function(CrashLogSettings) f) {
    final result = _queue.then((_) => _applyChange(f));
    _queue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<bool> _applyChange(
    CrashLogSettings Function(CrashLogSettings) f,
  ) async {
    try {
      await future;
    } catch (_) {
      // 読み込みに失敗していても、ユーザーの操作は受け付ける。
    }
    if (!ref.mounted) return false;
    final previous = state;
    final current = state.value ?? const CrashLogSettings();
    final next = f(current);
    state = AsyncData(next);
    final persist = ref.read(crashLogSettingsPersisterProvider);
    try {
      final saved = await persist(
        crashLogSettingsPrefsKey,
        jsonEncode(next.toJson()),
      );
      if (!saved) {
        throw StateError('failed to persist crash log settings');
      }
    } catch (e, s) {
      log('crash').warning('クラッシュログ設定を保存できませんでした', e, s);
      if (ref.mounted) state = previous;
      final prevValue = previous.value;
      if (prevValue != null) {
        try {
          await persist(
            crashLogSettingsPrefsKey,
            jsonEncode(prevValue.toJson()),
          );
        } catch (e2, s2) {
          log('crash').warning('クラッシュログ設定のロールバック保存に失敗しました', e2, s2);
        }
      }
      return false;
    }
    if (!ref.mounted) return true;
    try {
      await ref.read(crashLoggerProvider).setEnabled(next.enabled);
    } catch (e, s) {
      log('crash').warning('クラッシュログの有効状態を反映できませんでした', e, s);
    }
    return true;
  }
}

final crashLogSettingsProvider =
    AsyncNotifierProvider<CrashLogSettingsNotifier, CrashLogSettings>(
      CrashLogSettingsNotifier.new,
    );

final crashLoggerProvider = Provider<CrashLogger>(
  (ref) => CrashLogger.instance,
);
