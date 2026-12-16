// カメラ設定（配信に使うリア／フロントカメラと初期の向き）。
//
// Android / iOS で意味がある設定だが、表示制御は SettingsPage 側で行い、
// このウィジェット自体はプラットフォーム分岐を持たない。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../broadcast_settings.dart';
import '../voice_models.dart';
import '../voice_providers.dart';
import 'voice_settings_widgets.dart';

class CameraSettingsPage extends ConsumerWidget {
  const CameraSettingsPage({super.key, this.embedded = false});

  /// true のときはスクロール領域だけを返す（設定画面のサブページ用）。
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(broadcastSettingsProvider).value ?? const BroadcastSettings();

    void update(BroadcastSettings Function(BroadcastSettings) f) {
      unawaited(ref.read(broadcastSettingsProvider.notifier).change(f));
    }

    final body = ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          context.l10n.voiceCameraSettingsTitle,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          context.l10n.voiceCameraSettingsDescription,
          style: context.mvText.dim,
        ),
        const SizedBox(height: 20),
        // テストキーは音声設定にあった頃の voiceSettings.* を互換のため維持する。
        Column(
          children: [
            KeyedSubtree(
              key: const Key('voiceSettings.backCameraEnabled'),
              child: VoiceSettingsToggleCard(
                title: context.l10n.voiceCameraBackTitle,
                sub: context.l10n.voiceCameraBackSub,
                value: settings.backCameraEnabled,
                onChanged: (v) =>
                    update((s) => s.copyWith(backCameraEnabled: v)),
              ),
            ),
            const SizedBox(height: 10),
            KeyedSubtree(
              key: const Key('voiceSettings.frontCameraEnabled'),
              child: VoiceSettingsToggleCard(
                title: context.l10n.voiceCameraFrontTitle,
                sub: context.l10n.voiceCameraFrontSub,
                value: settings.frontCameraEnabled,
                onChanged: (v) =>
                    update((s) => s.copyWith(frontCameraEnabled: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          context.l10n.voiceCameraDefaultFacingTitle,
          style: context.mvText.dim,
        ),
        const SizedBox(height: 6),
        _CameraFacingSwitch(
          key: const Key('voiceSettings.defaultCameraFacing'),
          value: settings.defaultCameraFacing,
          backEnabled: settings.backCameraEnabled,
          frontEnabled: settings.frontCameraEnabled,
          onChanged: (f) => update((s) => s.copyWith(defaultCameraFacing: f)),
        ),
        if (!settings.anyCameraEnabled) ...[
          const SizedBox(height: 6),
          Text(
            context.l10n.voiceCameraAllDisabledHint,
            style: TextStyle(fontSize: 11, color: context.mvColors.warning),
          ),
        ],
        const SizedBox(height: 12),
        MvCard(
          shadow: false,
          color: context.mvColors.cardRaised,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Text(
            context.l10n.voiceCameraBackgroundNote,
            style: TextStyle(fontSize: 11, color: context.mvColors.textMuted),
          ),
        ),
      ],
    );
    return embedded
        ? body
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: body,
            ),
          );
  }
}

/// 初期カメラ向き（リア／フロント）のピル型セグメント。
///
/// 無効にしたカメラ側はグレーアウト＋ロックアイコンでタップできない。
/// 両方無効のときはどちらも選択表示にしない。
class _CameraFacingSwitch extends StatelessWidget {
  const _CameraFacingSwitch({
    super.key,
    required this.value,
    required this.backEnabled,
    required this.frontEnabled,
    required this.onChanged,
  });

  final VoiceCameraFacing value;
  final bool backEnabled;
  final bool frontEnabled;
  final ValueChanged<VoiceCameraFacing> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(VoiceCameraFacing facing, String label, bool enabled) {
      final on = enabled && facing == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          enabled: enabled,
          child: GestureDetector(
            key: Key('voiceSettings.defaultCameraFacing.${facing.name}'),
            onTap: enabled ? () => onChanged(facing) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                gradient: on ? context.mvColors.accentGradient : null,
                borderRadius: MvRadius.brPill,
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!enabled) ...[
                    Icon(
                      Icons.lock_outline,
                      size: 13,
                      color: context.mvColors.textDim,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    '${on ? '●' : '○'} $label',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: on
                          ? context.mvColors.onAccent
                          : enabled
                          ? context.mvColors.textMuted
                          : context.mvColors.textDim,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.mvColors.input,
        borderRadius: MvRadius.brPill,
        border: Border.all(color: context.mvColors.border),
      ),
      child: Row(
        children: [
          seg(
            VoiceCameraFacing.back,
            context.l10n.voiceCameraFacingBack,
            backEnabled,
          ),
          seg(
            VoiceCameraFacing.front,
            context.l10n.voiceCameraFacingFront,
            frontEnabled,
          ),
        ],
      ),
    );
  }
}
