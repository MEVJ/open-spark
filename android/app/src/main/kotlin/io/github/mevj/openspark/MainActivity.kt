package io.github.mevj.openspark

import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Turns picked files into what a model accepts, using only what Android has built in, and takes
 * over what other apps share.
 */
class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var shareChannel: MethodChannel? = null
    private var voice: Voice? = null
    private var background: Background? = null

    /** What another app shared, until the app has taken it. */
    private var shared: Intent? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Android repeats the last intent when it restores the app or opens it from the recents.
        val isOld = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!isOld) {
            keepShared(intent)
            Tasks.chat = intent.getStringExtra(Background.CHAT)
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (keepShared(intent)) shareChannel?.invokeMethod("shared", null)
        intent.getStringExtra(Background.CHAT)?.let {
            Tasks.chat = it
            Tasks.open?.invokeMethod("open", null)
        }
    }

    private fun keepShared(intent: Intent): Boolean {
        val isShare = intent.action == Intent.ACTION_SEND ||
            intent.action == Intent.ACTION_SEND_MULTIPLE
        if (isShare) shared = intent
        return isShare
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        voice = Voice(this, flutterEngine.dartExecutor.binaryMessenger, worker)
        background = Background(this, flutterEngine.dartExecutor.binaryMessenger)
        Tasks.connect(this, flutterEngine.dartExecutor.binaryMessenger)
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "open_spark/app")
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "takeShared" -> {
                            val intent = shared
                            shared = null
                            if (intent == null) {
                                result.success(null)
                            } else {
                                worker.execute {
                                    val content = readShared(intent)
                                    runOnUiThread { result.success(content) }
                                }
                            }
                        }
                        // Older versions need another theme for their unlock screen.
                        "canLock" -> result.success(Build.VERSION.SDK_INT >= 28)
                        "hideInRecents" -> {
                            if (Build.VERSION.SDK_INT >= 33) {
                                setRecentsScreenshotEnabled(!(call.arguments as Boolean))
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "open_spark/files")
            .setMethodCallHandler { call, result ->
                val file = File(call.argument<String>("path")!!)
                worker.execute {
                    val answer = try {
                        val value: Any = when (call.method) {
                            "image" -> readImage(file)
                            "pdf" -> readPdf(file, call.argument<Int>("maxPages")!!)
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

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        when (requestCode) {
            Voice.PERMISSION_REQUEST -> voice?.onPermission(granted)
            Background.PERMISSION_REQUEST -> background?.onPermission(granted)
        }
    }

    /** Going back on the first screen closes the app, which would end a running reply. */
    override fun finish() {
        if (ReplyService.shown == null || !moveTaskToBack(true)) super.finish()
    }

    override fun onDestroy() {
        voice?.close()
        background?.close()
        Tasks.disconnect()
        worker.shutdown()
        super.onDestroy()
    }

    private fun readShared(intent: Intent): Map<String, Any?> {
        @Suppress("DEPRECATION")
        val uris: List<Uri> = if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.filterNotNull().orEmpty()
        } else {
            listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        }
        val folder = File(cacheDir, "shared")
        folder.deleteRecursively()
        val files = uris.take(MAX_SHARED).mapIndexedNotNull { index, uri ->
            try {
                copyShared(uri, File(folder, "$index"))
            } catch (e: Exception) { // Whatever the other app's provider throws.
                null
            }
        }
        return mapOf(
            "text" to intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString(),
            "files" to files,
            "failed" to uris.size - files.size,
        )
    }

    private fun copyShared(uri: Uri, folder: File): Map<String, Any> {
        // An app could otherwise name this app's own private files.
        val authority = uri.authority.orEmpty().substringAfterLast('@')
        if (uri.scheme != "content" || authority.startsWith(packageName)) {
            throw SecurityException("Not shared content")
        }
        val type = contentResolver.getType(uri).orEmpty()
        val given = contentResolver
            .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
        val name = given.orEmpty().replace(Regex("[/\\\\\\p{Cntrl}]"), "_").takeLast(120)
            .trim('.', ' ')
            .ifEmpty { if (type == "application/pdf") "Document.pdf" else "File" }
        folder.mkdirs()
        val file = File(folder, name)
        contentResolver.openInputStream(uri)!!.use { input ->
            file.outputStream().use { output ->
                val buffer = ByteArray(65536)
                var total = 0L
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    total += count
                    if (total > MAX_SHARED_BYTES) throw IOException("Too large")
                    output.write(buffer, 0, count)
                }
            }
        }
        return mapOf("path" to file.path, "isPhoto" to type.startsWith("image/"))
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
        const val MAX_SHARED = 10
        const val MAX_SHARED_BYTES = 100L * 1024 * 1024
    }
}
