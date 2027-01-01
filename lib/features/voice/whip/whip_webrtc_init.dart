import 'dart:io' show Platform;

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:logger/logger.dart' as pkg_logger;

import '../../../core/logging.dart';

/// 環境変数 `SARDRY_WEBRTC_LOG` でネイティブログが明示設定されているか。
bool isWhipNativeLogConfigured({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final severity = env['SARDRY_WEBRTC_LOG'];
  return severity != null && severity.isNotEmpty;
}

/// libwebrtc のネイティブログをアプリのログへ送る。
///
/// flutter_webrtc は、`Helper.setLogger` でシンクが付けられている場合のみ
/// ネイティブログを Dart へ転送する。既定の重大度は 'none' (無効)。
/// `SARDRY_WEBRTC_LOG` を verbose|info|warning|error のいずれかに設定すると
/// 有効になる。ビルドモードは問わない。リリースビルドでも、ログシンクを
/// 登録すると libwebrtc の最小重大度が引き下げられるため
/// (`rtc_base/logging.cc` の `AddLogToStream` が `g_min_severity` を下げる)、
/// RTC_LOG の行は届く。
///
/// 注意: `Helper.setLogger` は `WebRTC.invokeMethod` を呼ぶため、WebRTC が
/// 未初期化だと既定オプションで `initialize()` してしまう。WebRTC が
/// 初期化された後 (通常は LiveKit 接続後、WHIP セッション採用時) にだけ
/// 呼ぶこと。未初期化の間は何もしない。
void enableWhipNativeLogs({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  if (!isWhipNativeLogConfigured(environment: env)) return;
  // WebRTC がまだ初期化されていない場合は触らない。`Helper.setLogger` は
  // `WebRTC.invokeMethod` を呼び、未初期化だと既定オプションで
  // `initialize()` してしまうため (LiveKit の初期化オプションを壊さない)。
  if (!rtc.WebRTC.initialized) return;
  final severity = env['SARDRY_WEBRTC_LOG']!;
  rtc.Helper.setLogger(pkg_logger.Logger(output: _WebrtcLogOutput()), severity);
}

/// エンコード済みリレーのパススルーエンコーダーを切り替える。
///
/// flutter-webrtc の `encodedRelaySetPassthroughEnabled` は libwebrtc の
/// プロセスグローバルなスイッチを操作する。無効時は通常の H.264 / Opus と
/// 同じ組み込みエンコーダーになるため、通常の H.264 配信へ影響させない
/// よう WHIP パススルー共有の開始・終了で切り替える。
///
/// 現在のピン (`deba8e0`) のネイティブ実装はこのメソッドを持たないため、
/// 呼び出すと失敗して `false` を返す。将来 flutter-webrtc のピンを、
/// 同じメソッドチャネル名を実装する `EncodedRelay.setPassthroughEnabled`
/// 対応版へ更新すると、この呼び出しだけで切り替えが効くようになる。
/// それまでは切り替え失敗を警告として扱い、通常 H.264 配信との分離は
/// ピン更新後に有効になる。
Future<bool> setWhipPassthroughEnabled(bool enabled) async {
  try {
    if (!await rtc.EncodedRelay.isSupported()) return false;
    await rtc.WebRTC.invokeMethod<void, void>(
      'encodedRelaySetPassthroughEnabled',
      <String, dynamic>{'enabled': enabled},
    );
    return true;
  } on Object catch (_) {
    return false;
  }
}

/// flutter_webrtc が要求する package:logger の出力先を、アプリのロガーへ橋渡しする。
class _WebrtcLogOutput extends pkg_logger.LogOutput {
  _WebrtcLogOutput();

  @override
  void output(pkg_logger.OutputEvent event) {
    for (final line in event.lines) {
      log('webrtc').info(line);
    }
  }
}
