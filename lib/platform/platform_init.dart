// プラットフォーム統合の入口（トレイ・通知・ウィンドウ・フォアグラウンドサービス）。
// 実装は P5 で追加する。

import 'package:material_ui/material_ui.dart';

Future<void> initPlatformBeforeRun() async {}

class PlatformIntegration extends StatelessWidget {
  const PlatformIntegration({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
