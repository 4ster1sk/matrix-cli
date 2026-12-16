// テーマの色トークン（MvPalette）と文字スタイル（MvTypography）、
// テーマ定義の JSON 変換・検証。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart' show MvFonts;

/// 色トークンのキー一覧（JSON のキー順もこの順で固定する）。
const mvPaletteTokenKeys = <String>[
  'background',
  'base',
  'card',
  'cardRaised',
  'input',
  'hover',
  'border',
  'borderStrong',
  'textStrong',
  'text',
  'textSoft',
  'textMuted',
  'textDim',
  'accent',
  'accentBright',
  'accentGradientEnd',
  'accentText',
  'accentCode',
  'accentSurface',
  'accentSurfaceDeep',
  'onAccent',
  'danger',
  'dangerSurface',
  'warning',
  'info',
  'online',
  'idle',
  'shadow',
];

/// `#RRGGBB` または `#AARRGGBB`（Flutter の `Color(0xAARRGGBB)` と同じ桁順）。
final _hexColorPattern = RegExp(r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

/// テーマ ID の形式。
final mvThemeIdPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

/// テーマ定義・パレット検証エラーの種類。
enum MvThemeValidationKind {
  structure,
  schema,
  version,
  id,
  name,
  missingToken,
  invalidColor,
}

/// 検証エラー。既存の `FormatException` としても扱える。
class MvThemeValidationException implements FormatException {
  const MvThemeValidationException(
    this.kind,
    this.message, {
    this.field,
    this.source,
    this.offset,
  });

  final MvThemeValidationKind kind;
  final String? field;

  @override
  final String message;

  @override
  final Object? source;

  @override
  final int? offset;

  @override
  String toString() => 'FormatException: $message';
}

/// テーマ定義 JSON の色文字列を [Color] に変換する。
///
/// 形式が不正な場合は [FormatException] を投げる。
Color parseMvColor(String value) {
  if (!_hexColorPattern.hasMatch(value)) {
    throw MvThemeValidationException(
      MvThemeValidationKind.invalidColor,
      'invalid color "$value": expected #RRGGBB or #AARRGGBB',
    );
  }
  final hex = value.substring(1);
  final argb = hex.length == 6 ? 'FF$hex' : hex;
  return Color(int.parse(argb, radix: 16));
}

/// [Color] を JSON 用の色文字列に変換する。
///
/// 不透明なら `#RRGGBB`、半透明なら `#AARRGGBB` にする。
String formatMvColor(Color color) {
  final argb = color.toARGB32();
  final alpha = (argb >> 24) & 0xFF;
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  if (alpha == 0xFF) return '#$rgb';
  final a = alpha.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#$a$rgb';
}

/// WCAG 2.x の相対輝度（sRGB）。
double relativeLuminance(Color color) {
  double channel(double c) =>
      c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  final r = channel(color.r);
  final g = channel(color.g);
  final b = channel(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// 2 色のコントラスト比（1.0〜21.0）。WCAG 2.x 準拠。
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// テーマの色パレット（28 トークン）。
@immutable
class MvPalette {
  const MvPalette({
    required this.brightness,
    required this.background,
    required this.base,
    required this.card,
    required this.cardRaised,
    required this.input,
    required this.hover,
    required this.border,
    required this.borderStrong,
    required this.textStrong,
    required this.text,
    required this.textSoft,
    required this.textMuted,
    required this.textDim,
    required this.accent,
    required this.accentBright,
    required this.accentGradientEnd,
    required this.accentText,
    required this.accentCode,
    required this.accentSurface,
    required this.accentSurfaceDeep,
    required this.onAccent,
    required this.danger,
    required this.dangerSurface,
    required this.warning,
    required this.info,
    required this.online,
    required this.idle,
    required this.shadow,
  });

  /// JSON の 1 パレットから生成する。欠落・型不正・色形式不正は [FormatException]。
  factory MvPalette.fromJson(
    Map<String, Object?> json, {
    required Brightness brightness,
  }) {
    Color read(String key) {
      if (!json.containsKey(key)) {
        throw MvThemeValidationException(
          MvThemeValidationKind.missingToken,
          'MvPalette: missing key "$key"',
          field: key,
        );
      }
      final raw = json[key];
      if (raw is! String) {
        throw MvThemeValidationException(
          MvThemeValidationKind.invalidColor,
          'MvPalette: "$key" must be a color string',
          field: key,
        );
      }
      try {
        return parseMvColor(raw);
      } on FormatException catch (e) {
        throw MvThemeValidationException(
          MvThemeValidationKind.invalidColor,
          'MvPalette: "$key": ${e.message}',
          field: key,
        );
      }
    }

    return MvPalette(
      brightness: brightness,
      background: read('background'),
      base: read('base'),
      card: read('card'),
      cardRaised: read('cardRaised'),
      input: read('input'),
      hover: read('hover'),
      border: read('border'),
      borderStrong: read('borderStrong'),
      textStrong: read('textStrong'),
      text: read('text'),
      textSoft: read('textSoft'),
      textMuted: read('textMuted'),
      textDim: read('textDim'),
      accent: read('accent'),
      accentBright: read('accentBright'),
      accentGradientEnd: read('accentGradientEnd'),
      accentText: read('accentText'),
      accentCode: read('accentCode'),
      accentSurface: read('accentSurface'),
      accentSurfaceDeep: read('accentSurfaceDeep'),
      onAccent: read('onAccent'),
      danger: read('danger'),
      dangerSurface: read('dangerSurface'),
      warning: read('warning'),
      info: read('info'),
      online: read('online'),
      idle: read('idle'),
      shadow: read('shadow'),
    );
  }

  final Brightness brightness;

  // 面
  final Color background;
  final Color base;
  final Color card;
  final Color cardRaised;
  final Color input;
  final Color hover;
  final Color border;
  final Color borderStrong;

  // テキスト
  final Color textStrong;
  final Color text;
  final Color textSoft;
  final Color textMuted;
  final Color textDim;

  // アクセント
  final Color accent;
  final Color accentBright;
  final Color accentGradientEnd;
  final Color accentText;
  final Color accentCode;
  final Color accentSurface;
  final Color accentSurfaceDeep;
  final Color onAccent;

  // ステータス
  final Color danger;
  final Color dangerSurface;
  final Color warning;
  final Color info;
  final Color online;
  final Color idle;

  // 効果
  final Color shadow;

  /// JSON の 1 パレット（28 色、`#RRGGBB` / `#AARRGGBB`）。
  Map<String, Object?> toJson() => {
    'background': formatMvColor(background),
    'base': formatMvColor(base),
    'card': formatMvColor(card),
    'cardRaised': formatMvColor(cardRaised),
    'input': formatMvColor(input),
    'hover': formatMvColor(hover),
    'border': formatMvColor(border),
    'borderStrong': formatMvColor(borderStrong),
    'textStrong': formatMvColor(textStrong),
    'text': formatMvColor(text),
    'textSoft': formatMvColor(textSoft),
    'textMuted': formatMvColor(textMuted),
    'textDim': formatMvColor(textDim),
    'accent': formatMvColor(accent),
    'accentBright': formatMvColor(accentBright),
    'accentGradientEnd': formatMvColor(accentGradientEnd),
    'accentText': formatMvColor(accentText),
    'accentCode': formatMvColor(accentCode),
    'accentSurface': formatMvColor(accentSurface),
    'accentSurfaceDeep': formatMvColor(accentSurfaceDeep),
    'onAccent': formatMvColor(onAccent),
    'danger': formatMvColor(danger),
    'dangerSurface': formatMvColor(dangerSurface),
    'warning': formatMvColor(warning),
    'info': formatMvColor(info),
    'online': formatMvColor(online),
    'idle': formatMvColor(idle),
    'shadow': formatMvColor(shadow),
  };

  /// アクセントのグラデーション（ロゴ・主要ボタン）。
  LinearGradient get accentGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, accentGradientEnd],
  );

  /// VAD レベルメーター用（アクセント → 警告 → 危険）。
  LinearGradient get meterGradient => LinearGradient(
    colors: [accent, accentGradientEnd, warning, danger],
    stops: const [0, 0.68, 0.86, 1],
  );

  /// アバターのフォールバック色（ユーザー ID のハッシュで選ぶ）。
  /// ダーク・ライトどちらでも使える固定 8 色。
  static const avatarPalette = [
    Color(0xFF38BDF8),
    Color(0xFFF59E0B),
    Color(0xFFC084FC),
    Color(0xFF2DD4BF),
    Color(0xFFFB7185),
    Color(0xFFA3D900),
    Color(0xFF60A5FA),
    Color(0xFFFBBF24),
  ];

  static Color avatarColorFor(String seed) {
    var h = 0;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return avatarPalette[h % avatarPalette.length];
  }

  MvPalette copyWith({
    Brightness? brightness,
    Color? background,
    Color? base,
    Color? card,
    Color? cardRaised,
    Color? input,
    Color? hover,
    Color? border,
    Color? borderStrong,
    Color? textStrong,
    Color? text,
    Color? textSoft,
    Color? textMuted,
    Color? textDim,
    Color? accent,
    Color? accentBright,
    Color? accentGradientEnd,
    Color? accentText,
    Color? accentCode,
    Color? accentSurface,
    Color? accentSurfaceDeep,
    Color? onAccent,
    Color? danger,
    Color? dangerSurface,
    Color? warning,
    Color? info,
    Color? online,
    Color? idle,
    Color? shadow,
  }) => MvPalette(
    brightness: brightness ?? this.brightness,
    background: background ?? this.background,
    base: base ?? this.base,
    card: card ?? this.card,
    cardRaised: cardRaised ?? this.cardRaised,
    input: input ?? this.input,
    hover: hover ?? this.hover,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    textStrong: textStrong ?? this.textStrong,
    text: text ?? this.text,
    textSoft: textSoft ?? this.textSoft,
    textMuted: textMuted ?? this.textMuted,
    textDim: textDim ?? this.textDim,
    accent: accent ?? this.accent,
    accentBright: accentBright ?? this.accentBright,
    accentGradientEnd: accentGradientEnd ?? this.accentGradientEnd,
    accentText: accentText ?? this.accentText,
    accentCode: accentCode ?? this.accentCode,
    accentSurface: accentSurface ?? this.accentSurface,
    accentSurfaceDeep: accentSurfaceDeep ?? this.accentSurfaceDeep,
    onAccent: onAccent ?? this.onAccent,
    danger: danger ?? this.danger,
    dangerSurface: dangerSurface ?? this.dangerSurface,
    warning: warning ?? this.warning,
    info: info ?? this.info,
    online: online ?? this.online,
    idle: idle ?? this.idle,
    shadow: shadow ?? this.shadow,
  );

  static MvPalette lerp(MvPalette a, MvPalette b, double t) {
    Color c(Color x, Color y) => Color.lerp(x, y, t) ?? y;
    return MvPalette(
      brightness: t < 0.5 ? a.brightness : b.brightness,
      background: c(a.background, b.background),
      base: c(a.base, b.base),
      card: c(a.card, b.card),
      cardRaised: c(a.cardRaised, b.cardRaised),
      input: c(a.input, b.input),
      hover: c(a.hover, b.hover),
      border: c(a.border, b.border),
      borderStrong: c(a.borderStrong, b.borderStrong),
      textStrong: c(a.textStrong, b.textStrong),
      text: c(a.text, b.text),
      textSoft: c(a.textSoft, b.textSoft),
      textMuted: c(a.textMuted, b.textMuted),
      textDim: c(a.textDim, b.textDim),
      accent: c(a.accent, b.accent),
      accentBright: c(a.accentBright, b.accentBright),
      accentGradientEnd: c(a.accentGradientEnd, b.accentGradientEnd),
      accentText: c(a.accentText, b.accentText),
      accentCode: c(a.accentCode, b.accentCode),
      accentSurface: c(a.accentSurface, b.accentSurface),
      accentSurfaceDeep: c(a.accentSurfaceDeep, b.accentSurfaceDeep),
      onAccent: c(a.onAccent, b.onAccent),
      danger: c(a.danger, b.danger),
      dangerSurface: c(a.dangerSurface, b.dangerSurface),
      warning: c(a.warning, b.warning),
      info: c(a.info, b.info),
      online: c(a.online, b.online),
      idle: c(a.idle, b.idle),
      shadow: c(a.shadow, b.shadow),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MvPalette &&
          brightness == other.brightness &&
          background == other.background &&
          base == other.base &&
          card == other.card &&
          cardRaised == other.cardRaised &&
          input == other.input &&
          hover == other.hover &&
          border == other.border &&
          borderStrong == other.borderStrong &&
          textStrong == other.textStrong &&
          text == other.text &&
          textSoft == other.textSoft &&
          textMuted == other.textMuted &&
          textDim == other.textDim &&
          accent == other.accent &&
          accentBright == other.accentBright &&
          accentGradientEnd == other.accentGradientEnd &&
          accentText == other.accentText &&
          accentCode == other.accentCode &&
          accentSurface == other.accentSurface &&
          accentSurfaceDeep == other.accentSurfaceDeep &&
          onAccent == other.onAccent &&
          danger == other.danger &&
          dangerSurface == other.dangerSurface &&
          warning == other.warning &&
          info == other.info &&
          online == other.online &&
          idle == other.idle &&
          shadow == other.shadow;

  @override
  int get hashCode => Object.hashAll([
    brightness,
    background,
    base,
    card,
    cardRaised,
    input,
    hover,
    border,
    borderStrong,
    textStrong,
    text,
    textSoft,
    textMuted,
    textDim,
    accent,
    accentBright,
    accentGradientEnd,
    accentText,
    accentCode,
    accentSurface,
    accentSurfaceDeep,
    onAccent,
    danger,
    dangerSurface,
    warning,
    info,
    online,
    idle,
    shadow,
  ]);
}

/// パレットから生成する文字スタイル（旧 MvText）。
@immutable
class MvTypography {
  factory MvTypography(MvPalette p) => MvTypography._raw(
    header: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: p.textStrong,
    ),
    category: TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      color: p.textDim,
      letterSpacing: 0.5,
    ),
    channel: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: p.textMuted,
    ),
    user: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: p.textStrong,
    ),
    message: TextStyle(fontSize: 14, color: p.text, height: 1.5),
    time: TextStyle(fontSize: 10.5, color: p.textDim),
    dim: TextStyle(fontSize: 11, color: p.textMuted),
    section: TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      color: p.textStrong,
    ),
    handle: MvFonts.monoStyle.copyWith(fontSize: 10.5, color: p.textDim),
    code: MvFonts.monoStyle.copyWith(fontSize: 11, color: p.accentCode),
  );

  const MvTypography._raw({
    required this.header,
    required this.category,
    required this.channel,
    required this.user,
    required this.message,
    required this.time,
    required this.dim,
    required this.section,
    required this.handle,
    required this.code,
  });
  final TextStyle header;
  final TextStyle category;
  final TextStyle channel;
  final TextStyle user;
  final TextStyle message;
  final TextStyle time;
  final TextStyle dim;
  final TextStyle section;
  final TextStyle handle;
  final TextStyle code;

  static MvTypography lerp(MvTypography a, MvTypography b, double t) =>
      MvTypography._raw(
        header: TextStyle.lerp(a.header, b.header, t) ?? b.header,
        category: TextStyle.lerp(a.category, b.category, t) ?? b.category,
        channel: TextStyle.lerp(a.channel, b.channel, t) ?? b.channel,
        user: TextStyle.lerp(a.user, b.user, t) ?? b.user,
        message: TextStyle.lerp(a.message, b.message, t) ?? b.message,
        time: TextStyle.lerp(a.time, b.time, t) ?? b.time,
        dim: TextStyle.lerp(a.dim, b.dim, t) ?? b.dim,
        section: TextStyle.lerp(a.section, b.section, t) ?? b.section,
        handle: TextStyle.lerp(a.handle, b.handle, t) ?? b.handle,
        code: TextStyle.lerp(a.code, b.code, t) ?? b.code,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MvTypography &&
          header == other.header &&
          category == other.category &&
          channel == other.channel &&
          user == other.user &&
          message == other.message &&
          time == other.time &&
          dim == other.dim &&
          section == other.section &&
          handle == other.handle &&
          code == other.code;

  @override
  int get hashCode => Object.hash(
    header,
    category,
    channel,
    user,
    message,
    time,
    dim,
    section,
    handle,
    code,
  );
}

