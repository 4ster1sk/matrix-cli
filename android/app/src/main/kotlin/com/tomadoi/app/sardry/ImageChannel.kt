package com.tomadoi.app.sardry

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * 画像変換用の MethodChannel（com.tomadoi.app.sardry/image）を扱うクラス。
 *
 * HEIC を正立済み・EXIF なしの JPEG に変換する処理を、単一スレッドの executor で
 * 実行してメインスレッドへ結果を返す。Activity の破棄後は結果を返さない。
 */
class ImageChannel(messenger: BinaryMessenger) {
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "com.tomadoi.app.sardry/image")

    @Volatile
    private var destroyed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "convertHeicToJpeg" -> {
                    if (destroyed) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    val bytes = call.argument<ByteArray>("bytes")
                    val quality = (call.argument<Number>("quality")?.toInt() ?: 90)
                        .coerceIn(1, 100)
                    if (bytes == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    // デコードと JPEG 圧縮は重いので UI スレッドで行わない。
                    try {
                        executor.execute {
                            if (destroyed) return@execute
                            val jpeg = convertHeicToJpeg(bytes, quality)
                            if (!destroyed) {
                                mainHandler.post { if (!destroyed) result.success(jpeg) }
                            }
                        }
                    } catch (_: RejectedExecutionException) {
                        // dispose() と競合して実行を拒否された場合、破棄前なら null を返す。
                        // 破棄後は仕様どおり応答しない。
                        if (!destroyed) result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Activity 破棄時に呼ぶ。実行中の変換を中断し、以後は結果を返さないようにする。
     */
    fun dispose() {
        destroyed = true
        channel.setMethodCallHandler(null)
        mainHandler.removeCallbacksAndMessages(null)
        executor.shutdownNow()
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
        } catch (e: OutOfMemoryError) {
            // 超高解像度のデコードでもワーカーを落とさず null を返す。
            Log.w("Sardry", "convertHeicToJpeg out of memory", e)
            null
        }
    }
}
