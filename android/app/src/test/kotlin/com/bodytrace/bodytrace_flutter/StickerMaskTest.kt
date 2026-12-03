package com.bodytrace.bodytrace_flutter

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.zip.GZIPInputStream

class StickerMaskTest {
    @Test fun darkCoffeeInputMatchesEveryChannelOfTheReferenceTensor() {
        // CC0 scikit-image coffee, resized to 320x320 and darkened to peak 64.
        val resource = requireNotNull(javaClass.getResourceAsStream("/coffee_dark.rgb.gz"))
        val rgb = GZIPInputStream(resource).use { it.readBytes() }
        assertEquals(320 * 320 * 3, rgb.size)
        val pixels = IntArray(320 * 320) { i ->
            ((rgb[i * 3].toInt() and 255) shl 16) or ((rgb[i * 3 + 1].toInt() and 255) shl 8) or
                (rgb[i * 3 + 2].toInt() and 255)
        }
        val input = requireNotNull(StickerMask.modelInput(pixels, 320, 320))
        val bytes = ByteBuffer.allocate(input.size * Float.SIZE_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        bytes.asFloatBuffer().put(input)
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes.array()).joinToString("") { "%02x".format(it) }
        assertEquals("137c1a60b12c436840ce46ef40be201ff449ad13d19e7ee936da1f7b30562ec5", hash)
    }

    @Test fun darkRgbUsesImagePeakAndNchwOrder() {
        val area = 320 * 320
        val dark = IntArray(area) { 0xff102040.toInt() }
        dark[area - 1] = 0xff10203f.toInt()
        val input = requireNotNull(StickerMask.modelInput(dark, 320, 320))
        assertEquals((0.25f - 0.485f) / 0.229f, input[0], 0.00001f)
        assertEquals((0.5f - 0.456f) / 0.224f, input[area], 0.00001f)
        assertEquals((1f - 0.406f) / 0.225f, input[2 * area], 0.00001f)
        assertNull(StickerMask.softAlpha(FloatArray(area) { 0.2f }, 50, 30))
    }

    @Test fun uniformColorsDoNotProduceAModelInput() {
        for (rgb in listOf(0x000000, 0xffffff, 0xfafbdc, 0x11110f)) {
            val pixels = IntArray(32 * 16) { rgb }
            assertNull(StickerMask.modelInput(pixels, 32, 16))
        }
    }

    @Test fun circularDistanceAndAntialiasingAgreeInBothAxes() {
        val edge = 19
        val pixels = IntArray(edge * edge)
        pixels[9 * edge + 9] = -1
        val result = StickerMask.whiteOutline(pixels, edge, 5f)
        fun alpha(dx: Int, dy: Int) = result[(9 + dy) * edge + 9 + dx] ushr 24
        assertEquals(255, alpha(4, 0))
        assertEquals(128, alpha(3, 4))
        assertEquals(128, alpha(0, -5))
        assertEquals(0, alpha(-6, 0))
        assertEquals(0, alpha(4, 5))
    }
}
