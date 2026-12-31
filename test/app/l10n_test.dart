import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/app/l10n.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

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

    test('地域付きロケールでも言語コードで対応ロケールに解決する', () {
      expect(
        resolveEffectiveLocale(const Locale('ja', 'JP'), const [Locale('ja')]),
        const Locale('ja'),
      );
    });

    test('明示的に英語を選ぶと英語になる', () {
      expect(
        resolveEffectiveLocale(const Locale('en'), const [Locale('ja', 'JP')]),
        const Locale('en'),
      );
      expect(
        resolveEffectiveLocale(const Locale('en', 'US'), const [Locale('ja')]),
        const Locale('en'),
      );
    });

    test('システムロケールが英語なら英語になる', () {
      expect(
        resolveEffectiveLocale(null, const [Locale('en', 'US')]),
        const Locale('en'),
      );
      expect(
        resolveEffectiveLocale(null, const [Locale('en')]),
        const Locale('en'),
      );
    });

    test('システムロケール一覧から対応する最初の言語を選ぶ', () {
      expect(
        resolveEffectiveLocale(null, const [
          Locale('fr', 'FR'),
          Locale('en', 'US'),
          Locale('ja', 'JP'),
        ]),
        const Locale('en'),
      );
      expect(
        resolveEffectiveLocale(null, const [
          Locale('de', 'DE'),
          Locale('ja', 'JP'),
          Locale('en', 'US'),
        ]),
        const Locale('ja'),
      );
    });
  });

  group('localeFromTag', () {
    test('言語コードだけのタグを解釈する', () {
      expect(localeFromTag('ja'), const Locale('ja'));
    });

    test('地域付きのタグを Locale.fromSubtags で解釈する', () {
      expect(
        localeFromTag('ja-JP'),
        const Locale.fromSubtags(languageCode: 'ja', countryCode: 'JP'),
      );
      expect(
        localeFromTag('zh_Hant_TW'),
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hant',
          countryCode: 'TW',
        ),
      );
    });

    test('保存したタグを往復できる', () {
      const settings = LocaleSettings(localeTag: 'ja-JP');
      final restored = LocaleSettings.fromJson(settings.toJson());
      expect(restored.localeTag, 'ja-JP');
      expect(
        restored.locale,
        const Locale.fromSubtags(languageCode: 'ja', countryCode: 'JP'),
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

    test('英語の文言を読み込める', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(l10n.appSyncing, 'Syncing…');
      expect(l10n.commonCancel, 'Cancel');
      expect(l10n.commonSave, 'Save');
      expect(l10n.commonClose, 'Close');
      expect(l10n.chatEditedSuffix, '· edited');
    });

    test('英語の単数・複数形を出し分ける', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(l10n.shellParticipantCount(1), '1 person');
      expect(l10n.shellParticipantCount(3), '3 people');
      expect(l10n.chatThreadReplyCount(1), '1 reply');
      expect(l10n.chatThreadReplyCount(4), '4 replies');
      expect(l10n.voiceParticipantCount(1), '1 person');
      expect(l10n.voiceParticipantCount(2), '2 people');
      expect(l10n.voiceStreamCount(1), '1 stream');
      expect(l10n.voiceStreamCount(2), '2 streams');
      expect(l10n.voiceParticipantsActive(1), '1 person in call');
      expect(l10n.voiceParticipantsActive(3), '3 people in call');
      expect(l10n.chatPendingAttachmentsCount(1), '1 attachment');
      expect(l10n.chatPendingAttachmentsCount(2), '2 attachments');
    });
  });
}
