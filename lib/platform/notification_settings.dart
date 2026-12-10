// 通知の設定（shared_preferences に保存）。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationSettings {
  const NotificationSettings({
    this.enabled = true,
    this.mentionsAndDmsOnly = true,
    this.playSound = true,
    this.closeToTray = true,
  });

  factory NotificationSettings.fromJson(Map<String, Object?> j) => NotificationSettings(
    enabled: j['enabled'] as bool? ?? true,
    mentionsAndDmsOnly: j['mentionsAndDmsOnly'] as bool? ?? true,
    playSound: j['playSound'] as bool? ?? true,
    closeToTray: j['closeToTray'] as bool? ?? true,
  );

  /// デスクトップ通知・Android 通知を出す。
  final bool enabled;

  /// グループではメンションだけ通知する（DM は常に通知）。
  final bool mentionsAndDmsOnly;
  final bool playSound;

  /// デスクトップ: ウィンドウを閉じてもトレイに残る。
  final bool closeToTray;

  NotificationSettings copyWith({bool? enabled, bool? mentionsAndDmsOnly, bool? playSound, bool? closeToTray}) =>
      NotificationSettings(
        enabled: enabled ?? this.enabled,
        mentionsAndDmsOnly: mentionsAndDmsOnly ?? this.mentionsAndDmsOnly,
        playSound: playSound ?? this.playSound,
        closeToTray: closeToTray ?? this.closeToTray,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'mentionsAndDmsOnly': mentionsAndDmsOnly,
    'playSound': playSound,
    'closeToTray': closeToTray,
  };
}

const _prefsKey = 'notification_settings.v1';

class NotificationSettingsNotifier extends AsyncNotifier<NotificationSettings> {
  @override
  Future<NotificationSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return const NotificationSettings();
    try {
      return NotificationSettings.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } on FormatException {
      return const NotificationSettings();
    }
  }

  Future<void> change(NotificationSettings Function(NotificationSettings) f) async {
    final next = f(state.value ?? const NotificationSettings());
    state = AsyncData(next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
  }
}

final notificationSettingsProvider = AsyncNotifierProvider<NotificationSettingsNotifier, NotificationSettings>(
  NotificationSettingsNotifier.new,
);