/// 1 テーマの定義（ダーク・ライト両方のパレット）。
@immutable
class MvThemeDefinition {
  const MvThemeDefinition({
    required this.id,
    required this.name,
    required this.dark,
    required this.light,
  });

  static const schema = 'niboshi.theme';
  static const version = 1;

  /// テーマ定義 JSON を検証して読み込む。
  ///
  /// schema / version / id / name / palettes の欠落・不正は [FormatException]。
  /// 未知のキーは将来拡張用として無視する。
  factory MvThemeDefinition.fromJson(Map<String, Object?> json) {
    final schemaValue = json['schema'];
    if (schemaValue != schema) {
      throw MvThemeValidationException(
        MvThemeValidationKind.schema,
        'MvThemeDefinition: unsupported schema "$schemaValue" (expected "$schema")',
      );
    }
    final versionValue = json['version'];
    if (versionValue != version) {
      throw MvThemeValidationException(
        MvThemeValidationKind.version,
        'MvThemeDefinition: unsupported version "$versionValue" (expected $version)',
      );
    }
    final idValue = json['id'];
    if (idValue is! String || !mvThemeIdPattern.hasMatch(idValue)) {
      throw MvThemeValidationException(
        MvThemeValidationKind.id,
        'MvThemeDefinition: invalid id "$idValue"',
      );
    }
    final nameValue = json['name'];
    if (nameValue is! String ||
        nameValue.trim().isEmpty ||
        nameValue.runes.length > 40) {
      throw const MvThemeValidationException(
        MvThemeValidationKind.name,
        'MvThemeDefinition: invalid name (must be 1-40 characters)',
      );
    }
    final palettesValue = json['palettes'];
    if (palettesValue is! Map) {
      throw const MvThemeValidationException(
        MvThemeValidationKind.structure,
        'MvThemeDefinition: "palettes" must be an object',
      );
    }
    final palettes = _stringKeyedMap(
      palettesValue,
      'MvThemeDefinition.palettes',
    );
    final darkValue = palettes['dark'];
    if (darkValue is! Map) {
      throw const MvThemeValidationException(
        MvThemeValidationKind.structure,
        'MvThemeDefinition: missing "palettes.dark"',
      );
    }
    final lightValue = palettes['light'];
    if (lightValue is! Map) {
      throw const MvThemeValidationException(
        MvThemeValidationKind.structure,
        'MvThemeDefinition: missing "palettes.light"',
      );
    }
    return MvThemeDefinition(
      id: idValue,
      name: nameValue,
      dark: MvPalette.fromJson(
        _stringKeyedMap(darkValue, 'MvThemeDefinition.palettes.dark'),
        brightness: Brightness.dark,
      ),
      light: MvPalette.fromJson(
        _stringKeyedMap(lightValue, 'MvThemeDefinition.palettes.light'),
        brightness: Brightness.light,
      ),
    );
  }

  final String id;
  final String name;
  final MvPalette dark;
  final MvPalette light;

  bool get isBuiltin => id.startsWith('builtin.');

  MvThemeDefinition copyWith({
    String? id,
    String? name,
    MvPalette? dark,
    MvPalette? light,
  }) => MvThemeDefinition(
    id: id ?? this.id,
    name: name ?? this.name,
    dark: dark ?? this.dark,
    light: light ?? this.light,
  );

  Map<String, Object?> toJson() => {
    'schema': schema,
    'version': version,
    'id': id,
    'name': name,
    'palettes': {'dark': dark.toJson(), 'light': light.toJson()},
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MvThemeDefinition &&
          id == other.id &&
          name == other.name &&
          dark == other.dark &&
          light == other.light;

  @override
  int get hashCode => Object.hash(id, name, dark, light);
}

Map<String, Object?> _stringKeyedMap(Map<Object?, Object?> raw, String name) {
  final out = <String, Object?>{};
  raw.forEach((key, value) {
    if (key is! String) {
      throw MvThemeValidationException(
        MvThemeValidationKind.structure,
        '$name: keys must be strings',
      );
    }
    out[key] = value;
  });
  return out;
}
