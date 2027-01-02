package com.tomadoi.app.sardry.background

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.ServiceInfo
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.ForegroundInfo
import androidx.work.WorkInfo
import androidx.work.WorkerParameters
import com.tomadoi.app.sardry.R
import kotlinx.coroutines.CancellationException

/** 1 回のバックグラウンド sync を実行する WorkManager Worker。 */
class BackgroundSyncWorker(
    appContext: Context,
    params: WorkerParameters,
) : CoroutineWorker(appContext, params) {
    override suspend fun doWork(): Result {
        val appContext = applicationContext
        val store = BackgroundFetchStore(appContext)
        if (!store.canSchedule()) {
            Log.i(TAG, "background sync skipped: cannot schedule")
            return Result.success()
        }
        val startElapsed = SystemClock.elapsedRealtime()
        Log.i(TAG, "background sync start timeoutMs=$DART_TIMEOUT_MS")
        try {
            val result = BackgroundSyncCoordinator.executeWorkerSync(
                appContext,
                DART_TIMEOUT_MS,
            ) { isStopped }
            val durationMs = SystemClock.elapsedRealtime() - startElapsed
            val status = result["status"] as? String ?: "error"
            val route = result["route"] as? String ?: "unknown"
            val errorMessage = result["errorMessage"] as? String
            store.recordSyncResult(status, System.currentTimeMillis())
            if (status == "logged_out") {
                BackgroundFetchAlarmScheduler.cancelAll(appContext)
            } else if (store.canSchedule()) {
                BackgroundFetchAlarmScheduler.scheduleNext(appContext)
            }
            val stopReason = describeStopReason()
            val message = "background sync end status=$status route=$route " +
                "durationMs=$durationMs notified=${result["notifiedCount"]} " +
                "cancelled=${result["cancelledCount"]} stopReason=$stopReason " +
                "error=$errorMessage"
            if (status == "success" || status == "skipped") {
                Log.i(TAG, message)
            } else {
                Log.w(TAG, message)
            }
            return Result.success()
        } catch (e: CancellationException) {
            Log.w(
                TAG,
                "background sync cancelled stopReason=${describeStopReason()} " +
                    "durationMs=${SystemClock.elapsedRealtime() - startElapsed}",
                e,
            )
            return Result.success()
        } catch (e: Exception) {
            Log.w(
                TAG,
                "background sync failed durationMs=${SystemClock.elapsedRealtime() - startElapsed}",
                e,
            )
            store.recordSyncResult("error", System.currentTimeMillis())
            if (store.canSchedule()) {
                BackgroundFetchAlarmScheduler.scheduleNext(appContext)
            }
            return Result.success()
        }
    }

    override suspend fun getForegroundInfo(): ForegroundInfo {
        val appContext = applicationContext
        ensureNotificationChannel(appContext)
        val notification: Notification = NotificationCompat.Builder(appContext, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(appContext.getString(R.string.background_sync_title))
            .setContentText(appContext.getString(R.string.background_sync_text))
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
        return ForegroundInfo(
            FOREGROUND_NOTIFICATION_ID,
            notification,
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
        )
    }

    private fun ensureNotificationChannel(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            context.getString(R.string.background_sync_channel_name),
            NotificationManager.IMPORTANCE_MIN,
        ).apply {
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(channel)
    }

    private fun describeStopReason(): String {
        if (!isStopped) return "none"
        return when (stopReason) {
            WorkInfo.STOP_REASON_NOT_STOPPED -> "NOT_STOPPED"
            WorkInfo.STOP_REASON_UNKNOWN -> "UNKNOWN"
            WorkInfo.STOP_REASON_CANCELLED_BY_APP -> "CANCELLED_BY_APP"
            WorkInfo.STOP_REASON_PREEMPT -> "PREEMPT"
            WorkInfo.STOP_REASON_TIMEOUT -> "TIMEOUT"
            WorkInfo.STOP_REASON_DEVICE_STATE -> "DEVICE_STATE"
            WorkInfo.STOP_REASON_CONSTRAINT_BATTERY_NOT_LOW ->
                "CONSTRAINT_BATTERY_NOT_LOW"
            WorkInfo.STOP_REASON_CONSTRAINT_CHARGING -> "CONSTRAINT_CHARGING"
            WorkInfo.STOP_REASON_CONSTRAINT_CONNECTIVITY ->
                "CONSTRAINT_CONNECTIVITY"
            WorkInfo.STOP_REASON_CONSTRAINT_DEVICE_IDLE ->
                "CONSTRAINT_DEVICE_IDLE"
            WorkInfo.STOP_REASON_CONSTRAINT_STORAGE_NOT_LOW ->
                "CONSTRAINT_STORAGE_NOT_LOW"
            WorkInfo.STOP_REASON_QUOTA -> "QUOTA"
            WorkInfo.STOP_REASON_BACKGROUND_RESTRICTION ->
                "BACKGROUND_RESTRICTION"
            WorkInfo.STOP_REASON_APP_STANDBY -> "APP_STANDBY"
            WorkInfo.STOP_REASON_USER -> "USER"
            WorkInfo.STOP_REASON_SYSTEM_PROCESSING -> "SYSTEM_PROCESSING"
            WorkInfo.STOP_REASON_ESTIMATED_APP_LAUNCH_TIME_CHANGED ->
                "ESTIMATED_APP_LAUNCH_TIME_CHANGED"
            WorkInfo.STOP_REASON_FOREGROUND_SERVICE_TIMEOUT ->
                "FOREGROUND_SERVICE_TIMEOUT"
            else -> "reason=$stopReason"
        }
    }

    companion object {
        private const val TAG = "SardryBgFetch"
        private const val DART_TIMEOUT_MS = 50_000L
        private const val CHANNEL_ID = "background_sync"
        private const val FOREGROUND_NOTIFICATION_ID = 4202
    }
}
