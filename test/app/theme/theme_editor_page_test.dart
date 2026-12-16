// カスタムテーマエディタの Widget テスト。

import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix_voice/app/theme.dart';
import 'package:matrix_voice/app/theme/theme_editor_page.dart';
import 'package:matrix_voice/app/theme/theme_generate.dart';
import 'package:matrix_voice/app/theme/theme_settings.dart';
import 'package:matrix_voice/l10n/generated/app_localizations.dart';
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
  final l10n = lookupAppLocalizations(const Locale('ja'));

  Future<ProviderContainer> pumpEditor(
    WidgetTester tester, {
    MvThemeDefinition? initial,
    Map<String, Object> prefs = const {},
    Size size = const Size(1200, 900),
    bool failWrites = false,
  }) async {
    if (failWrites) {
      final original = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _FailingPreferencesStore();
      SharedPreferences.resetStatic();
      addTearDown(() {
        SharedPreferencesStorePlatform.instance = original;
        SharedPreferences.resetStatic();
      });
    } else {
      SharedPreferences.setMockInitialValues(prefs);
    }
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(themeSettingsProvider.future);

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildMvTheme(MvBuiltinThemes.green.dark),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  key: const Key('openEditor'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ThemeEditorPage(initial: initial),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('openEditor')));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> enterName(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(const Key('themeEditor.name')), name);
    await tester.pump();
  }

  MvPalette previewPalette(WidgetTester tester) {
    final theme = tester.widget<Theme>(
      find
          .ancestor(
            of: find.byKey(const Key('themeEditor.preview')),
            matching: find.byType(Theme),
          )
          .first,
    );
    return theme.data.extension<MvThemeData>()!.palette;
  }

  testWidgets('新規テーマは名前を入力して保存すると自動採番 ID で追加・選択される', (tester) async {
    final container = await pumpEditor(tester);
    await enterName(tester, 'Sakura');
    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();

    final settings = container.read(themeSettingsProvider).value!;
    expect(settings.customThemes, hasLength(1));
    final def = settings.customThemes.single;
    expect(def.name, 'Sakura');
    expect(mvThemeIdPattern.hasMatch(def.id), isTrue);
    expect(def.id, startsWith('custom-sakura-'));
    expect(settings.colorThemeId, def.id);
    expect(def.dark, MvBuiltinThemes.green.dark);
    expect(def.light, MvBuiltinThemes.green.light);
    expect(find.byKey(const Key('themeEditor.save')), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_settings.v1'), contains(def.id));
  });

  testWidgets('既存テーマの編集では ID を維持し、上書き保存する', (tester) async {
    final initial = MvBuiltinThemes.pink.copyWith(
      id: 'custom-sakura-1a2b3c',
      name: '夜桜',
    );
    final container = await pumpEditor(
      tester,
      initial: initial,
      prefs: {
        'theme_settings.v1':
            '{"mode":"dark","colorThemeId":"custom-sakura-1a2b3c","customThemes":[${_jsonOf(initial)}]}',
      },
    );
    expect(find.text('夜桜'), findsOneWidget);
    expect(find.text('ID: custom-sakura-1a2b3c'), findsOneWidget);

    await enterName(tester, '夜桜 v2');
    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();

    final settings = container.read(themeSettingsProvider).value!;
    expect(settings.customThemes, hasLength(1));
    expect(settings.customThemes.single.id, 'custom-sakura-1a2b3c');
    expect(settings.customThemes.single.name, '夜桜 v2');
    expect(settings.colorThemeId, 'custom-sakura-1a2b3c');
  });

  testWidgets('テーマ名が空のときは保存せずエラーを表示する', (tester) async {
    final container = await pumpEditor(tester);
    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.settingsThemeEditorNameInvalid), findsOneWidget);
    expect(container.read(themeSettingsProvider).value?.customThemes, isEmpty);
    expect(find.byKey(const Key('themeEditor.save')), findsOneWidget);
  });

  testWidgets('もう一方のモードからパレットを生成できる', (tester) async {
    final container = await pumpEditor(tester);
    await enterName(tester, 'Gen');
    await tester.tap(find.byKey(const Key('themeEditor.color.accent.picker')));
    await tester.pumpAndSettle();
    tester
        .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
        .onColorChanged(const Color(0xFF112233));
    await tester.pump();
    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('themeEditor.generateFromOther')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();

    final def = container
        .read(themeSettingsProvider)
        .value!
        .customThemes
        .single;
    expect(def.dark.accent, const Color(0xFF112233));
    expect(def.light, deriveOtherPalette(def.dark));
  });

  testWidgets('詳細設定を開くと全 28 トークンを編集できる', (tester) async {
    await pumpEditor(tester);
    expect(
      find.byKey(const Key('themeEditor.detailColor.shadow')),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('themeEditor.detailsToggle')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.settingsThemeEditorDetailsTitle), findsOneWidget);
    for (final token in mvPaletteTokenKeys) {
      expect(
        find.byKey(Key('themeEditor.detailColor.$token')),
        findsOneWidget,
        reason: token,
      );
    }
  });

  testWidgets('カラーピッカーを開いて色変更・プリセットを即時反映できる', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const Key('themeEditor.color.accent.picker')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('themeEditor.picker')), findsOneWidget);
    expect(find.byType(ColorPicker), findsOneWidget);
    final picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect(picker.hexInputBar, isFalse);
    expect(picker.labelTypes, isEmpty);
    expect(picker.enableAlpha, isFalse);
    expect(picker.colorPickerWidth, equals(280));
    expect(find.byKey(const Key('themeEditor.color.accent.hex')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );

    picker.onColorChanged(const Color(0xFF123456));
    await tester.pump();
    expect(
      tester
          .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
          .pickerColor,
      const Color(0xFF123456),
    );
    expect(previewPalette(tester).accent, const Color(0xFF123456));

    await tester.tap(find.byKey(const Key('themeEditor.picker.preset.11')));
    await tester.pump();
    expect(
      tester
          .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
          .pickerColor,
      const Color(0xFFC95B84),
    );

    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();
    expect(previewPalette(tester).accent, const Color(0xFFC95B84));
  });

  testWidgets('ピッカーで彩度を 0 にしても色相が保持される', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const Key('themeEditor.color.accent.picker')));
    await tester.pumpAndSettle();

    final initial = HSVColor.fromColor(const Color(0xFF86B300));
    var picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect(picker.pickerHsvColor!.hue, closeTo(initial.hue, 0.01));
    expect(
      picker.pickerHsvColor!.saturation,
      closeTo(initial.saturation, 0.01),
    );

    picker.onHsvColorChanged!(picker.pickerHsvColor!.withSaturation(0));
    await tester.pump();
    picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect(picker.pickerHsvColor!.saturation, 0);
    expect(picker.pickerHsvColor!.hue, closeTo(initial.hue, 0.01));

    picker.onHsvColorChanged!(
      picker.pickerHsvColor!.withSaturation(initial.saturation),
    );
    await tester.pump();
    picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect(picker.pickerHsvColor!.hue, closeTo(initial.hue, 0.01));
    expect(picker.pickerColor, const Color(0xFF86B300));
  });

  testWidgets('shadow は alpha を保持し非 shadow は不透明に正規化される', (tester) async {
    final container = await pumpEditor(tester);
    await enterName(tester, 'Alpha');

    await tester.tap(find.byKey(const Key('themeEditor.color.accent.picker')));
    await tester.pumpAndSettle();
    var picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    picker.onColorChanged(const Color(0x80123456));
    await tester.pump();
    picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect(picker.pickerColor, const Color(0xFF123456));
    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('themeEditor.detailsToggle')));
    await tester.pumpAndSettle();
    final shadowPicker = find.byKey(
      const Key('themeEditor.detailColor.shadow.picker'),
    );
    await tester.ensureVisible(shadowPicker);
    await tester.pumpAndSettle();
    await tester.tap(shadowPicker);
    await tester.pumpAndSettle();
    picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect(picker.enableAlpha, isTrue);
    picker.onColorChanged(const Color(0x80123456));
    await tester.pump();
    picker = tester.widget<ColorPicker>(
      find.byKey(const Key('themeEditor.picker')),
    );
    expect((picker.pickerColor.a * 255).round(), 0x80);
    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();
    final def = container
        .read(themeSettingsProvider)
        .value!
        .customThemes
        .single;
    expect(def.dark.accent, const Color(0xFF123456));
    expect((def.dark.accent.a * 255).round(), 0xFF);
    expect((def.dark.shadow.a * 255).round(), 0x80);
  });

  testWidgets('shadow は alpha 編集可、他トークンは不透明に固定される', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const Key('themeEditor.color.accent.picker')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
          .enableAlpha,
      isFalse,
    );
    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('themeEditor.detailsToggle')));
    await tester.pumpAndSettle();
    final shadowPicker = find.byKey(
      const Key('themeEditor.detailColor.shadow.picker'),
    );
    await tester.ensureVisible(shadowPicker);
    await tester.pumpAndSettle();
    await tester.tap(shadowPicker);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
          .enableAlpha,
      isTrue,
    );
  });

  testWidgets('保存に失敗したらエラーを表示して画面を閉じない', (tester) async {
    final container = await pumpEditor(tester, failWrites: true);
    await enterName(tester, 'Fail');
    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.settingsThemeErrorSaveFailed), findsOneWidget);
    expect(find.byKey(const Key('themeEditor.save')), findsOneWidget);
    expect(container.read(themeSettingsProvider).value?.customThemes, isEmpty);
  });

  testWidgets('狭い画面でもエディタを開いて詳細設定・保存ができる', (tester) async {
    final container = await pumpEditor(tester, size: const Size(420, 800));
    await enterName(tester, 'Narrow');
    await tester.tap(find.byKey(const Key('themeEditor.detailsToggle')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('themeEditor.detailColor.shadow')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('themeEditor.save')));
    await tester.pumpAndSettle();
    final settings = container.read(themeSettingsProvider).value!;
    expect(settings.customThemes.single.name, 'Narrow');
  });

  testWidgets('コントラスト不足を警告し、ライブプレビューへ即時反映する', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const Key('themeEditor.color.text.picker')));
    await tester.pumpAndSettle();
    tester
        .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
        .onColorChanged(const Color(0xFF111111));
    await tester.pump();
    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('themeEditor.color.text.warning')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('themeEditor.color.accent.picker')));
    await tester.pumpAndSettle();
    tester
        .widget<ColorPicker>(find.byKey(const Key('themeEditor.picker')))
        .onColorChanged(const Color(0xFF123456));
    await tester.pump();
    await tester.tap(find.text(l10n.commonClose));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('themeEditor.preview')), findsOneWidget);
    expect(previewPalette(tester).accent, const Color(0xFF123456));
    expect(
      find.byKey(const Key('themeEditor.contrastSummary')),
      findsOneWidget,
    );
  });

  testWidgets('プレビューに新しいサンプル文言が表示されオンライン表示は無い', (tester) async {
    await pumpEditor(tester);
    expect(find.text('あおい'), findsWidgets);
    expect(find.text('こんにちは、サンプルメッセージです'), findsOneWidget);
    expect(find.text('ここにメッセージが表示されます'), findsOneWidget);
    expect(find.text('オンライン'), findsNothing);
  });
}

String _jsonOf(MvThemeDefinition def) {
  // ThemeSettings.toJson と同じ形式の定義 JSON を組み立てる。
  final map = def.toJson();
  final palettes = map['palettes']! as Map<String, Object?>;
  String encodePalette(Map<String, Object?> p) =>
      '{${p.entries.map((e) => '"${e.key}":"${e.value}"').join(',')}}';
  return '{"schema":"${map['schema']}","version":1,"id":"${map['id']}",'
      '"name":"${map['name']}","palettes":{'
      '"dark":${encodePalette(palettes['dark']! as Map<String, Object?>)},'
      '"light":${encodePalette(palettes['light']! as Map<String, Object?>)}}}';
}
