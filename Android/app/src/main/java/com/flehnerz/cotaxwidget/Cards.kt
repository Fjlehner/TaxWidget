package com.flehnerz.cotaxwidget

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.*
import android.net.Uri
import android.text.*
import android.text.style.StrikethroughSpan
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.max

/** Draws the pictures people share. Every one is 4:5, so it fits a phone screen in a social feed. The layout follows the iPhone's CardFrame. */
object CardArt {
    private const val SCALE = 3f
    private const val WIDTH = 360f
    private const val HEIGHT = 450f
    private const val EDGE = 24f
    private const val INSIDE = WIDTH - 2 * EDGE
    private const val LOGO_ROOM = 60f
    private val gold = Color.rgb(0xFF, 0xD7, 0)

    /** Something drawn at a height it was measured for. */
    private class Piece(val height: Float, val gap: Float = 0f, val isSpace: Boolean = false, val draw: (Canvas, Float) -> Unit = { _, _ -> })

    private fun paint(size: Float, weight: Int, isSerif: Boolean, color: Int) = TextPaint(Paint.ANTI_ALIAS_FLAG).also {
        it.textSize = size
        it.typeface = if (isSerif) Typeface.create(Typeface.SERIF, Typeface.ITALIC) else Typeface.create(Typeface.SANS_SERIF, weight, false)
        it.color = color
    }
    private fun spanned(parts: JSONArray?): CharSequence = SpannableStringBuilder().apply {
        for (p in parts.objects()) { val start = length; append(p.getString("text")); if (p.getBoolean("struck")) setSpan(StrikethroughSpan(), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
    }
    private fun lay(text: CharSequence, paint: TextPaint, width: Float, lines: Int = Int.MAX_VALUE) = StaticLayout.Builder.obtain(text, 0, text.length, paint, max(1, width.toInt()))
        .setIncludePad(false).setMaxLines(lines).setEllipsize(TextUtils.TruncateAt.END).build()
    private fun color(name: String) = when (name) { "gold" -> gold; "soft" -> Color.argb(204, 255, 255, 255); else -> Color.WHITE }

    private fun text(p: JSONObject, width: Float, shrink: Float): Piece {
        val text = spanned(p.optJSONArray("text")); val lines = if (p.isNull("lines")) Int.MAX_VALUE else p.getInt("lines")
        val size = p.getDouble("size").toFloat() * shrink; val weight = if (!p.getBoolean("isBold")) 400 else if (size > 50) 800 else 700
        // A long name or law gets smaller before it's cut off.
        var fit = 1f
        var layout: StaticLayout
        while (true) {
            layout = lay(text, paint(size * fit, weight, p.getBoolean("isSerif"), color(p.getString("color"))), width)
            if (layout.lineCount <= lines || fit < 0.6f) break
            fit -= 0.04f
        }
        if (layout.lineCount > lines) layout = lay(text, layout.paint, width, lines)
        return Piece(layout.height.toFloat(), p.getDouble("gap").toFloat()) { c, y -> c.at(EDGE, y) { layout.draw(it) } }
    }

    private fun row(p: JSONObject, shrink: Float): Piece {
        val isBold = p.getBoolean("isBold"); val weight = if (isBold) 700 else 400
        val value = p.getString("value"); val amount = paint(17 * shrink, weight, false, if (isBold) gold else Color.WHITE).apply { fontFeatureSettings = "tnum" }
        val room = INSIDE - amount.measureText(value) - 12
        val name = lay(spanned(p.getJSONArray("text")), paint(17 * shrink, weight, false, Color.WHITE), room)
        val detail = p.text("detail")?.let { lay(it, paint(13 * shrink, 400, false, color("soft")), room) }
        return Piece(name.height + (detail?.let { it.height + 1f } ?: 0f), p.getDouble("gap").toFloat()) { c, y ->
            c.at(EDGE, y) { name.draw(it) }
            detail?.let { d -> c.at(EDGE, y + name.height + 1) { d.draw(it) } }
            c.drawText(value, WIDTH - EDGE - amount.measureText(value), y + name.getLineBaseline(0), amount)
        }
    }

    private fun piece(p: JSONObject, shrink: Float): Piece = when (p.getString("kind")) {
        "space" -> Piece(8f, isSpace = true)
        "rule" -> Piece(1f, 9f) { c, y -> c.drawRect(EDGE, y, WIDTH - EDGE, y + 1, Paint().apply { color = Color.argb(89, 255, 255, 255) }) }
        "row" -> row(p, shrink)
        else -> text(p, INSIDE, shrink)
    }

    private inline fun Canvas.at(x: Float, y: Float, draw: (Canvas) -> Unit) { save(); translate(x, y); draw(this); restore() }

    fun draw(context: Context, card: JSONObject): Bitmap {
        val top = card.getJSONArray("top").objects(); val parts = card.getJSONArray("parts").objects()
        val signature = lay("Sincerely,\nA Colorado Taxpaying Widget", paint(15f, 400, true, Color.WHITE), INSIDE)
        val inside = HEIGHT - 2 * EDGE - signature.height - 9
        // Everything gets a little smaller together if it would be too tall.
        var shrink = 1f
        var head: List<Piece>; var rest: List<Piece>; var used: Float; var headHeight: Float
        while (true) {
            head = top.map { text(it, INSIDE - LOGO_ROOM, shrink) }
            rest = parts.map { piece(it, shrink) }
            headHeight = max(54f, head.sumOf { (it.height + it.gap).toDouble() }.toFloat())
            used = headHeight + rest.sumOf { (it.height + it.gap).toDouble() }.toFloat()
            if (used <= inside || shrink < 0.6f) break
            shrink -= 0.03f
        }
        val extra = max(0f, inside - used) / max(1, rest.count { it.isSpace })

        val bitmap = Bitmap.createBitmap((WIDTH * SCALE).toInt(), (HEIGHT * SCALE).toInt(), Bitmap.Config.ARGB_8888)
        val c = Canvas(bitmap)
        c.drawColor(Color.rgb(0, 0x28, 0x68))
        c.scale(SCALE, SCALE)
        logo(context, c)
        var y = EDGE
        for (p in head) { y += p.gap; p.draw(c, y); y += p.height }
        y = EDGE + headHeight
        for (p in rest) { y += p.gap; p.draw(c, y); y += p.height + if (p.isSpace) extra else 0f }
        val signed = HEIGHT - EDGE - signature.height
        c.at(EDGE, signed) { signature.draw(it) }
        card.text("page")?.let { n -> val p = paint(12f, 600, false, color("soft")); c.drawText(n, WIDTH - EDGE - p.measureText(n), signed + signature.getLineBaseline(1), p) }
        return bitmap
    }

    private fun logo(context: Context, c: Canvas) {
        val name = paint(9f, 600, false, Color.WHITE); val wide = name.measureText("TaxWidget"); val left = WIDTH - EDGE - max(40f, wide) + (max(40f, wide) - 40) / 2
        val box = RectF(left, EDGE, left + 40, EDGE + 40)
        c.save()
        c.clipPath(Path().apply { addRoundRect(box, 9f, 9f, Path.Direction.CW) })
        c.drawBitmap(BitmapFactory.decodeResource(context.resources, R.drawable.icon_art), null, box, Paint(Paint.FILTER_BITMAP_FLAG))
        c.restore()
        c.drawRoundRect(box, 9f, 9f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f; color = Color.argb(128, 255, 255, 255) })
        c.drawText("TaxWidget", WIDTH - EDGE - max(40f, wide) + (max(40f, wide) - wide) / 2, EDGE + 52, name)
    }

    /** What a screen reader says for a picture. */
    fun words(card: JSONObject) = (card.getJSONArray("top").objects() + card.getJSONArray("parts").objects())
        .flatMap { listOfNotNull(marked(it.optJSONArray("text")).text.ifEmpty { null }, it.text("detail"), it.text("value")) }.joinToString(" ") + " Sincerely, A Colorado Taxpaying Widget"

    /** Hands copies to the app the person picks. They sit in the cache until the next share. */
    fun share(context: Context, images: List<Bitmap>) {
        val folder = File(context.cacheDir, "shared").apply { deleteRecursively(); mkdirs() }
        val stamp = System.currentTimeMillis()
        val uris = images.mapIndexed { i, image ->
            val file = File(folder, "TaxWidget-$stamp-${i + 1}.png")
            file.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
            FileProvider.getUriForFile(context, "${context.packageName}.scans", file)
        }
        val send = if (uris.size == 1) Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0]) else Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList<Uri>(uris))
        send.type = "image/png"
        send.clipData = ClipData.newRawUri(null, uris[0]).apply { uris.drop(1).forEach { addItem(ClipData.Item(it)) } }
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(Intent.createChooser(send, null))
    }
}

