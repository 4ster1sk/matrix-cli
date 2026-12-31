English | [日本語](implementation_plan.md)

# Discord-style Matrix Client Implementation Plan (Voice & Chat / Linux, Android, Windows)

## Purpose

Create a new Matrix client in this repository based on Discord's UI/UX.

- **Chat**: A Discord-style layout that displays Spaces / Subspaces / Rooms using Matrix terminology as-is. Supports DMs, replies/edits/deletions/reactions, attachments, threads, and E2EE
- **Voice**: MatrixRTC (MSC4143) + LiveKit SFU. **Enable interoperable calls with Element Call / Element X / Element Web**. Always show voice room participants in the sidebar even when you are not participating (same as Discord)
- **Video streaming and screen sharing are out of scope for now** (structure should be extensible in anticipation of future additions)
- Target platforms: Linux / Android / Windows (iOS out of scope)
- Homeserver: public servers such as matrix.org

### Confirmed Assumptions (Requirements Gathering)

| Item | Decision |
|---|---|
| Tech stack | Flutter + matrix Dart SDK (famedly) + livekit_client |
| Voice method | MatrixRTC + LiveKit (Element Call compatible) |
| Server | Public servers such as matrix.org |
| MVP features | E2EE, Space/Room display, DMs, replies/edits/deletions/reactions, attachments, threads, desktop notifications / Tray residence, voice settings (PTT, input sensitivity, noise suppression) |
| Out of MVP scope | Typing/read receipts, Android push notifications (UnifiedPush/FCM) |
| CI | GitHub Actions (same configuration as cam-relay) |

---

## Research Findings (Important Points Affecting the Plan)

1. **matrix.org already provides LiveKit for MatrixRTC**
   `/.well-known/matrix/client` lists `org.matrix.msc4143.rtc_foci: [{type: livekit, livekit_service_url: https://livekit-jwt.call.matrix.org}]`, and `GET /_matrix/client/v1/rtc/transports` also returns 401 (authentication required = the endpoint exists). Since `org.matrix.msc4143.stable: true`, **no own SFU is needed**.
2. **matrix.org has delayed events (MSC4140) and sticky events (MSC4354) disabled**
   `/versions` shows `msc4140: false` / `msc4354: false`. Therefore, membership must be managed with the **legacy method (state event `org.matrix.msc3401.call.member`)**. Membership of crashed clients remains as "ghost participants", so mitigate this by keeping `expires` short and refreshing it periodically (see below).
3. **famedly's matrix Dart SDK call implementation is not compatible with Element Call**
   The SDK uses `com.famedly.call.member` for membership, while Element Call uses `org.matrix.msc3401.call.member` (legacy) or `m.rtc.member` (new). **Therefore, implement the MatrixRTC layer ourselves without using the SDK's VoIP module**. Port `src/matrixrtc/` of matrix-js-sdk (Apache-2.0) to Dart as a reference.
4. **LiveKit JWT retrieval endpoints are in transition**
   lk-jwt-service provides both `/get_token` (new, MSC4195) and `/sfu/get` (old), and the homeserver also has `/_matrix/client/v1/rtc/livekit/get_token`. Try the newer ones first, and fall back to older ones on failure.
5. **Authentication**: matrix.org supports OAuth 2.0 (MAS, `/v1/auth_metadata`) in addition to `m.login.password` / `m.login.sso`. The SDK has extensions for MSC2964 (OIDC login flow) and MSC2966 (dynamic client registration).
6. **License**: The matrix Dart SDK is **AGPL-3.0**.

---

## Items Requiring User Confirmation

> [!IMPORTANT]
> **License**: Since the matrix Dart SDK is AGPL-3.0, this client must also be distributed under **AGPL-3.0** (or a compatible license). Personal use alone is fine, but distribution creates an obligation to publish the source.

> [!IMPORTANT]
> **Installing the build environment**: This environment (Debian 13) does not have Flutter or Rust installed. Please confirm whether the following may be installed.
> - Flutter SDK (stable) → `~/sdk/flutter`
> - Rust (rustup). Required to build the E2EE library `flutter_vodozemac`
> - apt packages: `clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev libayatana-appindicator3-dev libnotify-dev libpulse-dev xvfb`
> - Android SDK (cmdline-tools) → `~/sdk/android`. For local Android builds; not needed if CI alone is sufficient
>
> Windows builds are done on Windows runners (GitHub Actions `windows-latest`).

