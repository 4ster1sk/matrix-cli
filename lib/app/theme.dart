// Misskey 風ダークテーマ（Discord の 4 カラム構造に載せる）。
//
// デザイン案: docs/design/implementation_plan.svg
// 色・角丸・余白はここで一元管理し、ウィジェット側でハードコードしない。

import 'package:material_ui/material_ui.dart';

/// カラーパレット。
abstract final class MvColors {
  // 下地とカード
  static const background = Color(0xFF111215); // ウィンドウの最下地
  static const base = Color(0xFF15161A); // 下地
  static const card = Color(0xFF1D1F24); // 浮遊角丸カード
  static const cardRaised = Color(0xFF22252C); // カード内のパネル
  static const input = Color(0xFF24272F); // 入力欄・ハイライト
  static const hover = Color(0xFF262931); // ホバー
  static const border = Color(0xFF2A2D35);
  static const borderStrong = Color(0xFF343844);

  // テキスト
  static const textStrong = Color(0xFFF3F4F6);
  static const text = Color(0xFFE5E7EB);
  static const textSoft = Color(0xFFC4C9D4);
  static const textMuted = Color(0xFF9CA3AF);
  static const textDim = Color(0xFF8B92A0);

  // アクセント（ライムグリーン）
  static const accent = Color(0xFF86B300);
  static const accentBright = Color(0xFFA3D900);
  static const accentText = Color(0xFFC5F028); // 選択中チャンネル名
  static const accentCode = Color(0xFFBEE830); // コード・ハンドル
  static const accentSurface = Color(0xFF263014); // アクセントの薄い面
  static const accentSurfaceDeep = Color(0xFF14180A);
  static const onAccent = Color(0xFF14180A); // アクセント上の文字

  // ステータス
  static const danger = Color(0xFFF43F5E);
  static const dangerSurface = Color(0xFF3B1D26);
  static const warning = Color(0xFFF59E0B);
  static const info = Color(0xFF38BDF8);
  static const online = Color(0xFF4ADE80);
  static const idle = Color(0xFFF59E0B);

  static const accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, Color(0xFFB0E010)],
  );

  /// VAD レベルメーター用（ライム → 黄 → 赤）。
  static const meterGradient = LinearGradient(
    colors: [accent, Color(0xFFB4E318), warning, danger],
    stops: [0, 0.68, 0.86, 1],
  );

  /// アバターのフォールバック色（ユーザー ID のハッシュで選ぶ）。
  static const avatarPalette = [
    info,
    warning,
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
}

/// 角丸。
abstract final class MvRadius {
  static const sm = Radius.circular(8);
  static const md = Radius.circular(10);
  static const lg = Radius.circular(12);
  static const xl = Radius.circular(14);
  static const card = Radius.circular(16);
  static const pill = Radius.circular(999);

  static const brSm = BorderRadius.all(sm);
  static const brMd = BorderRadius.all(md);
  static const brLg = BorderRadius.all(lg);
  static const brXl = BorderRadius.all(xl);
  static const brCard = BorderRadius.all(card);
  static const brPill = BorderRadius.all(pill);
}

/// 余白とレイアウト寸法。
abstract final class MvSize {
  static const gap = 8.0;
  static const serverRail = 72.0;
  static const channelSidebar = 240.0;
  static const memberList = 240.0;
  static const voiceChatPane = 360.0;
  static const voiceChatPaneMin = 280.0;
  static const voiceChatPaneMax = 520.0;
  static const voiceMainMin = 360.0;
  static const desktopBreakpoint = 1000.0;
}

/// フォント。OS のフォントを順に試す（アプリには同梱しない）。
abstract final class MvFonts {
  static const sans = 'Noto Sans CJK JP';
  static const sansFallback = [
    'Noto Sans JP',
    'Hiragino Sans',
    'Yu Gothic UI',
    'Meiryo',
    'Droid Sans Fallback',
    // 絵文字（OS ごとのカラー絵文字フォント）
    'Noto Color Emoji',
    'Segoe UI Emoji',
    'Apple Color Emoji',
    'sans-serif',
  ];
  static const mono = 'JetBrains Mono';
  static const monoFallback = [
    'Fira Code',
    'Consolas',
    'DejaVu Sans Mono',
    'monospace',
    ...sansFallback,
  ];

