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
import '../../../l10n/generated/app_localizations.dart';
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
        Text(l10n.voiceScreenShareSettingsDescription, style: MvText.dim),
        const SizedBox(height: 20),
        Text(l10n.voiceScreenShareResolutionTitle, style: MvText.section),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final resolution in ScreenShareResolution.values)
                _buildResolutionChip(l10n, settings, resolution),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildSliderCard(
          child: _buildSlider(
            key: const Key('screenShareSettings.fpsSlider'),
            title: l10n.voiceScreenShareFpsTitle,
            formatValue: l10n.voiceScreenShareFpsValue,
            min: kMinScreenShareFps.toDouble(),
            max: kMaxScreenShareFps.toDouble(),
            divisions: kMaxScreenShareFps - kMinScreenShareFps,
            value: fps,
            onChanged: (v) => setState(
              () => _draggingFps = clampScreenShareFps(v.round()).toDouble(),
            ),
            onChangeEnd: (v) {
              final next = clampScreenShareFps(v.round());
              setState(() => _draggingFps = null);
              _update((s) => s.copyWith(screenShareFps: next));
            },
          ),
        ),
        const SizedBox(height: 10),
        _buildSliderCard(
          child: _buildSlider(
            key: const Key('screenShareSettings.bitrateSlider'),
            title: l10n.voiceScreenShareBitrateTitle,
            formatValue: l10n.voiceScreenShareBitrateValue,
            min: kMinScreenShareBitrateKbps.toDouble(),
            max: kMaxScreenShareBitrateKbps.toDouble(),
            // 100 kbps 刻み。
            divisions:
                (kMaxScreenShareBitrateKbps - kMinScreenShareBitrateKbps) ~/
                100,
            value: bitrate,
            onChanged: (v) => setState(
              () =>
                  _draggingBitrate = clampScreenShareBitrateKbps(v.round())
                      .toDouble(),
            ),
            onChangeEnd: (v) {
              final next = clampScreenShareBitrateKbps(v.round());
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
          color: MvColors.cardRaised,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Text(
            l10n.voiceScreenShareApplyNote,
            style: const TextStyle(fontSize: 11, color: MvColors.textMuted),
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

  /// 解像度の選択肢（元の解像度 / 720p / 1080p / 1440p）。
  Widget _buildResolutionChip(
    AppLocalizations l10n,
    BroadcastSettings settings,
    ScreenShareResolution resolution,
  ) {
    final selected = settings.screenShareResolution == resolution;
    return ChoiceChip(
      key: Key('screenShareSettings.resolution.${resolution.name}'),
      label: Text(_resolutionLabel(l10n, resolution)),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) =>
          _update((s) => s.copyWith(screenShareResolution: resolution)),
      backgroundColor: MvColors.input,
      selectedColor: MvColors.accentSurface,
      side: BorderSide(color: selected ? MvColors.accent : MvColors.border),
      shape: const RoundedRectangleBorder(borderRadius: MvRadius.brPill),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: selected ? MvColors.accentText : MvColors.textMuted,
      ),
      visualDensity: VisualDensity.compact,
    );
  }

  static String _resolutionLabel(
    AppLocalizations l10n,
    ScreenShareResolution resolution,
  ) => switch (resolution) {
    ScreenShareResolution.source => l10n.voiceScreenShareResolutionSource,
    ScreenShareResolution.p720 => l10n.voiceScreenShareResolution720,
    ScreenShareResolution.p1080 => l10n.voiceScreenShareResolution1080,
    ScreenShareResolution.p1440 => l10n.voiceScreenShareResolution1440,
  };

  Widget _buildSliderCard({required Widget child}) => MvCard(
    shadow: false,
    color: MvColors.cardRaised,
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
    child: child,
  );

  /// 見出し（項目名と現在値）＋スライダー。
  Widget _buildSlider({
    required Key key,
    required String title,
    required String Function(int value) formatValue,
    required double min,
    required double max,
    required int divisions,
    required double value,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 13))),
          Text(
            formatValue(value.round()),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: MvColors.accentText,
            ),
          ),
        ],
      ),
      Slider(
        key: key,
        min: min,
        max: max,
        divisions: divisions,
        value: value,
        label: formatValue(value.round()),
        semanticFormatterCallback: (v) => formatValue(v.round()),
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    ],
  );
}