> [!WARNING]
> **Media E2EE compatibility when calling with Element Call is the biggest technical risk.** In encrypted rooms, Element Call encrypts LiveKit frames with per-participant keys (to-device `io.element.call.encryption_keys`). Key derivation (HKDF/ratchet salt and window size) must be reproduced with the Flutter livekit_client `BaseKeyProvider`. As a mitigation, **complete calls in plaintext rooms first (Phase 4a), then support E2EE media (Phase 4b)**. Compatibility will be verified with actual calls against Element Web (app.element.io).

> [!WARNING]
> **Platform-specific limitations**
> - **Global PTT hotkey**: Supported on Windows and Linux/X11. On **Linux/Wayland**, it works only while the app has focus (because Wayland has no standard mechanism for global hotkeys). Support for the XDG GlobalShortcuts portal will be considered in the future.
> - **Android notifications**: Push notifications are out of MVP scope, so notifications are shown only while the app is running (kept alive during calls by a Foreground service).
> - **Ghost participants**: Because matrix.org does not support delayed events, if the app terminates abnormally, it remains visible as a participant to other users until `expires` (planned: 10 minutes) elapses.

## Open Items

> [!IMPORTANT]
> 1. **App name and package ID**: Tentatively, display name "Matrix Voice" (placeholder), Dart package name `matrix_voice`, and Android applicationId `dev.ast.matrixvoice`. Let us know if you have any preferences.
> 2. **GitHub repository**: Run `git init` in this repository. Is the remote (GitHub repository URL) decided? We will create CI workflows, but will push only if a remote is specified.
> 3. **How to create voice rooms**: The proposal is to create them with the same room type as Element's "video room", `org.matrix.msc3417.call`. This way they are also displayed as call rooms on the Element side. If a call is taking place in a regular Text room, participants are also shown as "in a call". Is this policy acceptable?

---

## Architecture

```mermaid
flowchart TD
    subgraph UI["UI layer (Flutter / Discord-style)"]
        Rail["SpaceRail<br/>Space list + own icon"]
        Side["RoomSidebar<br/>Categories/Rooms/Voice participants"]
        Chat["ChatView<br/>Timeline/Composer/Thread"]
        Voice["VoiceRoomView<br/>Participant tiles"]
        Panel["VoiceStatusBar<br/>Connection status/PTT/Mute/Disconnect"]
    end
    subgraph State["State layer (Riverpod)"]
        CM["ClientManager"]
        ST["SpaceTreeProvider"]
        VC["VoiceController"]
        AS["AudioSettings<br/>Voice settings"]
        BS["BroadcastSettings<br/>Broadcast settings"]
    end
    subgraph Core["Core"]
        SDK["matrix Dart SDK<br/>sync / E2EE(vodozemac) / DB(sqlite)"]
        RTC["MatrixRTC layer (custom)<br/>Membership / Transport / KeyTransport"]
        LK["livekit_client<br/>WebRTC audio / FrameCryptor"]
    end
    subgraph Platform["Platform integration"]
        Tray["tray_manager / window_manager"]
        Notif["flutter_local_notifications"]
        FGS["Android Foreground Service"]
        HK["hotkey_manager (PTT)"]
    end
    UI --> State
    CM --> SDK
    ST --> SDK
    VC --> RTC
    VC --> LK
    RTC --> SDK
    State --> Platform
    SDK <--> HS[("matrix.org")]
    RTC -->|"OpenID → JWT"| JWT[("livekit-jwt.call.matrix.org")]
    LK <-->|"WebRTC"| SFU[("LiveKit SFU")]
```

### Matrix Concepts and Display

| Matrix | Display | Notes |
|---|---|---|
| Space (`m.space`) | Space | Shown in the Space rail on the far left. Rooms that belong to no Space are shown under "Home" |
| Subspace | Category | Expand child Spaces one level deep and show them as categories |
| Regular room | Text room | Ordered by `m.space.child` `order`, or by name if absent |
| Room with `type: org.matrix.msc3417.call` | Voice room | Show participants who have call membership under the room with avatars |
| Room registered in `m.direct` | DM | Listed on the Home screen. Calls can also be started within a DM |
| `m.thread` relation | Thread | Show the Thread in the right panel |

