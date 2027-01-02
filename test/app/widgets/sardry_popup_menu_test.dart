// ポップアップメニュー共通コンポーネントのウィジェットテスト。

import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/app/widgets/sardry_popup_menu.dart';

class _MenuHarness extends StatelessWidget {
  const _MenuHarness({
    required this.palette,
    required this.items,
    this.onSelected,
  });

  final AppPalette palette;
  final List<PopupMenuEntry<Object?>> Function() items;
  final ValueChanged<Object?>? onSelected;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      key: ObjectKey(palette),
      theme: buildAppTheme(palette),
      home: Scaffold(
        body: Center(
          child: PopupMenuButton<Object?>(
            key: const Key('menuButton'),
            tooltip: 'menu',
            icon: const Icon(Icons.more_horiz),
            constraints: SardryPopupMenu.constraints,
            onSelected: onSelected,
            itemBuilder: (context) => items(),
          ),
        ),
      ),
    );
  }
}

void main() {
  Future<void> pumpMenu(
    WidgetTester tester, {
    required AppPalette palette,
    required List<PopupMenuEntry<Object?>> Function() items,
    ValueChanged<Object?>? onSelected,
  }) async {
    await tester.pumpWidget(
      _MenuHarness(palette: palette, items: items, onSelected: onSelected),
    );
    await tester.tap(find.byKey(const Key('menuButton')));
    await tester.pumpAndSettle();
  }

  Finder switchOf(Key itemKey) => find.descendant(
    of: find.byKey(itemKey),
    matching: find.byType(SardryMenuToggleSwitch),
  );

  Finder thumbOf(Key itemKey) => find.descendant(
    of: switchOf(itemKey),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is AnimatedContainer &&
          widget.decoration is BoxDecoration &&
          (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
    ),
  );

  testWidgets('アクション項目は左アイコンとラベルが 14px から揃い、危険色と hover インセットが適用される', (
    tester,
  ) async {
    final palette = AppBuiltinThemes.purple.light;
    await pumpMenu(
      tester,
      palette: palette,
      items: () => [
        SardryPopupMenuActionItem<Object?>(
          key: const Key('crop'),
          value: 'crop',
          icon: Icons.crop,
          label: '切り抜き',
          active: true,
        ),
        const PopupMenuDivider(height: SardryPopupMenu.dividerHeight),
        SardryPopupMenuActionItem<Object?>(
          key: const Key('remove'),
          value: 'remove',
          icon: Icons.delete_outline,
          label: '削除',
          danger: true,
        ),
      ],
    );
    expect(tester.takeException(), isNull);

    final cropRect = tester.getRect(find.byKey(const Key('crop')));
    final removeRect = tester.getRect(find.byKey(const Key('remove')));
    expect(cropRect.height, SardryPopupMenu.itemHeight);
    expect(removeRect.height, SardryPopupMenu.itemHeight);

    final divider = tester.widget<PopupMenuDivider>(
      find.byType(PopupMenuDivider),
    );
    expect(divider.height, 12);
    expect(divider.height, SardryPopupMenu.dividerHeight);

    final cropIconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('crop')),
        matching: find.byIcon(Icons.crop),
      ),
    );
    final removeIconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('remove')),
        matching: find.byIcon(Icons.delete_outline),
      ),
    );
    // 20px のアイコンボックス内に 18px のアイコンを中央配置するため、
    // アイコン自体の左端は 14px + (20 - 18) / 2 = 15px になる。
    expect(
      cropIconRect.left - cropRect.left,
      SardryPopupMenu.horizontalPadding + 1,
    );
    expect(
      removeIconRect.left - removeRect.left,
      SardryPopupMenu.horizontalPadding + 1,
    );

    final cropLabelRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('crop')),
        matching: find.text('切り抜き'),
      ),
    );
    final removeLabelRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('remove')),
        matching: find.text('削除'),
      ),
    );
    expect(
      cropLabelRect.left - cropRect.left,
      SardryPopupMenu.horizontalPadding + 20 + 12,
    );
    expect(removeLabelRect.left, cropLabelRect.left);

    final cropIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('crop')),
        matching: find.byIcon(Icons.crop),
      ),
    );
    expect(cropIcon.color, palette.accentText);

    final removeIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('remove')),
        matching: find.byIcon(Icons.delete_outline),
      ),
    );
    expect(removeIcon.color, palette.danger);
    final removeLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('remove')),
        matching: find.text('削除'),
      ),
    );
    expect(removeLabel.style?.color, palette.danger);
    expect(removeLabel.style?.fontSize, 13.5);
    expect(removeLabel.style?.fontWeight, FontWeight.w500);

    final inkWell = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('crop')),
        matching: find.byType(InkWell),
      ),
    );
    expect(inkWell.hoverColor, palette.hover);
    expect(inkWell.borderRadius, MvRadius.brSm);
    final inkRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('crop')),
        matching: find.byType(InkWell),
      ),
    );
    expect(inkRect.left - cropRect.left, SardryPopupMenu.hoverInset);
    expect(cropRect.right - inkRect.right, SardryPopupMenu.hoverInset);
  });

  testWidgets('トグル項目は 42px 行・右端 36×20 トグル・左アイコン位置がアクションと一致する', (tester) async {
    final palette = AppBuiltinThemes.purple.light;
    await pumpMenu(
      tester,
      palette: palette,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('toggle'),
          icon: Icons.shuffle,
          label: 'ランダムなファイル名で送信',
          value: false,
          onChanged: (_) => true,
        ),
        SardryPopupMenuActionItem<Object?>(
          key: const Key('action'),
          value: 'crop',
          icon: Icons.crop,
          label: '切り抜き',
        ),
      ],
    );
    expect(tester.takeException(), isNull);

    final toggleRect = tester.getRect(find.byKey(const Key('toggle')));
    final actionRect = tester.getRect(find.byKey(const Key('action')));
    expect(toggleRect.height, SardryPopupMenu.itemHeight);
    expect(actionRect.height, SardryPopupMenu.itemHeight);

    final toggleIconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('toggle')),
        matching: find.byIcon(Icons.shuffle),
      ),
    );
    final actionIconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('action')),
        matching: find.byIcon(Icons.crop),
      ),
    );
    expect(
      toggleIconRect.left - toggleRect.left,
      SardryPopupMenu.horizontalPadding + 1,
    );
    expect(
      toggleIconRect.left - toggleRect.left,
      actionIconRect.left - actionRect.left,
    );

    final toggleLabelRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('toggle')),
        matching: find.text('ランダムなファイル名で送信'),
      ),
    );
    final actionLabelRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('action')),
        matching: find.text('切り抜き'),
      ),
    );
    expect(toggleLabelRect.left, actionLabelRect.left);

    final switchRect = tester.getRect(switchOf(const Key('toggle')));
    expect(switchRect.size, const Size(36, 20));
    expect(
      toggleRect.right - switchRect.right,
      SardryPopupMenu.horizontalPadding,
    );

    final inkRect = tester.getRect(
      find.descendant(
        of: find.byKey(const Key('toggle')),
        matching: find.byType(InkWell),
      ),
    );
    expect(inkRect.left - toggleRect.left, SardryPopupMenu.hoverInset);
    expect(toggleRect.right - inkRect.right, SardryPopupMenu.hoverInset);
  });

  testWidgets('長い日本語ラベルがメニュー幅 240..380 で不要に省略されない', (tester) async {
    await pumpMenu(
      tester,
      palette: AppBuiltinThemes.purple.light,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('threads'),
          icon: Icons.forum_outlined,
          label: 'スレッドの返信をタイムラインに表示',
          value: true,
          onChanged: (_) => true,
        ),
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('randomName'),
          icon: Icons.shuffle,
          label: 'ランダムなファイル名で送信',
          value: false,
          onChanged: (_) => true,
        ),
      ],
    );
    expect(tester.takeException(), isNull);

    final menuWidth = tester.getSize(find.byKey(const Key('threads'))).width;
    expect(menuWidth, inInclusiveRange(240, 380));
    for (final label in ['スレッドの返信をタイムラインに表示', 'ランダムなファイル名で送信']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
    }
  });

  testWidgets('トグルはメニューを閉じずに ON/OFF を連続切替でき、アクション選択で閉じる', (tester) async {
    final changes = <bool>[];
    final selected = <Object?>[];
    var value = false;
    await pumpMenu(
      tester,
      palette: AppBuiltinThemes.purple.light,
      onSelected: selected.add,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('toggle'),
          icon: Icons.shuffle,
          label: 'トグル項目',
          value: value,
          onChanged: (next) {
            value = next;
            changes.add(next);
            return true;
          },
        ),
        SardryPopupMenuActionItem<Object?>(
          key: const Key('action'),
          value: 'action',
          icon: Icons.crop,
          label: 'アクション項目',
        ),
      ],
    );

    final toggle = find.byKey(const Key('toggle'));
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isFalse,
    );
    final initialThumbCenter = tester.getCenter(thumbOf(const Key('toggle')));

    await tester.tap(toggle);
    await tester.pump();
    expect(changes, [true]);
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isTrue,
    );
    expect(find.text('トグル項目'), findsOneWidget);
    final align = tester.widget<AnimatedAlign>(
      find.descendant(of: toggle, matching: find.byType(AnimatedAlign)),
    );
    expect(align.alignment, Alignment.centerRight);
    expect(align.duration, const Duration(milliseconds: 160));

    await tester.pump(const Duration(milliseconds: 80));
    final midThumbCenter = tester.getCenter(thumbOf(const Key('toggle')));
    expect(midThumbCenter.dx, greaterThan(initialThumbCenter.dx));
    await tester.pumpAndSettle();
    final finalThumbCenter = tester.getCenter(thumbOf(const Key('toggle')));
    expect(finalThumbCenter.dx, greaterThan(midThumbCenter.dx));

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(changes, [true, false]);
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isFalse,
    );
    expect(find.text('トグル項目'), findsOneWidget);

    await tester.tap(find.byKey(const Key('action')));
    await tester.pumpAndSettle();
    expect(selected, ['action']);
    expect(find.text('トグル項目'), findsNothing);
  });

  testWidgets('トグル項目は単一の Semantics ノードで toggled と tap アクションを持つ', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final changes = <bool>[];
    await pumpMenu(
      tester,
      palette: AppBuiltinThemes.purple.light,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('toggle'),
          icon: Icons.visibility_outlined,
          label: '表示設定',
          value: false,
          onChanged: (next) {
            changes.add(next);
            return true;
          },
        ),
      ],
    );

    final node = find.semantics.byLabel('表示設定').evaluate().single;
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.role, SemanticsRole.menuItem);
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isToggled, Tristate.isFalse);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(changes, [true]);
    expect(find.text('表示設定'), findsOneWidget);

    final toggledNode = find.semantics.byLabel('表示設定').evaluate().single;
    expect(
      toggledNode.getSemanticsData().flagsCollection.isToggled,
      Tristate.isTrue,
    );
    handle.dispose();
  });

  testWidgets('トグルの onChanged が false を返すと表示・スイッチ・Semantics が反転しない', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final changes = <bool>[];
    await pumpMenu(
      tester,
      palette: AppBuiltinThemes.purple.light,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('toggle'),
          icon: Icons.shuffle,
          label: '拒否トグル',
          value: false,
          onChanged: (next) {
            changes.add(next);
            return false;
          },
        ),
      ],
    );

    final toggle = find.byKey(const Key('toggle'));
    final initialNode = find.semantics.byLabel('拒否トグル').evaluate().single;
    expect(
      initialNode.getSemanticsData().flagsCollection.isToggled,
      Tristate.isFalse,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(changes, [true]);
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isFalse,
    );
    final align = tester.widget<AnimatedAlign>(
      find.descendant(of: toggle, matching: find.byType(AnimatedAlign)),
    );
    expect(align.alignment, Alignment.centerLeft);
    final node = find.semantics.byLabel('拒否トグル').evaluate().single;
    expect(node.getSemanticsData().flagsCollection.isToggled, Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('無効なアクション・トグルは反応せず、無効色で描画される', (tester) async {
    final palette = AppBuiltinThemes.purple.light;
    final changes = <bool>[];
    final selected = <Object?>[];
    await pumpMenu(
      tester,
      palette: palette,
      onSelected: selected.add,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('toggle'),
          icon: Icons.shuffle,
          label: '無効トグル',
          value: false,
          enabled: false,
          onChanged: (next) {
            changes.add(next);
            return true;
          },
        ),
        SardryPopupMenuActionItem<Object?>(
          key: const Key('action'),
          value: 'remove',
          icon: Icons.delete_outline,
          label: '無効削除',
          danger: true,
          enabled: false,
        ),
      ],
    );

    final toggleIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('toggle')),
        matching: find.byIcon(Icons.shuffle),
      ),
    );
    expect(toggleIcon.color, palette.textMuted.withValues(alpha: 0.38));
    final actionIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('action')),
        matching: find.byIcon(Icons.delete_outline),
      ),
    );
    expect(actionIcon.color, palette.danger.withValues(alpha: 0.38));
    final actionLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('action')),
        matching: find.text('無効削除'),
      ),
    );
    expect(actionLabel.style?.color, palette.danger.withValues(alpha: 0.38));

    await tester.tap(find.byKey(const Key('toggle')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    expect(find.text('無効トグル'), findsOneWidget);

    await tester.tap(find.byKey(const Key('action')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(selected, isEmpty);
    expect(find.text('無効削除'), findsOneWidget);
  });

  testWidgets('ライト/ダーク両テーマで OFF/ON トグルが描画される', (tester) async {
    for (final palette in [
      AppBuiltinThemes.purple.light,
      AppBuiltinThemes.purple.dark,
    ]) {
      await pumpMenu(
        tester,
        palette: palette,
        items: () => [
          SardryPopupMenuToggleItem<Object?>(
            key: const Key('off'),
            icon: Icons.shuffle,
            label: 'OFF',
            value: false,
            onChanged: (_) => true,
          ),
          SardryPopupMenuToggleItem<Object?>(
            key: const Key('on'),
            icon: Icons.visibility_outlined,
            label: 'ON',
            value: true,
            onChanged: (_) => true,
          ),
        ],
      );
      expect(tester.takeException(), isNull);

      final offTrack = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: switchOf(const Key('off')),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      final offDecoration = offTrack.decoration! as BoxDecoration;
      expect(offDecoration.color, palette.input);
      final offForeground = offTrack.foregroundDecoration! as BoxDecoration;
      final offBorder = offForeground.border! as Border;
      expect(offBorder.top.color, palette.borderStrong);
      expect(offBorder.top.width, 1.2);

      final onTrack = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: switchOf(const Key('on')),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      final onDecoration = onTrack.decoration! as BoxDecoration;
      expect(onDecoration.color, palette.accentBright);
      final onForeground = onTrack.foregroundDecoration! as BoxDecoration;
      expect(onForeground.border, isNull);
    }
  });

  testWidgets('つまみの内側余白は ON/OFF/無効のすべてで 3px になる', (tester) async {
    await pumpMenu(
      tester,
      palette: AppBuiltinThemes.purple.light,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('off'),
          icon: Icons.shuffle,
          label: 'OFF',
          value: false,
          onChanged: (_) => true,
        ),
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('on'),
          icon: Icons.shuffle,
          label: 'ON',
          value: true,
          onChanged: (_) => true,
        ),
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('disabled'),
          icon: Icons.shuffle,
          label: '無効',
          value: false,
          enabled: false,
          onChanged: (_) => true,
        ),
      ],
    );
    expect(tester.takeException(), isNull);

    for (final key in const ['off', 'on', 'disabled']) {
      final trackRect = tester.getRect(switchOf(Key(key)));
      final thumbRect = tester.getRect(thumbOf(Key(key)));
      expect(thumbRect.size, const Size(14, 14), reason: key);
      expect(thumbRect.top - trackRect.top, 3, reason: key);
      expect(trackRect.bottom - thumbRect.bottom, 3, reason: key);
      if (key == 'on') {
        expect(trackRect.right - thumbRect.right, 3, reason: key);
      } else {
        expect(thumbRect.left - trackRect.left, 3, reason: key);
      }
    }
  });

  testWidgets('SardryPopupMenuToggleItem は親からの value 変更に追従する', (tester) async {
    final palette = AppBuiltinThemes.purple.light;
    var value = false;
    late StateSetter setState;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(palette),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setStateFn) {
              setState = setStateFn;
              return Semantics(
                role: SemanticsRole.menu,
                child: SardryPopupMenuToggleItem<Object?>(
                  key: const Key('toggle'),
                  icon: Icons.shuffle,
                  label: '追従トグル',
                  value: value,
                  onChanged: (_) => true,
                ),
              );
            },
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    final toggle = find.byKey(const Key('toggle'));
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isFalse,
    );
    expect(
      tester.widget<Text>(find.text('追従トグル')).style?.fontWeight,
      FontWeight.w500,
    );

    setState(() => value = true);
    await tester.pump();
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isTrue,
    );
    final onLabel = tester.widget<Text>(
      find.descendant(of: toggle, matching: find.text('追従トグル')),
    );
    expect(onLabel.style?.fontWeight, FontWeight.w600);
    expect(onLabel.style?.color, palette.textStrong);
    final onIcon = tester.widget<Icon>(
      find.descendant(of: toggle, matching: find.byIcon(Icons.shuffle)),
    );
    expect(onIcon.color, palette.accentText);

    setState(() => value = false);
    await tester.pump();
    expect(
      tester
          .widget<SardryMenuToggleSwitch>(switchOf(const Key('toggle')))
          .value,
      isFalse,
    );
    final offLabel = tester.widget<Text>(
      find.descendant(of: toggle, matching: find.text('追従トグル')),
    );
    expect(offLabel.style?.fontWeight, FontWeight.w500);
    expect(offLabel.style?.color, palette.text);
    final offIcon = tester.widget<Icon>(
      find.descendant(of: toggle, matching: find.byIcon(Icons.shuffle)),
    );
    expect(offIcon.color, palette.textMuted);
  });

  testWidgets('無効トグルは無効色で描画され、Semantics に tap アクションがない', (tester) async {
    final handle = tester.ensureSemantics();
    final palette = AppBuiltinThemes.purple.light;
    await pumpMenu(
      tester,
      palette: palette,
      items: () => [
        SardryPopupMenuToggleItem<Object?>(
          key: const Key('disabled'),
          icon: Icons.shuffle,
          label: '無効トグル',
          value: false,
          enabled: false,
          onChanged: (_) => true,
        ),
      ],
    );

    final switchFinder = switchOf(const Key('disabled'));
    final track = tester.widget<AnimatedContainer>(
      find
          .descendant(
            of: switchFinder,
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    final trackDecoration = track.decoration! as BoxDecoration;
    expect(trackDecoration.color, palette.border);
    final foreground = track.foregroundDecoration! as BoxDecoration;
    final border = foreground.border! as Border;
    expect(border.top.color, palette.border);
    expect(border.top.width, 1.2);

    final thumb = tester.widget<AnimatedContainer>(
      find.descendant(
        of: switchFinder,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedContainer &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
      ),
    );
    expect((thumb.decoration! as BoxDecoration).color, palette.textDim);

    final node = find.semantics.byLabel('無効トグル').evaluate().single;
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    expect(data.flagsCollection.isEnabled, Tristate.isFalse);
    handle.dispose();
  });

  test('popupMenuTheme の menuPadding は上下 6px に設定されている', () {
    for (final palette in [
      AppBuiltinThemes.purple.light,
      AppBuiltinThemes.purple.dark,
    ]) {
      final theme = buildAppTheme(palette);
      expect(
        theme.popupMenuTheme.menuPadding,
        const EdgeInsets.symmetric(vertical: 6),
      );
      expect(theme.popupMenuTheme.color, palette.cardRaised);
    }
  });
}
