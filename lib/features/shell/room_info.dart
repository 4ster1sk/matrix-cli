// ルーム情報ウィジェットと、ルーム ID からサーバー名を解決するヘルパー。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/client_manager.dart';
import '../spaces/space_tree.dart';
import '../voice/voice_providers.dart';

/// ルーム ID からサーバー名を取り出す。
///
/// `split(':')` ではポート付きドメインや IPv6 リテラルが途中で切れてしまうため、
/// SDK の [RoomId.domain] を使う（Issue #25）。
/// Room v12 のドメインなしルーム ID（`!hash`）では空文字を返す。
String roomServerName(String roomId) => RoomId(roomId).domain ?? '';

/// ルーム情報に表示するサーバー名を解決する。
///
/// 1. Room v1〜v11 のルーム ID に含まれるドメイン
/// 2. Room v12 等のドメインなしルーム ID では `m.room.create` の送信者ドメイン
/// 3. それでも取れない場合は正規エイリアス（`m.room.canonical_alias`）のドメイン
/// いずれも取得できない場合は空文字を返す。
String resolveRoomServerName(Room room) {
  final fromRoomId = roomServerName(room.id);
  if (fromRoomId.isNotEmpty) return fromRoomId;

  final fromCreator = room.getState(EventTypes.RoomCreate)?.senderId.domain;
  if (fromCreator != null && fromCreator.isNotEmpty) return fromCreator;

  final fromAlias = room.canonicalAlias.domain;
  if (fromAlias != null && fromAlias.isNotEmpty) return fromAlias;

  return '';
}

/// ルーム情報ウィジェット（暗号化・RTC SFU・サーバー）。
class RoomInfoWidget extends ConsumerWidget {
  const RoomInfoWidget({super.key, required this.roomId});
  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final text = context.appText;

    final l10n = context.l10n;
    final client = ref.watch(clientProvider);
    ref.watch(syncTickProvider);
    final room = client.getRoomById(RoomId(roomId));
    if (room == null) return const SizedBox.shrink();
    final resolvedServer = resolveRoomServerName(room);
    final server = resolvedServer.isNotEmpty
        ? resolvedServer
        : l10n.shellServerUnknown;
    final call = ref.watch(voiceCallStateProvider).value;
    final inThis = call?.roomId == roomId && (call?.isActive ?? false);

    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(k, style: text.dim),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              v,
              maxLines: 1,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: text.code,
            ),
          ),
        ],
      ),
    );

    return MvCard(
      shadow: false,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.shellRoomInfo,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.accentText,
            ),
          ),
          const SizedBox(height: 6),
          const Divider(),
          const SizedBox(height: 4),
          row(
            l10n.shellEncryption,
            room.encrypted
                ? l10n.shellEncryptionMegolm
                : l10n.shellEncryptionNone,
          ),
          if (isVoiceRoom(room) || inThis)
            row(
              'RTC SFU',
              inThis
                  ? 'LiveKit${call!.e2ee ? '（E2EE）' : ''}'
                  : 'LiveKit (MSC4143)',
            ),
          row(l10n.shellServer, server),
        ],
      ),
    );
  }
}
