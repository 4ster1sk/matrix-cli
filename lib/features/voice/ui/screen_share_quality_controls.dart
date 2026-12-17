// 画面共有の画質（解像度・フレームレート・ビットレート）とコーデックの操作部品、
// 配信中の送信状態（実際に使われたエンコーダーなど）の表示、配信中に開く画質パネル。
//
// 設定画面・共有開始ダイアログ・配信中の画質パネルで共用し、値は
// [broadcastSettingsProvider] と同期して変更のたびに保存する。配信中の
// 送信解像度・フレームレート・ビットレートは VoiceController 側で即時反映される。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../broadcast_settings.dart';
import '../screen_share_stats.dart';
import '../voice_providers.dart';
import 'voice_settings_widgets.dart';

void _updateSettings(
  WidgetRef ref,
  BroadcastSettings Function(BroadcastSettings) change,
) => unawaited(ref.read(broadcastSettingsProvider.notifier).change(change));

/// 解像度（カスタムの幅・高さを含む）・フレームレート・ビットレートの操作部品。
///
/// テスト用キーは `'$keyPrefix.…'`（`resolution.<name>` / `customWidth` /
/// `customHeight` / `fpsSlider` / `bitrateSlider` / `bitrateInput`）。
class ScreenShareQualityControls extends ConsumerStatefulWidget {
  const ScreenShareQualityControls({
    super.key,
    required this.keyPrefix,
    this.labelStyle,
    this.sliderHeaderPadding = EdgeInsets.zero,
  });

  final String keyPrefix;

  /// 見出し（解像度・フレームレート・ビットレート）の文字スタイル。
  final TextStyle? labelStyle;

  final EdgeInsetsGeometry sliderHeaderPadding;

  @override
  ConsumerState<ScreenShareQualityControls> createState() =>
      _ScreenShareQualityControlsState();
}

