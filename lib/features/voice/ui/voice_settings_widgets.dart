// 音声設定・カメラ設定で共用するウィジェット。

import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';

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
