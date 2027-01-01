English | [日本語](compatibility.md)

# Compatibility notes

- Call membership is sent in the same legacy format as Element Call (`org.matrix.msc3401.call.member`). The new `m.rtc.member` (sticky events) is supported for receiving only.
- For the LiveKit JWT, `/sfu/get` is tried first, and if that fails, `/get_token` is used. This is to identify Element Call participants in the `user:device` form.
- OAuth redirects are received on a loopback address (`http://127.0.0.1:<port>`, RFC 8252).
