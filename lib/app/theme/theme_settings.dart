// テーマ設定（外観モード・カラーテーマ・カスタムテーマ定義）の保持。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging.dart';
import 'mv_builtin_themes.dart';
import 'mv_palette.dart';
import 'theme_ids.dart';

/// 外観モード。既定はシステム追従。
enum MvThemeMode {
  system,
  light,
  dark;

  ThemeMode toThemeMode() => switch (this) {
    MvThemeMode.system => ThemeMode.system,
    MvThemeMode.light => ThemeMode.light,
    MvThemeMode.dark => ThemeMode.dark,
  };

  static MvThemeMode fromName(Object? raw) {
    if (raw is String) {
      for (final m in values) {
        if (m.name == raw) return m;
      }
    }
    return MvThemeMode.system;
  }
}

/// 保存されるテーマ設定。
@immutable
class ThemeSettings {
  const ThemeSettings({
    this.mode = MvThemeMode.system,
    this.colorThemeId = MvBuiltinThemes.greenId,
    this.customThemes = const [],
  });

  factory ThemeSettings.fromJson(Map<String, Object?> j) {
    final mode = MvThemeMode.fromName(j['mode']);
    final rawId = j['colorThemeId'];
    final colorThemeId = rawId is String && rawId.isNotEmpty
        ? rawId
        : MvBuiltinThemes.greenId;
    final rawCustom = j['customThemes'];
    final custom = <MvThemeDefinition>[];
    if (rawCustom is List) {
      for (final entry in rawCustom) {
        if (entry is! Map) continue;
        try {
          final map = <String, Object?>{};
          var ok = true;
          entry.forEach((key, value) {
            if (key is! String) {
              ok = false;
            } else {
              map[key] = value;
            }
          });
          if (!ok) continue;
          custom.add(MvThemeDefinition.fromJson(map));
        } on FormatException {
          // 壊れたカスタム定義 1 件だけを読み飛ばす。
        }
      }
    }
    final normalizedId = _normalizeColorThemeId(colorThemeId, custom);
    return ThemeSettings(
      mode: mode,
      colorThemeId: normalizedId,
      customThemes: List.unmodifiable(custom),
    );
  }

  final MvThemeMode mode;
  final String colorThemeId;
  final List<MvThemeDefinition> customThemes;

  ThemeSettings copyWith({
    MvThemeMode? mode,
    String? colorThemeId,
    List<MvThemeDefinition>? customThemes,
  }) => ThemeSettings(
    mode: mode ?? this.mode,
    colorThemeId: colorThemeId ?? this.colorThemeId,
    customThemes: customThemes ?? this.customThemes,
  );

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'colorThemeId': colorThemeId,
    'customThemes': [for (final t in customThemes) t.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ThemeSettings &&
          mode == other.mode &&
          colorThemeId == other.colorThemeId &&
          listEquals(customThemes, other.customThemes);

  @override
  int get hashCode =>
      Object.hash(mode, colorThemeId, Object.hashAll(customThemes));
}

String _normalizeColorThemeId(String id, List<MvThemeDefinition> custom) {
  if (MvBuiltinThemes.byId(id) != null) return id;
  if (custom.any((t) => t.id == id)) return id;
  return MvBuiltinThemes.greenId;
}

/// 組み込み・カスタムを合わせた既存テーマ ID の集合。
Set<String> existingThemeIds(ThemeSettings settings) => {
  for (final t in MvBuiltinThemes.all) t.id,
  for (final t in settings.customThemes) t.id,
};

/// 選択中のテーマ定義を解決する。不明な ID は既定のグリーンにフォールバック。
MvThemeDefinition resolveThemeDefinition(ThemeSettings settings) {
  final builtin = MvBuiltinThemes.byId(settings.colorThemeId);
  if (builtin != null) return builtin;
  for (final t in settings.customThemes) {
    if (t.id == settings.colorThemeId) return t;
  }
  return MvBuiltinThemes.green;
}

const _prefsKey = 'theme_settings.v1';

class ThemeSettingsNotifier extends AsyncNotifier<ThemeSettings> {
  Future<void> _queue = Future<void>.value();

