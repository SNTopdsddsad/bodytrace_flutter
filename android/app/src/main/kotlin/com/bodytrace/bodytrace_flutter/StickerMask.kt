package com.bodytrace.bodytrace_flutter

import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

internal object StickerMask {
    const val SIZE = 320
    private val mean = floatArrayOf(0.485f, 0.456f, 0.406f)
    private val deviation = floatArrayOf(0.229f, 0.224f, 0.225f)

    fun modelInput(pixels: IntArray, width: Int, height: Int): FloatArray? {
        val resized = resizeAxis(resizeAxis(pixels, width, height, true), SIZE, height, false)
        val firstRgb = resized.first() and 0xffffff
        var uniform = true
        var peak = 0
        for (pixel in resized) {
            if ((pixel and 0xffffff) != firstRgb) uniform = false
            peak = max(peak, maxOf(pixel shr 16 and 255, pixel shr 8 and 255, pixel and 255))
        }
        if (uniform) return null
        val values = FloatArray(resized.size * 3)
        for (channel in 0..2) {
            val shift = 16 - channel * 8
            val start = channel * resized.size
            for (i in resized.indices) {
                val value = (resized[i] shr shift and 255) / peak.toFloat()
                values[start + i] = (value - mean[channel]) / deviation[channel]
            }
        }
        return values
    }

    // Separate Lanczos-3 passes. Round each pass to 8-bit RGB as in Pillow.
    private fun resizeAxis(pixels: IntArray, width: Int, height: Int, horizontal: Boolean): IntArray {
        val length = if (horizontal) width else height
        if (length == SIZE) return pixels
        val lines = if (horizontal) height else width
        val output = IntArray(SIZE * lines)
        val scale = length.toDouble() / SIZE
        val stretch = max(1.0, scale)
        for (i in 0 until SIZE) {
            val center = (i + 0.5) * scale - 0.5
            val left = max(0, ceil(center - 3.0 * stretch).toInt())
            val right = min(length - 1, floor(center + 3.0 * stretch).toInt())
            val weights = DoubleArray(right - left + 1) { tap ->
                val x = (left + tap - center) / stretch
                if (x == 0.0) 1.0 else sin(PI * x) * sin(PI * x / 3) / (PI * PI * x * x / 3)
            }
            val sum = weights.sum()
            for (tap in weights.indices) weights[tap] /= sum
            for (line in 0 until lines) {
                var r = 0.0
                var g = 0.0
                var b = 0.0
                for (tap in weights.indices) {
                    val src = if (horizontal) line * width + left + tap else (left + tap) * width + line
                    val rgb = pixels[src]
                    val weight = weights[tap]
                    r += (rgb shr 16 and 255) * weight
                    g += (rgb shr 8 and 255) * weight
                    b += (rgb and 255) * weight
                }
                val dst = if (horizontal) line * SIZE + i else i * width + line
                output[dst] = (r.roundToInt().coerceIn(0, 255) shl 16) or
                    (g.roundToInt().coerceIn(0, 255) shl 8) or b.roundToInt().coerceIn(0, 255)
            }
        }
        return output
    }

    fun softAlpha(prediction: FloatArray, width: Int, height: Int): IntArray? {
        val low = prediction.minOrNull() ?: return null
        val range = (prediction.maxOrNull() ?: return null) - low
        if (!range.isFinite() || range < 1e-5f) return null
        val soft = FloatArray(prediction.size) {
            (((prediction[it] - low) / range - 0.15f) / 0.5f).coerceIn(0f, 1f) * 255f
        }
        return IntArray(width * height) { i ->
            val x = (((i % width + 0.5f) * SIZE / width) - 0.5f).coerceIn(0f, SIZE - 1f)
            val y = (((i / width + 0.5f) * SIZE / height) - 0.5f).coerceIn(0f, SIZE - 1f)
            val x0 = x.toInt()
            val y0 = y.toInt()
            val x1 = min(SIZE - 1, x0 + 1)
            val y1 = min(SIZE - 1, y0 + 1)
            val dx = x - x0
            val dy = y - y0
            val top = soft[y0 * SIZE + x0] * (1 - dx) + soft[y0 * SIZE + x1] * dx
            val bottom = soft[y1 * SIZE + x0] * (1 - dx) + soft[y1 * SIZE + x1] * dx
            (top * (1 - dy) + bottom * dy).roundToInt()
        }
    }

    // Squared Euclidean distance transform, one row and column pass.
    fun whiteOutline(foreground: IntArray, edge: Int, radius: Float): IntArray {
        val distances = FloatArray(edge * edge)
        val input = FloatArray(edge)
        val output = FloatArray(edge)
        val vertices = IntArray(edge)
        val limits = FloatArray(edge + 1)

        fun transformLine() {
            var k = 0
            vertices[0] = 0
            limits[0] = Float.NEGATIVE_INFINITY
            limits[1] = Float.POSITIVE_INFINITY
            for (q in 1 until edge) {
                var intersection: Float
                while (true) {
                    val v = vertices[k]
                    intersection = ((input[q] - input[v]) + (q * q - v * v)) / (2f * (q - v))
                    if (intersection > limits[k]) break
                    k--
                }
                vertices[++k] = q
                limits[k] = intersection
                limits[k + 1] = Float.POSITIVE_INFINITY
            }
            k = 0
            for (q in 0 until edge) {
                while (limits[k + 1] < q) k++
                val delta = q - vertices[k]
                output[q] = delta * delta + input[vertices[k]]
            }
        }

        val far = 4f * edge * edge
        for (y in 0 until edge) {
            for (x in 0 until edge) {
                input[x] = if (foreground[y * edge + x] ushr 24 >= 140) 0f else far
            }
            transformLine()
            output.copyInto(distances, y * edge)
        }
        val result = IntArray(edge * edge)
        for (x in 0 until edge) {
            for (y in 0 until edge) input[y] = distances[y * edge + x]
            transformLine()
            for (y in 0 until edge) {
                val coverage = ((radius + 1 - sqrt(output[y])) / 2).coerceIn(0f, 1f)
                result[y * edge + x] = ((coverage * 255).roundToInt() shl 24) or 0xFFFFFF
            }
        }
        return result
    }
}
