// ThemeSettings の JSON・解決フォールバック・永続化・ロールバックのテスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix_voice/app/theme.dart';
import 'package:matrix_voice/app/theme/theme_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FailingPreferencesStore extends InMemorySharedPreferencesStore {
  _FailingPreferencesStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  const customId = 'custom-sakura-1a2b3c';
  final customDef = MvBuiltinThemes.pink.copyWith(id: customId, name: '夜桜');

  group('ThemeSettings', () {
    test('既定値はシステム追従 + グリーン + カスタムなし', () {
      const s = ThemeSettings();
      expect(s.mode, MvThemeMode.system);
      expect(s.mode.toThemeMode(), ThemeMode.system);
      expect(s.colorThemeId, MvBuiltinThemes.greenId);
      expect(s.customThemes, isEmpty);
    });

    test('JSON で往復できる', () {
      final s = ThemeSettings(
        mode: MvThemeMode.dark,
        colorThemeId: customId,
        customThemes: [customDef],
      );
      final restored = ThemeSettings.fromJson(s.toJson());
      expect(restored, s);
      expect(restored.customThemes.single, customDef);
    });

    test('壊れたフィールドは既定値にフォールバックし、壊れたカスタム定義だけ読み飛ばす', () {
      final s = ThemeSettings.fromJson({
        'mode': 'sideways',
        'colorThemeId': 42,
        'customThemes': [
          'not a map',
          {'schema': 'wrong'},
          customDef.toJson(),
        ],
      });
      expect(s.mode, MvThemeMode.system);
      expect(s.colorThemeId, MvBuiltinThemes.greenId);
      expect(s.customThemes, [customDef]);
    });

    test('resolveThemeDefinition は組み込み・カスタムを解決し、不明 ID はグリーン', () {
      expect(
        resolveThemeDefinition(
          const ThemeSettings(colorThemeId: MvBuiltinThemes.blueId),
        ),
        MvBuiltinThemes.blue,
      );
      expect(
        resolveThemeDefinition(
          ThemeSettings(colorThemeId: customId, customThemes: [customDef]),
        ),
        customDef,
      );
      expect(
        resolveThemeDefinition(
          const ThemeSettings(colorThemeId: 'does.not.exist'),
        ),
        MvBuiltinThemes.green,
      );
      expect(
        resolveThemeDefinition(const ThemeSettings(colorThemeId: customId)),
        MvBuiltinThemes.green,
      );
    });
  });

  group('ThemeSettingsNotifier', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    Future<ProviderContainer> makeContainer() async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(themeSettingsProvider.future);
      return c;
    }

    test('外観モードとカラーテーマを保存し、再起動後も復元する', () async {
      final c = await makeContainer();
      await c.read(themeSettingsProvider.notifier).setMode(MvThemeMode.dark);
      await c
          .read(themeSettingsProvider.notifier)
          .selectColorTheme(MvBuiltinThemes.purpleId);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('theme_settings.v1');
      expect(raw, isNotNull);
      expect(raw, contains('"mode":"dark"'));
      expect(raw, contains('"colorThemeId":"builtin.purple"'));

      final c2 = ProviderContainer();
      addTearDown(c2.dispose);
      final restored = await c2.read(themeSettingsProvider.future);
      expect(restored.mode, MvThemeMode.dark);
      expect(restored.colorThemeId, MvBuiltinThemes.purpleId);
    });

    test('カスタムテーマの追加・更新・削除と選択フォールバック', () async {
      final c = await makeContainer();
      final n = c.read(themeSettingsProvider.notifier);

      await n.upsertCustomTheme(customDef);
      expect(c.read(themeSettingsProvider).value?.customThemes, [customDef]);

      final renamed = customDef.copyWith(name: '夜桜 v2');
      await n.upsertCustomTheme(renamed);
      expect(
        c.read(themeSettingsProvider).value?.customThemes.single.name,
        '夜桜 v2',
      );

      await n.selectColorTheme(customId);
      expect(c.read(themeSettingsProvider).value?.colorThemeId, customId);

      await n.deleteCustomTheme(customId);
      final after = c.read(themeSettingsProvider).value!;
      expect(after.customThemes, isEmpty);
      // 選択中のカスタムテーマを削除したらグリーンに戻す。
      expect(after.colorThemeId, MvBuiltinThemes.greenId);
    });

    test('初期ロード完了前の更新もロード結果に上書きされない', () async {
      SharedPreferences.setMockInitialValues({
        'theme_settings.v1': '{"mode":"dark","colorThemeId":"builtin.pink"}',
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      // build() の完了を待たずに更新する。
      final update = c
          .read(themeSettingsProvider.notifier)
          .setMode(MvThemeMode.light);
      await update;
      final s = c.read(themeSettingsProvider).value!;
      expect(s.mode, MvThemeMode.light);
      expect(s.colorThemeId, MvBuiltinThemes.pinkId);
    });

    test('壊れた保存 JSON は既定値になる', () async {
      for (final raw in ['{broken', '[]', '"text"', 'null']) {
        SharedPreferences.setMockInitialValues({'theme_settings.v1': raw});
        final c = ProviderContainer();
        addTearDown(c.dispose);
        final s = await c.read(themeSettingsProvider.future);
        expect(s, const ThemeSettings(), reason: raw);
      }
    });

    test('保存に失敗したら状態をロールバックする', () async {
      final original = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _FailingPreferencesStore();
      SharedPreferences.resetStatic();
      addTearDown(() {
        SharedPreferencesStorePlatform.instance = original;
        SharedPreferences.resetStatic();
      });

      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(themeSettingsProvider.future);
      expect(c.read(themeSettingsProvider).value?.mode, MvThemeMode.system);

      await c.read(themeSettingsProvider.notifier).setMode(MvThemeMode.dark);
      expect(c.read(themeSettingsProvider).value?.mode, MvThemeMode.system);

      await c
          .read(themeSettingsProvider.notifier)
          .selectColorTheme(MvBuiltinThemes.pinkId);
      expect(
        c.read(themeSettingsProvider).value?.colorThemeId,
        MvBuiltinThemes.greenId,
      );
    });
  });
}
