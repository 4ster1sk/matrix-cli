# AGENT.md — 開発ルール

このリポジトリで作業するエージェント（人間を含む）向けの運用ルール。

## 基本

- 設計の原本は `docs/design/implementation_plan.md`、UI デザイン案は `docs/design/implementation_plan.svg`。
- **コミットメッセージは日本語**で書く。1 行目は要約（50 文字程度）、空行のあとに必要なら詳細を書く。
- **コミットする前に必ず `dart format` を実行する**。追跡対象の Dart ファイル全体を整形し（`git ls-files -z -- '*.dart' | xargs -0 -r dart format`）、整形差分も同じコミットに含める。FVM 環境では `dart` を `fvm dart` に読み替える。
- フェーズ（P0〜P6）の区切りごとにコミットする。
- push はリモートが指定された場合だけ行う。

## ビルド環境

- Flutter: `.fvmrc` で固定したバージョン（3.50.3）を使う。FVM があれば `fvm install`（SDK は FVM のキャッシュに入り、`.fvm/flutter_sdk` はそこへの symlink）、なければ `~/sdk/flutter` に同じバージョンを置く
- Rust: rustup（`flutter_vodozemac` のビルドに必要）
- Android SDK: `~/sdk/android`

```bash
# FVM を使わない環境（~/sdk/flutter）では先に PATH を通す
export PATH="$HOME/sdk/flutter/bin:$HOME/.cargo/bin:$PATH"
flutter analyze
flutter test
xvfb-run -a flutter test integration_test -d linux
flutter build linux --release
```

FVM を使う環境では、先に `fvm install` を実行し、`flutter` を `fvm flutter`（または `.fvm/flutter_sdk/bin/flutter`）に読み替える。

Linux のビルドが CMake のキャッシュ（`Permission denied: /usr/local/...` など）で失敗したら、`build/linux` を消してからビルドし直す。

## コードの配置

| ディレクトリ | 内容 |
|---|---|
| `lib/app/` | テーマ、ルーティング、レスポンシブシェル |
| `lib/core/` | `Client` の生成、保存領域、ログ |
| `lib/features/auth/` | ログイン（OAuth 2.0 / SSO / パスワード） |
| `lib/features/e2ee/` | クロス署名、リカバリーキー、デバイス検証 |
| `lib/features/spaces/` | スペース → カテゴリ → チャンネルへの変換 |
| `lib/features/shell/` | サーバーレール、チャンネルサイドバー、メンバー一覧、通話ステータス |
| `lib/features/chat/` | タイムライン、コンポーザ、リアクション、スレッド |
| `lib/features/voice/rtc/` | MatrixRTC（Element Call 互換）の自前実装。Flutter に依存しない純粋な Dart にする |
| `lib/features/voice/` | 通話の制御、音声設定、VAD、PTT、通話画面 |
| `lib/platform/` | トレイ、通知、Android のフォアグラウンドサービス、ウィンドウ状態 |

## 実装上の約束

- 状態管理は Riverpod 3（`Notifier` / `Provider` / `StreamProvider`）。legacy の `StateProvider` は使わない。
- Material は Flutter 3.50 から `package:material_ui/material_ui.dart` を import する。
- 色・角丸・余白は `lib/app/theme.dart` の `MvColors` / `MvRadius` を使い、ハードコードしない。
- MatrixRTC 層は matrix SDK の VoIP モジュール（`com.famedly.call.member`）を**使わない**。
  Element Call と互換のある `org.matrix.msc3401.call.member` を使う。
- テストしやすいように、ロジック（ツリー変換、メッセージのグループ化、VAD、メンバーシップ解析）は純粋関数またはクラスに切り出す。

## 多言語化（l10n）

UI に表示する文言はハードコードせず、`flutter_localizations` + `gen-l10n`（ARB）で管理する。

- テンプレートは `lib/l10n/app_ja.arb`。生成コードは `lib/l10n/generated/` に出力し、**コミットする**。生成物は手編集しない。
  - 設定は `l10n.yaml`（`output-dir: lib/l10n/generated`、non-synthetic）。Flutter 3.50 では `synthetic-package` は使わない。
- Widget では `context.l10n.<key>`（`lib/app/l10n.dart` の拡張）を使う。
- 純粋関数・モデルは `AppLocalizations` を引数に取る。状態ホルダや OS 連携層（トレイ・通知・Android FGS）は `AppLocalizations Function()` を受け取り、MaterialApp の外からは `appLocalizationsProvider` を使う。
- キーは lowerCamelCase の `<domain><Component><Role>`（例: `commonCancel`, `settingsLanguageTitle`, `voiceStatusConnected`）。プレースホルダを持つキーには `@key` の `description` と `placeholders`（`type`）を必ず書く。
- 文言を追加・変更したら `flutter gen-l10n` を実行し、`lib/l10n/generated/` と `lib/l10n/untranslated.json` の差分もコミットする。
- デバッグログ（`log(...).info/warning/fine`）、コメント、開発者向けの診断用 `StateError` は翻訳しない。
- Matrix SDK のシステムイベント文言（`MatrixDefaultLocalizations`）は置き換えない。
- `lib/features/voice/rtc/` は Flutter 非依存を保つため、ユーザー向け文言を直接持たせない。例外にエラーコードを持たせ、`formatVoiceError` など UI 側で `AppLocalizations` に変換する。
- 言語を追加するときは `lib/l10n/app_xx.arb` を追加して `flutter gen-l10n` する。設定画面の言語一覧は `AppLocalizations.supportedLocales` から自動で増える。
- Widget テストで l10n が必要な場合は、`MaterialApp` に `localizationsDelegates` / `supportedLocales` / `locale` を渡し、文言は `lookupAppLocalizations(const Locale('ja'))` で取得する。

```bash
flutter gen-l10n
flutter analyze
flutter test
```
