// 画面共有のキャプチャ元を選ぶダイアログ。
//
// モニター（画面全体）とウィンドウをタブで切り替え、サムネイル付きの
// グリッドから 1 つ選ばせる。ダイアログ下部には開始前のクイック設定
// （解像度・フレームレート・ビットレート・システム音声）を置き、
// 変更はその場で [broadcastSettingsProvider] へ保存する。
//
// プラットフォーム分岐は持たない。画面共有が使えない環境では
// 呼び出し側（通話画面）がこのダイアログを開かない前提。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../broadcast_settings.dart';
import '../voice_models.dart';
import '../voice_providers.dart';
import 'voice_settings_widgets.dart';

/// 画面共有のキャプチャ元を選ばせる。
///
/// 共有を開始すると選んだ [VoiceScreenShareSource] を返す。
/// キャンセル・バリアタップ・Esc では null を返し、何も通知しない。
Future<VoiceScreenShareSource?> showScreenSharePickerDialog(
  BuildContext context,
) => showDialog<VoiceScreenShareSource>(
  context: context,
  builder: (_) => const ScreenSharePickerDialog(),
);

/// [showScreenSharePickerDialog] の本体。
class ScreenSharePickerDialog extends ConsumerStatefulWidget {
  const ScreenSharePickerDialog({super.key});

  @override
  ConsumerState<ScreenSharePickerDialog> createState() =>
      _ScreenSharePickerDialogState();
}

