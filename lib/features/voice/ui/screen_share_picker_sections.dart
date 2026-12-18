// 画面共有ピッカーの各セクション（ヘッダー・タブ・ソース一覧・クイック設定・フッター）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../broadcast_settings.dart';
import '../voice_controller.dart';
import '../voice_error_format.dart';
import '../voice_models.dart';
import 'screen_share_picker_provider.dart';
import 'source_card.dart';
import 'voice_settings_widgets.dart';

class NativePickerSection extends ConsumerWidget {
  const NativePickerSection({
    super.key,
    required this.prepared,
    required this.nativeError,
    required this.preparingNative,
    required this.nativePreviewBuilder,
    required this.onSelectNative,
  });

  final PreparedScreenShare? prepared;
  final Object? nativeError;
  final bool preparingNative;
  final Widget Function(lk.LocalVideoTrack track)? nativePreviewBuilder;
  final VoidCallback onSelectNative;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prepared = this.prepared;
    final nativeError = this.nativeError;
    return MvCard(
      key: const Key('screenSharePicker.nativePickerHint'),
      shadow: false,
      color: MvColors.cardRaised,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (prepared != null) ...[
            ClipRRect(
              borderRadius: MvRadius.brLg,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(
                  color: MvColors.background,
                  child:
                      (nativePreviewBuilder ??
                              ref.watch(
                                screenShareNativePreviewBuilderProvider,
                              ))
                          ?.call(prepared.videoTrack) ??
                      lk.VideoTrackRenderer(
                        prepared.videoTrack,
                        fit: lk.VideoViewFit.contain,
                      ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Icon(
                prepared != null
                    ? Icons.check_circle_outline
                    : Icons.screen_share_outlined,
                size: 16,
                color: MvColors.accentBright,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  prepared != null
                      ? l10n.voiceScreenShareNativeSelected
                      : l10n.voiceScreenShareNativePickerHint,
                  style: const TextStyle(
                    fontSize: 12,
                    color: MvColors.textSoft,
                  ),
                ),
              ),
            ],
          ),
          if (nativeError != null) ...[
            const SizedBox(height: 8),
            Text(
              formatVoiceError(nativeError, l10n),
              style: const TextStyle(fontSize: 11.5, color: MvColors.danger),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('screenSharePicker.selectNativeButton'),
              onPressed: preparingNative ? null : onSelectNative,
              icon: preparingNative
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      prepared != null
                          ? Icons.refresh
                          : Icons.screen_share_outlined,
                      size: 16,
                    ),
              label: Text(
                prepared != null
                    ? l10n.voiceScreenShareReselectNativeAction
                    : l10n.voiceScreenShareSelectNativeAction,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PickerHeader extends StatelessWidget {
  const PickerHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 10, 6),
      child: Row(
        children: [
          const Icon(
            Icons.screen_share_outlined,
            size: 18,
            color: MvColors.accentBright,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.voiceScreenSharePickerTitle,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: MvColors.textStrong,
              ),
            ),
          ),
          IconButton(
            key: const Key('screenSharePicker.closeButton'),
            tooltip: l10n.commonClose,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

class PickerTabs extends StatelessWidget {
  const PickerTabs({
    super.key,
    required this.windowsTab,
    required this.loading,
    required this.onTabSelected,
    required this.onReload,
  });

  final bool windowsTab;
  final bool loading;
  final ValueChanged<bool> onTabSelected;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: MvColors.input,
                borderRadius: MvRadius.brPill,
                border: Border.all(color: MvColors.border),
              ),
              child: Row(
                children: [
                  PickerTab(
                    tabKey: const Key('screenSharePicker.tabScreen'),
                    label: l10n.voiceScreenShareTabScreens,
                    icon: Icons.monitor_outlined,
                    selected: !windowsTab,
                    onTap: () => onTabSelected(false),
                  ),
                  PickerTab(
                    tabKey: const Key('screenSharePicker.tabWindow'),
                    label: l10n.voiceScreenShareTabWindows,
                    icon: Icons.web_asset_outlined,
                    selected: windowsTab,
                    onTap: () => onTabSelected(true),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Opacity(
            opacity: loading ? 0.4 : 1,
            child: MvRoundButton(
              key: const Key('screenSharePicker.reloadButton'),
              icon: Icons.refresh,
              tooltip: l10n.voiceScreenShareReload,
              onPressed: loading ? null : onReload,
            ),
          ),
        ],
      ),
    );
  }
}

class PickerTab extends StatelessWidget {
  const PickerTab({
    super.key,
    required this.tabKey,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final Key tabKey;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: tabKey,
            onTap: onTap,
            borderRadius: MvRadius.brPill,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                gradient: selected ? MvColors.accentGradient : null,
                borderRadius: MvRadius.brPill,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: selected ? MvColors.onAccent : MvColors.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? MvColors.onAccent
                            : MvColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class SourceArea extends StatelessWidget {
  const SourceArea({
    super.key,
    required this.loading,
    required this.error,
    required this.windowsTab,
    required this.visible,
    required this.selectedId,
    required this.onRetry,
    required this.onSourceTap,
  });

  final bool loading;
  final Object? error;
  final bool windowsTab;
  final List<VoiceScreenShareSource> visible;
  final String? selectedId;
  final VoidCallback onRetry;
  final ValueChanged<VoiceScreenShareSource> onSourceTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          children: [
            const Icon(Icons.error_outline, size: 28, color: MvColors.danger),
            const SizedBox(height: 8),
            Text(
              // 取得失敗の詳細は listScreenShareSources 側でログに残している。
              l10n.voiceScreenShareSourcesError,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: MvColors.textMuted),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              key: const Key('screenSharePicker.retryButton'),
              onPressed: onRetry,
              child: Text(l10n.voiceScreenShareRetry),
            ),
          ],
        ),
      );
    }
    if (visible.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          children: [
            Icon(
              windowsTab ? Icons.web_asset_outlined : Icons.monitor_outlined,
              size: 30,
              color: MvColors.textDim,
            ),
            const SizedBox(height: 8),
            Text(
              windowsTab
                  ? l10n.voiceScreenShareEmptyWindows
                  : l10n.voiceScreenShareEmptyScreens,
              key: Key(
                windowsTab
                    ? 'screenSharePicker.emptyWindows'
                    : 'screenSharePicker.emptyScreens',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: MvColors.textMuted),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final columns = constraints.maxWidth >= 600 ? 3 : 2;
        final tileWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        // 16:9 のサムネイル + 2 行までのソース名。
        final tileHeight = (tileWidth * 9 / 16 + 52).clamp(140.0, 260.0);
        return GridView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            mainAxisExtent: tileHeight,
          ),
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final source = visible[index];
            return SourceCard(
              // 並び替え・再読み込みでも同位置の要素を使い回さない。
              key: ValueKey(source.id),
              testKey: Key('screenSharePicker.source.${source.id}'),
              source: source,
              selected: selectedId == source.id,
              onTap: () => onSourceTap(source),
            );
          },
        );
      },
    );
  }
}

