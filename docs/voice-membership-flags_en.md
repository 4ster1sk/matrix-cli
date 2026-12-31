English | [日本語](voice-membership-flags.md)

# Voice Chat Membership State Flags

So that even clients not participating in voice chat (LiveKit SFU) can display the mic-muted, speaker-muted (deafened), and live streaming state of call participants, boolean flags are placed at the top level of call membership events.

## Target Events

- `org.matrix.msc3401.call.member` (state event)
- `m.rtc.member` (future sticky event format)

Because the flags are added flatly to the existing call membership event, they can be combined as-is with automatic expiration via `expires` / `created_ts`, delayed leave, and timeline join/leave detection.

## Fields

| State | JSON key | Value sent | Compatibility |
|---|---|---|---|
| Live streaming (screen sharing **or** camera streaming) | `org.sable.screen_sharing` | `true` only | Sable compatible |
| Speaker muted (deafened) | `org.sable.deafened` | `true` only | Sable compatible |
| Mic muted (`selfMuted \|\| deafened`) | `com.tomadoi.app.sardry.muted` | `true` only | Sardry-specific |

- Keys with a value of `false` are not sent (to match Sable's convention).
- Only boolean flags are sent. No information such as screen title or video metadata is included.
- `org.matrix.msc3401.call.member` is treated as a plaintext state event even in E2EE rooms.

## Receiving and Displaying

- Read as `isMuted` / `isDeafened` / `isStreaming` on `RtcCallMembership`.
- In rooms not participating in voice chat, membership values are reflected directly in the sidebar and the voice room screen.
- While participating in voice chat, values are reflected with the following priority:
  - Mic mute / live streaming: LiveKit's actual track state takes priority.
  - Speaker mute: treated as muted if either the LiveKit attribute (`sardry.deafened`) or the membership's `isDeafened` is `true`.
  - Participants not yet visible on LiveKit fall back to the membership values.

## Sending

Sent via `RtcMembershipManager.updateVoiceFlags`.

- A 500ms debounce batches consecutive toggles.
- If the value is the same as the last sent value, nothing is sent.
- When sending, `created_ts` and `expires` are preserved so that the timeline join/leave log does not show duplicates.
- When MSC4140 delayed events are used, `restartDelayedEvent` is re-run after sending.
- If sending a flag update fails, the call is not disconnected; only a warning is logged.
- On `leave()` / `dispose()` / failure, the debounce timer and any in-progress send are cancelled.
