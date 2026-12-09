package com.aigcwe.bodytrace

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.os.SystemClock
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.FloatBuffer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlin.math.max
import kotlin.math.min

private const val ENGINE = "android_onnx_u2netp"
private const val MODEL = "models/u2netp.onnx"
private val inferenceLock = Mutex()

internal class StickerCutoutHandler(
    context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, "com.bodytrace/sticker_cutout")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val hasModel by lazy { runCatching { appContext.assets.openFd(MODEL).use { it.length > 0 } }.getOrDefault(false) }

    init { channel.setMethodCallHandler(this) }

    fun detach() {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(mapOf(
                "supported" to hasModel, "engine" to if (hasModel) ENGINE else "none",
                "reason" to if (hasModel) null else "设备缺少离线抠图模型。",
            ))
            "warmUp" -> {
                val start = SystemClock.elapsedRealtime()
                if (!hasModel) {
                    result.success(mapOf(
                        "status" to "unsupported",
                        "engine" to "none",
                        "durationMs" to 0L,
                    ))
                } else {
                    scope.launch {
                        val response = withContext(Dispatchers.Default) {
                            try {
                                StickerInference.ensureSession(appContext)
                                mapOf(
                                    "status" to "ok",
                                    "engine" to ENGINE,
                                    "durationMs" to SystemClock.elapsedRealtime() - start,
                                )
                            } catch (cancelled: CancellationException) {
                                throw cancelled
                            } catch (_: LinkageError) {
                                mapOf(
                                    "status" to "unsupported",
                                    "engine" to "none",
                                    "durationMs" to SystemClock.elapsedRealtime() - start,
                                )
                            } catch (_: Exception) {
                                mapOf(
                                    "status" to "error",
                                    "engine" to ENGINE,
                                    "durationMs" to SystemClock.elapsedRealtime() - start,
                                )
                            }
                        }
                        Log.i(
                            "BodyTraceCutout",
                            "warmUp engine=${response["engine"]} status=${response["status"]} durationMs=${response["durationMs"]}",
                        )
                        result.success(response)
                    }
                }
            }
            "generateSticker" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val edge = call.argument<Number>("maxEdgePx")?.toInt() ?: 512
                val border = call.argument<Number>("borderWidthPx")?.toFloat() ?: 16f
                val padding = call.argument<Number>("paddingPx")?.toFloat() ?: 16f
                val start = SystemClock.elapsedRealtime()
                fun reply(status: String, message: String) = mapOf(
                    "status" to status, "engine" to if (hasModel) ENGINE else "none",
                    "durationMs" to SystemClock.elapsedRealtime() - start, "message" to message,
                )
                if (!hasModel) {
                    result.success(reply("unsupported", "设备缺少离线抠图模型。"))
                } else if (bytes == null || bytes.isEmpty() || bytes.size > 8 * 1024 * 1024 ||
                    edge !in 32..512 || !border.isFinite() || !padding.isFinite() ||
                    border < 0 || padding < 0 || 2 * (border + padding) >= edge) {
                    result.success(reply("error", "无法读取照片或贴纸尺寸。"))
                } else {
                    scope.launch {
                        val response = withContext(Dispatchers.Default) {
                            // A Dart timeout does not stop native inference. Never queue old photos.
                            if (!inferenceLock.tryLock()) return@withContext reply("error", "贴纸处理中。")
                            try {
                                val model = StickerInference.ensureSession(appContext)
                                val generated = generate(model, bytes, edge, border, padding)
                                mapOf(
                                    "status" to if (generated.first == null) "no_subject" else "ok",
                                    "engine" to ENGINE, "durationMs" to SystemClock.elapsedRealtime() - start,
                                    "pngBytes" to generated.first, "foregroundRatio" to generated.second,
                                )
                            } catch (cancelled: CancellationException) {
                                throw cancelled
                            } catch (_: Exception) {
                                reply("error", "暂时无法生成贴纸，仍可保存原图。")
                            } catch (_: LinkageError) {
                                reply("unsupported", "当前设备无法加载抠图引擎。")
                            } finally {
                                inferenceLock.unlock()
                            }
                        }
                        Log.i("BodyTraceCutout", "engine=${response["engine"]} status=${response["status"]} " +
                            "durationMs=${response["durationMs"]} ratio=${response["foregroundRatio"]}")
                        result.success(response)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun generate(model: OrtSession, bytes: ByteArray, edge: Int, border: Float, padding: Float): Pair<ByteArray?, Double> {
        val image = decodeUpright(bytes, edge)
        val width = image.width
        val height = image.height
        val pixels = IntArray(width * height)
        try {
            image.getPixels(pixels, 0, width, 0, 0, width, height)
        } finally {
            image.recycle()
        }
        val input = StickerMask.modelInput(pixels, width, height) ?: return null to 0.0
        val prediction = StickerInference.run(model, input)
        val alpha = StickerMask.softAlpha(prediction, width, height) ?: return null to 0.0
        val ratio = alpha.count { it >= 128 }.toDouble() / alpha.size
        if (ratio < 0.03 || ratio > 0.94) return null to ratio
        val bounds = Rect(width, height, 0, 0)
        for (y in 0 until height) for (x in 0 until width) {
            val i = y * width + x
            pixels[i] = (pixels[i] and 0xffffff) or (alpha[i] shl 24)
            if (alpha[i] > 0) {
                bounds.left = min(bounds.left, x)
                bounds.top = min(bounds.top, y)
                bounds.right = max(bounds.right, x + 1)
                bounds.bottom = max(bounds.bottom, y + 1)
            }
        }
        val scale = (edge - 2 * (border + padding)) / max(bounds.width(), bounds.height())
        val left = (edge - bounds.width() * scale) / 2
        val top = (edge - bounds.height() * scale) / 2
        val cut = Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
        val foreground = Bitmap.createBitmap(edge, edge, Bitmap.Config.ARGB_8888)
        try {
            Canvas(foreground).drawBitmap(cut, bounds, RectF(left, top, edge - left, edge - top), Paint(Paint.FILTER_BITMAP_FLAG))
            val placed = IntArray(edge * edge)
            foreground.getPixels(placed, 0, edge, 0, 0, edge, edge)
            val outlined = Bitmap.createBitmap(edge, edge, Bitmap.Config.ARGB_8888)
            try {
                outlined.setPixels(StickerMask.whiteOutline(placed, edge, border), 0, edge, 0, 0, edge, edge)
                Canvas(outlined).drawBitmap(foreground, 0f, 0f, null)
                return ByteArrayOutputStream().use { stream ->
                    check(outlined.compress(Bitmap.CompressFormat.PNG, 100, stream))
                    stream.toByteArray() to ratio
                }
            } finally { outlined.recycle() }
        } finally {
            cut.recycle()
            foreground.recycle()
        }
    }

    private fun decodeUpright(bytes: ByteArray, edge: Int): Bitmap {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        require(options.outWidth > 0 && options.outHeight > 0 && options.outWidth.toLong() * options.outHeight <= 40_000_000)
        var sample = 1
        while (max(options.outWidth, options.outHeight) / (2 * sample) >= edge) sample *= 2
        options.inJustDecodeBounds = false
        options.inSampleSize = sample
        options.inPreferredConfig = Bitmap.Config.ARGB_8888
        val orientation = bytes.inputStream().use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) }
        val image = requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options))
        val matrix = Matrix()
        when (orientation) {
            2 -> matrix.setScale(-1f, 1f)
            3 -> matrix.setRotate(180f)
            4 -> matrix.setScale(1f, -1f)
            5 -> { matrix.setRotate(90f); matrix.postScale(-1f, 1f) }
            6 -> matrix.setRotate(90f)
            7 -> { matrix.setRotate(-90f); matrix.postScale(-1f, 1f) }
            8 -> matrix.setRotate(-90f)
        }
        val scale = min(1f, edge.toFloat() / max(image.width, image.height))
        matrix.postScale(scale, scale)
        val upright = Bitmap.createBitmap(image, 0, 0, image.width, image.height, matrix, true)
        if (upright !== image) image.recycle()
        return upright
    }
}

