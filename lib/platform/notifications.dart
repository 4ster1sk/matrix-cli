// メッセージ通知（Linux: freedesktop 通知 / Windows: トースト / Android: 通知チャンネル）。
//
// SDK の onNotification（プッシュルールで notify と判定された新着イベント）を受けて、
// 設定・表示中のルーム・ウィンドウのフォーカスで絞り込んでから表示する。

import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

import '../core/app_config.dart';
import '../core/logging.dart';
import 'notification_settings.dart';

final _log = log('notifications');

/// 通知を出すかどうか（純粋関数・テスト用）。
bool shouldNotify({
  required NotificationSettings settings,
  required bool fromSelf,
  required bool isDirect,
  required bool isHighlight,
  required bool roomIsOpenAndFocused,
}) {
  if (!settings.enabled || fromSelf || roomIsOpenAndFocused) return false;
  if (settings.mentionsAndDmsOnly && !isDirect && !isHighlight) return false;
  return true;
}

class NotificationService {
  NotificationService({
    required this.client,
    required this.settings,
    required this.isRoomVisible,
    required this.onOpenRoom,
  });

  final Client client;
  final NotificationSettings Function() settings;

  /// そのルームを開いていて、かつウィンドウにフォーカスがあるか。
  final bool Function(String roomId) isRoomVisible;
  final void Function(String roomId) onOpenRoom;

  final _plugin = FlutterLocalNotificationsPlugin();
  StreamSubscription<Event>? _sub;
  bool _ready = false;

  /// ルームごとの通知 ID（同じルームの通知は置き換える）。
  int _idFor(String roomId) => roomId.hashCode & 0x7fffffff;

  Future<void> start() async {
    try {
      _ready =
          await _plugin.initialize(
            settings: InitializationSettings(
              android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
              linux: LinuxInitializationSettings(
                defaultActionName: '開く',
                defaultIcon: AssetsLinuxIcon('assets/icons/app_icon.png'),
              ),
              windows: const WindowsInitializationSettings(
                appName: AppConfig.appName,
                appUserModelId: AppConfig.packageId,
                guid: 'b5d0a7e4-3c1f-4f7e-9a51-6d2a0c8e7f13',
              ),
            ),
            onDidReceiveNotificationResponse: (r) {
              final roomId = r.payload;
              if (roomId != null && roomId.isNotEmpty) onOpenRoom(roomId);
            },
          ) ??
          false;
      if (Platform.isAndroid) {
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
    } on Object catch (e, s) {
      // 通知デーモンがない環境などでは通知なしで続ける
      _log.warning('通知を初期化できませんでした', e, s);
      _ready = false;
    }
    _sub = client.onNotification.stream.listen((e) => unawaited(_handle(e)));
  }

  Future<void> _handle(Event event) async {
    if (!_ready) return;
    final room = event.room;
    final eval = client.pushruleEvaluator.match(event);
    final notify = shouldNotify(
      settings: settings(),
      fromSelf: event.senderId == client.userID,
      isDirect: room.isDirectChat,
      isHighlight: eval.highlight,
      roomIsOpenAndFocused: isRoomVisible(room.id),
    );
    if (!notify) return;

    final sender = event.senderFromMemoryOrFallback.calcDisplayname();
    final roomName = room.getLocalizedDisplayname();
    final title = room.isDirectChat ? sender : '$sender（#$roomName）';
    final body = event.type == EventTypes.Encrypted
        ? '暗号化されたメッセージ'
        : event.calcLocalizedBody(const MatrixDefaultLocalizations(), hideReply: true, plaintextBody: true);
    final sound = settings().playSound;

    try {
      await _plugin.show(
        id: _idFor(room.id),
        title: title,
        body: body,
        payload: room.id,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            room.isDirectChat ? 'dm' : 'messages',
            room.isDirectChat ? 'ダイレクトメッセージ' : 'メッセージ',
            importance: Importance.high,
            priority: Priority.high,
            playSound: sound,
            category: AndroidNotificationCategory.message,
          ),
          linux: LinuxNotificationDetails(category: LinuxNotificationCategory.imReceived, suppressSound: !sound),
          windows: WindowsNotificationDetails(audio: sound ? null : WindowsNotificationAudio.silent()),
        ),
      );
    } on Object catch (e, s) {
      _log.warning('通知を表示できませんでした', e, s);
    }
  }

  Future<void> cancelRoom(String roomId) async {
    if (_ready) await _plugin.cancel(id: _idFor(roomId));
  }

  Future<void> cancelAll() async {
    if (_ready) await _plugin.cancelAll();
  }

  Future<void> dispose() async {
    await _sub?.cancel();
  }
}