class QuickSettings extends StatelessWidget {
  const QuickSettings({
    super.key,
    required this.settings,
    required this.fps,
    required this.bitrate,
    required this.onResolutionChanged,
    required this.onFpsChanged,
    required this.onFpsChangeEnd,
    required this.onBitrateChanged,
    required this.onBitrateChangeEnd,
    required this.onAudioChanged,
  });

  final BroadcastSettings settings;
  final double fps;
  final double bitrate;
  final ValueChanged<ScreenShareResolution> onResolutionChanged;
  final ValueChanged<double> onFpsChanged;
  final ValueChanged<int> onFpsChangeEnd;
  final ValueChanged<double> onBitrateChanged;
  final ValueChanged<int> onBitrateChangeEnd;
  final ValueChanged<bool> onAudioChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.tune, size: 15, color: MvColors.textMuted),
            const SizedBox(width: 6),
            Text(
              l10n.voiceScreenShareQuickSettingsTitle,
              style: MvText.section,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(l10n.voiceScreenShareResolutionTitle, style: MvText.dim),
        const SizedBox(height: 6),
        ScreenShareResolutionChips(
          keyPrefix: 'screenSharePicker',
          value: settings.screenShareResolution,
          onChanged: onResolutionChanged,
        ),
        const SizedBox(height: 14),
        ScreenShareSettingSlider(
          sliderKey: const Key('screenSharePicker.fpsSlider'),
          title: l10n.voiceScreenShareFpsTitle,
          titleStyle: MvText.dim,
          headerPadding: const EdgeInsets.symmetric(horizontal: 2),
          formatValue: l10n.voiceScreenShareFpsValue,
          min: kMinScreenShareFps,
          max: kMaxScreenShareFps,
          divisions: kMaxScreenShareFps - kMinScreenShareFps,
          value: fps,
          clampValue: clampScreenShareFps,
          onChanged: onFpsChanged,
          onChangeEnd: onFpsChangeEnd,
        ),
        const SizedBox(height: 4),
        ScreenShareSettingSlider(
          sliderKey: const Key('screenSharePicker.bitrateSlider'),
          title: l10n.voiceScreenShareBitrateTitle,
          titleStyle: MvText.dim,
          headerPadding: const EdgeInsets.symmetric(horizontal: 2),
          formatValue: l10n.voiceScreenShareBitrateValue,
          min: kMinScreenShareBitrateKbps,
          max: kMaxScreenShareBitrateKbps,
          // 100 kbps 刻み。
          divisions:
              (kMaxScreenShareBitrateKbps - kMinScreenShareBitrateKbps) ~/ 100,
          value: bitrate,
          clampValue: clampScreenShareBitrateKbps,
          onChanged: onBitrateChanged,
          onChangeEnd: onBitrateChangeEnd,
        ),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: const Key('screenSharePicker.audioToggle'),
          child: VoiceSettingsToggleCard(
            title: l10n.voiceScreenShareAudioTitle,
            sub: l10n.voiceScreenShareAudioSub,
            value: settings.screenShareAudioEnabled,
            onChanged: onAudioChanged,
          ),
        ),
      ],
    );
  }
}

class PickerFooter extends StatelessWidget {
  const PickerFooter({super.key, required this.onStart});

  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            key: const Key('screenSharePicker.cancelButton'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.commonCancel),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const Key('screenSharePicker.startButton'),
            onPressed: onStart,
            child: Text(l10n.voiceScreenShareStartAction),
          ),
        ],
      ),
    );
  }
}