// Application lifetime. Session initialization is serialized by sessionLock so
// background warmUp never causes an immediate first capture to fail tryLock().
private object StickerInference {
    private val sessionLock = Mutex()
    @Volatile private var session: OrtSession? = null
    private var options: OrtSession.SessionOptions? = null

    suspend fun ensureSession(context: Context): OrtSession {
        session?.let { return it }
        return sessionLock.withLock {
            session?.let { return@withLock it }
            val env = OrtEnvironment.getEnvironment()
            val config = OrtSession.SessionOptions()
            try {
                config.setIntraOpNumThreads(min(4, Runtime.getRuntime().availableProcessors()))
                config.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                // PYB110 retained another ~300 MiB after the first run with a cached memory pattern.
                config.setMemoryPatternOptimization(false)
                val weights = context.assets.open(MODEL).use { it.readBytes() }
                env.createSession(weights, config).also {
                    session = it
                    options = config
                }
            } catch (error: Throwable) {
                config.close()
                throw error
            }
        }
    }

    fun run(model: OrtSession, input: FloatArray): FloatArray {
        val env = OrtEnvironment.getEnvironment()
        val shape = longArrayOf(1, 3, StickerMask.SIZE.toLong(), StickerMask.SIZE.toLong())
        OnnxTensor.createTensor(env, FloatBuffer.wrap(input), shape).use { tensor ->
            model.run(mapOf(model.inputNames.first() to tensor), setOf(model.outputNames.first())).use { result ->
                val output = (result[0] as OnnxTensor).floatBuffer
                return FloatArray(output.remaining()).also { output.get(it) }
            }
        }
    }
}
