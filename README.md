[English](README_en.md) | 日本語

# Sardry

チャットと常設のボイスルームを備えた [Matrix](https://matrix.org) クライアントです。

- **スペース / サブスペース / ルーム**の構成を Matrix の用語のまま表示します。スペースのサブスペースはカテゴリになり、通常のルームはテキストルーム、通話用のルームはボイスルームとして表示します。
- **ボイスルーム**は MatrixRTC（MSC4143）と LiveKit で動き、Element Call / Element X / Element Web と同じ通話に入れます。
- 通話に参加していなくても、各ボイスルームにいる人がサイドバーに表示されます。
- 見た目は浮遊カードとライムグリーンを使ったダークテーマです。

## 対応プラットフォーム

| プラットフォーム | 対応バージョン | アーキテクチャ | 配布形式 |
|---|---|---|---|
| Linux | Debian 12（bookworm）以降（glibc 2.36 以降） | x86_64 / arm64 | tar.gz / .deb |
| Windows | Windows 10 / 11 | x86_64 | zip |
| Android | Android 11（API 30）以降 | arm64-v8a / x86_64 | APK（F-Droid は arm64-v8a のみ） |

- Linux 版は Debian 12 の環境でビルドしており、glibc 2.36 以降が必要です。`.deb` は Debian 12 以降で利用できます。
- macOS と iOS には対応していません。
- ビルドには Flutter 3.50.3 を使用しています（開発者向けの手順は [docs/development.md](docs/development.md)）。
- ビルドの入手先や更新の通知は [Nightly ビルドと更新の通知](#nightly-ビルドと更新の通知) を参照してください。

### プラットフォームごとの制限

- **Linux / Wayland:** Push-to-Talk のグローバルホットキーは X11（XWayland 含む）でのみ使えます。Wayland ネイティブのウィンドウでは、アプリにフォーカスがある間だけ効きます。
- **Linux / GNOME:** トレイアイコンを表示するには AppIndicator 拡張が必要です（Ubuntu には標準で入っています）。トレイがない環境でウィンドウを閉じると、アプリも終了します。
- **Linux / キーストア:** Secret Service（GNOME Keyring / KWallet）がない環境では、トークンを OS のキーストアに保存しません。
- **Linux / 音声:** PulseAudio または PipeWire が必要です。音声デバイスがない環境では通話に参加できず、エラーが表示されます。
- **Android:** バックグラウンドで通話を続けるため、通話中は通知を常に表示します（フォアグラウンドサービス）。メッセージ通知はアプリが動いている間だけ届きます。プッシュ通知（UnifiedPush / FCM）には未対応です。

## 機能

| 分類 | 内容 |
|---|---|
| ログイン | OAuth 2.0（次世代認証 / MAS、MSC2964・2966）、SSO、パスワード。ホームサーバーは `.well-known` から自動で検出します。 |
| 暗号化 | E2EE（vodozemac）、リカバリーキーの発行と復元、絵文字 SAS による端末の検証、クロス署名 |
| チャット | Markdown、返信、編集、削除、リアクション、添付ファイル（D&D・画像の貼り付け）、スレッド、@メンションの補完、未読とメンションのバッジ、カスタム絵文字（画像パック）の表示 |
| 通話 | ボイスルーム（`org.matrix.msc3417.call`）と通常ルームでの通話、メディアの E2EE、発話中の表示、参加者ごとの音量 |
| 音声 | 入出力デバイスの選択、VAD（入力感度のゲート）、Push-to-Talk（グローバルホットキー）、ノイズ抑制・エコー抑制・自動ゲイン |
| OS 連携 | トレイ常駐（ミュート・切断・終了）、デスクトップ通知、Android のフォアグラウンドサービス（通知からミュート・切断） |
| 更新 | 新しい Nightly ビルドがあれば画面上部で知らせる（[下記](#nightly-ビルドと更新の通知)） |

入力感度（VAD）の動作は [docs/vad.md](docs/vad.md)、互換性のメモは [docs/compatibility.md](docs/compatibility.md) を参照してください。

## 開発

開発環境の準備、各プラットフォームのビルド、テストの実行方法は [docs/development.md](docs/development.md) を参照してください。

## Nightly ビルドと更新の通知

main の最新のコミットからビルドしたテスト版を、GitHub Releases の [`nightly`](https://github.com/sardry-dev/sardry/releases/tag/nightly)（プレリリース）で配布しています。ダウンロードに GitHub のログインは要りません。Nightly は表示名 `Sardry Nightly`、アプリ ID `com.tomadoi.app.sardry.nightly` で、バージョンは `YYYY.MM.DD+<コミット数>` です。

Android の arm64-v8a 向けリリース版と Nightly は、自前の F-Droid リポジトリ `https://sardry-dev.github.io/sardry/repo` からもインストール・更新できます。アプリ ID が異なるため、F-Droid 上では `Sardry` と `Sardry Nightly` の 2 アプリとして表示されます。F-Droid で配布するのは arm64-v8a の最新版のみで、それ以外の ABI（x86_64）や過去のリリース版は GitHub Releases から入手してください。設定と注意点は [docs/fdroid-repo.md](docs/fdroid-repo.md) を参照してください。

Linux 向け Nightly は、tar.gz に加えて `.deb`（amd64 / arm64）も配布しています。パッケージ名は `sardry-nightly` で、`sardry` などほかのチャンネルと並べてインストールできます。

アプリは、Nightly ビルドのときだけ、起動して 20 秒後と、そのあと 6 時間ごとに新しいビルドがあるかを確かめます。PR ビルド（`Sardry Debug`）や開発ビルドは更新の確認も通知もしません。

- 動いているものより新しいビルドがあれば、画面の上部にバナーを出します。「ダウンロードページを開く」で `nightly` のリリースを開きます。
- バナーを閉じると、そのビルドでは知らせません。もっと新しいビルドが出たら、また知らせます。
- 設定の「このアプリについて」で、いまのビルド番号を確かめられます。確認をやめたり、すぐに確かめたりもできます。

CI の仕組みは [docs/development.md](docs/development.md#ci-ワークフロー) を参照してください。

## ライセンス

Sardry は [GNU Affero General Public License v3.0](LICENSE)（AGPL-3.0）で配布しています。

`lib/features/voice/rtc/` の一部は [matrix-js-sdk](https://github.com/matrix-org/matrix-js-sdk)（Apache License 2.0）や [Element Call](https://github.com/element-hq/element-call)（AGPL-3.0-only または商用ライセンス）を Dart に移植・参考にしたコードを含みます。Apache License 2.0 の全文は [LICENSES/Apache-2.0.txt](LICENSES/Apache-2.0.txt)、帰属表示と移植元ファイルの一覧は [NOTICE](NOTICE) を参照してください。
