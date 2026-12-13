// 音声通話まわりの例外を、ユーザー向けのローカライズ済み文言へ変換する。

import '../../l10n/generated/app_localizations.dart';
import 'audio_backend.dart';
import 'rtc/livekit_token.dart';
import 'rtc/transport_discovery.dart';

/// ログイン情報（userID / deviceID / homeserver）が揃っておらず通話を開始できない。
class VoiceNotLoggedInException implements Exception {
  const VoiceNotLoggedInException();

  @override
  String toString() => 'VoiceNotLoggedInException';
}

/// [error] を [l10n] の文言にする。未知の例外はそのまま文字列化する。
String formatVoiceError(Object error, AppLocalizations l10n) {
  if (error is LivekitTokenException) {
    return switch (error.code) {
      LivekitTokenErrorCode.openIdFailed => l10n.voiceErrorOpenIdFailed,
      LivekitTokenErrorCode.jwtUnavailable => l10n.voiceErrorJwtUnavailable,
      LivekitTokenErrorCode.homeserverUrlMissing =>
        l10n.voiceErrorHomeserverUrlMissing,
      LivekitTokenErrorCode.invalidResponse => l10n.voiceErrorInvalidResponse,
      LivekitTokenErrorCode.requestFailed => l10n.voiceErrorRequestFailed,
      LivekitTokenErrorCode.endpointUnsupported =>
        l10n.voiceErrorEndpointUnsupported,
      LivekitTokenErrorCode.httpError => l10n.voiceErrorHttp(
        error.statusCode ?? 0,
      ),
    };
  }
  if (error is RtcTransportDiscoveryException) {
    return switch (error.code) {
      RtcTransportDiscoveryErrorCode.noLivekitTransport =>
        l10n.voiceErrorNoTransport,
    };
  }
  if (error is NoAudioBackendException) {
    return l10n.voiceErrorNoAudioBackend;
  }
  if (error is VoiceNotLoggedInException) {
    return l10n.voiceErrorNotLoggedIn;
  }
  return error.toString();
}
