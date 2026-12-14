// Android: 通話中はフォアグラウンドサービス（種類 microphone）で
// バックグラウンドでもマイクと接続を維持する。通知からミュート・切断できる。

import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../core/logging.dart';
import '../features/voice/voice_models.dart';
import '../l10n/generated/app_localizations.dart';

final _log = log('android-fgs');

AppLocalizations _defaultL10n() => lookupAppLocalizations(const Locale('ja'));

const _btnMute = 'mute';
const _btnDisconnect = 'disconnect';

/// 通話用フォアグラウンドサービスのオプションを組み立てる。
///
/// `stopWithTask` は意図的に未指定（null）にする。`flutter_foreground_task` 11.x では
/// `stopWithTask: true` を渡すと `TrackVisibilityUtils` が有効になり、`onActivityPaused`
/// （バックグラウンド遷移・画面消灯）でサービスが即停止してしまう。
/// 未指定にすると SharedPreferences のフラグが削除され、`AndroidManifest.xml` の
/// `android:stopWithTask="true"`（タスクスワイプ時のみ停止）がそのまま効く。
ForegroundTaskOptions buildCallForegroundTaskOptions() => ForegroundTaskOptions(
  eventAction: ForegroundTaskEventAction.nothing(),
  allowWakeLock: true,
  allowWifiLock: true,
  allowAutoRestart: false,
);

/// Android の通話用フォアグラウンドサービスを動かすべき状態か。
///
/// `connecting` ではマイク権限取得（LocalAudioTrack.create）がまだ終わっていない
/// 可能性があり、Android 14+ では RECORD_AUDIO 未許可で microphone 型 FGS を
/// 開始すると SecurityException になるため、確立後（connected / reconnecting）に限定する。
bool shouldRunAndroidCallService(VoiceCallState call) =>
    call.status == VoiceConnectionStatus.connected ||
    call.status == VoiceConnectionStatus.reconnecting;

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
  void onNotificationButtonPressed(String id) =>
      FlutterForegroundTask.sendDataToMain(id);

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();
}

/// フォアグラウンドサービスの開始・更新・停止。テストで差し替えられるよう分離している。
abstract interface class CallServiceBackend {
  Future<ServiceRequestResult> start({
    required String text,
    required List<NotificationButton> buttons,
  });

  Future<ServiceRequestResult> update({
    required String text,
    required List<NotificationButton> buttons,
  });

  Future<ServiceRequestResult> stop();

  Future<bool> isRunning();
}

class _ForegroundTaskBackend implements CallServiceBackend {
  const _ForegroundTaskBackend(this._l10n);

  final AppLocalizations Function() _l10n;

  @override
  Future<ServiceRequestResult> start({
    required String text,
    required List<NotificationButton> buttons,
  }) => FlutterForegroundTask.startService(
    serviceId: 4143,
    serviceTypes: [ForegroundServiceTypes.microphone],
    notificationTitle: _l10n().callNotificationTitle,
    notificationText: text,
    notificationButtons: buttons,
    callback: callServiceEntryPoint,
  );

  @override
  Future<ServiceRequestResult> update({
    required String text,
    required List<NotificationButton> buttons,
  }) => FlutterForegroundTask.updateService(
    notificationTitle: _l10n().callNotificationTitle,
    notificationText: text,
    notificationButtons: buttons,
  );

  @override
  Future<ServiceRequestResult> stop() => FlutterForegroundTask.stopService();

  @override
  Future<bool> isRunning() => FlutterForegroundTask.isRunningService;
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
  String? _lastLocaleName;

  /// 開始待ち（最大 5 秒）中に次の状態変化が来ても二重開始しないよう、操作を直列化する。
  Future<void> _queue = Future.value();

  /// サービスが動いているとみなしているか（テスト用）。
  bool get isRunning => _running;

  static void initBeforeRun() => FlutterForegroundTask.initCommunicationPort();

