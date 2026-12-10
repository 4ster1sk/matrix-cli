// 画面の選択状態（どのスペース・チャンネル・スレッドを開いているか）。
//
// Discord 風シェルは常に 1 画面なので、ルーターではなくこの状態で表示を切り替える。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

enum RightPanel { members, thread }

/// メイン領域に何を出すか。
enum MainView {
  /// テキストチャット。
  chat,

  /// ボイスチャンネルの参加者グリッド。
  voice,
}

@immutable
class NavState {
  const NavState({
    this.spaceId,
    this.roomId,
    this.mainView = MainView.chat,
    this.threadRootId,
    this.rightPanel = RightPanel.members,
    this.showRightPanel = true,
    this.lastRoomBySpace = const {},
  });

  /// 選択中のスペース。null はホーム（DM とスペース外のルーム）。
  final String? spaceId;
  final String? roomId;
  final MainView mainView;
  final String? threadRootId;
  final RightPanel rightPanel;
  final bool showRightPanel;

  /// スペースごとに最後に開いていたルーム（スペースを切り替えたときに復元する）。
  final Map<String, String> lastRoomBySpace;

  static const homeKey = '__home__';

  NavState copyWith({
    String? spaceId,
    bool clearSpace = false,
    String? roomId,
    bool clearRoom = false,
    MainView? mainView,
    String? threadRootId,
    bool clearThread = false,
    RightPanel? rightPanel,
    bool? showRightPanel,
    Map<String, String>? lastRoomBySpace,
  }) =>
      NavState(
        spaceId: clearSpace ? null : (spaceId ?? this.spaceId),
        roomId: clearRoom ? null : (roomId ?? this.roomId),
        mainView: mainView ?? this.mainView,
        threadRootId: clearThread ? null : (threadRootId ?? this.threadRootId),
        rightPanel: rightPanel ?? this.rightPanel,
        showRightPanel: showRightPanel ?? this.showRightPanel,
        lastRoomBySpace: lastRoomBySpace ?? this.lastRoomBySpace,
      );
}

class NavController extends Notifier<NavState> {
  @override
  NavState build() => const NavState();

  void selectSpace(String? spaceId) {
    final last = state.lastRoomBySpace[spaceId ?? NavState.homeKey];
    state = NavState(
      spaceId: spaceId,
      roomId: last,
      rightPanel: RightPanel.members,
      showRightPanel: state.showRightPanel,
      lastRoomBySpace: state.lastRoomBySpace,
    );
  }

  void openRoom(String roomId, {MainView view = MainView.chat, String? spaceId}) {
    final space = spaceId ?? state.spaceId;
    state = state.copyWith(
      spaceId: space,
      clearSpace: space == null,
      roomId: roomId,
      mainView: view,
      clearThread: true,
      rightPanel: RightPanel.members,
      lastRoomBySpace: {
        ...state.lastRoomBySpace,
        space ?? NavState.homeKey: roomId,
      },
    );
  }

  void setMainView(MainView view) => state = state.copyWith(mainView: view);

  void openThread(String rootEventId) => state = state.copyWith(
        threadRootId: rootEventId,
        rightPanel: RightPanel.thread,
        showRightPanel: true,
      );

  void closeThread() => state = state.copyWith(
        clearThread: true,
        rightPanel: RightPanel.members,
      );

  void setRightPanel(RightPanel panel) =>
      state = state.copyWith(rightPanel: panel, showRightPanel: true);

  void toggleRightPanel() =>
      state = state.copyWith(showRightPanel: !state.showRightPanel);

  /// ルームから退出した・ルームが消えたときに選択を外す。
  void clearRoom() => state = state.copyWith(clearRoom: true, clearThread: true);
}

final navProvider = NotifierProvider<NavController, NavState>(NavController.new);
