// 設定画面の各節で共用するウィジェット。

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// ラジオ選択のカード（送信キー・表示言語の選択で共用）。
class SettingsChoiceCard extends StatelessWidget {
  const SettingsChoiceCard({
    super.key,
    required this.selected,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.tapKey,
  });

  final bool selected;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// タップ対象（InkWell）に付けるテスト用キー。
  final Key? tapKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected
            ? MvColors.accentSurface.withValues(alpha: 0.45)
            : MvColors.cardRaised,
        shape: RoundedRectangleBorder(
          borderRadius: MvRadius.brLg,
          side: BorderSide(color: selected ? MvColors.accent : MvColors.border),
        ),
        child: InkWell(
          key: tapKey,
          borderRadius: MvRadius.brLg,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: selected ? MvColors.accentBright : MvColors.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: MvText.handle),
                      ],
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
