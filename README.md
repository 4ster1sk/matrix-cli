# Matrix Voice（niboshi）

Discord 風の操作感で使える [Matrix](https://matrix.org) クライアントです。チャットと常設のボイスチャンネルを備えています。
Flutter で書かれ、Linux・Windows・Android で動きます。

- **スペース = サーバー、ルーム = チャンネル**として表示します。スペースのサブスペースはカテゴリになります。
- **ボイスチャンネル**は MatrixRTC（MSC4143）と LiveKit で動き、Element Call / Element X / Element Web と同じ通話に入れます。
- 通話に参加していなくても、各ボイスチャンネルにいる人がサイドバーに表示されます。
- 見た目は Misskey 風のダークテーマ（浮遊カード・ライムグリーン）です。

設計書: [docs/design/implementation_plan.md](docs/design/implementation_plan.md)

## 機能

| 分類 | 内容 |
|---|---|
| ログイン | OAuth 2.0（次世代認証 / MAS、MSC2964・2966）、SSO、パスワード。ホームサーバーは `.well-known` から自動で検出します。 |
| 暗号化 | E2EE（vodozemac）、リカバリーキーの発行と復元、絵文字 SAS による端末の検証、クロス署名 |
| チャット | Markdown、返信、編集、削除、リアクション、添付ファイル（D&D・画像の貼り付け）、スレッド、@メンションの補完、未読とメンションのバッジ |
| 通話 | ボイスチャンネル（`org.matrix.msc3417.call`）と通常ルームでの通話、メディアの E2EE、発話中の表示、参加者ごとの音量 |
| 音声 | 入出力デバイスの選択、VAD（入力感度のゲート）、Push-to-Talk（グローバルホットキー）、ノイズ抑制・エコー抑制・自動ゲイン |
| OS 連携 | トレイ常駐（ミュート・切断・終了）、デスクトップ通知、Android のフォアグラウンドサービス（通知からミュート・切断） |

## ビルド

必要なもの: Flutter（バージョンは [`.fvmrc`](.fvmrc) で固定。CI も同じバージョンを使います）、Rust（vodozemac のビルドに使います）。

```sh
flutter pub get
flutter run -d linux        # 開発用に起動
```

[FVM](https://fvm.app/) を使う場合は、先に `fvm install` で固定したバージョンを入れ、以下のコマンドの `flutter` を `fvm flutter` に読み替えてください。

### Linux

Ubuntu / Debian で必要なパッケージ:

```sh
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev \
  libjsoncpp-dev libayatana-appindicator3-dev libnotify-dev libpulse-dev \
  libkeybinder-3.0-dev libsqlite3-dev liblzma-dev
# 日本語・絵文字フォント（入っていない場合）
sudo apt install fonts-noto-cjk fonts-noto-color-emoji

flutter build linux --release
# → build/linux/x64/release/bundle/
```

`cannot copy file to /usr/local/...` と出てビルドが失敗するときは、`build/linux` を消してからビルドし直してください。

### Android

Android SDK Platform 37（`compileSdk`）、JDK 17、NDK が必要です。Rust のターゲットも追加します:
`rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`

```sh
flutter build apk --release --split-per-abi
# → build/app/outputs/flutter-apk/
```

リリース用の署名は未設定で、今はデバッグ鍵で署名しています。配布する場合は `android/app/build.gradle.kts` の `signingConfig` を設定してください。

### Windows

Visual Studio 2022（C++ によるデスクトップ開発）が必要です。

```sh
flutter build windows --release
```

## テスト

```sh
flutter analyze
flutter test                                              # 単体テスト
xvfb-run -a flutter test integration_test -d linux        # 統合テスト（メモリ上のデモサーバーを使う）
```

デモデータで画面を確認する場合:

```sh
flutter run -d linux -t integration_test/demo_main.dart
```

## プラットフォームごとの制限

- **Linux / Wayland:** Push-to-Talk のグローバルホットキーは X11（XWayland 含む）でのみ使えます。Wayland ネイティブのウィンドウでは、アプリにフォーカスがある間だけ効きます。
- **Linux / GNOME:** トレイアイコンを表示するには AppIndicator 拡張が必要です（Ubuntu には標準で入っています）。トレイがない環境でウィンドウを閉じると、アプリも終了します。
- **Linux / キーストア:** Secret Service（GNOME Keyring / KWallet）がない環境では、トークンを OS のキーストアに保存しません。
- **Linux / 音声:** PulseAudio または PipeWire が必要です。音声デバイスがない環境では通話に参加できず、エラーが表示されます。
- **Android:** バックグラウンドで通話を続けるため、通話中は通知を常に表示します（フォアグラウンドサービス）。メッセージ通知はアプリが動いている間だけ届きます。プッシュ通知（UnifiedPush / FCM）には未対応です。

## 互換性のメモ

- 通話のメンバーシップは、Element Call と同じレガシー形式（`org.matrix.msc3401.call.member`）で送ります。新しい `m.rtc.member`（sticky events）は受信だけに対応しています。
- LiveKit の JWT は `/sfu/get` を先に試し、だめなら `/get_token` を使います。Element Call の参加者を `user:device` の形で識別するためです。
- OAuth のリダイレクトは、ループバックアドレス（`http://127.0.0.1:<port>`、RFC 8252）で受け取ります。

## ライセンス

[AGPL-3.0-or-later](https://www.gnu.org/licenses/agpl-3.0.html)。依存先の matrix Dart SDK が AGPL-3.0 のためです。
