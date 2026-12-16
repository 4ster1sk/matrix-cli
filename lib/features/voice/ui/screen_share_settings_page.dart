// 画面共有の設定（解像度・フレームレート・ビットレート・システム音声・カーソル）。
//
// 画面共有はデスクトップ（Linux / Windows）専用の機能だが、表示制御は
// SettingsPage 側で行い、このウィジェット自体はプラットフォーム分岐を持たない。
// 値は [broadcastSettingsProvider] と同期し、変更のたびに保存する
// （配信中のフレームレート・ビットレートは VoiceController 側で即時反映される）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../broadcast_settings.dart';
import '../voice_providers.dart';
import 'voice_settings_widgets.dart';

class ScreenShareSettingsPage extends ConsumerStatefulWidget {
  const ScreenShareSettingsPage({super.key, this.embedded = false});

  /// true のときはスクロール領域だけを返す（設定画面のサブページ用）。
  final bool embedded;

  @override
  ConsumerState<ScreenShareSettingsPage> createState() =>
      _ScreenShareSettingsPageState();
}

class _ScreenShareSettingsPageState
    extends ConsumerState<ScreenShareSettingsPage> {
  /// スライダーのドラッグ中だけ使う表示用の値。null なら保存値を表示する。
  double? _draggingFps;
  double? _draggingBitrate;

  void _update(BroadcastSettings Function(BroadcastSettings) change) {
    // 変更は即時保存する（画面を離れる前に確定させる）。
    unawaited(ref.read(broadcastSettingsProvider.notifier).change(change));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings =
        ref.watch(broadcastSettingsProvider).value ?? const BroadcastSettings();

    final fps = (_draggingFps ?? settings.screenShareFps.toDouble()).clamp(
      kMinScreenShareFps.toDouble(),
      kMaxScreenShareFps.toDouble(),
    );
    final bitrate =
        (_draggingBitrate ?? settings.screenShareBitrateKbps.toDouble()).clamp(
          kMinScreenShareBitrateKbps.toDouble(),
          kMaxScreenShareBitrateKbps.toDouble(),
        );

    final body = ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          l10n.voiceScreenShareSettingsTitle,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          l10n.voiceScreenShareSettingsDescription,
          style: context.mvText.dim,
        ),
        const SizedBox(height: 20),
        Text(
          l10n.voiceScreenShareResolutionTitle,
          style: context.mvText.section,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: ScreenShareResolutionChips(
            keyPrefix: 'screenShareSettings',
            value: settings.screenShareResolution,
            onChanged: (resolution) =>
                _update((s) => s.copyWith(screenShareResolution: resolution)),
          ),
        ),
        const SizedBox(height: 16),
        _buildSliderCard(
          child: ScreenShareSettingSlider(
            sliderKey: const Key('screenShareSettings.fpsSlider'),
            title: l10n.voiceScreenShareFpsTitle,
            formatValue: l10n.voiceScreenShareFpsValue,
            min: kMinScreenShareFps,
            max: kMaxScreenShareFps,
            divisions: kMaxScreenShareFps - kMinScreenShareFps,
            value: fps,
            clampValue: clampScreenShareFps,
            onChanged: (v) => setState(() => _draggingFps = v),
            onChangeEnd: (next) {
              setState(() => _draggingFps = null);
              _update((s) => s.copyWith(screenShareFps: next));
            },
          ),
        ),
        const SizedBox(height: 10),
        _buildSliderCard(
          child: ScreenShareSettingSlider(
            sliderKey: const Key('screenShareSettings.bitrateSlider'),
            title: l10n.voiceScreenShareBitrateTitle,
            formatValue: l10n.voiceScreenShareBitrateValue,
            min: kMinScreenShareBitrateKbps,
            max: kMaxScreenShareBitrateKbps,
            // 100 kbps 刻み。
            divisions:
                (kMaxScreenShareBitrateKbps - kMinScreenShareBitrateKbps) ~/
                100,
            value: bitrate,
            clampValue: clampScreenShareBitrateKbps,
            onChanged: (v) => setState(() => _draggingBitrate = v),
            onChangeEnd: (next) {
              setState(() => _draggingBitrate = null);
              _update((s) => s.copyWith(screenShareBitrateKbps: next));
            },
          ),
        ),
        const SizedBox(height: 14),
        KeyedSubtree(
          key: const Key('screenShareSettings.audioToggle'),
          child: VoiceSettingsToggleCard(
            title: l10n.voiceScreenShareAudioTitle,
            sub: l10n.voiceScreenShareAudioSub,
            value: settings.screenShareAudioEnabled,
            onChanged: (v) =>
                _update((s) => s.copyWith(screenShareAudioEnabled: v)),
          ),
        ),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: const Key('screenShareSettings.cursorToggle'),
          child: VoiceSettingsToggleCard(
            title: l10n.voiceScreenShareCursorTitle,
            sub: l10n.voiceScreenShareCursorSub,
            value: settings.screenShareShowCursor,
            onChanged: (v) =>
                _update((s) => s.copyWith(screenShareShowCursor: v)),
          ),
        ),
        const SizedBox(height: 12),
        MvCard(
          shadow: false,
          color: context.mvColors.cardRaised,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Text(
            l10n.voiceScreenShareApplyNote,
            style: TextStyle(fontSize: 11, color: context.mvColors.textMuted),
          ),
        ),
      ],
    );
    return widget.embedded
        ? body
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: body,
            ),
          );
  }

  Widget _buildSliderCard({required Widget child}) => MvCard(
    shadow: false,
    color: context.mvColors.cardRaised,
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
    child: child,
  );
}