class _ScreenShareQualityControlsState
    extends ConsumerState<ScreenShareQualityControls> {
  /// スライダーのドラッグ中だけ使う表示用の値。null なら設定値を表示する。
  double? _draggingFps;
  double? _draggingBitrate;

  void _update(BroadcastSettings Function(BroadcastSettings) change) =>
      _updateSettings(ref, change);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings =
        ref.watch(broadcastSettingsProvider).value ?? const BroadcastSettings();
    final prefix = widget.keyPrefix;
    final labelStyle = widget.labelStyle ?? MvText.section;
    final fps = (_draggingFps ?? settings.screenShareFps.toDouble()).clamp(
      kMinScreenShareFps.toDouble(),
      kMaxScreenShareFps.toDouble(),
    );
    final bitrate =
        (_draggingBitrate ?? settings.screenShareBitrateKbps.toDouble()).clamp(
          kMinScreenShareBitrateKbps.toDouble(),
          kMaxScreenShareBitrateKbps.toDouble(),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.voiceScreenShareResolutionTitle, style: labelStyle),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: ScreenShareResolutionChips(
            keyPrefix: prefix,
            value: settings.screenShareResolution,
            onChanged: (resolution) =>
                _update((s) => s.copyWith(screenShareResolution: resolution)),
          ),
        ),
        if (settings.screenShareResolution == ScreenShareResolution.custom) ...[
          const SizedBox(height: 10),
          _buildCustomSize(l10n, settings),
        ],
        const SizedBox(height: 14),
        ScreenShareSettingSlider(
          sliderKey: Key('$prefix.fpsSlider'),
          title: l10n.voiceScreenShareFpsTitle,
          titleStyle: widget.labelStyle,
          headerPadding: widget.sliderHeaderPadding,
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
        const SizedBox(height: 4),
        ScreenShareSettingSlider(
          sliderKey: Key('$prefix.bitrateSlider'),
          title: l10n.voiceScreenShareBitrateTitle,
          titleStyle: widget.labelStyle,
          headerPadding: widget.sliderHeaderPadding,
          formatValue: l10n.voiceScreenShareBitrateValue,
          min: kMinScreenShareBitrateKbps,
          max: kMaxScreenShareBitrateKbps,
          // 100 kbps 刻み。細かい値は下の入力欄で指定する。
          divisions:
              (kMaxScreenShareBitrateKbps - kMinScreenShareBitrateKbps) ~/ 100,
          value: bitrate,
          clampValue: clampScreenShareBitrateKbps,
          onChanged: (v) => setState(() => _draggingBitrate = v),
          onChangeEnd: (next) {
            setState(() => _draggingBitrate = null);
            _update((s) => s.copyWith(screenShareBitrateKbps: next));
          },
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 200,
            child: ScreenShareNumberField(
              fieldKey: Key('$prefix.bitrateInput'),
              label: l10n.voiceScreenShareBitrateInputLabel,
              value: settings.screenShareBitrateKbps,
              clamp: clampScreenShareBitrateKbps,
              onCommitted: (v) =>
                  _update((s) => s.copyWith(screenShareBitrateKbps: v)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCustomSize(AppLocalizations l10n, BroadcastSettings settings) {
    final prefix = widget.keyPrefix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 120,
              child: ScreenShareNumberField(
                fieldKey: Key('$prefix.customWidth'),
                label: l10n.voiceScreenShareCustomWidth,
                value: settings.screenShareCustomWidth,
                clamp: clampScreenShareCustomWidth,
                onCommitted: (v) =>
                    _update((s) => s.copyWith(screenShareCustomWidth: v)),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Text('×', style: TextStyle(color: MvColors.textMuted)),
            ),
            SizedBox(
              width: 120,
              child: ScreenShareNumberField(
                fieldKey: Key('$prefix.customHeight'),
                label: l10n.voiceScreenShareCustomHeight,
                value: settings.screenShareCustomHeight,
                clamp: clampScreenShareCustomHeight,
                onCommitted: (v) =>
                    _update((s) => s.copyWith(screenShareCustomHeight: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          l10n.voiceScreenShareCustomSizeNote(
            kMinScreenShareCustomWidth,
            kMinScreenShareCustomHeight,
            kMaxScreenShareCustomWidth,
            kMaxScreenShareCustomHeight,
          ),
          style: MvText.handle,
        ),
      ],
    );
  }
}

/// 整数を入力する欄。Enter またはフォーカスが外れたときに範囲へ丸めて確定する。
///
/// 入力中でなければ [value] の変化（スライダー操作など）に表示を合わせる。
class ScreenShareNumberField extends StatefulWidget {
  const ScreenShareNumberField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.value,
    required this.clamp,
    required this.onCommitted,
  });

  final Key fieldKey;
  final String label;
  final int value;
  final int Function(int value) clamp;
  final ValueChanged<int> onCommitted;

  @override
  State<ScreenShareNumberField> createState() => _ScreenShareNumberFieldState();
}

class _ScreenShareNumberFieldState extends State<ScreenShareNumberField> {
  late final TextEditingController _text = TextEditingController(
    text: '${widget.value}',
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant ScreenShareNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.value != widget.value) {
      _text.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final parsed = int.tryParse(_text.text.trim());
    if (parsed == null) {
      // 空や不正な入力は元の値に戻す。
      _text.text = '${widget.value}';
      return;
    }
    final next = widget.clamp(parsed);
    _text.text = '$next';
    if (next != widget.value) widget.onCommitted(next);
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: _text,
    focusNode: _focus,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: const TextStyle(fontSize: 13),
    decoration: InputDecoration(
      isDense: true,
      labelText: widget.label,
      labelStyle: const TextStyle(fontSize: 12),
    ),
    onSubmitted: (_) => _commit(),
  );
}

/// コーデック（VP8 / VP9 / H.264）の選択部品。
///
/// テスト用キーは `'$keyPrefix.codec.<name>'`。
class ScreenShareCodecControls extends ConsumerWidget {
  const ScreenShareCodecControls({
    super.key,
    required this.keyPrefix,
    this.labelStyle,
  });

  final String keyPrefix;
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings =
        ref.watch(broadcastSettingsProvider).value ?? const BroadcastSettings();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.voiceScreenShareCodecTitle,
          style: labelStyle ?? MvText.section,
        ),
        const SizedBox(height: 6),
        VoiceChoiceChips<ScreenShareCodec>(
          keyPrefix: '$keyPrefix.codec',
          values: ScreenShareCodec.values,
          value: settings.screenShareCodec,
          labelOf: (c) => c.label,
          keyOf: (c) => c.name,
          onChanged: (c) =>
              _updateSettings(ref, (s) => s.copyWith(screenShareCodec: c)),
        ),
        const SizedBox(height: 4),
        Text(l10n.voiceScreenShareCodecNote, style: MvText.handle),
      ],
    );
  }
}

