// カメラ・画面共有操作のフィードバック（確認ダイアログ・SnackBar 表示）補助。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../broadcast_settings.dart';
import '../voice_controller.dart';
import '../voice_error_format.dart';
import '../voice_models.dart';
import '../voice_providers.dart';

/// ローカルカメラの向きを切り替えられる状態か。
///
/// 再接続中（コントローラ側が no-op になる）や切替処理中、片方のカメラが
/// 無効なときは切替ボタンを出さない。ローカル画面共有には向きが無いので出さない。
bool canSwitchLocalCamera(
  VoiceVideoStream stream,
  VoiceConnectionStatus status,
  BroadcastSettings broadcastSettings,
  bool busy,
) =>
    stream.isLocal &&
    stream.source == VoiceVideoSource.camera &&
    status == VoiceConnectionStatus.connected &&
    broadcastSettings.canSwitchCamera &&
    !busy;

/// カメラ切替の確認ダイアログを出し、了承されたときだけ実際に切り替える。
///
/// 誤操作で配信映像が切り替わらないよう、現在の向きと切替先を本文で明示する。
Future<void> confirmAndSwitchCamera(
  BuildContext context,
  WidgetRef ref,
  VoiceVideoStream stream,
) async {
  final l10n = context.l10n;
  final toFront = stream.cameraFacing == VoiceCameraFacing.back;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.voiceCameraSwitchConfirmTitle),
      content: Text(
        toFront
            ? l10n.voiceCameraSwitchConfirmToFront
            : l10n.voiceCameraSwitchConfirmToBack,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.voiceCameraSwitchConfirmAction),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await ref.read(voiceControllerProvider).switchCamera();
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(formatVoiceError(e, context.l10n))));
  }
}

/// カメラの ON/OFF を実行し、失敗時は SnackBar で理由を表示する。
///
/// 下部バーのカメラボタンとローカル配信タイルの停止（×）で共通に使う。
Future<void> setCameraEnabledWithFeedback(
  BuildContext context,
  WidgetRef ref,
  bool enabled,
) async {
  try {
    await ref.read(voiceControllerProvider).setCameraEnabled(enabled);
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(formatVoiceError(e, context.l10n))));
  }
}

/// 画面共有の失敗を SnackBar で表示する。
///
/// ピッカーやキャプチャをユーザー自身が取り消した [VoiceScreenShareErrorCode.cancelled]
/// は意図した操作なので何も表示しない（キャンセルは静かに扱う）。
void _showScreenShareError(BuildContext context, Object error) {
  if (error is VoiceScreenShareException &&
      error.code == VoiceScreenShareErrorCode.cancelled) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(formatVoiceError(error, context.l10n))),
  );
}

/// 選択した共有元で画面共有を開始し、失敗時は SnackBar で理由を表示する。
Future<void> startScreenShareWithFeedback(
  BuildContext context,
  WidgetRef ref,
  VoiceScreenShareSource source,
) async {
  try {
    await ref
        .read(voiceControllerProvider)
        .startScreenShare(sourceId: source.id, sourceName: source.name);
  } on Object catch (e) {
    if (!context.mounted) return;
    _showScreenShareError(context, e);
  }
}

/// 事前取得済みの画面共有（Wayland）を公開し、失敗時は SnackBar で理由を表示する。
Future<void> startPreparedScreenShareWithFeedback(
  BuildContext context,
  WidgetRef ref,
  PreparedScreenShare prepared,
) async {
  try {
    await ref.read(voiceControllerProvider).startPreparedScreenShare(prepared);
  } on Object catch (e) {
    if (!context.mounted) return;
    _showScreenShareError(context, e);
  }
}

/// 画面共有を停止し、失敗時は SnackBar で理由を表示する。
Future<void> stopScreenShareWithFeedback(
  BuildContext context,
  WidgetRef ref,
) async {
  try {
    await ref.read(voiceControllerProvider).stopScreenShare();
  } on Object catch (e) {
    if (!context.mounted) return;
    _showScreenShareError(context, e);
  }
}

/// ローカル配信タイルの停止（×）を、配信種別に応じた停止処理へ振り分ける。
///
/// カメラはカメラ配信の停止、画面共有は画面共有の停止でなければ止まらない。
Future<void> stopLocalStreamWithFeedback(
  BuildContext context,
  WidgetRef ref,
  VoiceVideoStream stream,
) async {
  switch (stream.source) {
    case VoiceVideoSource.camera:
      await setCameraEnabledWithFeedback(context, ref, false);
    case VoiceVideoSource.screenShare:
      await stopScreenShareWithFeedback(context, ref);
  }
}
