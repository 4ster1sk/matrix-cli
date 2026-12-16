# テーマと外観設定

設定「外観」で、外観モード（システム / ライト / ダーク）とカラーテーマを選べます。既定はシステム追従 + グリーンです。

## パレットと ThemeExtension

- 色は `MvPalette`（`lib/app/theme/mv_palette.dart`）の 28 トークンで管理します。
  - 面: `background` `base` `card` `cardRaised` `input` `hover` `border` `borderStrong`
  - テキスト: `textStrong` `text` `textSoft` `textMuted` `textDim`
  - アクセント: `accent` `accentBright` `accentGradientEnd` `accentText` `accentCode` `accentSurface` `accentSurfaceDeep` `onAccent`
  - ステータス: `danger` `dangerSurface` `warning` `info` `online` `idle`
  - 効果: `shadow`（`#AARRGGBB` 可）
- `buildMvTheme(palette)` が `ThemeData` と `MvThemeData`（`ThemeExtension`）を生成します。ウィジェットからは `context.mvColors` / `context.mvText` で参照します。
- 組み込みテーマは `builtin.green`（既定）/ `builtin.pink` / `builtin.blue` / `builtin.orange` / `builtin.purple` / `builtin.gray` の 6 種で、各テーマがダーク・ライト両方のパレットを持ちます（`lib/app/theme/mv_builtin_themes.dart`）。

## テーマ定義 JSON

```json
{
  "schema": "niboshi.theme",
  "version": 1,
  "id": "custom-sakura-1a2b3c",
  "name": "夜桜",
  "palettes": {
    "dark": { "background": "#151114", "...": "全 28 トークン" },
    "light": { "background": "#F4EEF1", "...": "全 28 トークン" }
  }
}
```

- 色は `#RRGGBB` または `#AARRGGBB`。
- `id` は `^[a-z0-9][a-z0-9._-]{0,63}$`、`name` は 1〜40 文字。
- 未知キーは無視し、必須キーの欠落・型不正・色形式不正はエラーにします。
- 書き出しファイル名は `niboshi-theme-<id>.json`（1 ファイル 1 テーマ）。読み込み時に組み込み ID（`builtin.*`）は `custom-<name>` に変換し、既存のカスタムテーマと衝突する場合は `-2`, `-3` … の連番で自動採番して、既存テーマを上書きしません。

## 保存と編集

- 設定は `SharedPreferences` の `theme_settings.v1` に JSON で保存します（`ThemeSettingsNotifier`、`lib/app/theme/theme_settings.dart`）。
- カスタムテーマは設定「外観」のカスタムテーマ節から新規作成・編集・複製・削除・JSON 書き出し・読み込みができます。
- エディタ（`lib/app/theme/theme_editor_page.dart`）ではテーマ名、ダーク / ライトのタブ、主要 5 色と全 28 トークン、コントラスト警告、ライブプレビューを扱います。色はスウォッチをタップして `flutter_colorpicker` の `ColorPicker` を開いて編集します。エディタ行の hex 入力欄は削除済みで、ピッカーにも hex 入力はありません（`hexInputBar: false`）。`shadow` のみ alpha スライダーを有効にし、それ以外のトークンは不透明に固定します。プリセットからの選択にも対応しています。
- 「もう一方から生成」は `deriveOtherPalette`（`lib/app/theme/theme_generate.dart`）で HSL の明度反転とアクセント調整を決定的に行います。
- ファイル入出力は `ThemeFileService` / `ThemeFilePicker`（`lib/app/theme/theme_file.dart`）に分離し、`file_picker` を利用します。