/// 自分の画面共有の送信状態（エンコーダー・コーデック・送信解像度など）。
class ScreenShareStatsView extends ConsumerWidget {
  const ScreenShareStatsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final stats = ref.watch(screenShareStatsProvider).value;
    return MvCard(
      key: const Key('screenShareStats'),
      shadow: false,
      color: MvColors.cardRaised,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.voiceScreenShareStatsTitle, style: MvText.section),
          const SizedBox(height: 6),
          if (stats == null)
            Text(l10n.voiceScreenShareStatsLoading, style: MvText.dim)
          else
            ..._rows(l10n, stats),
        ],
      ),
    );
  }

  static List<Widget> _rows(AppLocalizations l10n, ScreenShareSendStats stats) {
    final s = stats.sample;
    final unknown = l10n.voiceScreenShareStatsUnknown;
    final encoderName = s.encoderImplementation;
    final encoder = encoderName == null
        ? unknown
        : s.powerEfficientEncoder == true
        ? l10n.voiceScreenShareStatsEncoderHardware(encoderName)
        : encoderName;
    final codec = s.codec?.label ?? s.codecMimeType ?? unknown;
    final width = s.frameWidth;
    final height = s.frameHeight;
    final sourceWidth = s.sourceWidth;
    final sourceHeight = s.sourceHeight;
    final String resolution;
    if (width == null || height == null) {
      resolution = unknown;
    } else if (sourceWidth != null &&
        sourceHeight != null &&
        (sourceWidth != width || sourceHeight != height)) {
      resolution = l10n.voiceScreenShareStatsSizeWithSource(
        width,
        height,
        sourceWidth,
        sourceHeight,
      );
    } else {
      resolution = l10n.voiceScreenShareStatsSize(width, height);
    }
    final fps = s.framesPerSecond;
    final bitrate = stats.bitrateBps;
    final limitation = switch (s.qualityLimitation) {
      null => unknown,
      ScreenShareQualityLimitation.none =>
        l10n.voiceScreenShareStatsLimitationNone,
      ScreenShareQualityLimitation.bandwidth =>
        l10n.voiceScreenShareStatsLimitationBandwidth,
      ScreenShareQualityLimitation.cpu =>
        l10n.voiceScreenShareStatsLimitationCpu,
      ScreenShareQualityLimitation.other =>
        l10n.voiceScreenShareStatsLimitationOther,
    };
    return [
      _row('encoder', l10n.voiceScreenShareStatsEncoder, encoder),
      _row('codec', l10n.voiceScreenShareStatsCodec, codec),
      _row('resolution', l10n.voiceScreenShareStatsResolution, resolution),
      _row(
        'fps',
        l10n.voiceScreenShareStatsFps,
        fps == null ? unknown : l10n.voiceScreenShareFpsValue(fps.round()),
      ),
      _row(
        'bitrate',
        l10n.voiceScreenShareStatsBitrate,
        bitrate == null
            ? unknown
            : l10n.voiceScreenShareStatsBitrateValue(
                (bitrate / 1000000).toStringAsFixed(1),
              ),
      ),
      _row('limitation', l10n.voiceScreenShareStatsLimitation, limitation),
    ];
  }

  static Widget _row(String key, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 110, child: Text(label, style: MvText.dim)),
        Expanded(
          child: Text(
            value,
            key: Key('screenShareStats.$key'),
            style: const TextStyle(fontSize: 12.5, color: MvColors.textStrong),
          ),
        ),
      ],
    ),
  );
}

/// 配信中に画質（解像度・フレームレート・ビットレート）を変えるパネルを開く。
///
/// 変更はその場で保存され、配信中の送信にすぐ反映される。送信状態も併せて表示する。
Future<void> showScreenShareQualityPanel(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (context) => const ScreenShareQualityPanel(),
    );

/// [showScreenShareQualityPanel] の本体。
class ScreenShareQualityPanel extends StatelessWidget {
  const ScreenShareQualityPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      backgroundColor: MvColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: MvRadius.brCard,
        side: BorderSide(color: MvColors.border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 10, 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.tune,
                    size: 18,
                    color: MvColors.accentBright,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.voiceScreenShareQualityTitle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: MvColors.textStrong,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('screenShareQuality.closeButton'),
                    tooltip: l10n.commonClose,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                children: [
                  const ScreenShareStatsView(),
                  const SizedBox(height: 14),
                  const ScreenShareQualityControls(
                    keyPrefix: 'screenShareQuality',
                    labelStyle: MvText.dim,
                    sliderHeaderPadding: EdgeInsets.symmetric(horizontal: 2),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.voiceScreenShareQualityLiveNote,
                    style: const TextStyle(
                      fontSize: 11,
                      color: MvColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
