// Discord 風シェル。
//
// - デスクトップ（幅 1000px 以上）: サーバーレール / チャンネル / メイン / メンバー の 4 カラム
// - モバイル: 左スワイプでサーバーとチャンネル、右スワイプでメンバー一覧（ドロワー）

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../core/client_manager.dart';
import '../features/chat/timeline_view.dart';
import '../features/shell/channel_sidebar.dart';
import '../features/shell/member_list.dart';
import '../features/shell/server_rail.dart';
import '../features/update/update_banner.dart';
import '../features/voice/ui/voice_channel_view.dart';
import '../features/voice/ui/voice_chat_side_pane.dart';
import 'l10n.dart';
import 'navigation.dart';
import 'responsive.dart';
import 'theme.dart';
import 'widgets/mv_card.dart';

class ResponsiveShell extends ConsumerWidget {
  const ResponsiveShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return UpdateBannerHost(
      child: isCompactLayout(context)
          ? const _MobileShell()
          : const _DesktopShell(),
    );
  }
}

class _DesktopShell extends ConsumerWidget {
  const _DesktopShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    final roomId = nav.roomId;
    final showRight =
        roomId != null && nav.showRightPanel && nav.mainView == MainView.chat;
    final showVoiceChat =
        roomId != null &&
        nav.mainView == MainView.voice &&
        nav.showVoiceChatPane;
    return Scaffold(
      backgroundColor: context.mvColors.base,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(MvSize.gap),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // ServerRail(72 + border 2) + gap + ChannelSidebar(240) + gap
              // + メイン最小幅(360) + リサイズハンドル幅 を差し引いた残りをサイドペイン上限とする。
              const fixedWidth =
                  MvSize.serverRail +
                  2 +
                  MvSize.gap +
                  MvSize.channelSidebar +
                  MvSize.gap +
                  MvSize.voiceMainMin +
                  kVoiceChatResizeHandleWidth;
              final maxVoiceChatWidth = constraints.maxWidth - fixedWidth;
              final canShowVoiceChat =
                  showVoiceChat && maxVoiceChatWidth >= MvSize.voiceChatPaneMin;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ServerRail(),
                  const SizedBox(width: MvSize.gap),
                  const ChannelSidebar(),
                  const SizedBox(width: MvSize.gap),
                  Expanded(
                    child: MvCard(
                      shadow: false,
                      child: _MainArea(roomId: roomId, view: nav.mainView),
                    ),
                  ),
                  if (showRight) ...[
                    const SizedBox(width: MvSize.gap),
                    RightColumn(roomId: roomId),
                  ] else if (canShowVoiceChat)
                    VoiceChatSidePane(
                      roomId: roomId,
                      maxAvailableWidth: maxVoiceChatWidth,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MobileShell extends ConsumerStatefulWidget {
  const _MobileShell();

  @override
  ConsumerState<_MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends ConsumerState<_MobileShell> {
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final nav = ref.watch(navProvider);
    final width = MediaQuery.sizeOf(context).width;
    final roomId = nav.roomId;
    return Scaffold(
      key: _scaffold,
      backgroundColor: context.mvColors.base,
      // 画面の端からだけでなく広い範囲でスワイプできるようにする。
      drawerEdgeDragWidth: width * 0.45,
      drawer: Drawer(
        width: MvSize.serverRail + MvSize.channelSidebar + MvSize.gap * 3,
        backgroundColor: context.mvColors.base,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(MvSize.gap),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ServerRail(),
                const SizedBox(width: MvSize.gap),
                ChannelSidebar(
                  onNavigate: () => _scaffold.currentState?.closeDrawer(),
                ),
              ],
            ),
          ),
        ),
      ),
      endDrawer: roomId == null
          ? null
          : Drawer(
              width: 320,
              backgroundColor: context.mvColors.base,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(MvSize.gap),
                  child: RightColumn(roomId: roomId),
                ),
              ),
            ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(MvSize.gap),
          child: MvCard(
            shadow: false,
            child: _MainArea(
              roomId: roomId,
              view: nav.mainView,
              onOpenDrawer: () => _scaffold.currentState?.openDrawer(),
              onOpenMembers: () => _scaffold.currentState?.openEndDrawer(),
            ),
          ),
        ),
      ),
    );
  }
}

class _MainArea extends ConsumerWidget {
  const _MainArea({
    required this.roomId,
    required this.view,
    this.onOpenDrawer,
    this.onOpenMembers,
  });
  final String? roomId;
  final MainView view;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenMembers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = roomId;
    final client = ref.watch(clientProvider);
    if (id == null || client.getRoomById(RoomId(id)) == null) {
      return _Welcome(onOpenDrawer: onOpenDrawer);
    }
    if (view == MainView.voice) {
      return VoiceChannelView(
        key: ValueKey('voice:$id'),
        roomId: id,
        onOpenDrawer: onOpenDrawer,
        onOpenMembers: onOpenMembers,
      );
    }
    return ChatView(
      key: ValueKey('chat:$id'),
      roomId: id,
      onOpenDrawer: onOpenDrawer,
      onOpenMembers: onOpenMembers,
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({this.onOpenDrawer});
  final VoidCallback? onOpenDrawer;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (onOpenDrawer != null)
        Positioned(
          left: 8,
          top: 8,
          child: IconButton(
            onPressed: onOpenDrawer,
            icon: const Icon(Icons.menu),
          ),
        ),
      Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.forum_outlined,
              size: 48,
              color: context.mvColors.accentBright,
            ),
            const SizedBox(height: 12),
            Text(context.l10n.shellWelcomeTitle, style: context.mvText.header),
            const SizedBox(height: 4),
            Text(context.l10n.shellWelcomeBody, style: context.mvText.dim),
          ],
        ),
      ),
    ],
  );
}
