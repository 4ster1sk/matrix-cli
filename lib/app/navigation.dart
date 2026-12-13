// 画面の選択状態（どのスペース・チャンネル・スレッドを開いているか）。
//
// Discord 風シェルは常に 1 画面なので、ルーターではなくこの状態で表示を切り替える。

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

import 'theme.dart';

/// ボイス通話チャットサイドペインの幅を許容範囲（280〜520px）かつ
/// 利用可能な最大幅にクランプする。
double clampVoiceChatPaneWidth(double width, {double? maxAvailable}) {
  final rawMax = maxAvailable == null
      ? MvSize.voiceChatPaneMax
      : math.min(MvSize.voiceChatPaneMax, maxAvailable);
  final upper = math.max(MvSize.voiceChatPaneMin, rawMax);
  if (width.isNaN) return MvSize.voiceChatPane.clamp(MvSize.voiceChatPaneMin, upper);
  return width.clamp(MvSize.voiceChatPaneMin, upper).toDouble();
}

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
    this.showVoiceChatPane = false,
    this.voiceChatPaneWidth = MvSize.voiceChatPane,
    this.lastRoomBySpace = const {},
    this.lastViewBySpace = const {},
  });

  /// 選択中のスペース。null はホーム（DM とスペース外のルーム）。
  final String? spaceId;
  final String? roomId;
  final MainView mainView;
  final String? threadRootId;
  final RightPanel rightPanel;
  final bool showRightPanel;

  /// ボイス通話画面（デスクトップ）で右側にチャットサイドペインを表示しているか。
  final bool showVoiceChatPane;

  /// ボイス通話チャットサイドペインの幅（ドラッグで調整可能）。
  final double voiceChatPaneWidth;

  /// スペースごとに最後に開いていたルーム（スペースを切り替えたときに復元する）。
  final Map<String, String> lastRoomBySpace;

  /// スペースごとに最後に開いていたメインビュー（ボイスルーム復帰時に復元する）。
  final Map<String, MainView> lastViewBySpace;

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
    bool? showVoiceChatPane,
    double? voiceChatPaneWidth,
    Map<String, String>? lastRoomBySpace,
    Map<String, MainView>? lastViewBySpace,
  }) =>
      NavState(
        spaceId: clearSpace ? null : (spaceId ?? this.spaceId),
        roomId: clearRoom ? null : (roomId ?? this.roomId),
        mainView: mainView ?? this.mainView,
        threadRootId: clearThread ? null : (threadRootId ?? this.threadRootId),
        rightPanel: rightPanel ?? this.rightPanel,
        showRightPanel: showRightPanel ?? this.showRightPanel,
        showVoiceChatPane: showVoiceChatPane ?? this.showVoiceChatPane,
        voiceChatPaneWidth: voiceChatPaneWidth ?? this.voiceChatPaneWidth,
        lastRoomBySpace: lastRoomBySpace ?? this.lastRoomBySpace,
        lastViewBySpace: lastViewBySpace ?? this.lastViewBySpace,
      );
}

class NavController extends Notifier<NavState> {
  @override
  NavState build() => const NavState();

  void selectSpace(String? spaceId) {
    final key = spaceId ?? NavState.homeKey;
    final last = state.lastRoomBySpace[key];
    final lastView =
        last == null ? MainView.chat : (state.lastViewBySpace[key] ?? MainView.chat);
    state = NavState(
      spaceId: spaceId,
      roomId: last,
      mainView: lastView,
      rightPanel: RightPanel.members,
      showRightPanel: state.showRightPanel,
      showVoiceChatPane: state.showVoiceChatPane,
      voiceChatPaneWidth: state.voiceChatPaneWidth,
      lastRoomBySpace: state.lastRoomBySpace,
      lastViewBySpace: state.lastViewBySpace,
    );
  }

  void openRoom(String roomId, {MainView view = MainView.chat, String? spaceId}) {
    final space = spaceId ?? state.spaceId;
    final key = space ?? NavState.homeKey;
    state = state.copyWith(
      spaceId: space,
      clearSpace: space == null,
      roomId: roomId,
      mainView: view,
      clearThread: true,
      rightPanel: RightPanel.members,
      lastRoomBySpace: {
        ...state.lastRoomBySpace,
        key: roomId,
      },
      lastViewBySpace: {
        ...state.lastViewBySpace,
        key: view,
      },
    );
  }

  void setMainView(MainView view) {
    final key = state.spaceId ?? NavState.homeKey;
    state = state.copyWith(
      mainView: view,
      clearThread: view == MainView.voice && !state.showVoiceChatPane,
      rightPanel: view == MainView.voice && !state.showVoiceChatPane
          ? RightPanel.members
          : state.rightPanel,
      lastViewBySpace: state.roomId == null
          ? state.lastViewBySpace
          : {
              ...state.lastViewBySpace,
              key: view,
            },
    );
  }

  void openThread(String rootEventId) => state = state.copyWith(
        threadRootId: rootEventId,
        rightPanel: RightPanel.thread,
        showRightPanel: state.mainView == MainView.voice
            ? state.showRightPanel
            : true,
        showVoiceChatPane: state.mainView == MainView.voice
            ? true
            : state.showVoiceChatPane,
      );

  void closeThread() => state = state.copyWith(
        clearThread: true,
        rightPanel: RightPanel.members,
      );

  void setRightPanel(RightPanel panel) =>
      state = state.copyWith(rightPanel: panel, showRightPanel: true);

  void toggleRightPanel() =>
      state = state.copyWith(showRightPanel: !state.showRightPanel);

  void toggleVoiceChatPane() {
    final nextShow = !state.showVoiceChatPane;
    state = state.copyWith(
      showVoiceChatPane: nextShow,
      clearThread: !nextShow,
      rightPanel: !nextShow ? RightPanel.members : state.rightPanel,
    );
  }

  void setVoiceChatPane(bool show) => state = state.copyWith(
        showVoiceChatPane: show,
        clearThread: !show,
        rightPanel: !show ? RightPanel.members : state.rightPanel,
      );

  void setVoiceChatPaneWidth(double width) => state = state.copyWith(
        voiceChatPaneWidth: clampVoiceChatPaneWidth(width),
      );

  /// ルームから退出した・ルームが消えたときに選択を外す。
  void clearRoom() => state = state.copyWith(
        clearRoom: true,
        clearThread: true,
        rightPanel: RightPanel.members,
      );
}

final navProvider = NotifierProvider<NavController, NavState>(NavController.new);
