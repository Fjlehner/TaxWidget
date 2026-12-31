package com.flehnerz.cotaxwidget

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import java.io.File
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

/** A photo or PDF shared from another app, copied so it can still be read after that app closes. */
object Shared {
    val waiting = AtomicReference<File?>()
    private const val MOST_BYTES = 60_000_000L

    fun copy(context: Context, uri: Uri): File {
        // Only another app's file, never one of this app's own.
        if (uri.scheme != "content" || context.packageManager.resolveContentProvider(uri.authority.orEmpty().substringAfterLast('@'), 0)?.packageName == context.packageName) throw java.io.IOException("Not a shared file")
        val isPdf = context.contentResolver.getType(uri) == "application/pdf"
        val file = File(File(context.cacheDir, "scans").apply { mkdirs() }, "shared-${System.currentTimeMillis()}.${if (isPdf) "pdf" else "image"}")
        try {
            (context.contentResolver.openInputStream(uri) ?: throw java.io.IOException()).use { from ->
                file.outputStream().use { to ->
                    val part = ByteArray(65_536); var total = 0L
                    while (true) {
                        val n = from.read(part)
                        if (n < 0) break
                        total += n
                        if (total > MOST_BYTES) throw java.io.IOException("Too large")
                        to.write(part, 0, n)
                    }
                }
            }
        } catch (e: Exception) { file.delete(); throw e }
        return file
    }
}

/** Shows nothing itself. It hands the file to the app's main screen. */
class ShareActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        @Suppress("DEPRECATION") val uri = if (intent.action == Intent.ACTION_SEND) intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) else null
        if (uri == null || state != null) { finish(); return }
        thread {
            val file = runCatching { Shared.copy(applicationContext, uri) }.getOrNull()
            runOnUiThread {
                if (file == null) Toast.makeText(applicationContext, "That file couldn't be opened.", Toast.LENGTH_LONG).show() else {
                    Shared.waiting.getAndSet(file)?.delete()
                    startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                }
                finish()
            }
        }
    }
}
