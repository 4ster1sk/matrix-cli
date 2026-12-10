// 画面幅によるレイアウトの切り替え。

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 幅 1000px 未満はモバイル（ドロワー）レイアウト。
bool isCompactLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width < MvSize.desktopBreakpoint;
