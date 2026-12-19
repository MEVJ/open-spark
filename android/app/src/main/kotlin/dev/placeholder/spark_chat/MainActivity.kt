package dev.placeholder.spark_chat

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Xml
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import java.util.zip.ZipFile
import kotlin.math.max
import kotlin.math.roundToInt
import org.xmlpull.v1.XmlPullParser

/** Turns picked files into what a model accepts, using only what Android has built in. */
class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spark_chat/files")
            .setMethodCallHandler { call, result ->
                val file = File(call.argument<String>("path")!!)
                worker.execute {
                    val answer = try {
                        val value: Any = when (call.method) {
                            "image" -> readImage(file)
                            "pdf" -> readPdf(file, call.argument<Int>("maxPages")!!)
                            "docx" -> readDocx(file)
                            else -> throw IllegalArgumentException(call.method)
                        }
                        Result.success(value)
                    } catch (e: Throwable) { // Includes running out of memory.
                        Result.failure(e)
                    }
                    runOnUiThread {
                        answer.fold(
                            { result.success(it) },
                            {
                                val code = if (it is SecurityException) "locked" else "unreadable"
                                result.error(code, it.message, null)
                            },
                        )
                    }
                }
            }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }

    /** Scales down and drops metadata such as the place a photo was taken. */
    private fun readImage(file: File): ByteArray {
        val bitmap = if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
                val scale = scaleFor(info.size.width, info.size.height).coerceAtMost(1f)
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetSize(
                    max(1, (info.size.width * scale).roundToInt()),
                    max(1, (info.size.height * scale).roundToInt()),
                )
            }
        } else {
            val full = BitmapFactory.decodeFile(file.path)
                ?: throw IllegalArgumentException("Not an image")
            val scale = scaleFor(full.width, full.height).coerceAtMost(1f)
            Bitmap.createScaledBitmap(
                full,
                max(1, (full.width * scale).roundToInt()),
                max(1, (full.height * scale).roundToInt()),
                true,
            )
        }
        return jpeg(bitmap)
    }

    private fun readPdf(file: File, maxPages: Int): Map<String, Any> =
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            PdfRenderer(descriptor).use { pdf ->
                val pages = (0 until minOf(pdf.pageCount, maxPages)).map { index ->
                    pdf.openPage(index).use { page ->
                        val scale = scaleFor(page.width, page.height)
                        val bitmap = Bitmap.createBitmap(
                            max(1, (page.width * scale).roundToInt()),
                            max(1, (page.height * scale).roundToInt()),
                            Bitmap.Config.ARGB_8888,
                        )
                        bitmap.eraseColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        jpeg(bitmap)
                    }
                }
                mapOf("pages" to pages, "count" to pdf.pageCount)
            }
        }

    private fun readDocx(file: File): String = ZipFile(file).use { zip ->
        val entry = zip.getEntry("word/document.xml")
            ?: throw IllegalArgumentException("Not a Word document")
        val text = StringBuilder()
        zip.getInputStream(entry).use { stream ->
            // Reports names without their "w:" prefix.
            val xml = Xml.newPullParser()
            xml.setInput(stream, null)
            var inText = false
            while (xml.next() != XmlPullParser.END_DOCUMENT && text.length < MAX_TEXT) {
                when (xml.eventType) {
                    XmlPullParser.START_TAG -> when (xml.name) {
                        "t" -> inText = true
                        "tab" -> text.append('\t')
                        "br" -> text.append('\n')
                    }
                    XmlPullParser.TEXT -> if (inText) text.append(xml.text)
                    XmlPullParser.END_TAG -> when (xml.name) {
                        "t" -> inText = false
                        "p" -> text.append('\n')
                    }
                }
            }
        }
        text.toString()
    }

    private fun scaleFor(width: Int, height: Int) = LONGEST_SIDE / max(width, height)

    private fun jpeg(source: Bitmap): ByteArray {
        // JPEG has no transparency, which would otherwise turn black.
        val flat = Bitmap.createBitmap(source.width, source.height, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply {
            drawColor(Color.WHITE)
            drawBitmap(source, 0f, 0f, null)
        }
        source.recycle()
        return ByteArrayOutputStream().also {
            flat.compress(Bitmap.CompressFormat.JPEG, 85, it)
            flat.recycle()
        }.toByteArray()
    }

    private companion object {
        const val LONGEST_SIDE = 1536f
        const val MAX_TEXT = 1_000_000
    }
}
