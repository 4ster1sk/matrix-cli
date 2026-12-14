# 開発者向けガイド

このドキュメントは開発者向けです。利用者向けの概要や機能は [README](../README.md) を参照してください。

## 必要なもの

- **Flutter** — バージョンは [`.fvmrc`](../.fvmrc) で固定しています。CI も同じバージョンを使います。
- **Rust**（rustup） — vodozemac のビルドに使います。
- **Android をビルドする場合** — 必要な SDK・JDK・NDK は [Android](#android) にまとめています。

[FVM](https://fvm.app/) を使う場合は、先に `fvm install` で固定したバージョンを入れ、以下のコマンドの `flutter` を `fvm flutter` に、`dart` を `fvm dart` に読み替えてください。

## 取得と起動

```sh
flutter pub get
flutter run -d linux        # 開発用に起動
```

## Linux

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

## Android

Android SDK Platform 37（`compileSdk`）、JDK 17、NDK が必要です。Rust のターゲットも追加します:
`rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`

```sh
flutter build apk --release --split-per-abi
# → build/app/outputs/flutter-apk/
```

### リリース署名

配布用の APK は GitHub Actions Secrets に保管したリリース鍵で署名します。鍵とパスワードはリポジトリにコミットしません。

| Secret 名 | 必須 | 内容 |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 必須 | リリースキーストア（PKCS12）を base64 にしたもの |
| `ANDROID_KEYSTORE_PASSWORD` | 必須 | キーストアのパスワード |
| `ANDROID_KEY_ALIAS` | 必須 | 鍵のエイリアス（例: `matrixvoice`） |
| `ANDROID_KEY_PASSWORD` | 必須 | 鍵のパスワード（PKCS12 ではストアと同じ） |
| `ANDROID_CERT_SHA256` | 任意（強く推奨） | 証明書の SHA-256 フィンガープリント。設定すると CI が署名を照合します |

鍵の作成と Secrets への登録手順は [Android リリース署名の設定](android-release-signing.md) を参照してください。Secrets は CI を実行するリポジトリに登録します。同一リポジトリのブランチ PR にも渡るため、書き込み権限の管理に注意してください。

ローカルでリリースビルドする場合は `android/key.properties` を用意します（`storeFile` は絶対パスで指定します。Windows では `C:/keys/release.keystore` のように `/` を使います）。

```properties
storeFile=/absolute/path/to/release.keystore
storePassword=********
keyAlias=matrixvoice
keyPassword=********
```

デバッグ鍵で署名したビルドから切り替えるときは、一度だけアンインストールが必要です。切り替え後のビルドは上書きで更新できます。

## Windows

Visual Studio 2022（C++ によるデスクトップ開発）が必要です。

```sh
flutter build windows --release
```

## テスト

```sh
git ls-files -z -- '*.dart' | xargs -0 dart format --output=none --set-exit-if-changed  # 整形チェック
git ls-files -z -- '*.dart' | xargs -0 dart format                                  # 整形する
flutter analyze
flutter test                                              # 単体テスト
xvfb-run -a flutter test integration_test -d linux        # 統合テスト（メモリ上のデモサーバーを使う）
```

デモデータで画面を確認する場合:

```sh
flutter run -d linux -t integration_test/demo_main.dart
```

## Nightly ビルド（CI）

`main` に push されるたびに、GitHub Actions（[`build.yaml`](../.github/workflows/build.yaml)）が Linux・Android・Windows 向けにビルドし、GitHub Releases の [`nightly`](https://github.com/shiroha-a/niboshi/releases/tag/nightly)（プレリリース）を差し替えます。ダウンロードに GitHub のログインは要りません。`v*` タグを push した場合は、通常の GitHub Release にも成果物を添付します。

### ジョブの流れ

- `analyze-test` で `dart format` の整形チェック・`flutter analyze`・`flutter test`・統合テスト（xvfb）を実行します。整形チェックに失敗したときの PR へのコメントは、別ワークフロー [`format-comment.yaml`](../.github/workflows/format-comment.yaml)（`workflow_run`）が行います。fork からの PR でも、ベースリポジトリのデフォルトブランチにこのワークフローがマージされていればコメントされます。
- それが通ると、`build-linux`・`build-android`・`build-windows` が並行してビルドします。`build` が失敗した場合は `format-comment` が受け取り、整形チェックの失敗なら PR にコメントします。
- 最後に `publish-nightly` が成果物を集め、`nightly` リリースを差し替えます（`main` への push のときだけ動きます）。

### ビルド番号

- ビルド番号は main のコミット数（`git rev-list --count HEAD`）です。Android の versionCode にも使います。
- 各ビルドジョブは履歴をすべて取得してから（`fetch-depth: 0`）番号を数えます。

### nightly リリースの差し替え

- 続けて push されたときは、新しい方で差し替えます。nightly を公開するジョブは `concurrency` で直列化し、新しい push があれば古い公開処理を取りやめます。
- 古いコミットのビルドが後から終わっても、`nightly` を古いもので上書きしません。公開済みの `nightly` タグがそのコミット以降を含んでいれば、そのビルドは公開しません。
- リリースには成果物と一緒に `nightly.json`（ビルド番号・コミット・コミットの 1 行目・作った時刻）を置きます。アプリはこのファイルを読んで新しいビルドを知らせます。
- リリースノートには、前回の Nightly からの変更（マージコミットを除くコミットの 1 行目、最大 50 件）を載せます。

### ビルド情報の埋め込み

CI はビルド情報を `--dart-define` で埋め込みます（`--build-number` にも同じビルド番号を渡します）。

| 変数 | 内容 |
| --- | --- |
| `MV_BUILD_NUMBER` | ビルド番号（main のコミット数） |
| `MV_BUILD_SHA` | ビルドしたコミットの SHA |
| `MV_BUILD_REPO` | リポジトリ（`owner/name`） |

手元で `flutter build` / `flutter run` したものは「開発ビルド」になり、更新の確認はしません。フォークの CI でビルドしたものは、フォーク側のリポジトリの `nightly` を見ます。

## 関連ドキュメント

- [設計書（implementation_plan.md）](design/implementation_plan.md)
- [Android リリース署名の設定](android-release-signing.md)
