// 添付タイル用のファイル名ランダム化トグルボタン。

import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// 添付タイル左上に重ねる小さな円形のランダム名トグルボタン。
class PendingAttachmentRandomizeButton extends StatelessWidget {
  const PendingAttachmentRandomizeButton({
    super.key,
    required this.active,
    required this.enabled,
    required this.tooltip,
    required this.onTap,
    this.buttonKey,
    this.semanticsKey,
  });

  final bool active;
  final bool enabled;
  final String tooltip;
  final VoidCallback onTap;
  final Key? buttonKey;
  final Key? semanticsKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        key: semanticsKey,
        container: true,
        button: true,
        toggled: active,
        enabled: enabled,
        label: tooltip,
        onTap: enabled ? onTap : null,
        excludeSemantics: true,
        child: SizedBox.square(
          // 見た目の丸は 20px のまま、タップ領域だけ 28px に広げる。
          dimension: 28,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: buttonKey,
              customBorder: const CircleBorder(),
              onTap: enabled ? onTap : null,
              child: Center(
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? colors.accent
                        : colors.background.withValues(alpha: 0.82),
                    border: Border.all(
                      color: active ? colors.accent : colors.borderStrong,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.shuffle,
                      size: 12,
                      color: active
                          ? colors.onAccent
                          : enabled
                          ? colors.textStrong
                          : colors.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
