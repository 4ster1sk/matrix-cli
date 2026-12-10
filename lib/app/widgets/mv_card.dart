// 浮遊角丸カード（Misskey 風）。

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

class MvCard extends StatelessWidget {
  const MvCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.color = MvColors.card,
    this.borderColor = MvColors.border,
    this.radius = MvRadius.brCard,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;
  final BorderRadius radius;
  final bool shadow;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: color,
          borderRadius: radius,
          border: Border.all(color: borderColor),
          boxShadow: shadow
              ? const [
                  BoxShadow(
                      color: Color(0x52000000),
                      blurRadius: 24,
                      offset: Offset(0, 8)),
                ]
              : null,
        ),
        child: child,
      );
}

/// 小さなラベル（`E2EE`、`m.space`、`Dev` など）。
class MvTag extends StatelessWidget {
  const MvTag(this.label,
      {super.key, this.icon, this.color = MvColors.accentBright, this.mono = false});

  final String label;
  final IconData? icon;
  final Color color;
  final bool mono;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: MvRadius.brPill,
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 10, color: color),
              const SizedBox(width: 3),
            ],
            Text(label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontFamily: mono ? MvFonts.mono : null,
                  fontFamilyFallback: mono ? MvFonts.monoFallback : null,
                )),
          ],
        ),
      );
}

/// 未読・メンション数のバッジ。
class MvCountBadge extends StatelessWidget {
  const MvCountBadge(this.count, {super.key, this.color = MvColors.danger});
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(color: color, borderRadius: MvRadius.brPill),
        alignment: Alignment.center,
        child: Text(count > 99 ? '99+' : '$count',
            style: const TextStyle(
                fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
      );
}

/// 丸いアイコンボタン（通話コントロールなど）。
class MvRoundButton extends StatelessWidget {
  const MvRoundButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 34,
    this.iconSize = 18,
    this.background = MvColors.input,
    this.foreground = MvColors.text,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color background;
  final Color foreground;

  /// オンのとき（ミュート中など）は赤系で表示する。
  final bool active;

  @override
  Widget build(BuildContext context) {
    final bg = active ? MvColors.dangerSurface : background;
    final fg = active ? MvColors.danger : foreground;
    final button = Material(
      color: bg,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox.square(
          dimension: size,
          child: Icon(icon, size: iconSize, color: fg),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
