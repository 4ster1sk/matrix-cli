// バックグラウンド自動取得の状態モデルと純粋関数。

import 'package:freezed_annotation/freezed_annotation.dart';

part 'background_fetch_models.freezed.dart';

@freezed
abstract class BackgroundFetchStatus with _$BackgroundFetchStatus {
  const factory BackgroundFetchStatus({
    @Default(false) bool enabled,
    @Default(30) int intervalMinutes,
    @Default(0) int nextScheduledAtMs,
    @Default(0) int lastSyncAtMs,
    @Default(0) int consecutiveFailures,
    @Default(false) bool loggedIn,
    @Default(true) bool notificationsEnabled,
    @Default(false) bool ignoringBatteryOptimizations,
    @Default(-1) int standbyBucket,
    @Default(true) bool notificationsPermissionGranted,
  }) = _BackgroundFetchStatus;

  /// Kotlin 側の `getStatus` が返す Map から復元する。
  factory BackgroundFetchStatus.fromJson(Map<String, Object?> json) {
    bool flag(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    int integer(String key, int fallback) {
      final value = json[key];
      return value is num ? value.toInt() : fallback;
    }

    return BackgroundFetchStatus(
      enabled: flag('enabled', false),
      intervalMinutes: integer('intervalMinutes', 30),
      nextScheduledAtMs: integer('nextScheduledAtMs', 0),
      lastSyncAtMs: integer('lastSyncAtMs', 0),
      consecutiveFailures: integer('consecutiveFailures', 0),
      loggedIn: flag('loggedIn', false),
      notificationsEnabled: flag('notificationsEnabled', true),
      ignoringBatteryOptimizations: flag('ignoringBatteryOptimizations', false),
      standbyBucket: integer('standbyBucket', -1),
      notificationsPermissionGranted: flag(
        'notificationsPermissionGranted',
        true,
      ),
    );
  }
}

const int minBackgroundFetchIntervalMinutes = 10;
const int maxBackgroundFetchIntervalMinutes = 1440;
const int defaultBackgroundFetchIntervalMinutes = 30;
const List<int> backgroundFetchIntervalPresets = [10, 15, 30, 60];

/// カスタム間隔の入力を検証して分に変換する。不正なら null。
int? parseBackgroundFetchInterval(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty || !RegExp(r'^\d+$').hasMatch(trimmed)) return null;
  final minutes = int.tryParse(trimmed);
  if (minutes == null) return null;
  if (minutes < minBackgroundFetchIntervalMinutes ||
      minutes > maxBackgroundFetchIntervalMinutes) {
    return null;
  }
  return minutes;
}

/// 1日あたりの確認回数のおおよその目安。
int estimatedDailyFetchCount(int intervalMinutes) {
  if (intervalMinutes <= 0) return 0;
  return (1440 / intervalMinutes).round();
}

/// Android の App Standby Bucket 区分。
enum StandbyBucketKind {
  exempted,
  active,
  workingSet,
  frequent,
  rare,
  restricted,
  never,
  unknown,
}

/// Android の `STANDBY_BUCKET_*` 定数（5/10/20/30/40/45/50）を enum に変換する。
StandbyBucketKind standbyBucketKindFromValue(int value) => switch (value) {
  5 => StandbyBucketKind.exempted,
  10 => StandbyBucketKind.active,
  20 => StandbyBucketKind.workingSet,
  30 => StandbyBucketKind.frequent,
  40 => StandbyBucketKind.rare,
  45 => StandbyBucketKind.restricted,
  50 => StandbyBucketKind.never,
  _ => StandbyBucketKind.unknown,
};