---

## Detailed Design for Voice (MatrixRTC)

### Join Sequence

```mermaid
sequenceDiagram
    participant U as User
    participant VC as VoiceController
    participant HS as Homeserver
    participant JWT as lk-jwt-service
    participant SFU as LiveKit SFU
    U->>VC: Click a voice room
    VC->>HS: GET /_matrix/client/v1/rtc/transports
    alt Not supported
        VC->>HS: GET /.well-known/matrix/client (rtc_foci)
    end
    VC->>HS: POST /user/{me}/openid/request_token
    VC->>JWT: POST /get_token (fallback to /sfu/get on failure)
    JWT-->>VC: { url, jwt }
    VC->>SFU: Room.connect(url, jwt, e2ee?)
    VC->>HS: PUT state org.matrix.msc3401.call.member (own membership)
    VC->>HS: to-device io.element.call.encryption_keys (encrypted rooms only)
    loop Every 80% of expires elapsed
        VC->>HS: Refresh membership (extend expires)
    end
    U->>VC: Disconnect
    VC->>HS: PUT state {} (empty content = leave)
    VC->>SFU: disconnect
```

### Membership Event to Send (Compatible with Element Call's Legacy Method)

```json5
// type: org.matrix.msc3401.call.member
// state_key: "_@alice:matrix.org_ABCDEF_m.call"
//   （読み取り時は state_key の書式に依存せず、content の内容で判定する）
{
  "application": "m.call",
  "call_id": "",                 // ルーム全体の通話
  "scope": "m.room",
  "device_id": "ABCDEF",
  "created_ts": 1765300000000,
  "expires": 600000,             // delayed events がない場合は10分にして定期更新する
  "focus_active": { "type": "livekit", "focus_selection": "multi_sfu" },
  "foci_preferred": [{
    "type": "livekit",
    "livekit_service_url": "https://livekit-jwt.call.matrix.org",
    "livekit_alias": "!roomid:matrix.org"
  }],
  "m.call.intent": "audio"
}
```

- If the server supports `org.matrix.msc4140`, reserve leave with a delayed leave event so that abnormal termination also leaves automatically (future support for migrating to a self-hosted server)
- Implement **receiving** `m.rtc.member` (sticky events method). **Sending** is planned to be enabled if the server supports MSC4354; prepare only the interface for now

### Participant Information (Discord-style Display)

The `VoiceParticipant` model is built by merging two information sources.

```dart
class VoiceParticipant {
  final String userId;          // Matrix の user ID
  final String deviceId;
  final String displayName;     // ルームのメンバー情報から取得
  final Uri? avatarUrl;
  // 以下は自分も LiveKit に接続しているときだけ確定する
  final bool isSpeaking;        // LiveKit の ActiveSpeakersChangedEvent / audioLevel
  final bool isMuted;           // マイクトラックの muted 状態
  final bool isDeafened;        // LiveKit の participant attributes で共有（独自キー）
  final ConnectionQuality quality;
}
```

- **When not participating**: Show participant avatars and names in the sidebar from membership in room state
- **When participating**: Match against LiveKit information to show a green ring for speaking, mute/deafen icons, and connection quality
- In `VoiceRoomView`, since there is no video, display participants as an **avatar tile grid** like Discord

### Voice Settings

| Feature | Implementation |
|---|---|
| Audio input/output device selection | `Hardware.instance.enumerateDevices()` and `room.setAudioOutputDevice` |
| Noise suppression / echo cancellation / auto gain control | Use WebRTC standard processing via `AudioCaptureOptions(noiseSuppression, echoCancellation, autoGainControl)` |
| Input sensitivity (VAD gate) | Monitor the local track's audioLevel and mute transmission when it falls below the threshold (use 300ms hysteresis for silence detection). Show a level meter in the settings screen |
| Push-to-Talk | On desktop, support global hotkeys with `hotkey_manager` (Wayland only while the app has focus). On Android, operate with an on-screen PTT button |
| Speaker mute | Disable all remote audio tracks and simultaneously mute your own mic (same behavior as Discord) |
| Per-participant volume | `setVolume` on remote audio tracks (changed from the participant menu) |
| Background calls on Android | Keep alive with a Foreground service with `foregroundServiceType="microphone"` |

---

## Changes

All files are new (in this repository). Listed in dependency order.

