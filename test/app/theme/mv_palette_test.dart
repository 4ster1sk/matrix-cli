// MvPalette / MvThemeDefinition の JSON 変換・検証、組み込みテーマの
// コントラスト、ThemeData 組み立てのテスト。

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix_voice/app/theme.dart';

MvThemeDefinition _withId(MvThemeDefinition base, String id) =>
    base.copyWith(id: id, name: 'テスト');

void main() {
  group('色文字列の変換', () {
    test('#RRGGBB は不透明として読み込み、書き出しは 6 桁になる', () {
      final c = parseMvColor('#86b300');
      expect(c, const Color(0xFF86B300));
      expect(formatMvColor(c), '#86B300');
    });

    test('#AARRGGBB はアルファ付きで読み書きできる', () {
      final c = parseMvColor('#52000000');
      expect(c, const Color(0x52000000));
      expect(formatMvColor(c), '#52000000');
    });

    test('不正な形式は FormatException', () {
      for (final raw in [
        '',
        '#',
        '#123',
        '#12345',
        '#1234567',
        '86B300',
        '#GGGGGG',
        ' #86B300',
      ]) {
        expect(() => parseMvColor(raw), throwsFormatException, reason: raw);
      }
    });
  });

  group('MvPalette JSON', () {
    test('組み込み全パレットが往復し、キー数が 28 で固定される', () {
      for (final def in MvBuiltinThemes.all) {
        for (final p in [def.dark, def.light]) {
          final json = p.toJson();
          expect(json.keys.toList(), mvPaletteTokenKeys);
          expect(json, hasLength(28));
          final restored = MvPalette.fromJson(json, brightness: p.brightness);
          expect(restored, p, reason: '${def.id} ${p.brightness}');
          expect(restored.brightness, p.brightness);
        }
      }
    });

    test('未知キーは無視し、8 桁の shadow を保持する', () {
      final json = {
        ...MvBuiltinThemes.green.dark.toJson(),
        'futureToken': '#123456',
      };
      final p = MvPalette.fromJson(json, brightness: Brightness.dark);
      expect(p, MvBuiltinThemes.green.dark);
      expect(p.toJson()['shadow'], '#52000000');
    });

    test('欠落キーはキー名を含む FormatException', () {
      final json = {...MvBuiltinThemes.green.dark.toJson()}..remove('accent');
      expect(
        () => MvPalette.fromJson(json, brightness: Brightness.dark),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('accent'),
          ),
        ),
      );
    });

    test('型不正・色形式不正は FormatException', () {
      final wrongType = {...MvBuiltinThemes.green.dark.toJson(), 'card': 123};
      expect(
        () => MvPalette.fromJson(wrongType, brightness: Brightness.dark),
        throwsFormatException,
      );
      final badColor = {
        ...MvBuiltinThemes.green.dark.toJson(),
        'danger': '#RGB',
      };
      expect(
        () => MvPalette.fromJson(badColor, brightness: Brightness.dark),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('danger'),
          ),
        ),
      );
    });
  });

  group('MvThemeDefinition JSON', () {
    test('組み込み全テーマが定義 JSON として往復する', () {
      for (final def in MvBuiltinThemes.all) {
        final json = def.toJson();
        expect(json['schema'], 'niboshi.theme');
        expect(json['version'], 1);
        expect(json['id'], def.id);
        expect(json['name'], def.name);
        final restored = MvThemeDefinition.fromJson(json);
        expect(restored, def);
        expect(restored.isBuiltin, isTrue);
      }
    });

    test('未知キーはルート・パレットとも無視する', () {
      final json = {
        ...MvBuiltinThemes.pink.toJson(),
        'extra': true,
        'palettes': {
          'dark': {...MvBuiltinThemes.pink.dark.toJson(), 'future': '#000000'},
          'light': MvBuiltinThemes.pink.light.toJson(),
        },
      };
      final restored = MvThemeDefinition.fromJson(json);
      expect(restored, MvBuiltinThemes.pink);
    });

    test('schema / version / id / name / palettes の不正を拒否する', () {
      final base = MvBuiltinThemes.pink.toJson();

      Map<String, Object?> mutated(
        void Function(Map<String, Object?> j) change,
      ) {
        final copy = {...base};
        change(copy);
        return copy;
      }

      expect(
        () => MvThemeDefinition.fromJson(mutated((j) => j['schema'] = 'x')),
        throwsFormatException,
      );
      expect(
        () => MvThemeDefinition.fromJson(mutated((j) => j['version'] = 2)),
        throwsFormatException,
      );
      expect(
        () => MvThemeDefinition.fromJson(mutated((j) => j['version'] = '1')),
        throwsFormatException,
      );
      for (final badId in ['', 'Upper', '-start', 'a b', 'a' * 65]) {
        expect(
          () => MvThemeDefinition.fromJson(mutated((j) => j['id'] = badId)),
          throwsFormatException,
          reason: badId,
        );
      }
      for (final badName in ['', '   ', 'あ' * 41]) {
        expect(
          () => MvThemeDefinition.fromJson(mutated((j) => j['name'] = badName)),
          throwsFormatException,
          reason: badName,
        );
      }
      expect(
        () =>
            MvThemeDefinition.fromJson(mutated((j) => j['palettes'] = 'nope')),
        throwsFormatException,
      );
      expect(
        () => MvThemeDefinition.fromJson(
          mutated((j) => j['palettes'] = {'dark': base['palettes']}),
        ),
        throwsFormatException,
      );
      final dark = MvBuiltinThemes.pink.dark.toJson()..remove('text');
      expect(
        () => MvThemeDefinition.fromJson(
          mutated(
            (j) => j['palettes'] = {'dark': dark, 'light': base['palettes']},
          ),
        ),
        throwsFormatException,
      );
    });

    test('カスタム ID（英小文字・数字・記号）は受理される', () {
      final def = _withId(MvBuiltinThemes.pink, 'custom-sakura-1a2b3c');
      expect(MvThemeDefinition.fromJson(def.toJson()), def);
      expect(def.isBuiltin, isFalse);
    });
  });

  group('派生ヘルパー', () {
    test('accentGradient / meterGradient はパレットの色を使う', () {
      final p = MvBuiltinThemes.blue.dark;
      expect(p.accentGradient.colors, [p.accent, p.accentGradientEnd]);
      expect(p.meterGradient.colors, [
        p.accent,
        p.accentGradientEnd,
        p.warning,
        p.danger,
      ]);
      expect(p.meterGradient.stops, [0, 0.68, 0.86, 1]);
    });

    test('avatarColorFor は同じ種で安定し、固定 8 色から選ぶ', () {
      expect(MvPalette.avatarPalette, hasLength(8));
      for (final seed in ['@alice:example.org', '@bob:example.org', 'room']) {
        final c = MvPalette.avatarColorFor(seed);
        expect(MvPalette.avatarPalette, contains(c));
        expect(MvPalette.avatarColorFor(seed), c);
      }
    });

    test('MvTypography は全スタイルが等しければ等価', () {
      final p = MvBuiltinThemes.green.dark;
      final a = MvTypography(p);
      final b = MvTypography(p);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(MvTypography(MvBuiltinThemes.green.light)));
      final themeA = buildMvTheme(p).extension<MvThemeData>();
      final themeB = buildMvTheme(p).extension<MvThemeData>();
      expect(themeA, themeB);
      expect(themeA.hashCode, themeB.hashCode);
    });

    test('MvTypography はパレットの色を使う', () {
      final p = MvBuiltinThemes.pink.light;
      final t = MvTypography(p);
      expect(t.header.color, p.textStrong);
      expect(t.channel.color, p.textMuted);
      expect(t.message.color, p.text);
      expect(t.time.color, p.textDim);
      expect(t.handle.color, p.textDim);
      expect(t.code.color, p.accentCode);
      expect(t.handle.fontFamily, MvFonts.mono);
      expect(t.code.fontFamily, MvFonts.mono);
    });
  });

  group('コントラスト', () {
    test('contrastRatio は白黒で 21、同色で 1', () {
      expect(contrastRatio(Colors.black, Colors.white), closeTo(21, 0.01));
      expect(
        contrastRatio(const Color(0xFF86B300), const Color(0xFF86B300)),
        closeTo(1, 0.0001),
      );
    });

    test('組み込み 6 テーマ × ダーク/ライトが WCAG の基準を満たす', () {
      const surfaces = ['background', 'base', 'card', 'cardRaised'];
      for (final def in MvBuiltinThemes.all) {
        for (final p in [def.dark, def.light]) {
          final label = '${def.id} ${p.brightness.name}';
          Color surface(String name) => switch (name) {
            'background' => p.background,
            'base' => p.base,
            'card' => p.card,
            'cardRaised' => p.cardRaised,
            _ => throw StateError(name),
          };
          final texts = <String, Color>{
            'textStrong': p.textStrong,
            'text': p.text,
            'textSoft': p.textSoft,
            'textMuted': p.textMuted,
            'textDim': p.textDim,
          };
          for (final entry in texts.entries) {
            for (final s in surfaces) {
              expect(
                contrastRatio(entry.value, surface(s)),
                greaterThanOrEqualTo(4.5),
                reason: '$label: ${entry.key} on $s',
              );
            }
          }
          for (final s in [...surfaces, 'accentSurface']) {
            final bg = s == 'accentSurface' ? p.accentSurface : surface(s);
            expect(
              contrastRatio(p.accentText, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$label: accentText on $s',
            );
          }
          for (final bg in [p.accentBright, p.accent, p.accentGradientEnd]) {
            expect(
              contrastRatio(p.onAccent, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$label: onAccent on accent tokens',
            );
          }
          for (final s in ['input', 'hover', 'accentSurface']) {
            final bg = switch (s) {
              'input' => p.input,
              'hover' => p.hover,
              _ => p.accentSurface,
            };
            expect(
              contrastRatio(p.textDim, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$label: textDim on $s',
            );
          }
          for (final status in [
            p.danger,
            p.warning,
            p.info,
            p.online,
            p.idle,
          ]) {
            for (final bg in [p.card, p.cardRaised]) {
              expect(
                contrastRatio(status, bg),
                greaterThanOrEqualTo(4.5),
                reason: '$label: status color as text',
              );
            }
          }
          final onError = buildMvTheme(p).colorScheme.onError;
          expect(
            contrastRatio(onError, p.danger),
            greaterThanOrEqualTo(4.5),
            reason: '$label: onError on danger',
          );
          expect(
            onError == Colors.white || onError == p.background,
            isTrue,
            reason: '$label: onError should be white or background',
          );
          for (final accent in [p.accent, p.accentBright]) {
            for (final s in surfaces) {
              expect(
                contrastRatio(accent, surface(s)),
                greaterThanOrEqualTo(3.0),
                reason: '$label: $accent on $s',
              );
            }
          }
        }
      }
    });

    test('グレーテーマもステータス色は有色のまま', () {
      for (final p in [MvBuiltinThemes.gray.dark, MvBuiltinThemes.gray.light]) {
        for (final c in [p.danger, p.warning, p.info, p.online]) {
          final channels = [
            (c.r * 255).round(),
            (c.g * 255).round(),
            (c.b * 255).round(),
          ];
          final spread =
              channels.reduce((a, b) => a > b ? a : b) -
              channels.reduce((a, b) => a < b ? a : b);
          expect(spread, greaterThan(40));
        }
      }
    });
  });

  group('MvPalette / buildMvTheme', () {
    test('グリーンダークは従来の MvColors を基準に最小限の調整のみ', () {
      final p = MvBuiltinThemes.green.dark;
      expect(p.background, const Color(0xFF111215));
      expect(p.base, const Color(0xFF15161A));
      expect(p.card, const Color(0xFF1D1F24));
      expect(p.cardRaised, const Color(0xFF22252C));
      expect(p.input, const Color(0xFF24272F));
      expect(p.hover, const Color(0xFF262931));
      expect(p.border, const Color(0xFF2A2D35));
      expect(p.borderStrong, const Color(0xFF343844));
      expect(p.textStrong, const Color(0xFFF3F4F6));
      expect(p.text, const Color(0xFFE5E7EB));
      expect(p.textSoft, const Color(0xFFC4C9D4));
      expect(p.textMuted, const Color(0xFF9CA3AF));
      expect(p.textDim, const Color(0xFF8D93A1));
      expect(p.accent, const Color(0xFF86B300));
      expect(p.accentBright, const Color(0xFFA3D900));
      expect(p.accentGradientEnd, const Color(0xFFB0E010));
      expect(p.accentText, const Color(0xFFC5F028));
      expect(p.accentCode, const Color(0xFFBEE830));
      expect(p.accentSurface, const Color(0xFF263014));
      expect(p.accentSurfaceDeep, const Color(0xFF14180A));
      expect(p.onAccent, const Color(0xFF14180A));
      expect(p.danger, const Color(0xFFF54E6A));
      expect(p.dangerSurface, const Color(0xFF3B1D26));
      expect(p.warning, const Color(0xFFF59E0B));
      expect(p.info, const Color(0xFF38BDF8));
      expect(p.online, const Color(0xFF4ADE80));
      expect(p.idle, const Color(0xFFF59E0B));
      expect(p.shadow, const Color(0x52000000));
    });

    test('buildMvTheme は明暗に応じた ThemeData と拡張を返す', () {
      for (final p in [
        MvBuiltinThemes.green.dark,
        MvBuiltinThemes.green.light,
      ]) {
        final theme = buildMvTheme(p);
        expect(theme.brightness, p.brightness);
        expect(theme.scaffoldBackgroundColor, p.base);
        expect(theme.colorScheme.primary, p.accentBright);
        expect(theme.colorScheme.onPrimary, p.onAccent);
        expect(theme.colorScheme.surface, p.card);
        expect(theme.colorScheme.onSurface, p.text);
        expect(theme.colorScheme.error, p.danger);
        expect(
          theme.appBarTheme.systemOverlayStyle,
          p.brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
        );
        expect(
          theme.textButtonTheme.style?.foregroundColor?.resolve({}),
          p.accentText,
        );
        expect(theme.sliderTheme.thumbColor, p.accentText);
        expect(theme.sliderTheme.thumbShape, isNotNull);
        final ext = theme.extension<MvThemeData>();
        expect(ext, isNotNull);
        expect(ext!.palette, p);
        expect(ext.text.header.color, p.textStrong);
        expect(ext.text.code.color, p.accentCode);
      }
    });

    test('MvThemeData.lerp はパレットと文字スタイルを補間する', () {
      final a = buildMvTheme(MvBuiltinThemes.green.dark)
          .extension<MvThemeData>()!;
      final b = buildMvTheme(MvBuiltinThemes.green.light)
          .extension<MvThemeData>()!;
      final mid = a.lerp(b, 0.5);
      expect(
        mid.palette.accent,
        Color.lerp(a.palette.accent, b.palette.accent, 0.5),
      );
      expect(mid.palette.brightness, Brightness.light);
      expect(a.lerp(b, 0.4).palette.brightness, Brightness.dark);
      final end = a.lerp(b, 1.0);
      expect(end.palette.brightness, Brightness.light);
      expect(end.palette.card, b.palette.card);
      expect(end.text.header.color, b.text.header.color);
      expect(a.copyWith(palette: b.palette).palette, b.palette);
    });
  });
}
