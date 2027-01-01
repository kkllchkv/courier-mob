package com.kkllchkv.courier

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Paint
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Makes a photo small enough for the 5 MB limit. Drawing it again also removes the place and time of the shot. */
object DeliveryPhoto {
    private const val MAX_SIDE = 1600

    /** Throws [IOException] if this is not a picture. */
    suspend fun jpeg(source: ImageDecoder.Source): ByteArray = withContext(Dispatchers.IO) {
        val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val scale = MAX_SIDE.toDouble() / max(info.size.width, info.size.height)
            if (scale < 1) {
                decoder.setTargetSize(
                    max(1, (info.size.width * scale).roundToInt()),
                    max(1, (info.size.height * scale).roundToInt()),
                )
            }
        }
        compress(bitmap)
    }

    /** For an emulator and tests, see [AppConfig.fakeCamera]. */
    fun fake(): ByteArray {
        val bitmap = Bitmap.createBitmap(800, 600, Bitmap.Config.ARGB_8888)
        Canvas(bitmap).apply {
            drawColor(Color.rgb(48, 176, 199))
            drawRect(250f, 200f, 550f, 450f, Paint().apply { color = Color.rgb(162, 132, 94) })
        }
        return compress(bitmap)
    }

    private fun compress(bitmap: Bitmap): ByteArray {
        val out = ByteArrayOutputStream()
        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 80, out)) throw IOException("cannot make a JPEG")
        bitmap.recycle()
        return out.toByteArray()
    }
}
