// チャット画面（ヘッダー・タイムライン・コンポーザ）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/client_manager.dart';
import 'chat_header.dart';
import 'composer.dart';
import 'invite_view.dart';
import 'side_pane_chat_header.dart';
import 'thread_list_view.dart';
import 'timeline_list.dart';

export 'chat_header.dart';

class ChatView extends ConsumerWidget {
  const ChatView({
    super.key,
    required this.roomId,
    this.onOpenDrawer,
    this.onOpenMembers,
    this.sidePane = false,
    this.onCloseSidePane,
    this.onExpandFromSidePane,
  });

  final String roomId;

  /// モバイルでヘッダーのメニューボタンを押したとき。
  final VoidCallback? onOpenDrawer;

  /// コンパクトレイアウトでメンバーボタンを押したとき。
  final VoidCallback? onOpenMembers;

  /// ボイス通話横のチャットサイドペインとして表示するか。
  final bool sidePane;
  final VoidCallback? onCloseSidePane;
  final VoidCallback? onExpandFromSidePane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.appText;

    final client = ref.watch(clientProvider);
    ref.watch(
      syncTickProvider.select((_) {
        final r = client.getRoomById(RoomId(roomId));
        return (r != null, r?.membership);
      }),
    );
    final room = client.getRoomById(RoomId(roomId));
    final showThreadList = ref.watch(
      navProvider.select((s) => s.showThreadList),
    );
    if (room == null) {
      return Center(
        child: Text(context.l10n.chatRoomNotFound, style: text.dim),
      );
    }
    if (room.membership == Membership.invite) {
      return InviteView(room: room);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Consumer(
          builder: (context, ref, _) {
            ref.watch(syncTickProvider);
            final current = client.getRoomById(RoomId(roomId)) ?? room;
            if (sidePane) {
              return SidePaneChatHeader(
                room: current,
                onExpand: onExpandFromSidePane,
                onClose: onCloseSidePane,
              );
            }
            return ChatHeader(
              room: current,
              onOpenDrawer: onOpenDrawer,
              onOpenMembers: onOpenMembers,
            );
          },
        ),
        const Divider(),
        if (!sidePane && showThreadList)
          Expanded(
            child: ThreadListView(
              key: ValueKey('threads:$roomId'),
              roomId: roomId,
            ),
          )
        else ...[
          Expanded(
            child: TimelineList(
              key: ValueKey('timeline:$roomId'),
              roomId: roomId,
            ),
          ),
          Padding(
            padding: sidePane
                ? const EdgeInsets.fromLTRB(10, 6, 10, 10)
                : const EdgeInsets.fromLTRB(14, 6, 14, 14),
            child: Consumer(
              builder: (context, ref, _) {
                ref.watch(syncTickProvider);
                final current = client.getRoomById(RoomId(roomId)) ?? room;
                return Composer(
                  key: ValueKey('composer:$roomId'),
                  room: current,
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}
