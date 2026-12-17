// 音声設定・カメラ設定・画面共有設定で共用するウィジェット。

import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../broadcast_settings.dart';

/// タイトル・補足・トグルの 1 行カード。
class VoiceSettingsToggleCard extends StatelessWidget {
  const VoiceSettingsToggleCard({
    super.key,
    required this.title,
    required this.sub,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String sub;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MvCard(
    shadow: false,
    color: MvColors.cardRaised,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: MvRadius.brCard,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 13)),
                    Text(sub, style: MvText.handle),
                  ],
                ),
              ),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 選択肢のチップ一覧（1 つだけ選べる）。画面共有の解像度・エンコーダー・コーデックで共用する。
///
/// テスト用キーは `'$keyPrefix.${keyOf(value)}'`。[enabled] が false を返す選択肢は
/// 押せない（選択中でも薄く表示する）。
class VoiceChoiceChips<T> extends StatelessWidget {
  const VoiceChoiceChips({
    super.key,
    required this.keyPrefix,
    required this.values,
    required this.value,
    required this.labelOf,
    required this.keyOf,
    required this.onChanged,
    this.enabled,
  });

  final String keyPrefix;
  final List<T> values;
  final T value;
  final String Function(T value) labelOf;
  final String Function(T value) keyOf;
  final ValueChanged<T> onChanged;
  final bool Function(T value)? enabled;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [for (final v in values) _chip(v)],
  );

  Widget _chip(T v) {
    final selected = value == v;
    final isEnabled = enabled?.call(v) ?? true;
    return Opacity(
      opacity: isEnabled ? 1 : 0.45,
      child: ChoiceChip(
        key: Key('$keyPrefix.${keyOf(v)}'),
        label: Text(labelOf(v)),
        selected: selected,
        showCheckmark: false,
        onSelected: isEnabled ? (_) => onChanged(v) : null,
        backgroundColor: MvColors.input,
        disabledColor: selected ? MvColors.accentSurface : MvColors.input,
        selectedColor: MvColors.accentSurface,
        side: BorderSide(color: selected ? MvColors.accent : MvColors.border),
        shape: const RoundedRectangleBorder(borderRadius: MvRadius.brPill),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? MvColors.accentText : MvColors.textMuted,
        ),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

/// 画面共有の解像度選択肢（元の解像度 / 480p〜2160p / カスタム）のチップ一覧。
///
/// ピッカー・設定画面・配信中の画質パネルで共用する。
/// テスト用キーは `'$keyPrefix.resolution.${r.name}'`。
class ScreenShareResolutionChips extends StatelessWidget {
  const ScreenShareResolutionChips({
    super.key,
    required this.keyPrefix,
    required this.value,
    required this.onChanged,
  });

  final String keyPrefix;
  final ScreenShareResolution value;
  final ValueChanged<ScreenShareResolution> onChanged;

  static String labelOf(
    AppLocalizations l10n,
    ScreenShareResolution resolution,
  ) => switch (resolution) {
    ScreenShareResolution.source => l10n.voiceScreenShareResolutionSource,
    ScreenShareResolution.p480 => l10n.voiceScreenShareResolution480,
    ScreenShareResolution.p720 => l10n.voiceScreenShareResolution720,
    ScreenShareResolution.p1080 => l10n.voiceScreenShareResolution1080,
    ScreenShareResolution.p1440 => l10n.voiceScreenShareResolution1440,
    ScreenShareResolution.p2160 => l10n.voiceScreenShareResolution2160,
    ScreenShareResolution.custom => l10n.voiceScreenShareResolutionCustom,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return VoiceChoiceChips<ScreenShareResolution>(
      keyPrefix: '$keyPrefix.resolution',
      values: ScreenShareResolution.values,
      value: value,
      labelOf: (r) => labelOf(l10n, r),
      keyOf: (r) => r.name,
      onChanged: onChanged,
    );
  }
}

/// 画面共有の数値設定（フレームレート・ビットレート）の見出し＋スライダー。
///
/// ピッカーと設定画面で共用し、刻み幅やフォーマットのズレを防ぐ。
class ScreenShareSettingSlider extends StatelessWidget {
  const ScreenShareSettingSlider({
    super.key,
    required this.sliderKey,
    required this.title,
    required this.formatValue,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.clampValue,
    required this.onChanged,
    required this.onChangeEnd,
    this.titleStyle,
    this.headerPadding = EdgeInsets.zero,
  });

  final Key sliderKey;
  final String title;
  final String Function(int value) formatValue;
  final int min;
  final int max;
  final int divisions;
  final double value;
  final int Function(int value) clampValue;
  final ValueChanged<double> onChanged;
  final ValueChanged<int> onChangeEnd;
  final TextStyle? titleStyle;
  final EdgeInsetsGeometry headerPadding;

  @override
  Widget build(BuildContext context) {
    final rounded = clampValue(value.round());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: headerPadding,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: titleStyle ?? const TextStyle(fontSize: 13),
                ),
              ),
              Text(
                formatValue(rounded),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: MvColors.accentText,
                ),
              ),
            ],
          ),
        ),
        Slider(
          key: sliderKey,
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: divisions,
          value: value,
          label: formatValue(rounded),
          semanticFormatterCallback: (v) => formatValue(clampValue(v.round())),
          onChanged: (v) => onChanged(clampValue(v.round()).toDouble()),
          onChangeEnd: (v) => onChangeEnd(clampValue(v.round())),
        ),
      ],
    );
  }
}
