English | [日本語](README.md)

# Sardry

A [Matrix](https://matrix.org) client with chat and persistent voice rooms.

- **Spaces / Subspaces / Rooms** are displayed using Matrix terminology as-is. Subspaces of a Space become categories, regular rooms are shown as Text rooms, and rooms for calls are shown as Voice rooms.
- **Voice rooms** run on MatrixRTC (MSC4143) and LiveKit, and let you join the same calls as Element Call / Element X / Element Web.
- Even when you are not in a call, the people in each Voice room are shown in the sidebar.
- The look is a dark theme with floating cards and lime green accents.

## Supported platforms

| Platform | Supported version | Architecture | Distribution format |
|---|---|---|---|
| Linux | Debian 12 (bookworm) or later (glibc 2.36 or later) | x86_64 / arm64 | tar.gz / .deb |
| Windows | Windows 10 / 11 | x86_64 | zip |
| Android | Android 11 (API 30) or later | arm64-v8a / x86_64 | APK (F-Droid: arm64-v8a only) |

- Linux builds are produced in a Debian 12 environment and require glibc 2.36 or later. `.deb` packages can be used on Debian 12 or later.
- macOS and iOS are not supported.
- Builds use Flutter 3.50.3 (see [docs/development_en.md](docs/development_en.md) for developer instructions).
- See [Nightly builds and update notifications](#nightly-builds-and-update-notifications) for where to get builds and how update notifications work.

### Platform-specific limitations

- **Linux / Wayland:** Push-to-Talk global hotkeys only work on X11 (including XWayland). In native Wayland windows, they only work while the app has focus.
- **Linux / GNOME:** Displaying the Tray icon requires the AppIndicator extension (included by default on Ubuntu). If you close the window in an environment without a Tray, the app also exits.
- **Linux / keystore:** In environments without Secret Service (GNOME Keyring / KWallet), tokens are not stored in the OS Keystore.
- **Linux / audio:** PulseAudio or PipeWire is required. In environments without audio devices, you cannot join calls and an error is displayed.
- **Android:** To keep calls running in the background, a notification is always shown during a call (Foreground service). Message notifications arrive only while the app is running. Push notifications (UnifiedPush / FCM) are not supported.

## Features

| Category | Details |
|---|---|
| Login | OAuth 2.0 (next-generation auth / MAS, MSC2964/MSC2966), SSO, password. The homeserver is discovered automatically from `.well-known`. |
| Encryption | E2EE (vodozemac), issuing and restoring Recovery keys, device Verification with emoji SAS, Cross-signing |
| Chat | Markdown, replies, edits, deletions, reactions, Attachment files (drag-and-drop and pasting images), Threads, @mention completion, unread and mention badges, custom emoji (image packs) |
| Calls | Voice rooms (`org.matrix.msc3417.call`) and calls in regular rooms, media E2EE, speaking indicators, per-participant volume |
| Audio | Input/output device selection, VAD (input sensitivity gate), Push-to-Talk (global hotkey), noise suppression, echo cancellation, automatic gain |
| OS integration | Tray (mute, disconnect, quit), desktop notifications, Android Foreground service (mute and disconnect from the notification) |
| Updates | Shows a notice at the top of the screen when a new Nightly build is available ([below](#nightly-builds-and-update-notifications)) |

See [docs/vad_en.md](docs/vad_en.md) for how input sensitivity (VAD) works, and [docs/compatibility_en.md](docs/compatibility_en.md) for compatibility notes.

## Development

See [docs/development_en.md](docs/development_en.md) for setting up the development environment, building for each platform, and running tests.

## Nightly builds and update notifications

Test builds built from the latest commit on main are distributed as a prerelease under [`nightly`](https://github.com/shiroha-a/niboshi/releases/tag/nightly) on GitHub Releases. No GitHub login is required to download. Nightly has the display name `Sardry Nightly` and app ID `com.tomadoi.app.sardry.nightly`, and its version is `YYYY.MM.DD+<commit count>`.

Android arm64-v8a release and Nightly builds can also be installed and updated from our own F-Droid Repository at `https://sardry-dev.github.io/sardry/repo`. Because their app IDs differ, they appear as two apps in F-Droid: `Sardry` and `Sardry Nightly`. Only the latest arm64-v8a builds are distributed via F-Droid; for other ABIs (x86_64) and past release versions, obtain them from GitHub Releases. See [docs/fdroid-repo_en.md](docs/fdroid-repo_en.md) for configuration and caveats.

Linux Nightly builds are distributed not only as tar.gz but also as `.deb` packages (amd64 / arm64). The package name is `sardry-nightly`, and it can be installed alongside other channels such as `sardry`.

The app checks for new Nightly builds only when running a Nightly build: 20 seconds after startup and every 6 hours thereafter. PR builds (`Sardry Debug`) and development builds neither check for updates nor show notifications.

- If a newer build than the running one is available, a banner appears at the top of the screen. "Open download page" opens the `nightly` release.
- Dismissing the banner suppresses the notice for that build. When a newer build appears, it notifies again.
- In Settings under "About this app", you can check the current build number, stop checking, or check immediately.

See [docs/development_en.md](docs/development_en.md#ci-workflows) for how CI works.

## License

Sardry is distributed under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

Some code in `lib/features/voice/rtc/` includes code ported from or based on [matrix-js-sdk](https://github.com/matrix-org/matrix-js-sdk) (Apache License 2.0) and [Element Call](https://github.com/element-hq/element-call) (AGPL-3.0-only or commercial license) into Dart. See [LICENSES/Apache-2.0.txt](LICENSES/Apache-2.0.txt) for the full text of Apache License 2.0, and [NOTICE](NOTICE) for attribution and the list of source files.