### Project Foundation

#### [NEW] AGENT.md
Describe the same operating rules as existing projects (commit messages in Japanese).

#### [NEW] README.md
Describe build steps, supported features, platform-specific limitations, and license (AGPL-3.0).

#### [NEW] pubspec.yaml (Main Dependencies)
```yaml
environment:
  sdk: ">=3.11.0 <4.0.0"
  flutter: ">=3.38.0"
dependencies:
  matrix: ^20.0.0            # Matrix SDK（sync/E2EE/DB）
  flutter_vodozemac: ^0.10.0 # Olm/Megolm
  livekit_client: ^2.15.0    # 音声（SFU）
  flutter_riverpod: ^3.x     # 状態管理
  go_router: ^x              # 画面遷移
  sqflite_common_ffi: ^x     # デスクトップ用 DB
  flutter_secure_storage: ^x # アクセストークンや鍵の保存（Linux は libsecret）
  flutter_web_auth_2: ^x     # SSO/OIDC のリダイレクト受信
  file_picker / cached_network_image / flutter_markdown / emoji_picker_flutter
  tray_manager / window_manager / flutter_local_notifications / hotkey_manager
  flutter_foreground_task    # Android の通話維持
dev_dependencies:
  flutter_test / integration_test / mocktail / flutter_lints
```
(`^x` packages will be pinned to the latest stable version on pub.dev at implementation time)

#### [NEW] .github/workflows/build.yaml
- `analyze-test` (ubuntu): `flutter analyze` and `flutter test`
- `build-linux` (ubuntu): release build and tar.gz creation
- `build-android` (ubuntu): APK (split-per-abi)
- `build-windows` (windows-latest): release build and zip creation
- Every job sets up the Rust toolchain (for vodozemac). When a tag is pushed, artifacts are attached to the Release

---

### Core (`lib/core/`)

#### [NEW] client_manager.dart
Handles `Client` creation, DB initialization (`MatrixSdkDatabase` and sqlite), `flutter_vodozemac.init()`, and restoring login state.

#### [NEW] secure_store.dart / logging.dart
Handles storing tokens and DB encryption keys, and log output.

---

### Auth / E2EE (`lib/features/auth/`, `lib/features/e2ee/`)

#### [NEW] login_page.dart / homeserver_discovery.dart / oidc_login.dart
When a homeserver is entered, check `/v1/auth_metadata` first. If OAuth 2.0 is supported, log in using MSC2966 dynamic client registration and PKCE (both desktop and Android receive the redirect on the loopback address `http://127.0.0.1:<port>`). If OAuth is not supported, log in with SSO; if that is also unavailable, with password.

#### [NEW] bootstrap_wizard.dart / verification_dialog.dart / key_backup.dart
Initial setup of Cross-signing and SSSS (Recovery key), verification of other devices via emoji SAS, and restoring key backups.

---

### Discord-style Shell (`lib/features/shell/`, `lib/features/spaces/`, `lib/app/`)

#### [NEW] theme.dart
Based on Discord's layout structure, define a Misskey-style dark theme (base `#15161A` / floating rounded cards `#1D1F24` / inputs and highlights `#24272F`, lime green accent `#86B300`–`#A3D900`, rounded pill buttons and reaction chips, right-column widget card composition). See [implementation_plan.svg](./implementation_plan.svg) for the design mockup (the SVG is unchanged and its sample labels remain in Japanese).

#### [NEW] responsive_shell.dart
- Desktop (width 1000px or more): 4 columns: `SpaceRail` (72px), `RoomSidebar` (240px), `ChatView`, `MemberList` (240px, toggleable)
- Mobile: like Discord mobile, swipe left for Spaces and Rooms, swipe right for the member list

#### [NEW] space_rail.dart / room_sidebar.dart / member_list.dart / voice_status_bar.dart
- `space_rail.dart`: Leftmost pane. In addition to the Space list and DMs, place a settings button and **your own user icon (status display / account menu)** at the bottom.
- `voice_status_bar.dart`: Floating card at the bottom of the room sidebar. Does not show your own name; focuses on call connection status, PTT state, mic/speaker mute, voice settings, and disconnect controls.

