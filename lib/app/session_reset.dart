// ログアウト / アカウント切り替え時のセッション状態リセット。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';

import '../core/logging.dart';
import '../features/chat/attachment_cache.dart';
import '../features/chat/composer_state.dart';
import '../features/chat/composer_ui_state.dart';
import '../features/e2ee/bootstrap_wizard.dart';
import '../features/e2ee/key_backup.dart';
import '../features/voice/voice_providers.dart';
import 'navigation.dart';
import 'widgets/mv_avatar.dart';
import 'widgets/mxc_image.dart';

/// ログアウト / アカウント切り替え時にセッション依存の Provider 状態をすべて初期化する。
///
/// 言語設定（localeSettingsProvider）はアカウントではなく端末の設定なので、
/// ここではリセットしない（別アカウントでログインし直しても表示言語を維持する）。
Future<void> resetSessionProviders(ProviderContainer container) async {
  clearMxcThumbCache();
  // 前アカウントの画面位置が次回起動時に復元されないよう消す。
  // navProvider は invalidate せずリセットする（空状態の保存で clear を
  // 上書きしないようにするため）。
  container.read(navProvider.notifier).resetForLogout();
  unawaited(container.read(navLocationStoreProvider).clear());
  container
    ..invalidate(e2eeSetupSkippedProvider)
    ..invalidate(cryptoSetupInfoProvider)
    ..invalidate(cryptoSetupStatusProvider)
    ..invalidate(composerTargetProvider)
    ..invalidate(composerUiProvider)
    ..invalidate(userAvatarFallbackProvider)
    ..invalidate(voiceControllerProvider);
  await clearAttachmentCache();
}

/// 通話中であれば先に退出してからログアウトし、必要に応じてセッション依存の状態を初期化する。
Future<void> performLogout({
  required ProviderContainer container,
  required Client client,
  bool resetProviders = true,
}) async {
  final voice = container.read(voiceControllerProvider);
  if (voice.state.isActive) {
    try {
      await voice.leave();
    } catch (e, s) {
      log('voice').warning('ログアウト前の通話退出に失敗しました', e, s);
    }
  }
  try {
    await client.logout();
  } finally {
    if (resetProviders && !client.isLogged()) {
      await resetSessionProviders(container);
    }
  }
}
