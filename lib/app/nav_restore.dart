// 起動時に「前回開いていた場所」を復元する。
//
// 保存値は別アカウント・別端末でも古くなりうるので、ルーム一覧と照合して
// 参加していないルームや消えたスペースは復元しない。

import 'package:matrix/matrix.dart';

import '../core/logging.dart';
import '../features/spaces/space_tree.dart';
import 'navigation.dart';

/// 起動直後に復元すべき画面位置を返す。復元できなければ null。
Future<NavLocation?> loadStartupNavLocation(
  Client client,
  NavLocationStore store,
) async {
  if (!client.isLogged()) return null;

  // roomsLoading が未完了だと getRoomById がまだルームを返さない。
  final loading = client.roomsLoading;
  if (loading != null) {
    try {
      await loading;
    } catch (e, s) {
      log('navigation')
          .warning('起動時のルーム一覧を読み込めないため、前回の場所を復元しません', e, s);
      return null;
    }
  }

  final saved = await store.load();
  if (saved == null) return null;
  return resolveStartupNavLocation(saved, client);
}

/// 保存値を今のクライアント状態と照合して、復元してよい値に補正する。
NavLocation resolveStartupNavLocation(NavLocation saved, Client client) {
  final spaceId = saved.spaceId;
  if (spaceId != null) {
    final space = client.getRoomById(RoomId(spaceId));
    // 招待中・退出済み・消えたスペースはホームに戻す。
    if (space == null || space.membership != Membership.join || !space.isSpace) {
      return const NavLocation();
    }
  }

  var roomId = saved.roomId;
  var mainView = saved.mainView;
  final room =
      roomId == null ? null : client.getRoomById(RoomId(roomId));
  if (room == null || room.membership != Membership.join || room.isSpace) {
    // 不明なルーム・招待・未参加のルーム・スペースは復元しない（スペースは残す）。
    roomId = null;
    mainView = MainView.chat;
  } else if (mainView == MainView.voice && !isVoiceRoom(room)) {
    // ボイス表示はボイスルームでだけ復元する。
    mainView = MainView.chat;
  }

  return NavLocation(spaceId: spaceId, roomId: roomId, mainView: mainView);
}
