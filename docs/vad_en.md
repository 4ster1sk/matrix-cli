English | [日本語](vad.md)

# How input sensitivity (VAD) works

Input sensitivity runs a dedicated track (meter) that measures the microphone input level separately from transmission. When the level exceeds the threshold, transmission starts; when it stays below the threshold for 0.3 seconds, transmission stops. While transmission is stopped, the transmit track is disabled.

In WebRTC, when all transmit tracks are disabled, microphone recording itself stops. If the meter receives audio from the same recording, the level stops arriving once transmission is stopped, and transmission does not resume even when you start speaking. To avoid this, the app does the following.

- **Android:** While the meter is running, the app requests that recording continue. Therefore, microphone recording continues even while transmission is stopped by input sensitivity. It stops when muted and after leaving the call.
- **Linux / Windows:** The meter uses its own capture (RNNoise) regardless of the setting. Therefore, even with noise suppression turned off, input sensitivity decisions and microphone test displays use the level after noise removal. The audio sent to others follows the setting.

## Fallback behavior (switching to always transmitting)

When the meter level stops arriving, the app stops making input sensitivity decisions and always transmits microphone audio. This prevents the microphone from freezing in silence.

- **Conditions for switching:**
  - When the meter could not be started
  - When no level has arrived at all for 1.5 seconds after starting the meter
  - When a level that had been arriving is absent for 1.5 seconds or more
- **After switching:** Microphone audio is always transmitted even when you are not speaking. Mute and noise suppression continue to work as before.
- **When it reverts:** If the level had never arrived from the start, it reverts to input sensitivity when the level starts arriving later. If the level stopped midway, it does not revert even if the level starts arriving again midway (to avoid repeatedly toggling transmission on and off). It reverts when the meter is recreated. Specifically, when you do any of the following.
  - Mute and then unmute
  - Rejoin the call
  - Change the input device or audio settings
- **How to notice:** Currently nothing is shown on screen. If the level stopped midway, a warning is recorded in the `voice` log: 「入力レベルが途絶えたため、入力感度の判定をやめて常に送信します」.

Normally, the measures above prevent the level from stopping. This fallback behavior is intended for cases where the measures stop working due to library updates or similar changes.
