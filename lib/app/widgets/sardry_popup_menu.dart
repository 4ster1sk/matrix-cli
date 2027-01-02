// ポップアップメニュー共通コンポーネント（左アイコン ＋ ラベル ＋ 右トグル）。

import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// ポップアップメニュー項目の共通レイアウト定数。
abstract final class SardryPopupMenu {
  /// 1 行の最小高さ。
  static const double itemHeight = 42.0;

  /// 危険操作の前の区切り線の高さ。
  static const double dividerHeight = 12.0;

  /// メニュー幅の制約。
  static const BoxConstraints constraints = BoxConstraints(
    minWidth: 240,
    maxWidth: 380,
  );

  /// メニュー左端からアイコン左端までの距離。
  static const double horizontalPadding = 14.0;

  /// ホバーハイライトをメニュー端から内側へ寄せる量。
  static const double hoverInset = 6.0;

  /// ホバーハイライト内側からコンテンツまでの水平余白。
  ///
  /// [hoverInset] と合わせて [horizontalPadding] になる。
  static const double itemInnerHorizontalPadding =
      horizontalPadding - hoverInset;
}

/// メニュー内に置く 36 × 20 px のコンパクトトグル。
class SardryMenuToggleSwitch extends StatelessWidget {
  const SardryMenuToggleSwitch({
    super.key,
    required this.value,
    this.enabled = true,
  });

  final bool value;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final Color trackColor;
    final Color thumbColor;
    final Border? border;
    if (!enabled) {
      trackColor = colors.border;
      border = Border.all(color: colors.border, width: 1.2);
      thumbColor = colors.textDim;
    } else if (value) {
      trackColor = colors.accentBright;
      border = null;
      thumbColor = colors.onAccent;
    } else {
      trackColor = colors.input;
      border = Border.all(color: colors.borderStrong, width: 1.2);
      thumbColor = colors.textMuted;
    }

    return ExcludeSemantics(
      child: AnimatedContainer(
        width: 36,
        height: 20,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: MvRadius.brPill,
        ),
        // 枠線は前景で描画し、レイアウト（つまみの内側余白 3px）に影響させない。
        // ON でも非 null の BoxDecoration を渡して要素ツリーの構造を保ち、
        // 切り替え時に子の AnimatedAlign が再生成されないようにする。
        foregroundDecoration: BoxDecoration(
          borderRadius: MvRadius.brPill,
          border: border,
        ),
        child: AnimatedAlign(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            width: 14,
            height: 14,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: thumbColor,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

/// 左アイコン ＋ ラベルの通常アクション / 危険アクション項目。
///
/// タップするとメニューを閉じ、[PopupMenuItem.value] を返す。
class SardryPopupMenuActionItem<T> extends PopupMenuItem<T> {
  SardryPopupMenuActionItem({
    super.key,
    required super.value,
    required this.icon,
    required this.label,
    this.active = false,
    this.danger = false,
    super.enabled = true,
    super.onTap,
  }) : super(
         height: SardryPopupMenu.itemHeight,
         padding: const EdgeInsets.symmetric(
           horizontal: SardryPopupMenu.horizontalPadding,
         ),
         child: Builder(
           builder: (context) {
             final colors = context.appColors;
             final baseIconColor = danger
                 ? colors.danger
                 : active
                 ? colors.accentText
                 : colors.textMuted;
             final baseLabelColor = danger ? colors.danger : colors.text;
             final iconColor = enabled
                 ? baseIconColor
                 : baseIconColor.withValues(alpha: 0.38);
             final labelColor = enabled
                 ? baseLabelColor
                 : baseLabelColor.withValues(alpha: 0.38);
             return Row(
               children: [
                 SizedBox(
                   width: 20,
                   child: Center(child: Icon(icon, size: 18, color: iconColor)),
                 ),
                 const SizedBox(width: 12),
                 Flexible(
                   child: Text(
                     label,
                     maxLines: 1,
                     overflow: TextOverflow.ellipsis,
                     style: TextStyle(
                       fontSize: 13.5,
                       fontWeight: FontWeight.w500,
                       color: labelColor,
                     ),
                   ),
                 ),
               ],
             );
           },
         ),
       );

  final IconData icon;
  final String label;

  /// 適用済み状態（例: 切り抜き済み）としてアイコンをアクセント色にする。
  final bool active;

  /// 危険操作としてアイコン・ラベルを危険色にする。
  final bool danger;

  @override
  PopupMenuItemState<T, SardryPopupMenuActionItem<T>> createState() =>
      _SardryPopupMenuActionItemState<T>();
}

class _SardryPopupMenuActionItemState<T>
    extends PopupMenuItemState<T, SardryPopupMenuActionItem<T>> {
  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = widget.enabled;
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.menuItem,
        enabled: enabled,
        button: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SardryPopupMenu.hoverInset,
          ),
          child: InkWell(
            onTap: enabled ? handleTap : null,
            canRequestFocus: enabled,
            hoverColor: colors.hover,
            borderRadius: MvRadius.brSm,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.height),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SardryPopupMenu.itemInnerHorizontalPadding,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: buildChild(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// トグル項目の値変更コールバック。
///
/// 変更を受理した場合は `true`、拒否した場合は `false` を返す。
typedef SardryPopupMenuToggleChanged = bool Function(bool value);

/// 左アイコン ＋ ラベル ＋ 右トグルの項目。
///
/// [PopupMenuEntry] を直接継承し、タップしてもメニューを閉じずに切り替える。
class SardryPopupMenuToggleItem<T> extends PopupMenuEntry<T> {
  const SardryPopupMenuToggleItem({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.height = SardryPopupMenu.itemHeight,
  });

  final IconData icon;
  final String label;
  final bool value;
  final SardryPopupMenuToggleChanged onChanged;
  final bool enabled;

  @override
  final double height;

  @override
  bool represents(T? value) => false;

  @override
  State<SardryPopupMenuToggleItem<T>> createState() =>
      _SardryPopupMenuToggleItemState<T>();
}

class _SardryPopupMenuToggleItemState<T>
    extends State<SardryPopupMenuToggleItem<T>> {
  late bool _value = widget.value;

  @override
  void didUpdateWidget(covariant SardryPopupMenuToggleItem<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _value) {
      _value = widget.value;
    }
  }

  void _handleTap() {
    if (!widget.enabled) return;
    final next = !_value;
    final accepted = widget.onChanged(next);
    if (!accepted || !mounted) return;
    setState(() => _value = next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final baseIconColor = _value ? colors.accentText : colors.textMuted;
    final baseLabelColor = _value ? colors.textStrong : colors.text;
    final iconColor = widget.enabled
        ? baseIconColor
        : baseIconColor.withValues(alpha: 0.38);
    final labelColor = widget.enabled
        ? baseLabelColor
        : baseLabelColor.withValues(alpha: 0.38);

    return Semantics(
      role: SemanticsRole.menuItem,
      button: true,
      label: widget.label,
      toggled: _value,
      enabled: widget.enabled,
      onTap: widget.enabled ? _handleTap : null,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SardryPopupMenu.hoverInset,
        ),
        child: InkWell(
          onTap: widget.enabled ? _handleTap : null,
          canRequestFocus: widget.enabled,
          hoverColor: colors.hover,
          borderRadius: MvRadius.brSm,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: widget.height),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SardryPopupMenu.itemInnerHorizontalPadding,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: Center(
                      child: Icon(widget.icon, size: 18, color: iconColor),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: _value ? FontWeight.w600 : FontWeight.w500,
                        color: labelColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SardryMenuToggleSwitch(
                    value: _value,
                    enabled: widget.enabled,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
