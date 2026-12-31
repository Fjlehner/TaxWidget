package com.flehnerz.cotaxwidget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

class ScanError(message: String) : Exception(message)

/** Reads text on the phone. Nothing is uploaded: the app has no internet permission. */
object Scanner {
    private const val MAX_PIXELS = 12_000_000.0

    /** Returns the scan's form and warnings. */
    suspend fun read(context: Context, uri: Uri): JSONObject = withContext(Dispatchers.IO) {
        val boxes = JSONArray()
        if (context.contentResolver.getType(uri) == "application/pdf" || uri.path.orEmpty().endsWith(".pdf")) readPdf(context, uri, boxes) else recognize(photo(context, uri), 0, boxes)
        if (boxes.length() == 0) throw ScanError("No text was found. Try a sharper photo, or enter the receipt by hand.")
        Engine.ask("scan", "boxes" to boxes)
    }

    private fun photo(context: Context, uri: Uri): Bitmap = try {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            // Limits the area, not the longest side, so a tall screenshot stays readable.
            val scale = sqrt(MAX_PIXELS / (info.size.width.toDouble() * info.size.height))
            if (scale < 1) decoder.setTargetSize(max(1, (info.size.width * scale).toInt()), max(1, (info.size.height * scale).toInt()))
        }
    } catch (e: java.io.IOException) { throw ScanError("That file couldn't be opened as a photo or PDF.") }

    private suspend fun readPdf(context: Context, uri: Uri, boxes: JSONArray) {
        try {
            (context.contentResolver.openFileDescriptor(uri, "r") ?: throw java.io.IOException()).use { file ->
                PdfRenderer(file).use { pdf ->
                    for (i in 0 until minOf(pdf.pageCount, 10)) {
                        val image = pdf.openPage(i).use { page ->
                            val scale = 2000.0 / max(page.width, page.height)
                            Bitmap.createBitmap(max(1, (page.width * scale).toInt()), max(1, (page.height * scale).toInt()), Bitmap.Config.ARGB_8888).also {
                                it.eraseColor(Color.WHITE)
                                page.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            }
                        }
                        recognize(image, i, boxes)
                    }
                }
            }
        } catch (e: java.io.IOException) { throw ScanError("That file couldn't be opened as a photo or PDF.")
        } catch (e: SecurityException) { throw ScanError("That PDF is locked with a password.") }
    }

    /** Adds each line of text with its place on the page, from 0 to 1. Later pages sit below earlier ones. */
    private suspend fun recognize(image: Bitmap, page: Int, boxes: JSONArray) {
        val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val text = try {
            suspendCancellableCoroutine { next ->
                reader.process(InputImage.fromBitmap(image, 0)).addOnSuccessListener { next.resume(it) }.addOnFailureListener { next.resumeWithException(it) }
            }
        } finally { reader.close() }
        val lines = text.textBlocks.flatMap { it.lines }.filter { it.cornerPoints != null }
        if (lines.isEmpty()) return
        // A tilted photo is straightened first, so a price stays level with its item.
        val tilt = Math.toRadians(-lines.map { it.angle }.sorted()[lines.size / 2].toDouble())
        val corners = lines.map { line -> line.cornerPoints!!.map { (it.x * cos(tilt) - it.y * sin(tilt)) to (it.x * sin(tilt) + it.y * cos(tilt)) } }
        val all = corners.flatten()
        val left = all.minOf { it.first }; val top = all.minOf { it.second }
        val width = max(1.0, all.maxOf { it.first } - left); val height = max(1.0, all.maxOf { it.second } - top)
        lines.zip(corners).forEach { (line, points) ->
            val x = points.minOf { it.first }; val y = points.minOf { it.second }
            boxes.put(JSONObject().put("text", line.text).put("x", (x - left) / width).put("y", page + (y - top) / height)
                .put("w", (points.maxOf { it.first } - x) / width).put("h", (points.maxOf { it.second } - y) / height))
        }
    }
}