  @override
  Future<ThemeSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return const ThemeSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const ThemeSettings();
      final map = <String, Object?>{};
      for (final entry in decoded.entries) {
        if (entry.key is String) map[entry.key as String] = entry.value;
      }
      return ThemeSettings.fromJson(map);
    } on FormatException {
      return const ThemeSettings();
    }
  }

  Future<bool> _update(ThemeSettings Function(ThemeSettings) change) {
    final completer = Completer<bool>();
    _queue = _queue.then((_) async {
      try {
        final ok = await _applyUpdate(change);
        if (!completer.isCompleted) completer.complete(ok);
      } catch (e, s) {
        log('theme').warning('テーマ設定の更新に失敗しました', e, s);
        if (!completer.isCompleted) completer.complete(false);
      }
    });
    return completer.future;
  }

  Future<bool> _applyUpdate(
    ThemeSettings Function(ThemeSettings) change,
  ) async {
    // 初期ロードが終わる前に更新すると、あとから完了する build() に上書きされる。
    try {
      await future;
    } catch (_) {
      // 読み込みに失敗していても、ユーザーの選択は受け付ける。
    }
    if (!ref.mounted) return false;
    final previous = state;
    final current = state.value ?? const ThemeSettings();
    final next = change(current);
    state = AsyncData(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
      if (!saved) throw StateError('failed to persist theme settings');
      return true;
    } catch (e, s) {
      log('theme').warning('テーマ設定の保存に失敗しました', e, s);
      // 保存できていないのに選択済みに見せない。
      if (ref.mounted) state = previous;
      // 保存先が中途半端な状態になっていないか、前の値へ戻すベストエフォート。
      final prevValue = previous.value;
      if (prevValue != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_prefsKey, jsonEncode(prevValue.toJson()));
        } catch (e2, s2) {
          log('theme').warning('テーマ設定のロールバック保存に失敗しました', e2, s2);
        }
      }
      return false;
    }
  }

  Future<bool> setMode(MvThemeMode mode) =>
      _update((s) => s.copyWith(mode: mode));

  Future<bool> selectColorTheme(String id) =>
      _update((s) => s.copyWith(colorThemeId: id));

  Future<bool> upsertCustomTheme(MvThemeDefinition def) => _update((s) {
    final list = [...s.customThemes];
    final index = list.indexWhere((t) => t.id == def.id);
    if (index >= 0) {
      list[index] = def;
    } else {
      list.add(def);
    }
    return s.copyWith(customThemes: List.unmodifiable(list));
  });

  /// カスタムテーマの追加・更新と選択を 1 回の保存で行う。
  Future<bool> upsertAndSelectCustomTheme(MvThemeDefinition def) =>
      _update((s) {
        final list = [...s.customThemes];
        final index = list.indexWhere((t) => t.id == def.id);
        if (index >= 0) {
          list[index] = def;
        } else {
          list.add(def);
        }
        return s.copyWith(
          customThemes: List.unmodifiable(list),
          colorThemeId: def.id,
        );
      });

  /// 読み込んだテーマを ID 衝突解決して追加し、選択状態にする。
  Future<MvThemeDefinition?> importCustomTheme(MvThemeDefinition def) async {
    MvThemeDefinition? imported;
    final ok = await _update((s) {
      final id = resolveImportedThemeId(def.id, existingThemeIds(s));
      final nextDef = id == def.id ? def : def.copyWith(id: id);
      imported = nextDef;
      return s.copyWith(
        customThemes: List.unmodifiable([...s.customThemes, nextDef]),
        colorThemeId: nextDef.id,
      );
    });
    return ok ? imported : null;
  }

  Future<bool> deleteCustomTheme(String id) => _update((s) {
    final list = s.customThemes
        .where((t) => t.id != id)
        .toList(growable: false);
    return s.copyWith(
      customThemes: List.unmodifiable(list),
      colorThemeId: s.colorThemeId == id
          ? MvBuiltinThemes.greenId
          : s.colorThemeId,
    );
  });
}

final themeSettingsProvider =
    AsyncNotifierProvider<ThemeSettingsNotifier, ThemeSettings>(
      ThemeSettingsNotifier.new,
    );