  /// バッテリー最適化（Doze）の除外状態。Android 以外では true。
  static Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      return await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    } on Object catch (e, s) {
      _log.warning('バッテリー最適化の状態取得に失敗', e, s);
      return false;
    }
  }

  /// OS のバッテリー最適化設定画面を開き、復帰後の除外状態を返す。
  /// Android 以外または失敗時は null。
  static Future<bool?> openBatteryOptimizationSettings() async {
    if (!Platform.isAndroid) return null;
    try {
      return await FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
    } on Object catch (e, s) {
      _log.warning('バッテリー最適化設定を開けませんでした', e, s);
      return null;
    }
  }

  void start() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'voice_call',
        // 通知チャンネル名は OS 側で作成後に変更できないため、初期化時点の言語を使う。
        channelName: _l10n().callNotificationChannelName,
        channelDescription: _l10n().callNotificationChannelDescription,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: buildCallForegroundTaskOptions(),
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
      NotificationButton(
        id: _btnMute,
        text: muted ? l10n.callNotificationUnmute : l10n.callNotificationMute,
      ),
      NotificationButton(
        id: _btnDisconnect,
        text: l10n.callNotificationDisconnect,
      ),
    ];
  }

  /// 通話の状態に合わせてサービスを開始・更新・停止する。
  Future<void> update({
    required bool inCall,
    required bool muted,
    String? roomName,
  }) =>
      _enqueue(() => _apply(inCall: inCall, muted: muted, roomName: roomName));

  /// 通話中なのにサービスが止まっている場合に開始し直す（アプリ復帰時などに呼ぶ）。
  Future<void> syncIfInCall({
    required bool inCall,
    required bool muted,
    String? roomName,
  }) => _enqueue(() async {
    if (!inCall) return;
    final bool running;
    try {
      running = await backend.isRunning();
    } on Object catch (e, s) {
      _log.warning('フォアグラウンドサービスの稼働確認に失敗', e, s);
      return;
    }
    if (!running) {
      _running = false;
      _maybeRunning = false;
      _lastText = null;
      _lastLocaleName = null;
    } else if (!_running) {
      // 開始がタイムアウト扱いでも実際には動いていた場合。通知を最新化する。
      _running = true;
      _maybeRunning = false;
      _lastText = null;
      _lastLocaleName = null;
    }
    await _apply(inCall: inCall, muted: muted, roomName: roomName);
  });

  Future<void> _enqueue(Future<void> Function() op) =>
      _queue = _queue.then((_) => op());

  Future<void> _apply({
    required bool inCall,
    required bool muted,
    String? roomName,
    bool retry = true,
  }) async {
    try {
      if (!inCall) {
        if (_running || _maybeRunning) await _stop();
        return;
      }
      final l10n = _l10n();
      final room = roomName ?? '';
      final text = muted
          ? l10n.callNotificationRoomMuted(room)
          : l10n.callNotificationRoom(room);
      if (!_running) {
        final result = await backend.start(
          text: text,
          buttons: _buttons(muted),
        );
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
          _lastLocaleName = null;
        } else {
          _running = true;
          _lastText = text;
          _lastLocaleName = l10n.localeName;
        }
      }
      if (text != _lastText || l10n.localeName != _lastLocaleName) {
        final result = await backend.update(
          text: text,
          buttons: _buttons(muted),
        );
        if (result is ServiceRequestFailure) {
          _log.warning('フォアグラウンドサービスの更新に失敗', result.error);
          _lastText = null;
          _lastLocaleName = null;
          // サービスが既に止まっていれば開始からやり直す。それ以外は次回更新を再試行する。
          if (result.error is ServiceNotStartedException) {
            _running = false;
            if (retry) {
              await _apply(
                inCall: inCall,
                muted: muted,
                roomName: roomName,
                retry: false,
              );
            }
          }
          return;
        }
        _lastText = text;
        _lastLocaleName = l10n.localeName;
      }
    } on Object catch (e, s) {
      _log.warning('フォアグラウンドサービスの操作に失敗', e, s);
    }
  }

  Future<void> _stop() async {
    final result = await backend.stop();
    _lastText = null;
    _lastLocaleName = null;
    if (result is ServiceRequestFailure &&
        result.error is! ServiceNotStartedException) {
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