#### [NEW] space_tree.dart
Pure function (to be tested) that converts the Space hierarchy into a "Category → Room" tree.
```dart
List<RoomCategory> buildSpaceTree(Room space, Client client) {
  // m.space.child を order → 名前の順に並べる
  // 子がスペースの場合はカテゴリとして展開する（1階層まで）
  // room.type == 'org.matrix.msc3417.call' のルームは RoomKind.voice にする
}
```

---

### Chat (`lib/features/chat/`)

#### [NEW] timeline_view.dart / message_tile.dart
Use `room.getTimeline()` and load past messages when scrolling upward. Like Discord, group consecutive messages from the same sender within 5 minutes into one. Also insert date dividers.

#### [NEW] composer.dart
Support Markdown input, reply and edit previews, attachments (drag & drop, paste from clipboard, file_picker), and @mention completion.

#### [NEW] reactions.dart / attachments.dart / thread_panel.dart / message_actions.dart
Implement reactions (`m.annotation`), image preview and file download (including decryption of encrypted media), threads, and hover actions (reply, edit, delete, react, create thread).

#### [NEW] unread_badges.dart
Badges for unread count and mention count. Like Discord, bold room names with unread messages and show a red badge when mentioned.

---

### Voice (`lib/features/voice/`)

#### [NEW] rtc/call_membership.dart
Parsing/generation of `org.matrix.msc3401.call.member` and `m.rtc.member`, and expiration checks.

#### [NEW] rtc/transport_discovery.dart
Get available SFU information from `/v1/rtc/transports`, and fall back to well-known `rtc_foci` if unavailable.

#### [NEW] rtc/livekit_token.dart
Get an OpenID token and obtain a JWT via `/get_token`. Fall back to `/sfu/get` on failure.

#### [NEW] rtc/membership_manager.dart
Handles join/refresh/leave state transitions, retries on rate limiting, and delayed events support (when available).

#### [NEW] rtc/matrix_rtc_session.dart
Per-room session. Watches the set of memberships and streams participant changes.

#### [NEW] rtc/key_transport.dart / rtc/matrix_key_provider.dart (Phase 4b)
Sending: distribute your keys via encrypted to-device event `io.element.call.encryption_keys`. Receiving: pass received keys to livekit's `BaseKeyProvider`. Rotate keys when a participant leaves.

#### [NEW] voice_controller.dart / audio_settings.dart / vad_gate.dart / ptt_service.dart

#### [NEW] ui/voice_room_view.dart / ui/participant_tile.dart / ui/voice_settings_page.dart

---

### Platform Integration (`lib/platform/`)

#### [NEW] tray.dart / desktop_notifications.dart / android_foreground.dart / window_state.dart
- Desktop: closing the window minimizes it to the Tray. The Tray menu allows show, mute, and quit. Notify mentions and DMs
- Android: during a call, show a persistent notification with mute/disconnect buttons

---

### Tests (`test/`, `integration_test/`)

#### [NEW] test/voice/call_membership_test.dart
Verify that events actually sent by Element Call (sampled from js-sdk test data) can be parsed and round-tripped, and that expiration checks are correct.

#### [NEW] test/voice/livekit_token_test.dart
Verify switching from `/get_token` to `/sfu/get` and error handling with a mock HTTP server.

#### [NEW] test/voice/membership_manager_test.dart
Use fake_async to verify `expires` refresh timing, leave, and retries.

#### [NEW] test/spaces/space_tree_test.dart
Use the SDK's `FakeMatrixApi` to verify categorization, ordering, and voice room detection.

#### [NEW] test/chat/message_grouping_test.dart / test/voice/vad_gate_test.dart

#### [NEW] integration_test/app_smoke_test.dart
Use FakeMatrixApi to verify from login through room display to sending a message (on Linux, run on xvfb).

---

## Implementation Phases

```mermaid
flowchart LR
    P0["P0 Environment/scaffold/CI"] --> P1["P1 Auth/Sync/E2EE"]
    P1 --> P2["P2 Discord-style shell"]
    P2 --> P3["P3 Chat features"]
    P2 --> P4a["P4a Voice (plaintext rooms)"]
    P4a --> P4b["P4b Voice E2EE/voice settings"]
    P3 --> P5["P5 Notifications/Tray/FGS"]
    P4b --> P5
    P5 --> P6["P6 Packaging/polish"]
```

