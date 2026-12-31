English | [日本語](fdroid-repo.md)

# F-Droid Repository Setup

This document summarizes the initial setup for publishing Sardry Nightly APKs as a self-hosted F-Droid Repository on GitHub Pages. The Repository signing key is stored in GitHub Actions Repository secrets and is not committed to the repository.

## Overview

After a push to `main` succeeds in building Nightly and publishing the `nightly` release on GitHub Releases, the `publish-fdroid` job in `build-nightly.yaml` automatically updates the F-Droid Repository. `publish-fdroid` runs only when `publish-nightly` actually published `nightly` (`publish == true`).

- Publication destination (GitHub Pages project site): <https://sardry-dev.github.io/sardry/>
- Repository `repo_url`: `https://sardry-dev.github.io/sardry/repo`
- APKs distributed via F-Droid: `arm64-v8a` only
- APKs for other ABIs (`x86_64`) remain in `nightly` on GitHub Releases as before

Because `fdroidserver` requires `repo_url` to end with `/repo`, the generated `repo/` directory is deployed under `/sardry/repo/` on the Pages site.

The `publish-fdroid` job extracts only the arm64-v8a APK from the `sardry-nightly-android` artifact uploaded by `build-android`, generates a signed index with `fdroidserver`'s `fdroid update`, and deploys it to GitHub Pages. It does not re-download the APK from Releases.

Immediately before deploying to Pages, it fetches the `nightly` tag from `origin`; if that tag points to a descendant commit newer than the built commit (`$GITHUB_SHA`), it skips deployment so that an old build does not overwrite Pages.

This repository is a **self-hosted F-Droid Repository** operated on GitHub Pages by the Sardry developers, and is not registered in the official f-droid.org. Users install it by adding the Repository URL to the F-Droid app.

## Create the signing Keystore once

On your local machine, use `keytool` (bundled with the JDK) to create a PKCS12 format Keystore. Place the Keystore outside the repository (e.g. `$HOME/keys/`).

```sh
mkdir -p "$HOME/keys"
keytool -genkeypair -v \
  -keystore "$HOME/keys/fdroid.p12" \
  -storetype PKCS12 \
  -alias sardry-fdroid \
  -keyalg RSA \
  -keysize 4096 \
  -validity 10000 \
  -dname "CN=Sardry F-Droid, OU=fdroid, O=sardry-dev"
```

- `-alias sardry-fdroid` becomes `FDROID_KEY_ALIAS` as-is. If you continue using an existing key, specify its alias.
- `-validity 10000` is about 27 years. Choose a period longer than you expect to continue distributing.
- With PKCS12, the Keystore password and key password are the same. The password `keytool` asks for is used for both.
- Specify `CN=Sardry F-Droid, OU=fdroid, O=sardry-dev` for `-dname`. Match it with `keydname` in `config.yml`.

### Back up the Keystore and password

Back up the Keystore and password in a safe place. **If you lose this key, you will sign the index with a different key from then on.** F-Droid clients do not accept updates where the Repository signature changes, so users will need to remove and re-add the Repository. Store the password at the same time, and preferably keep the key and password in separate locations.

## Encode as base64

To pass it to CI, encode the Keystore as a single-line base64 string.

Linux:

```sh
base64 -w0 "$HOME/keys/fdroid.p12" > "$HOME/keys/fdroid.p12.b64"
```

macOS:

```sh
base64 -i "$HOME/keys/fdroid.p12" | tr -d '\n' > "$HOME/keys/fdroid.p12.b64"
```

Register the output as-is in `FDROID_KEYSTORE_BASE64`. For safety, make it a single line with `-w0` or `tr -d '\n'`. CI also removes whitespace, CR, and newlines before decoding. Delete the `.b64` file after registering it.

## Register Secrets

In **Settings > Secrets and variables > Actions** of the repository that runs the workflow, register the following Repository secrets.

| Secret name | Required | Contents |
| --- | --- | --- |
| `FDROID_KEYSTORE_BASE64` | Required | The base64 string created in the steps above |
| `FDROID_KEYSTORE_PASSWORD` | Required | Keystore password |
| `FDROID_KEY_ALIAS` | Required | Key alias (e.g. `sardry-fdroid`) |
| `FDROID_KEY_PASSWORD` | Required | Key password (same as the store password for PKCS12) |

Notes:

- These are Secrets for signing the F-Droid Repository index and are **separate** from `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, and `ANDROID_CERT_SHA256` used to sign the APK itself ([Android release signing configuration](android-release-signing_en.md)). Because the APK signing key and the F-Droid Repository signing key have different purposes, do not reuse the same key; prepare each separately.
- If any of the four `FDROID_*` Secrets is unset, the `publish-fdroid` job fails with an error.
- Replacing `FDROID_KEYSTORE_BASE64` with a different key by mistake will prevent updates in users' F-Droid clients. Check it against your backup before registering.

## Configure GitHub Pages once

In **Settings > Pages > Build and deployment > Source** of the repository, select **GitHub Actions**. Because the `publish-fdroid` job publishes the generated `repo/` under `/sardry/repo/` on Pages using `actions/upload-pages-artifact` and `actions/deploy-pages`, deploying from a branch (Deploy from a branch) is not used.

The `github-pages` environment is created on the first deployment. If the repository's protection rules require Environment approval, also check the `github-pages` environment settings.

## Add it from the F-Droid app

In the F-Droid app, go to **Settings > Repositories > Add Repository** (Japanese UI: 設定 > リポジトリ > リポジトリを追加) and enter the following URL.

```text
https://sardry-dev.github.io/sardry/repo
```

After adding it and fetching the update index, `Sardry Nightly` (app ID `com.tomadoi.app.sardry.nightly`) appears. This URL is the same as `repo_url` in `config.yml`.

## Operational notes

- GitHub Pages has soft limits such as a published site size of 1 GB or less and roughly 100 GB of monthly bandwidth (check GitHub's documentation for exact conditions). Only one Nightly arm64-v8a APK is published at a time and old APKs are not retained, but each build causes a Pages deployment and downloads. If you expect to exceed the limits, review the publication method.
- `publish-fdroid` runs only when `publish-nightly` published `nightly`. Furthermore, immediately before deploying to Pages, it fetches the `nightly` tag from `origin`; if the tag points to a descendant commit newer than `$GITHUB_SHA`, it skips deployment so that an old build does not overwrite Pages.
- GitHub Pages deployments are serialized with `concurrency.group: pages` (`cancel-in-progress: false`). However, this alone does not guarantee that an older build started later will not overwrite a newer build, so the tag freshness check above prevents deploying builds older than the latest `nightly`.
- Because this Repository is self-operated, there is no review or listing as with the official f-droid.org. APKs are built from the Sardry repository on GitHub, and Nightly APKs are signed with the Android release key.
- Distribution is arm64-v8a only. For APKs for x86_64 (such as emulators), obtain them from `nightly` on GitHub Releases.