/** The pictures, with buttons to share all of them or only the one showing. */
@Composable fun Cards(cards: List<JSONObject>) {
    val context = LocalContext.current; val scope = rememberCoroutineScope()
    val keys = cards.map(JSONObject::toString)
    var images by remember { mutableStateOf<Map<String, Bitmap>>(emptyMap()) }
    var isSharing by remember { mutableStateOf(false) }
    // Only pictures that changed are drawn again. The old set stays up until the new one is ready.
    LaunchedEffect(keys) { images = withContext(Dispatchers.Default) { keys.zip(cards).associate { (k, card) -> k to (images[k] ?: CardArt.draw(context, card)) } } }
    val ready = keys.mapNotNull { images[it] }
    val pager = rememberPagerState { cards.size }
    // The last line is on the first picture.
    LaunchedEffect(keys.first()) { if (pager.currentPage != 0) pager.animateScrollToPage(0) }
    val current = pager.currentPage.coerceIn(0, cards.size - 1)
    fun share(which: List<Bitmap>) { if (isSharing) return; isSharing = true; scope.launch { try { withContext(Dispatchers.IO) { CardArt.share(context, which) } } finally { isSharing = false } } }

    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
        HorizontalPager(pager, Modifier.fillMaxWidth(), pageSpacing = 16.dp) { i ->
            Box(Modifier.fillMaxWidth(), Alignment.Center) {
                Box(Modifier.widthIn(max = 360.dp).fillMaxWidth().aspectRatio(0.8f).clip(RoundedCornerShape(20.dp)).background(androidx.compose.ui.graphics.Color(0xFF002868)).clearAndSetSemantics { contentDescription = CardArt.words(cards[i]) }) {
                    // A stale picture never stands in for a new one.
                    images[keys[i]]?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize()) }
                }
            }
        }
        if (cards.size > 1) Row(Modifier.clearAndSetSemantics { contentDescription = "Image ${current + 1} of ${cards.size}" }, Arrangement.spacedBy(8.dp)) {
            repeat(cards.size) { Box(Modifier.size(7.dp).background(if (it == current) look.text else look.faint.copy(alpha = 0.4f), CircleShape)) }
        }
        Prominent(when (cards.size) { 1 -> "Share image"; 2 -> "Share both images"; else -> "Share all ${cards.size} images" }, R.drawable.ic_share, ready.size == cards.size) { share(ready) }
        if (cards.size > 1) Text("Share only this one", Modifier.clip(RoundedCornerShape(8.dp)).clickable(ready.size == cards.size) { share(listOf(ready[current])) }.padding(10.dp), look.accent)
    }
}

/** The main button on a page. */
@Composable fun Prominent(text: String, icon: Int? = null, isOn: Boolean = true, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().clip(CircleShape).background(look.accent.copy(alpha = if (isOn) 1f else 0.5f)).clickable(isOn, onClick = onClick).heightIn(min = 50.dp).padding(horizontal = 20.dp),
        Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        val color = MaterialTheme.colorScheme.onPrimary
        if (icon != null) Glyph(icon, color, size = 20)
        Text(text, color = color, fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold)
    }
