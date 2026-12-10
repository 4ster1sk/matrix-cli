// デスクトップ（Linux / Windows）: トレイアイコンとウィンドウ。
//
// - ウィンドウを閉じると（設定が有効なら）トレイに格納し、通話は続ける
// - トレイメニュー: 表示 / ミュート / 切断 / 終了
// - 終了時は通話から抜けてからプロセスを終える

import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_config.dart';
import '../core/logging.dart';

final _log = log('desktop');

bool get isDesktop => !kIsWeb && (Platform.isLinux || Platform.isWindows);

/// トレイの表示に使う通話の状態。
class TrayCallState {
  const TrayCallState({this.inCall = false, this.muted = false, this.roomName});
  final bool inCall;
  final bool muted;
  final String? roomName;

  @override
  bool operator ==(Object other) =>
      other is TrayCallState && other.inCall == inCall && other.muted == muted && other.roomName == roomName;

  @override
  int get hashCode => Object.hash(inCall, muted, roomName);
}

class DesktopShell {
  DesktopShell({
    required this.closeToTray,
    required this.onToggleMute,
    required this.onDisconnect,
    required this.beforeQuit,
  });

  final bool Function() closeToTray;
  final VoidCallback onToggleMute;
  final VoidCallback onDisconnect;
  final Future<void> Function() beforeQuit;

  Window? _window;
  ListenerId? _windowListener;
  TrayIcon? _tray;
  Menu? _menu;
  bool _quitting = false;
  bool _focused = true;
  TrayCallState _call = const TrayCallState();

  /// ウィンドウにフォーカスがあるか（通知の抑制に使う）。
  bool get isFocused => _focused;

  Future<void> start() async {
    final w = _window = WindowManager.instance.getCurrent();
    if (w != null) {
      w.minimumSize = const Size(400, 560).toNative();
      _windowListener = w.addListener((event) {
        switch (event) {
          case WindowCloseRequestedEvent():
            if (_quitting) return;
            event.request.cancel();
            if (_tray != null && closeToTray()) {
              w.hide();
            } else {
              unawaited(quit());
            }
          case WindowFocusedEvent():
            _focused = true;
          case WindowBlurredEvent():
            _focused = false;
          default:
            break;
        }
      });
    }

    try {
      final tray = TrayIcon.create();
      if (tray == null) throw StateError('TrayIcon.create() が null を返しました');
      tray
        ..icon = ImageAsset.fromAsset(_iconPath(muted: false))
        ..setTooltip(AppConfig.appName)
        ..setContextMenuTrigger(ContextMenuTrigger.rightClicked)
        ..addListener((event) {
          if (event is TrayIconClickedEvent) unawaited(showWindow());
        });
      _tray = tray;
      _rebuildMenu();
      tray.setVisible(true);
    } on Object catch (e, s) {
      // StatusNotifierItem を表示できないデスクトップ（GNOME で拡張なし等）では閉じる＝終了
      _log.warning('トレイアイコンを作れませんでした', e, s);
      _tray = null;
    }
  }

  String _iconPath({required bool muted}) => muted ? 'assets/icons/tray_muted.png' : 'assets/icons/tray.png';

  Future<void> updateCall(TrayCallState state) async {
    if (state == _call) return;
    final iconChanged = state.muted != _call.muted || state.inCall != _call.inCall;
    _call = state;
    final tray = _tray;
    if (tray == null) return;
    try {
      if (iconChanged) tray.icon = ImageAsset.fromAsset(_iconPath(muted: state.inCall && state.muted));
      tray.setTooltip(state.inCall ? '${AppConfig.appName} — 通話中: ${state.roomName ?? ''}' : AppConfig.appName);
      _rebuildMenu();
    } on Object catch (e) {
      _log.fine('トレイの更新に失敗: $e');
    }
  }

  void _rebuildMenu() {
    final tray = _tray;
    final menu = Menu.create();
    if (tray == null || menu == null) return;
    void item(
      String label,
      VoidCallback onClick, {
      MenuItemType type = MenuItemType.normal,
      bool enabled = true,
      bool? checked,
    }) {
      final i = MenuItem.createWithLabelAndType(label, type);
      if (i == null) return;
      i.isEnabled = enabled;
      if (checked != null) i.state = checked ? MenuItemState.checked : MenuItemState.unchecked;
      i.addListener((event) {
        if (event is MenuItemClickedEvent) onClick();
      });
      menu.addItem(i);
    }

    item('${AppConfig.appName} を表示', () => unawaited(showWindow()));
    menu.addSeparator();
    if (_call.inCall) {
      item('通話中: ${_call.roomName ?? ''}', () {}, enabled: false);
      item('マイクをミュート', onToggleMute, type: MenuItemType.checkbox, checked: _call.muted);
      item('通話を切断', onDisconnect);
      menu.addSeparator();
    }
    item('終了', () => unawaited(quit()));

    final old = _menu;
    tray.setContextMenu(menu);
    _menu = menu;
    old?.dispose();
  }

  Future<void> showWindow() async {
    _window
      ?..show()
      ..focus();
  }

  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    try {
      await beforeQuit().timeout(const Duration(seconds: 3));
    } on Object catch (e) {
      _log.warning('終了前の処理に失敗: $e');
    }
    _tray
      ?..setVisible(false)
      ..dispose();
    exit(0);
  }

  Future<void> dispose() async {
    final id = _windowListener;
    if (id != null) _window?.removeListener(id);
  }
}
