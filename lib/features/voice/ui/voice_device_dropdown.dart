// 音声入出力デバイスの選択ドロップダウン。

import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../controller/voice_capture.dart';

/// 音声デバイスを選択するドロップダウン。
///
/// 同じ ID のデバイスが複数列挙されても先勝ちで 1 件にまとめる。選択中の ID が
/// 一覧に無い場合は既定のデバイス表示へフォールバックする。
class VoiceDeviceDropdown extends StatelessWidget {
  const VoiceDeviceDropdown({
    super.key,
    required this.title,
    required this.devices,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final List<VoiceAudioDevice> devices;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final seen = <String>{};
    final unique = [
      for (final d in devices)
        if (seen.add(d.id)) d,
    ];
    final effectiveValue = unique.any((d) => d.id == value) ? value : null;
    final sortedIds = unique.map((d) => d.id).toList()..sort();
    final fieldKey = ValueKey((effectiveValue, sortedIds.join('\u0000')));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.dim),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          key: fieldKey,
          initialValue: effectiveValue,
          isExpanded: true,
          dropdownColor: colors.cardRaised,
          items: [
            DropdownMenuItem(
              value: null,
              child: Text(context.l10n.voiceDefaultDevice),
            ),
            for (final d in unique)
              DropdownMenuItem(
                value: d.id,
                child: Text(d.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ],
    );
  }
}
