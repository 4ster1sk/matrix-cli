// テーマの共通定数（角丸・余白・フォント）と、新しいテーマ基盤の再エクスポート。
//
// デザイン案: docs/design/implementation_plan.svg
// 色は MvPalette（lib/app/theme/mv_palette.dart）で実行時に切り替え、
// ウィジェットからは context.mvColors / context.mvText で参照する。

import 'package:material_ui/material_ui.dart';

export 'theme/mv_builtin_themes.dart';
export 'theme/mv_palette.dart';
export 'theme/mv_theme.dart';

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