| Phase | Completion criteria |
|---|---|
| P0 | Create the scaffold with `flutter create` (linux/android/windows), set up lint and CI, and get the Linux build passing |
| P1 | Can log in to matrix.org, session is restored after restart, and encrypted rooms can be decrypted |
| P2 | Can display Spaces, categories, Rooms, and DMs in Discord style (desktop and mobile layouts) |
| P3 | Sending/receiving, replies, edits, deletions, reactions, attachments, and threads display correctly both ways with Element Web |
| P4a | Two-way voice calls with Element Web (Element Call) in plaintext rooms, with correct participant list, speaking indicator, and mute display |
| P4b | Can call with Element Web in encrypted rooms. PTT, input sensitivity, noise suppression, and device selection work |
| P5 | Desktop notifications and Tray residence work; on Android, calls continue in the background |
| P6 | Artifacts for all 3 platforms are generated in CI and README is in place |

On completing each phase, commit with a Japanese message.

---

## Verification Plan

### Automated Tests
```bash
# リポジトリのルートで実行
flutter analyze
flutter test                                   # ユニットテスト・ウィジェットテスト
xvfb-run flutter test integration_test -d linux # スモークテスト
flutter build linux --release
flutter build apk --release --split-per-abi    # Android SDK を導入した場合
```
Also verify in CI (GitHub Actions) that the Linux, Android, and Windows builds pass.

### Manual Verification (Items We Would Like the User to Help With)
**Two** test accounts on matrix.org are needed (registration includes a captcha, so please create them on your side).

1. **Chat**: Open the same room in this client and Element Web (app.element.io), and confirm that replies, edits, deletions, reactions, attachments, and threads display correctly on both sides
2. **E2EE**: Log in on a new device, confirm that past messages can be decrypted with the Recovery key, and that verification via emoji SAS works
3. **Voice (plaintext)**: Start a call in Element Web's video room and join from this client. Confirm that audio is heard both ways, participants appear in the sidebar, and speaking and mute indicators are shown
4. **Voice (E2EE)**: Confirm the same as step 3 in an encrypted room
5. **Ghost participants**: Force-quit this client and confirm it disappears from Element's participant list within 10 minutes
6. **Platforms**: On Windows, confirm Tray, notifications, and global PTT. On Android, confirm the call continues when the app is in the background
7. Attach a screenshot of the Linux version to the walkthrough

---

## Smartphone Camera Streaming (Addendum)

Stream the front/rear cameras of Android / iOS physical devices as LiveKit's `TrackSource.camera` (the current release target is Android).

- **Target files**: `lib/features/voice/voice_controller.dart` (camera start/stop/switch),
  `lib/features/voice/voice_models.dart` (`VoiceCameraFacing` / `isLocal` / `cameraEnabled`, etc.),
  `lib/features/voice/audio_settings.dart` (voice settings),
  `lib/features/voice/broadcast_settings.dart` (broadcast settings. Camera, future screen sharing),
  `lib/features/voice/voice_error_format.dart` (`VoiceCameraException`),
  `lib/features/voice/ui/{voice_room_view,video_stream_tile,video_view_helpers,camera_settings_page,voice_settings_widgets}.dart`,
  `lib/features/settings/settings_page.dart` (adding the "Camera" section and display control),
  `lib/platform/platform_init.dart` (automatic stop in the background),
  `android/app/src/main/AndroidManifest.xml` (CAMERA permission)
- **Requirements**:
  - In the app settings "Camera" section, enable rear/front individually; a disabled orientation cannot be selected either in initial setup or when switching during a call.
    Camera settings are separated from voice settings, and only voice settings can be opened from the call screen.
  - The initial camera orientation defaults to rear. Switching during a call is possible only when both are enabled (via a confirmation dialog).
  - If the camera in use is disabled in settings while streaming, it stops automatically. If both are disabled, the camera button is disabled.
  - Local preview is mirrored only for the front camera; rear and remote are unmirrored.
  - UI is Android / iOS (determined by `voiceCameraUiSupportedProvider`). On unsupported platforms, the "Camera" section in settings is not shown at all. Control logic is platform-independent.
- **Background stop**: On `AppLifecycleState.paused`, stop only the camera and continue the voice call and the `microphone`-type FGS.
  Do not stop on `inactive` (notification shade, permission dialog).
- **E2EE**: Use the existing `MatrixKeyProvider` as-is and encrypt camera video frames as well for streaming.
