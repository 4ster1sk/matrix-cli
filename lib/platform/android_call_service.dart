// Android: 通話中はフォアグラウンドサービス（種類 microphone）で
// バックグラウンドでもマイクと接続を維持する。通知からミュート・切断できる。

import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../core/logging.dart';
import '../l10n/generated/app_localizations.dart';

final _log = log('android-fgs');

AppLocalizations _defaultL10n() => lookupAppLocalizations(const Locale('ja'));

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

/// フォアグラウンドサービスの開始・更新・停止。テストで差し替えられるよう分離している。
abstract interface class CallServiceBackend {
  Future<ServiceRequestResult> start({required String text, required List<NotificationButton> buttons});

  Future<ServiceRequestResult> update({required String text, required List<NotificationButton> buttons});

  Future<ServiceRequestResult> stop();
}

class _ForegroundTaskBackend implements CallServiceBackend {
  const _ForegroundTaskBackend(this._l10n);

  final AppLocalizations Function() _l10n;

  @override
  Future<ServiceRequestResult> start({required String text, required List<NotificationButton> buttons}) =>
      FlutterForegroundTask.startService(
        serviceId: 4143,
        serviceTypes: [ForegroundServiceTypes.microphone],
        notificationTitle: _l10n().callNotificationTitle,
        notificationText: text,
        notificationButtons: buttons,
        callback: callServiceEntryPoint,
      );

  @override
  Future<ServiceRequestResult> update({required String text, required List<NotificationButton> buttons}) =>
      FlutterForegroundTask.updateService(
        notificationTitle: _l10n().callNotificationTitle,
        notificationText: text,
        notificationButtons: buttons,
      );

  @override
  Future<ServiceRequestResult> stop() => FlutterForegroundTask.stopService();
}

class AndroidCallService {
  AndroidCallService({
    required this.onToggleMute,
    required this.onDisconnect,
    CallServiceBackend? backend,
    AppLocalizations Function()? l10n,
  }) : _l10n = l10n ?? _defaultL10n,
       backend = backend ?? _ForegroundTaskBackend(l10n ?? _defaultL10n);

  final void Function() onToggleMute;
  final void Function() onDisconnect;
  final CallServiceBackend backend;
  final AppLocalizations Function() _l10n;

  bool _running = false;

  /// 開始に失敗したが、実際には起動している可能性がある（タイムアウトなど）。
  /// 通話を抜けるときは念のため停止を呼ぶ。
  bool _maybeRunning = false;
  String? _lastText;

  /// 開始待ち（最大 5 秒）中に次の状態変化が来ても二重開始しないよう、操作を直列化する。
  Future<void> _queue = Future.value();

  /// サービスが動いているとみなしているか（テスト用）。
  bool get isRunning => _running;

  static void initBeforeRun() => FlutterForegroundTask.initCommunicationPort();

  void start() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'voice_call',
        // 通知チャンネル名は OS 側で作成後に変更できないため、初期化時点の言語を使う。
        channelName: _l10n().callNotificationChannelName,
        channelDescription: _l10n().callNotificationChannelDescription,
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

  List<NotificationButton> _buttons(bool muted) {
    final l10n = _l10n();
    return [
      NotificationButton(id: _btnMute, text: muted ? l10n.callNotificationUnmute : l10n.callNotificationMute),
      NotificationButton(id: _btnDisconnect, text: l10n.callNotificationDisconnect),
    ];
  }

  /// 通話の状態に合わせてサービスを開始・更新・停止する。
  Future<void> update({required bool inCall, required bool muted, String? roomName}) =>
      _enqueue(() => _apply(inCall: inCall, muted: muted, roomName: roomName));

  Future<void> _enqueue(Future<void> Function() op) => _queue = _queue.then((_) => op());

  Future<void> _apply({required bool inCall, required bool muted, String? roomName, bool retry = true}) async {
    try {
      if (!inCall) {
        if (_running || _maybeRunning) await _stop();
        return;
      }
      final l10n = _l10n();
      final room = roomName ?? '';
      final text = muted ? l10n.callNotificationRoomMuted(room) : l10n.callNotificationRoom(room);
      if (!_running) {
        final result = await backend.start(text: text, buttons: _buttons(muted));
        if (result is ServiceRequestFailure) {
          if (result.error is! ServiceAlreadyStartedException) {
            // 失敗時は停止扱いのままにし、次の状態変化で開始を再試行する。
            // タイムアウトでは遅れて起動することがあるので、抜けるときは停止を呼ぶ。
            _log.warning('フォアグラウンドサービスの開始に失敗', result.error);
            _maybeRunning = true;
            return;
          }
          // 前回タイムアウト扱いだった開始が遅れて完了していた等。稼働中として通知だけ更新する。
          _running = true;
          _lastText = null;
        } else {
          _running = true;
          _lastText = text;
        }
      }
      if (text != _lastText) {
        final result = await backend.update(text: text, buttons: _buttons(muted));
        if (result is ServiceRequestFailure) {
          _log.warning('フォアグラウンドサービスの更新に失敗', result.error);
          _lastText = null;
          // サービスが既に止まっていれば開始からやり直す。それ以外は次回更新を再試行する。
          if (result.error is ServiceNotStartedException) {
            _running = false;
            if (retry) await _apply(inCall: inCall, muted: muted, roomName: roomName, retry: false);
          }
          return;
        }
        _lastText = text;
      }
    } on Object catch (e, s) {
      _log.warning('フォアグラウンドサービスの操作に失敗', e, s);
    }
  }

  Future<void> _stop() async {
    final result = await backend.stop();
    _lastText = null;
    if (result is ServiceRequestFailure && result.error is! ServiceNotStartedException) {
      // まだ動いている可能性があるので稼働扱いのままにし、次回の停止で再試行する。
      _log.warning('フォアグラウンドサービスの停止に失敗', result.error);
      return;
    }
    _running = false;
    _maybeRunning = false;
  }

  Future<void> dispose() async {
    FlutterForegroundTask.removeTaskDataCallback(_onData);
    await _enqueue(() async {
      try {
        if (_running || _maybeRunning) await _stop();
      } on Object catch (e, s) {
        _log.warning('フォアグラウンドサービスの停止に失敗', e, s);
      }
    });
  }
}
