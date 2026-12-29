// 画像切り抜きダイアログの縦横比ツールバー。

import 'package:material_ui/material_ui.dart';
import 'package:sardry_image_tools/sardry_image_tools.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';

/// 縦横比プリセットとリセットボタンを横スクロールで並べるツールバー。
class CropRatioBar extends StatelessWidget {
  const CropRatioBar({super.key, required this.controller});

  final ImageCropController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final options = <(CropAspectRatio, String, String)>[
      (CropAspectRatio.free, l10n.chatCropFree, 'free'),
      (CropAspectRatio.square, l10n.chatCropRatioSquare, 'square'),
      (CropAspectRatio.ratio4x3, l10n.chatCropRatio43, '4x3'),
      (CropAspectRatio.ratio16x9, l10n.chatCropRatio169, '16x9'),
      (CropAspectRatio.ratio3x4, l10n.chatCropRatio34, '3x4'),
      (CropAspectRatio.ratio9x16, l10n.chatCropRatio916, '9x16'),
    ];
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (ratio, label, id) in options) ...[
                _CropChip(
                  key: Key('imageCrop.ratio.$id'),
                  label: label,
                  selected: controller.aspectRatio == ratio,
                  onTap: () => controller.setAspectRatio(ratio),
                ),
                const SizedBox(width: 6),
              ],
              _CropChip(
                key: const Key('imageCrop.reset'),
                label: l10n.chatCropReset,
                selected: false,
                onTap: () {
                  controller.setAspectRatio(CropAspectRatio.free);
                  controller.reset();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CropChip extends StatelessWidget {
  const _CropChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final shape = RoundedRectangleBorder(
      borderRadius: MvRadius.brPill,
      side: BorderSide(color: selected ? colors.accent : colors.border),
    );
    return Material(
      color: selected ? colors.accentSurface : colors.cardRaised,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? colors.accentText : colors.textSoft,
            ),
          ),
        ),
      ),
    );
  }
}