class _ScreenSharePickerDialogState
    extends ConsumerState<ScreenSharePickerDialog> {
  /// 取得済みのキャプチャ元（未取得なら null）。
  List<VoiceScreenShareSource>? _sources;

  /// 直近の取得失敗。null なら失敗していない。
  Object? _error;

  bool _loading = true;

  /// ウィンドウタブを選択中か（false ならモニター）。
  bool _windowsTab = false;

  VoiceScreenShareSource? _selected;

  /// スライダーのドラッグ中だけ使う表示用の値。null なら設定値を表示する。
  double? _draggingFps;
  double? _draggingBitrate;

  /// 古い取得結果が新しい結果を上書きしないための世代番号。
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    // 初回は initState から呼ばれるので、まだ build されていないうちは
    // setState せずにフィールドだけ整える。
    if (_loading) {
      _error = null;
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final sources = await ref
          .read(voiceControllerProvider)
          .listScreenShareSources();
      if (!mounted || token != _loadToken) return;
      setState(() {
        _sources = sources;
        _loading = false;
        // 再読み込みで閉じられたソースは選択を解除する。残っていれば維持する。
        final selected = _selected;
        if (selected != null) {
          _selected = _sourceById(sources, selected.id);
        }
      });
    } on Object catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _error = e;
        _loading = false;
        // 取得に失敗したら、以前の選択を残さない（開始ボタンも無効になる）。
        _selected = null;
      });
    }
  }

  static VoiceScreenShareSource? _sourceById(
    List<VoiceScreenShareSource> sources,
    String id,
  ) {
    for (final source in sources) {
      if (source.id == id) return source;
    }
    return null;
  }

  void _update(BroadcastSettings Function(BroadcastSettings) change) {
    unawaited(ref.read(broadcastSettingsProvider.notifier).change(change));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings =
        ref.watch(broadcastSettingsProvider).value ?? const BroadcastSettings();

    final sources = _sources ?? const <VoiceScreenShareSource>[];
    final visible = <VoiceScreenShareSource>[
      for (final source in sources)
        if (source.isWindow == _windowsTab) source,
    ];

    // 開始できるのは、読み込みも失敗もしておらず、選択中のソースが
    // いま表示しているタブに含まれているときだけ。
    VoiceScreenShareSource? visibleSelection;
    final selected = _selected;
    if (!_loading && _error == null && selected != null) {
      for (final source in visible) {
        if (source.id == selected.id) {
          visibleSelection = source;
          break;
        }
      }
    }

    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    final fps = (_draggingFps ?? settings.screenShareFps.toDouble()).clamp(
      kMinScreenShareFps.toDouble(),
      kMaxScreenShareFps.toDouble(),
    );
    final bitrate =
        (_draggingBitrate ?? settings.screenShareBitrateKbps.toDouble()).clamp(
          kMinScreenShareBitrateKbps.toDouble(),
          kMaxScreenShareBitrateKbps.toDouble(),
        );

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      backgroundColor: MvColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: MvRadius.brCard,
        side: BorderSide(color: MvColors.border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 760, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(l10n),
            _buildTabs(l10n),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                children: [
                  _buildSourceArea(l10n, visible),
                  const SizedBox(height: 18),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  _buildQuickSettings(l10n, settings, fps, bitrate),
                ],
              ),
            ),
            const Divider(height: 1),
            _buildFooter(l10n, visibleSelection),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(AppLocalizations l10n) => Padding(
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

  Widget _buildTabs(AppLocalizations l10n) => Padding(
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
                _buildTab(
                  key: const Key('screenSharePicker.tabScreen'),
                  label: l10n.voiceScreenShareTabScreens,
                  icon: Icons.monitor_outlined,
                  selected: !_windowsTab,
                  onTap: () {
                    if (!_windowsTab) return;
                    setState(() {
                      _windowsTab = false;
                      // 表示していないタブの選択を持ち越さない。
                      _selected = null;
                    });
                  },
                ),
                _buildTab(
                  key: const Key('screenSharePicker.tabWindow'),
                  label: l10n.voiceScreenShareTabWindows,
                  icon: Icons.web_asset_outlined,
                  selected: _windowsTab,
                  onTap: () {
                    if (_windowsTab) return;
                    setState(() {
                      _windowsTab = true;
                      _selected = null;
                    });
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Opacity(
          opacity: _loading ? 0.4 : 1,
          child: MvRoundButton(
            key: const Key('screenSharePicker.reloadButton'),
            icon: Icons.refresh,
            tooltip: l10n.voiceScreenShareReload,
            onPressed: _loading ? null : () => unawaited(_load()),
          ),
        ),
      ],
    ),
  );

  Widget _buildTab({
    required Key key,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: key,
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

  Widget _buildSourceArea(
    AppLocalizations l10n,
    List<VoiceScreenShareSource> visible,
  ) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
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
              onPressed: () => unawaited(_load()),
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
              _windowsTab ? Icons.web_asset_outlined : Icons.monitor_outlined,
              size: 30,
              color: MvColors.textDim,
            ),
            const SizedBox(height: 8),
            Text(
              _windowsTab
                  ? l10n.voiceScreenShareEmptyWindows
                  : l10n.voiceScreenShareEmptyScreens,
              key: Key(
                _windowsTab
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
            return _SourceCard(
              // 並び替え・再読み込みでも同位置の要素を使い回さない。
              key: ValueKey(source.id),
              testKey: Key('screenSharePicker.source.${source.id}'),
              source: source,
              selected: _selected?.id == source.id,
              onTap: () => setState(() => _selected = source),
            );
          },
        );
      },
    );
  }

  Widget _buildQuickSettings(
    AppLocalizations l10n,
    BroadcastSettings settings,
    double fps,
    double bitrate,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Icon(Icons.tune, size: 15, color: MvColors.textMuted),
          const SizedBox(width: 6),
          Text(l10n.voiceScreenShareQuickSettingsTitle, style: MvText.section),
        ],
      ),
      const SizedBox(height: 12),
      Text(l10n.voiceScreenShareResolutionTitle, style: MvText.dim),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final resolution in ScreenShareResolution.values)
            _buildResolutionChip(l10n, settings, resolution),
        ],
      ),
      const SizedBox(height: 14),
      _buildSliderHeader(
        l10n.voiceScreenShareFpsTitle,
        l10n.voiceScreenShareFpsValue(fps.round()),
      ),
      Slider(
        key: const Key('screenSharePicker.fpsSlider'),
        min: kMinScreenShareFps.toDouble(),
        max: kMaxScreenShareFps.toDouble(),
        divisions: kMaxScreenShareFps - kMinScreenShareFps,
        value: fps,
        label: l10n.voiceScreenShareFpsValue(fps.round()),
        semanticFormatterCallback: (v) =>
            l10n.voiceScreenShareFpsValue(clampScreenShareFps(v.round())),
        onChanged: (v) => setState(
          () => _draggingFps = clampScreenShareFps(v.round()).toDouble(),
        ),
        onChangeEnd: (v) {
          final next = clampScreenShareFps(v.round());
          setState(() => _draggingFps = null);
          _update((s) => s.copyWith(screenShareFps: next));
        },
      ),
      const SizedBox(height: 4),
      _buildSliderHeader(
        l10n.voiceScreenShareBitrateTitle,
        l10n.voiceScreenShareBitrateValue(bitrate.round()),
      ),
      Slider(
        key: const Key('screenSharePicker.bitrateSlider'),
        min: kMinScreenShareBitrateKbps.toDouble(),
        max: kMaxScreenShareBitrateKbps.toDouble(),
        // 100 kbps 刻み。
        divisions:
            (kMaxScreenShareBitrateKbps - kMinScreenShareBitrateKbps) ~/ 100,
        value: bitrate,
        label: l10n.voiceScreenShareBitrateValue(bitrate.round()),
        semanticFormatterCallback: (v) => l10n.voiceScreenShareBitrateValue(
          clampScreenShareBitrateKbps(v.round()),
        ),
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
      const SizedBox(height: 10),
      KeyedSubtree(
        key: const Key('screenSharePicker.audioToggle'),
        child: VoiceSettingsToggleCard(
          title: l10n.voiceScreenShareAudioTitle,
          sub: l10n.voiceScreenShareAudioSub,
          value: settings.screenShareAudioEnabled,
          onChanged: (v) =>
              _update((s) => s.copyWith(screenShareAudioEnabled: v)),
        ),
      ),
    ],
  );

  Widget _buildSliderHeader(String title, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: Row(
      children: [
        Expanded(child: Text(title, style: MvText.dim)),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: MvColors.accentText,
          ),
        ),
      ],
    ),
  );

  Widget _buildResolutionChip(
    AppLocalizations l10n,
    BroadcastSettings settings,
    ScreenShareResolution resolution,
  ) {
    final selected = settings.screenShareResolution == resolution;
    return ChoiceChip(
      key: Key('screenSharePicker.resolution.${resolution.name}'),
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

  Widget _buildFooter(
    AppLocalizations l10n,
    VoiceScreenShareSource? selected,
  ) => Padding(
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
          onPressed: selected == null
              ? null
              : () => Navigator.of(context).pop(selected),
          child: Text(l10n.voiceScreenShareStartAction),
        ),
      ],
    ),
  );
}

