package com.tomadoi.app.sardry

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val audioExecutor = Executors.newSingleThreadExecutor()
    private val imageExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var destroyed = false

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
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tomadoi.app.sardry/image")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "convertHeicToJpeg" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val quality = (call.argument<Number>("quality")?.toInt() ?: 90)
                            .coerceIn(1, 100)
                        if (bytes == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        // デコードと JPEG 圧縮は重いので UI スレッドで行わない。
                        imageExecutor.execute {
                            if (destroyed) return@execute
                            val jpeg = convertHeicToJpeg(bytes, quality)
                            if (!destroyed) {
                                mainHandler.post { if (!destroyed) result.success(jpeg) }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        destroyed = true
        audioExecutor.shutdown()
        imageExecutor.shutdownNow()
        super.onDestroy()
    }

    /**
     * Android 標準の ImageDecoder で HEIC を正立済み・EXIF なしの JPEG に変換する。
     *
     * ImageDecoder は HEIC の回転情報（irot/imir/EXIF）をピクセルへ適用するため、
     * そのまま JPEG へ圧縮すれば向きが正されたメタデータなしの画像になる。
     */
    private fun convertHeicToJpeg(bytes: ByteArray, quality: Int): ByteArray? {
        return try {
            val source = ImageDecoder.createSource(ByteBuffer.wrap(bytes))
            val bitmap = ImageDecoder.decodeBitmap(source) { decoder, _, _ ->
                // ハードウェアビットマップは compress() に失敗することがある。
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
            try {
                val out = ByteArrayOutputStream()
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)) {
                    Log.w("Sardry", "convertHeicToJpeg: JPEG compress failed")
                    return null
                }
                out.toByteArray()
            } finally {
                bitmap.recycle()
            }
        } catch (e: Exception) {
            Log.w("Sardry", "convertHeicToJpeg failed", e)
            null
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
        return try {
            val pluginClass = Class.forName("com.cloudwebrtc.webrtc.FlutterWebRTCPlugin")
            val plugin = pluginClass.getField("sharedSingleton").get(null) ?: return false
            val adm = pluginClass.getMethod("getAudioDeviceModule").invoke(plugin) ?: return false
            if (enabled) {
                adm.javaClass.getMethod("requestStartRecording").invoke(adm) as? Boolean ?: true
            } else {
                adm.javaClass.getMethod("requestStopRecording").invoke(adm)
                true
            }
        } catch (e: Exception) {
            Log.w("Sardry", "setKeepRecording($enabled) failed", e)
            false
        }
    }
}
