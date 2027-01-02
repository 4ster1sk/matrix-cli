package com.tomadoi.app.sardry.background

import android.content.Context
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** メインエンジンとバックグラウンド自動取得設定・状態をやり取りするハンドラ。 */
class BackgroundFetchPluginHandler(
    private val context: Context,
) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "waitForBackgroundSyncIdle" -> {
                val timeoutMs = call.argument<Number>("timeoutMs")?.toLong() ?: 8000L
                CoroutineScope(Dispatchers.Main).launch {
                    val idle = BackgroundSyncCoordinator.waitForIdleBeforeMainDbOpen(timeoutMs)
                    result.success(idle)
                }
            }
            "mainSyncHandlersReady" -> {
                BackgroundSyncCoordinator.markMainChannelReady()
                result.success(null)
            }
            "getStatus" -> result.success(statusSnapshot())
            "setEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                val store = BackgroundFetchStore(context)
                store.enabled = enabled
                if (enabled) {
                    if (store.canSchedule()) {
                        BackgroundFetchAlarmScheduler.scheduleNext(context)
                    } else {
                        BackgroundFetchAlarmScheduler.cancelAll(context)
                    }
                } else {
                    BackgroundFetchAlarmScheduler.cancelAll(context)
                }
                result.success(statusSnapshot())
            }
            "setIntervalMinutes" -> {
                val minutes = call.argument<Number>("minutes")?.toInt()
                if (minutes == null ||
                    !BackgroundFetchStore.validateIntervalMinutes(minutes)
                ) {
                    result.error(
                        "ArgumentError",
                        "intervalMinutes must be between " +
                            "${BackgroundFetchStore.MIN_INTERVAL_MINUTES} and " +
                            BackgroundFetchStore.MAX_INTERVAL_MINUTES,
                        null,
                    )
                    return
                }
                val store = BackgroundFetchStore(context)
                store.intervalMinutes = minutes
                if (store.enabled && store.canSchedule()) {
                    BackgroundFetchAlarmScheduler.scheduleNext(context)
                }
                result.success(statusSnapshot())
            }
            "syncAppState" -> {
                val store = BackgroundFetchStore(context)
                val loggedIn = call.argument<Boolean>("loggedIn")
                val notificationsEnabled = call.argument<Boolean>("notificationsEnabled")
                val inCall = call.argument<Boolean>("inCall")
                val isForeground = call.argument<Boolean>("isForeground")
                if (loggedIn != null) {
                    store.loggedIn = loggedIn
                    if (loggedIn) store.reauthNotified = false
                }
                if (notificationsEnabled != null) {
                    store.notificationsEnabled = notificationsEnabled
                }
                if (inCall != null) BackgroundSyncCoordinator.isInCall = inCall
                if (isForeground != null) {
                    BackgroundSyncCoordinator.isForeground = isForeground
                }
                when {
                    loggedIn == false -> {
                        BackgroundFetchAlarmScheduler.cancelAll(context)
                        store.clearSessionState()
                    }
                    notificationsEnabled == false -> {
                        BackgroundFetchAlarmScheduler.cancelAll(context)
                    }
                    (loggedIn == true || notificationsEnabled == true) &&
                        store.canSchedule() -> {
                        BackgroundFetchAlarmScheduler.scheduleNext(context)
                    }
                }
                result.success(null)
            }
            "onAppResumed" -> {
                BackgroundSyncCoordinator.isForeground = true
                BackgroundFetchAlarmScheduler.cancelPendingWork(context)
                val store = BackgroundFetchStore(context)
                if (store.canSchedule()) {
                    BackgroundFetchAlarmScheduler.scheduleNext(context)
                }
                result.success(null)
            }
            "onAppPaused" -> {
                val inCall = call.argument<Boolean>("inCall") ?: false
                BackgroundSyncCoordinator.isForeground = false
                BackgroundSyncCoordinator.isInCall = inCall
                val store = BackgroundFetchStore(context)
                if (store.canSchedule()) {
                    BackgroundFetchAlarmScheduler.scheduleNext(context)
                }
                result.success(null)
            }
            "recordForegroundSyncSuccess" -> {
                val timestampMs = call.argument<Number>("timestampMs")?.toLong()
                    ?: System.currentTimeMillis()
                BackgroundFetchStore(context).recordSyncResult("success", timestampMs)
                result.success(null)
            }
            "clearForLogout" -> {
                BackgroundFetchAlarmScheduler.cancelAll(context)
                BackgroundFetchStore(context).clearSessionState()
                result.success(null)
            }
            "requestIgnoreBatteryOptimizations" -> result.success(
                BatteryOptimizationHelper.requestIgnoreBatteryOptimizations(context),
            )
            "openBatteryOptimizationSettings" -> result.success(
                BatteryOptimizationHelper.openBatteryOptimizationSettings(context),
            )
            "openAutoStartSettings" -> result.success(
                BatteryOptimizationHelper.openAutoStartSettings(context),
            )
            "openNotificationSettings" -> result.success(
                BatteryOptimizationHelper.openNotificationSettings(context),
            )
            else -> result.notImplemented()
        }
    }

    private fun statusSnapshot(): Map<String, Any?> {
        val store = BackgroundFetchStore(context)
        return mapOf(
            "enabled" to store.enabled,
            "intervalMinutes" to store.intervalMinutes,
            "nextScheduledAtMs" to store.nextScheduledAtMs,
            "lastSyncAtMs" to store.lastSyncAtMs,
            "consecutiveFailures" to store.consecutiveFailures,
            "loggedIn" to store.loggedIn,
            "notificationsEnabled" to store.notificationsEnabled,
            "ignoringBatteryOptimizations" to
                BatteryOptimizationHelper.isIgnoringBatteryOptimizations(context),
            "standbyBucket" to BatteryOptimizationHelper.getStandbyBucket(context),
            "notificationsPermissionGranted" to
                BatteryOptimizationHelper.isNotificationPermissionGranted(context),
        )
    }
}
