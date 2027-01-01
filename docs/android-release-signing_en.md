English | [日本語](android-release-signing.md)

# Android Release Signing Setup

This document summarizes the initial setup steps for signing distribution APKs with a release key. The key is stored in GitHub Actions Repository secrets and is not committed to the repository.

## Why Release Signing Is Needed

GitHub-hosted runners start from a clean environment every time, and the debug keystore (`~/.android/debug.keystore`) is also generated on the spot. Therefore, APKs signed with the debug key have a different certificate on every build, and the device treats them as "an app with a different signature." As a result, each update requires uninstalling the app before it can be installed.

When a fixed release key is reused in CI, every build has the same certificate and can be updated in place.

## Creating the Keystore Once

On your local machine, use `keytool` (bundled with the JDK) to create a PKCS12 keystore. Place the keystore outside the repository (for example, `$HOME/keys/`).

```sh
mkdir -p "$HOME/keys"
keytool -genkeypair -v \
  -keystore "$HOME/keys/release.keystore" \
  -storetype PKCS12 \
  -alias sardry \
  -keyalg RSA \
  -keysize 4096 \
  -validity 10000 \
  -dname "CN=Sardry, OU=Mobile, O=Sardry, L=Tokyo, ST=Tokyo, C=JP"
```

- `-alias sardry` becomes `ANDROID_KEY_ALIAS` as-is. If you continue using an existing key, specify its alias.
- `-validity 10000` is about 27 years. Choose a validity period longer than you plan to keep distributing.
- With PKCS12, the keystore password and the key password are the same. The password prompted by `keytool` is used for both.
- `-dname` is an example. You may adjust the organization name, etc. to match your environment. Certificate identification mainly uses the fingerprint, so there is no problem as long as you do not change it after distribution.

## Backing Up the Keystore and Password

Back up the keystore and password in a safe place. **If you lose the key, all subsequent builds will be treated as a different app.** Existing users will need to uninstall, and if you publish to a store, it will be treated as a new app. Store the password at the same time; ideally keep the key and the password in separate locations.

## Encoding to base64

To pass it to CI, convert the keystore into a single-line base64 string.

Linux:

```sh
base64 -w0 "$HOME/keys/release.keystore" > "$HOME/keys/release.keystore.b64"
```

macOS:

```sh
base64 -i "$HOME/keys/release.keystore" | tr -d '\n' > "$HOME/keys/release.keystore.b64"
```

Register the output directly as `ANDROID_KEYSTORE_BASE64`. Using `-w0` or `tr -d '\n'` to keep it on a single line is safe. The CI side also removes whitespace, CR, and newlines before decoding. Delete the `.b64` file after registering it.

## Registering Secrets

In the repository where the workflow runs, go to **Settings > Secrets and variables > Actions** and register the following Repository secrets.

| Secret name | Required | Description |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Required | The base64 string created in the steps above |
| `ANDROID_KEYSTORE_PASSWORD` | Required | Keystore password |
| `ANDROID_KEY_ALIAS` | Required | Key alias (e.g. `sardry`) |
| `ANDROID_KEY_PASSWORD` | Required | Key password (same as the store for PKCS12) |
| `ANDROID_CERT_SHA256` | Optional (strongly recommended) | Certificate SHA-256 fingerprint. If set, CI verifies it after the build |

Notes:

- The app ID differs by channel. Release is `com.tomadoi.app.sardry`, Nightly is `com.tomadoi.app.sardry.nightly`, and debug is `com.tomadoi.app.sardry.debug`. Nightly release builds are also signed with the same release key.
- PR builds (`build-pr.yaml`) sign the `pr` flavor release build with the debug key. They do not use the release key.
- In `build-nightly.yaml` (pushes to `main` and manual `workflow_dispatch` runs) and in `build-release.yaml` (both automatic runs after merging a `release/` branch PR and manual runs on `main`), the release key is required. These workflows fail without `ANDROID_KEYSTORE_BASE64` and have no fallback to the debug key.
- Android signing Repository secrets are used in `build-nightly.yaml` and `build-release.yaml`. `build-pr.yaml` always uses the debug key with `SARDRY_CHANNEL=debug` and does not reference Secrets. `bump-release.yaml` does not build Android and does not use the release key. Separately from Android signing, `publish-fdroid.yaml` receives the `FDROID_*` Repository secrets explicitly from `build-nightly.yaml` / `build-release.yaml`. If you want key usage to require approval, move it to Environment secrets with protection rules instead of Repository secrets.
- `ANDROID_CERT_SHA256` can detect mistakes such as registering a different keystore or rotating the key. It is strongly recommended to set it before publishing Nightly or release builds.

## Getting the SHA-256 Fingerprint

If you set `ANDROID_CERT_SHA256`, you can obtain it in either of the following ways.

From the keystore:

```sh
keytool -list -v -keystore "$HOME/keys/release.keystore" -alias sardry
```

Copy the `SHA256:` line from the output.

From a signed APK:

```sh
# ANDROID_HOME が未設定なら、flutter doctor -v に表示される Android SDK のパスを指定する
APKSIGNER="$(find "${ANDROID_HOME:-$HOME/Android/Sdk}/build-tools" \
  -type f -name apksigner | grep -v -- '-rc' | sort -V | tail -n1)"
for apk in build/app/outputs/flutter-apk/*.apk; do
  "$APKSIGNER" verify --print-certs "$apk"
done
```

Copy the value of `Signer #1 certificate SHA-256 digest:` from the output.

Either format is accepted regardless of upper/lower case, `:`, whitespace, or the presence of the `SHA256:` prefix. The CI side normalizes them before comparing.

## Using It for Local Development

When building a release locally without CI, create `android/key.properties`. This file is excluded by `.gitignore` and is not committed. Place the keystore itself outside the repository.

```properties
storeFile=/absolute/path/to/release.keystore
storePassword=********
keyAlias=sardry
keyPassword=********
```

Specify `storeFile` as an absolute path. On Windows, use `/` as in `C:/keys/release.keystore`. Because `java.util.Properties` treats `\` as an escape, `C:\keys\...` is not interpreted correctly.

If `key.properties` is absent, the build is signed with the debug key and Gradle emits a warning. If even one of the four items is set, the missing remaining items cause an error and fail the build (to prevent partial configurations such as only `storeFile` or only a password).

If environment variables (`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) are set, they take precedence over `key.properties`.

## Uninstalling When Switching for the First Time

On a device that has a build signed with the debug key, a one-time uninstall is required when switching to a release-key build, because a changed signature cannot be updated in place. After switching, builds signed with the same release key can be updated in place.

Because the app ID differs from the previous `dev.ast.matrixvoice`, Sardry is installed as a separate app. Data from the old app is not carried over.

## Verifying the Built APK

To check the signature locally, use `apksigner`. With `--split-per-abi`, APKs are split by ABI, so check every generated APK.

```sh
# ANDROID_HOME が未設定なら、flutter doctor -v に表示される Android SDK のパスを指定する
APKSIGNER="$(find "${ANDROID_HOME:-$HOME/Android/Sdk}/build-tools" \
  -type f -name apksigner | grep -v -- '-rc' | sort -V | tail -n1)"
for apk in build/app/outputs/flutter-apk/*.apk; do
  "$APKSIGNER" verify --print-certs "$apk"
done
```

If `Signer #1 certificate SHA-256 digest:` matches the value obtained from the keystore or `ANDROID_CERT_SHA256`, the APK is correctly signed.
