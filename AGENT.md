# AGENT.md — 開発ルール

このリポジトリで作業するエージェント（人間を含む）向けの運用ルール。

## 基本

- 設計の原本は `docs/design/implementation_plan.md`、UI デザイン案は `docs/design/implementation_plan.svg`。
- **コミットメッセージは日本語**で書く。1 行目は要約（50 文字程度）、空行のあとに必要なら詳細を書く。
- フェーズ（P0〜P6）の区切りごとにコミットする。
- push はリモートが指定された場合だけ行う。

## ビルド環境

- Flutter: `.fvmrc` で固定したバージョン（3.50.2）を使う。FVM があれば `fvm install`（SDK は FVM のキャッシュに入り、`.fvm/flutter_sdk` はそこへの symlink）、なければ `~/sdk/flutter` に同じバージョンを置く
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
