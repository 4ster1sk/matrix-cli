// 多言語化の基盤。ロケール設定の保持と、現在のロケール・AppLocalizations の解決。

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/logging.dart';
import '../l10n/generated/app_localizations.dart';

/// Widget から現在のロケールの [AppLocalizations] を取る。
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// ロケールの自称表記（言語選択の一覧に出す）。
String localeNativeName(Locale locale) => switch (locale.languageCode) {
      'ja' => '日本語',
      'en' => 'English',
      'zh' => '中文',
      'ko' => '한국어',
      _ => locale.toLanguageTag(),
    };

/// 言語設定。`localeTag` が null ならシステム既定に従う。
@immutable
class LocaleSettings {
  const LocaleSettings({this.localeTag});

  factory LocaleSettings.fromJson(Map<String, Object?> j) {
    final raw = j['localeTag'];
    return LocaleSettings(
      localeTag: raw is String && raw.isNotEmpty ? raw : null,
    );
  }

  final String? localeTag;

  /// 保存されたタグから復元したロケール（null はシステム既定）。
  Locale? get locale => localeTag == null ? null : Locale(localeTag!);

  Map<String, Object?> toJson() => {'localeTag': localeTag};
}

const _prefsKey = 'locale_settings.v1';

class LocaleSettingsNotifier extends AsyncNotifier<LocaleSettings> {
  @override
  Future<LocaleSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return const LocaleSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const LocaleSettings();
      return LocaleSettings.fromJson(decoded.cast<String, Object?>());
    } on FormatException {
      return const LocaleSettings();
    }
  }

  /// null を渡すとシステム既定に戻す。
  Future<void> setLocale(String? tag) async {
    final next = LocaleSettings(localeTag: tag);
    if (!ref.mounted) return;
    state = AsyncData(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
    } catch (e, s) {
      log('l10n').warning('ロケール設定の保存に失敗しました', e, s);
    }
  }
}

final localeSettingsProvider =
    AsyncNotifierProvider<LocaleSettingsNotifier, LocaleSettings>(
  LocaleSettingsNotifier.new,
);

/// OS のロケール一覧。[PlatformIntegration.didChangeLocales] から更新する。
class SystemLocalesNotifier extends Notifier<List<Locale>> {
  @override
  List<Locale> build() => WidgetsBinding.instance.platformDispatcher.locales;

  void setLocales(List<Locale> locales) {
    if (listEquals(locales, state)) return;
    state = List<Locale>.unmodifiable(locales);
  }
}

final systemLocalesProvider =
    NotifierProvider<SystemLocalesNotifier, List<Locale>>(
  SystemLocalesNotifier.new,
);

/// 対応ロケールの中から [locale] に合うものを返す（言語コード優先）。
Locale? _matchSupported(Locale locale) {
  final supported = AppLocalizations.supportedLocales;
  for (final s in supported) {
    if (s == locale) return s;
  }
  for (final s in supported) {
    if (s.languageCode == locale.languageCode) return s;
  }
  return null;
}

/// 選択中のロケールと OS のロケールから、実際に使うロケールを決める。
///
/// [selected] が null なら OS のロケールに従い、解決できなければ日本語にする。
Locale resolveEffectiveLocale(Locale? selected, List<Locale> systemLocales) {
  if (selected != null) {
    return _matchSupported(selected) ?? const Locale('ja');
  }
  final resolved = basicLocaleListResolution(
    systemLocales,
    AppLocalizations.supportedLocales,
  );
  return _matchSupported(resolved) ?? const Locale('ja');
}

/// 実際に使うロケール。設定の読み込み中・失敗時はシステム既定として扱う。
final effectiveLocaleProvider = Provider<Locale>((ref) {
  final selected = ref.watch(localeSettingsProvider).value?.locale;
  final systemLocales = ref.watch(systemLocalesProvider);
  return resolveEffectiveLocale(selected, systemLocales);
});

/// 現在のロケールの文言。MaterialApp の外側（OS 連携層）からも参照する。
final appLocalizationsProvider = Provider<AppLocalizations>(
  (ref) => lookupAppLocalizations(ref.watch(effectiveLocaleProvider)),
);
