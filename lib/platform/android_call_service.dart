// Android: 通話中はフォアグラウンドサービス（種類 microphone）で
// バックグラウンドでもマイクと接続を維持する。通知からミュート・切断できる。

import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../core/logging.dart';

final _log = log('android-fgs');

const _btnMute = 'mute';
const _btnDisconnect = 'disconnect';

/// サービス側の isolate。通知ボタンの押下をメイン isolate に送るだけ。
@pragma('vm:entry-point')
void callServiceEntryPoint() {
  FlutterForegroundTask.setTaskHandler(_CallTaskHandler());
}

class _CallTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) => FlutterForegroundTask.sendDataToMain(id);

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();
}

class AndroidCallService {
  AndroidCallService({required this.onToggleMute, required this.onDisconnect});

  final void Function() onToggleMute;
  final void Function() onDisconnect;

  bool _running = false;
  String? _lastText;

  static void initBeforeRun() => FlutterForegroundTask.initCommunicationPort();

  void start() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'voice_call',
        channelName: '通話',
        channelDescription: '通話中に表示されます',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowWifiLock: true,
        stopWithTask: true,
      ),
    );
    FlutterForegroundTask.addTaskDataCallback(_onData);
  }

  void _onData(Object data) {
    switch (data) {
      case _btnMute:
        onToggleMute();
      case _btnDisconnect:
        onDisconnect();
    }
  }

  List<NotificationButton> _buttons(bool muted) => [
    NotificationButton(id: _btnMute, text: muted ? 'ミュート解除' : 'ミュート'),
    const NotificationButton(id: _btnDisconnect, text: '切断'),
  ];

  /// 通話の状態に合わせてサービスを開始・更新・停止する。
  Future<void> update({required bool inCall, required bool muted, String? roomName}) async {
    try {
      if (!inCall) {
        if (_running) {
          _running = false;
          _lastText = null;
          await FlutterForegroundTask.stopService();
        }
        return;
      }
      final text = muted ? '#${roomName ?? ''}（ミュート中）' : '#${roomName ?? ''}';
      if (!_running) {
        _running = true;
        _lastText = text;
        await FlutterForegroundTask.startService(
          serviceId: 4143,
          serviceTypes: [ForegroundServiceTypes.microphone],
          notificationTitle: '通話中',
          notificationText: text,
          notificationButtons: _buttons(muted),
          callback: callServiceEntryPoint,
        );
      } else if (text != _lastText) {
        _lastText = text;
        await FlutterForegroundTask.updateService(
          notificationTitle: '通話中',
          notificationText: text,
          notificationButtons: _buttons(muted),
        );
      }
    } on Object catch (e, s) {
      _log.warning('フォアグラウンドサービスの操作に失敗', e, s);
    }
  }

  Future<void> dispose() async {
    FlutterForegroundTask.removeTaskDataCallback(_onData);
    if (_running) await FlutterForegroundTask.stopService();
  }
}
