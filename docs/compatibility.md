[English](compatibility_en.md) | 日本語

# 互換性のメモ

- 通話のメンバーシップは、Element Call と同じレガシー形式（`org.matrix.msc3401.call.member`）で送ります。新しい `m.rtc.member`（sticky events）は受信だけに対応しています。
- LiveKit の JWT は `/sfu/get` を先に試し、だめなら `/get_token` を使います。Element Call の参加者を `user:device` の形で識別するためです。
- OAuth のリダイレクトは、ループバックアドレス（`http://127.0.0.1:<port>`、RFC 8252）で受け取ります。
