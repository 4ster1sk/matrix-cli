// アプリ全体の定数。

abstract final class AppConfig {
  static const appName = 'Matrix Voice';
  static const clientName = 'Matrix Voice';
  static const packageId = 'dev.ast.matrixvoice';
  static const defaultHomeserver = 'matrix.org';

  /// OAuth 2.0 の動的クライアント登録（MSC2966）で送る client_uri。
  /// https である必要がある（ログイン時の同意画面にアプリのページとして表示される）。
  static final oidcClientUri = Uri.parse(
    'https://github.com/shiroha-a/niboshi',
  );

  /// ボイスチャンネル（Element の「ビデオルーム」と同じルームタイプ）。
  static const voiceRoomType = 'org.matrix.msc3417.call';
}
