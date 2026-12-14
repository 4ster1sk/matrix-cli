// アプリ全体の定数。

abstract final class AppConfig {
  static const appName = 'Matrix Voice';
  static const clientName = 'Matrix Voice';
  static const packageId = 'dev.ast.matrixvoice';
  static const defaultHomeserver = 'matrix.org';

  /// OAuth 2.0 の動的クライアント登録（MSC2966）で送る client_uri。
  /// https である必要がある（ログイン時の同意画面にアプリのページとして表示される）。
  static final oidcClientUri = Uri.parse('https://github.com/shiroha-a/niboshi');

  /// ボイスチャンネル（Element の「ビデオルーム」と同じルームタイプ）。
  static const voiceRoomType = 'org.matrix.msc3417.call';

  /// 画像パック（stable / MSC2545）。state event と account data。
  static const imagePackEventType = 'm.room.image_pack';
  static const imagePackRoomsAccountDataType = 'm.image_pack.rooms';

  /// 個人パック。MSC2545 の stable 仕様には含まれないが、実装している
  /// クライアントがあるため legacy の `im.ponies.user_emotes` と併読する。
  static const imagePackAccountDataType = 'm.image_pack';

  /// 画像パック（legacy / Element などが使う im.ponies.*）。
  static const legacyRoomEmotesEventType = 'im.ponies.room_emotes';
  static const legacyEmoteRoomsAccountDataType = 'im.ponies.emote_rooms';
  static const legacyUserEmotesAccountDataType = 'im.ponies.user_emotes';
}
