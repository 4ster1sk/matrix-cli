package com.tomadoi.app.sardry

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val audioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingBluetoothPermissionResults = mutableListOf<MethodChannel.Result>()
    private var bluetoothPermissionRequestInFlight = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tomadoi.app.sardry/audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepRecording" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        // AudioRecord の開始・停止は時間がかかることがあるので UI スレッドで行わない。
                        audioExecutor.execute {
                            val ok = setKeepRecording(enabled)
                            mainHandler.post { result.success(ok) }
                        }
                    }
                    "logAudioDiag" -> {
                        // SardryAudioDiag: 一時的な診断ログ（クラッシュ調査後に削除する）。
                        // リフレクションと状態ダンプは setKeepRecording と同じ executor に
                        // 直列化して UI スレッドをブロックしない。
                        val message = call.argument<String>("message") ?: ""
                        try {
                            audioExecutor.execute {
                                try {
                                    ensureAudioDiagErrorCallbackInstalled()
                                    Log.i(
                                        "SardryAudioDiag",
                                        "$message state=${audioRecordStateDump()}",
                                    )
                                } catch (t: Throwable) {
                                    Log.w("SardryAudioDiag", "logAudioDiag failed: $t")
                                }
                                mainHandler.post { result.success(null) }
                            }
                        } catch (t: Throwable) {
                            Log.w("SardryAudioDiag", "logAudioDiag enqueue failed: $t")
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tomadoi.app.sardry/permissions")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestBluetoothConnect" -> requestBluetoothConnect(result)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_BLUETOOTH_CONNECT) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        completeBluetoothPermissionRequests(granted)
    }

    override fun onDestroy() {
        // 権限ダイアログ表示中に Activity が破棄された場合も Dart 側の Future を終わらせる。
        completeBluetoothPermissionRequests(false)
        audioExecutor.shutdown()
        super.onDestroy()
    }

    /**
     * Android 12+（API 31+）の BLUETOOTH_CONNECT 実行時権限を確認し、未許可なら要求する。
     * 既に許可済み・Android 11 以下ならダイアログを出さず true を返す。
     * 要求中に別の呼び出しが来た場合は同じ結果を返す。
     */
    private fun requestBluetoothConnect(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            result.success(true)
            return
        }
        if (checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (isFinishing || isDestroyed) {
            result.success(false)
            return
        }
        pendingBluetoothPermissionResults.add(result)
        if (bluetoothPermissionRequestInFlight) return
        bluetoothPermissionRequestInFlight = true
        try {
            requestPermissions(
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                REQUEST_BLUETOOTH_CONNECT,
            )
        } catch (e: Exception) {
            Log.w("Sardry", "requestBluetoothConnect failed", e)
            completeBluetoothPermissionRequests(false)
        }
    }

    private fun completeBluetoothPermissionRequests(granted: Boolean) {
        bluetoothPermissionRequestInFlight = false
        val results = pendingBluetoothPermissionResults.toList()
        pendingBluetoothPermissionResults.clear()
        for (result in results) {
            result.success(granted)
        }
    }

    /**
     * flutter_webrtc の JavaAudioDeviceModule に、アプリ側からの録音要求を出す（または取り下げる）。
     *
     * webrtc-sdk は送信トラックがすべて無効になると録音を止めるが、アプリ側から
     * requestStartRecording() していれば録音を続ける。入力感度（VAD）のメーターは
     * この録音から音を受け取るので、送信を止めている間もレベルを測れるようにする。
     *
     * org.webrtc はアプリのコンパイル時のクラスパスにないので、リフレクションで呼ぶ。
     */
    private fun setKeepRecording(enabled: Boolean): Boolean {
        // SardryAudioDiag: 一時的な診断ログ（クラッシュ調査後に削除する）。
        ensureAudioDiagErrorCallbackInstalled()
        Log.i(
            "SardryAudioDiag",
            "setKeepRecording before enabled=$enabled state=${audioRecordStateDump()}",
        )
        return try {
            val adm = getAudioDeviceModule() ?: run {
                Log.i(
                    "SardryAudioDiag",
                    "setKeepRecording after enabled=$enabled result=adm_null state=${audioRecordStateDump()}",
                )
                return false
            }
            val ok = if (enabled) {
                adm.javaClass.getMethod("requestStartRecording").invoke(adm) as? Boolean ?: true
            } else {
                adm.javaClass.getMethod("requestStopRecording").invoke(adm)
                true
            }
            Log.i(
                "SardryAudioDiag",
                "setKeepRecording after enabled=$enabled result=${if (ok) "ok" else "false"} " +
                    "state=${audioRecordStateDump()}",
            )
            ok
        } catch (e: Exception) {
            Log.w("Sardry", "setKeepRecording($enabled) failed", e)
            Log.i(
                "SardryAudioDiag",
                "setKeepRecording after enabled=$enabled " +
                    "result=exception:${e.javaClass.simpleName} state=${audioRecordStateDump()}",
            )
            false
        }
    }

    // --- SardryAudioDiag: 一時的な診断ログ（クラッシュ調査後に削除する） ---
    // AudioRecord のクラッシュ経路を logcat で判別するためのリフレクション補助。

    private var cachedPluginClass: Class<*>? = null
    private var cachedSharedSingletonField: java.lang.reflect.Field? = null
    private var cachedGetAudioDeviceModuleMethod: java.lang.reflect.Method? = null
    private val cachedFields = java.util.concurrent.ConcurrentHashMap<String, java.lang.reflect.Field>()

    private fun getAudioDeviceModule(): Any? {
        val pluginClass = cachedPluginClass
            ?: Class.forName("com.cloudwebrtc.webrtc.FlutterWebRTCPlugin").also {
                cachedPluginClass = it
            }
        val sharedField = cachedSharedSingletonField
            ?: pluginClass.getField("sharedSingleton").also {
                it.isAccessible = true
                cachedSharedSingletonField = it
            }
        val plugin = sharedField.get(null) ?: return null
        val method = cachedGetAudioDeviceModuleMethod
            ?: pluginClass.getMethod("getAudioDeviceModule").also {
                it.isAccessible = true
                cachedGetAudioDeviceModuleMethod = it
            }
        return method.invoke(plugin)
    }

    private fun getAudioInput(): Any? {
        return try {
            val adm = getAudioDeviceModule() ?: return null
            val field = findDeclaredField(adm.javaClass, "audioInput") ?: return null
            field.get(adm)
        } catch (t: Throwable) {
            null
        }
    }

    private fun findDeclaredField(clazz: Class<*>, name: String): java.lang.reflect.Field? {
        val key = "${clazz.name}#$name"
        cachedFields[key]?.let { return it }
        var c: Class<*>? = clazz
        while (c != null) {
            try {
                val field = c.getDeclaredField(name)
                field.isAccessible = true
                cachedFields[key] = field
                return field
            } catch (_: NoSuchFieldException) {
                // 親クラスを探す。
            }
            c = c.superclass
        }
        return null
    }

    private fun readAtomicBooleanField(target: Any, name: String): String {
        return try {
            val field = findDeclaredField(target.javaClass, name) ?: return "missing"
            when (val value = field.get(target)) {
                null -> "null"
                is java.util.concurrent.atomic.AtomicBoolean -> value.get().toString()
                else -> value.toString()
            }
        } catch (t: Throwable) {
            "err"
        }
    }

    private fun fieldNullness(target: Any, name: String): String {
        return try {
            val field = findDeclaredField(target.javaClass, name) ?: return "missing"
            if (field.get(target) == null) "null" else "nonnull"
        } catch (t: Throwable) {
            "err"
        }
    }

    private fun dumpAudioRecordFieldsLocked(input: Any): String {
        return "init=${readAtomicBooleanField(input, "nativeCalledInitRecording")} " +
            "start=${readAtomicBooleanField(input, "nativeCalledStartRecording")} " +
            "clientStart=${readAtomicBooleanField(input, "clientCalledStartRecording")} " +
            "audioThread=${fieldNullness(input, "audioThread")} " +
            "audioRecord=${fieldNullness(input, "audioRecord")}"
    }

    private fun audioRecordStateDump(): String {
        val input = getAudioInput() ?: return "audioInput=null"
        return try {
            // audioThread / audioRecord は audioRecordStateLock で保護されている。
            val lockField = findDeclaredField(input.javaClass, "audioRecordStateLock")
            val lock = lockField?.get(input)
            if (lock != null) {
                synchronized(lock) { dumpAudioRecordFieldsLocked(input) }
            } else {
                dumpAudioRecordFieldsLocked(input)
            }
        } catch (t: Throwable) {
            "err:${t.javaClass.simpleName}"
        }
    }

    private val audioDiagCallbackLock = Any()

    @Volatile
    private var audioDiagCallbackInstalled = false

    @Volatile
    private var audioDiagCallbackWarned = false

    private fun ensureAudioDiagErrorCallbackInstalled() {
        if (audioDiagCallbackInstalled) return
        synchronized(audioDiagCallbackLock) {
            if (audioDiagCallbackInstalled) return
            try {
                val input = getAudioInput() ?: throw IllegalStateException("audioInput unavailable")
                val callbackInterface = Class.forName(
                    "org.webrtc.audio.JavaAudioDeviceModule\$AudioRecordErrorCallback",
                )
                val field = findDeclaredField(input.javaClass, "errorCallback")
                    ?: throw NoSuchFieldException("errorCallback")
                val original = field.get(input)
                val chainedProxy = java.lang.reflect.Proxy.newProxyInstance(
                    callbackInterface.classLoader,
                    arrayOf(callbackInterface),
                ) { proxyObj, method, args ->
                    if (method.declaringClass == Any::class.java) {
                        when (method.name) {
                            "equals" -> return@newProxyInstance proxyObj === args?.firstOrNull()
                            "hashCode" -> return@newProxyInstance System.identityHashCode(proxyObj)
                            "toString" -> return@newProxyInstance "SardryAudioDiagAudioRecordErrorCallback"
                        }
                    }
                    val argsText = args?.joinToString(prefix = "[", postfix = "]") {
                        it?.toString() ?: "null"
                    } ?: "[]"
                    Log.e("SardryAudioDiag", "callback=${method.name} args=$argsText")
                    if (original != null) {
                        try {
                            val originalMethod = original.javaClass.getMethod(
                                method.name,
                                *method.parameterTypes,
                            )
                            originalMethod.isAccessible = true
                            originalMethod.invoke(original, *(args ?: emptyArray<Any?>()))
                        } catch (t: Throwable) {
                            Log.w("SardryAudioDiag", "original callback failed: $t")
                        }
                    }
                    null
                }
                field.set(input, chainedProxy)
                audioDiagCallbackInstalled = true
                Log.i(
                    "SardryAudioDiag",
                    "errorCallback installed original=${original != null}",
                )
            } catch (t: Throwable) {
                if (!audioDiagCallbackWarned) {
                    audioDiagCallbackWarned = true
                    Log.w(
                        "SardryAudioDiag",
                        "errorCallback install failed: ${t.javaClass.simpleName}: ${t.message}",
                    )
                }
            }
        }
    }

    companion object {
        private const val REQUEST_BLUETOOTH_CONNECT = 4101
    }
}