/// サムネイル付きのキャプチャ元カード。
class _SourceCard extends StatelessWidget {
  const _SourceCard({
    super.key,
    required this.testKey,
    required this.source,
    required this.selected,
    required this.onTap,
  });

  /// テストから掴むためのキー（ソース ID 由来）。
  final Key testKey;

  final VoiceScreenShareSource source;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final thumbnail = source.thumbnail;
    return Semantics(
      key: testKey,
      button: true,
      selected: selected,
      label: source.name,
      // カード内の Text と二重に読み上げない（ラベルはこのノードだけ）。
      excludeSemantics: true,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: MvRadius.brLg,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: selected ? MvColors.accentSurface : MvColors.cardRaised,
                borderRadius: MvRadius.brLg,
                border: Border.all(
                  color: selected ? MvColors.accentBright : MvColors.border,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: thumbnail == null || thumbnail.isEmpty
                        ? _placeholder()
                        : Image.memory(
                            thumbnail,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => _placeholder(),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 5, 8, 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            source.isWindow
                                ? Icons.web_asset_outlined
                                : Icons.monitor_outlined,
                            size: 12,
                            color: selected
                                ? MvColors.accentText
                                : MvColors.textDim,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            source.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? MvColors.textStrong
                                  : MvColors.textSoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
    color: MvColors.input,
    alignment: Alignment.center,
    child: Icon(
      source.isWindow ? Icons.web_asset_outlined : Icons.monitor_outlined,
      size: 30,
      color: MvColors.textDim,
    ),
  );
}
