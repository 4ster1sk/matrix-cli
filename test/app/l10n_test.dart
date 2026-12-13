import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/app/l10n.dart';
import 'package:matrix_voice/l10n/generated/app_localizations.dart';

void main() {
  group('resolveEffectiveLocale', () {
    test('未対応のロケールは日本語にフォールバックする', () {
      expect(
        resolveEffectiveLocale(const Locale('fr'), const [Locale('fr', 'FR')]),
        const Locale('ja'),
      );
    });

    test('選択が null ならシステムロケールから解決する', () {
      expect(
        resolveEffectiveLocale(null, const [Locale('ja', 'JP')]).languageCode,
        'ja',
      );
    });

    test('システムロケールが未対応なら日本語にする', () {
      expect(
        resolveEffectiveLocale(null, const [Locale('de', 'DE')]),
        const Locale('ja'),
      );
    });
  });

  group('localeNativeName', () {
    test('既知の言語は自称表記を返す', () {
      expect(localeNativeName(const Locale('ja')), '日本語');
      expect(localeNativeName(const Locale('en')), 'English');
      expect(localeNativeName(const Locale('zh')), '中文');
      expect(localeNativeName(const Locale('ko')), '한국어');
    });

    test('未知の言語は言語タグを返す', () {
      expect(localeNativeName(const Locale('fr', 'FR')), 'fr-FR');
    });
  });

  group('LocaleSettings', () {
    test('JSON に往復できる', () {
      const settings = LocaleSettings(localeTag: 'en');
      final decoded =
          jsonDecode(jsonEncode(settings.toJson())) as Map<String, Object?>;
      final restored = LocaleSettings.fromJson(decoded);
      expect(restored.localeTag, 'en');
      expect(restored.locale, const Locale('en'));
    });

    test('localeTag が無ければシステム既定として扱う', () {
      final restored = LocaleSettings.fromJson(const <String, Object?>{});
      expect(restored.localeTag, isNull);
      expect(restored.locale, isNull);
    });
  });

  group('AppLocalizations', () {
    test('日本語の文言を読み込める', () {
      final l10n = lookupAppLocalizations(const Locale('ja'));
      expect(l10n.appSyncing, '同期しています…');
      expect(l10n.commonCancel, 'キャンセル');
      expect(l10n.commonSave, '保存');
    });
  });
}