  static const TextStyle monoStyle = TextStyle(
    fontFamily: mono,
    fontFamilyFallback: monoFallback,
  );
}

/// よく使う文字スタイル。
abstract final class MvText {
  static const header = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    color: MvColors.textStrong,
  );
  static const category = TextStyle(
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    color: MvColors.textDim,
    letterSpacing: 0.5,
  );
  static const channel = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: MvColors.textMuted,
  );
  static const user = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: MvColors.textStrong,
  );
  static const message = TextStyle(
    fontSize: 14,
    color: MvColors.text,
    height: 1.5,
  );
  static const time = TextStyle(fontSize: 10.5, color: MvColors.textDim);
  static const dim = TextStyle(fontSize: 11, color: MvColors.textMuted);
  static const section = TextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w700,
    color: MvColors.textStrong,
  );
  static final handle = MvFonts.monoStyle.copyWith(
    fontSize: 10.5,
    color: MvColors.textDim,
  );
  static final code = MvFonts.monoStyle.copyWith(
    fontSize: 11,
    color: MvColors.accentCode,
  );
}

ThemeData buildMvTheme() {
  const scheme = ColorScheme.dark(
    primary: MvColors.accentBright,
    onPrimary: MvColors.onAccent,
    secondary: MvColors.accent,
    onSecondary: MvColors.onAccent,
    surface: MvColors.card,
    onSurface: MvColors.text,
    surfaceContainerLowest: MvColors.background,
    surfaceContainerLow: MvColors.base,
    surfaceContainer: MvColors.card,
    surfaceContainerHigh: MvColors.cardRaised,
    surfaceContainerHighest: MvColors.input,
    error: MvColors.danger,
    onError: Colors.white,
    outline: MvColors.borderStrong,
    outlineVariant: MvColors.border,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: MvFonts.sans,
    fontFamilyFallback: MvFonts.sansFallback,
    scaffoldBackgroundColor: MvColors.base,
    canvasColor: MvColors.base,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.compact,
  );

  OutlineInputBorder inputBorder(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: MvRadius.brLg,
    borderSide: BorderSide(color: c, width: w),
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: MvColors.text,
      displayColor: MvColors.textStrong,
    ),
    dividerTheme: const DividerThemeData(
      color: MvColors.border,
      thickness: 1,
      space: 1,
    ),
    cardTheme: const CardThemeData(
      color: MvColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: MvRadius.brCard),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MvColors.input,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: const TextStyle(color: MvColors.textDim),
      labelStyle: const TextStyle(color: MvColors.textMuted),
      border: inputBorder(MvColors.border),
      enabledBorder: inputBorder(MvColors.border),
      focusedBorder: inputBorder(MvColors.accent, 1.5),
      errorBorder: inputBorder(MvColors.danger),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: MvColors.accentBright,
        foregroundColor: MvColors.onAccent,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: MvColors.text,
        side: const BorderSide(color: MvColors.borderStrong),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: MvColors.accentBright,
        shape: const StadiumBorder(),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: MvColors.textMuted),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: MvColors.input,
        borderRadius: MvRadius.brSm,
      ),
      textStyle: TextStyle(color: MvColors.text, fontSize: 12),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: MvColors.cardRaised,
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brLg,
        side: BorderSide(color: MvColors.border),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: MvColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brCard,
        side: BorderSide(color: MvColors.border),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: MvColors.cardRaised,
      contentTextStyle: TextStyle(color: MvColors.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: MvRadius.brLg),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Colors.white
            : MvColors.textMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? MvColors.accentBright
            : MvColors.input,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: MvColors.accentBright,
      inactiveTrackColor: MvColors.input,
      thumbColor: Colors.white,
      overlayColor: Color(0x3386B300),
      trackHeight: 6,
    ),
    scrollbarTheme: const ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(MvColors.borderStrong),
      radius: MvRadius.pill,
      thickness: WidgetStatePropertyAll(6),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: MvColors.accentBright,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? MvColors.accentBright : null,
      ),
      checkColor: const WidgetStatePropertyAll(MvColors.onAccent),
      side: const BorderSide(color: MvColors.textMuted, width: 1.5),
    ),
  );
}
