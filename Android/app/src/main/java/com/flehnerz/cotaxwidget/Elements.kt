package com.flehnerz.cotaxwidget

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import org.json.JSONObject

// Draws the pages described in the bridge's Elements.swift. A kind added there needs a case here.

/** What taps do. */
class Act(val open: (String, Map<String, String>) -> Unit, /** Chooses a value for an element's key. */ val set: (JSONObject, String) -> Unit)

private val icons = mapOf("share" to R.drawable.ic_share, "save" to R.drawable.ic_save, "restore" to R.drawable.ic_restore, "thanks" to R.drawable.ic_thanks, "sign" to R.drawable.ic_edit, "guide" to R.drawable.ic_guide,
    "again" to R.drawable.ic_again, "soon" to R.drawable.ic_soon, "lock" to R.drawable.ic_lock, "chart" to R.drawable.ic_chart, "map" to R.drawable.ic_map, "people" to R.drawable.ic_people,
    "good" to R.drawable.ic_good, "off" to R.drawable.ic_off, "unsure" to R.drawable.ic_unsure)

/** Dark enough for white text in light and dark mode. */
private val votedYes = Color(0xFFBF1221)

@Composable fun Sections(page: JSONObject, act: Act) {
    for (s in page.getJSONArray("sections").objects()) {
        val rows = s.getJSONArray("rows").objects()
        if (s.optBoolean("isPlain")) Column(Modifier.fillMaxWidth().padding(top = 20.dp), Arrangement.spacedBy(12.dp)) {
            for (e in rows) if (e.getString("kind") == "button") Box(Modifier.fillMaxWidth(), Alignment.Center) { Element(e, act, false) } else Element(e, act, false)
        } else Card(s.marked("title").ifEmpty { null } as androidx.compose.ui.text.AnnotatedString?, s.marked("footer"), rows = rows.map { { Element(it, act, true) } })
    }
}

/** `isRow` is true for a row of a card, which adds its own space around the content. */
@Composable private fun Element(e: JSONObject, act: Act, isRow: Boolean) {
    val inset = if (isRow) rowPadding else Modifier.fillMaxWidth()
    fun tap(onClick: () -> Unit) = Modifier.fillMaxWidth().clickable(onClick = onClick).then(inset)
    when (e.getString("kind")) {
        "text" -> Words(e, inset)
        "pair" -> PairOf(e, inset)
        // Groups inside a group sit further apart than lines do.
        "stack" -> Column(inset, Arrangement.spacedBy(if (e.rows().any { it.getString("kind") == "stack" }) 12.dp else 4.dp)) { e.rows().forEach { Element(it, act, false) } }
        "box" -> Column(inset.padding(top = 4.dp).background(look.box, RoundedCornerShape(10.dp)).padding(10.dp), Arrangement.spacedBy(6.dp)) { e.rows().forEach { Element(it, act, false) } }
        "panel" -> {
            val isYes = e.optBoolean("isOn"); val shape = RoundedCornerShape(8.dp)
            Column(Modifier.fillMaxWidth().background(if (isYes) votedYes.copy(alpha = 0.12f) else Color.Transparent, shape).border(if (isYes) 2.dp else 1.dp, if (isYes) votedYes else look.line, shape).padding(10.dp)
                .semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp)) { e.rows().forEach { Element(it, act, false) } }
        }
        "vote" -> Row(inset, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(e.marked("text"), Modifier.weight(1f), style = style(e.text("style")), color = look.text)
            if (!e.isNull("isOn")) Badge(e.getBoolean("isOn"))
        }
        "links" -> {
            val opener = LocalUriHandler.current
            FlowRow(if (isRow) Modifier.padding(horizontal = 16.dp, vertical = 8.dp) else Modifier, Arrangement.spacedBy(16.dp)) {
                for (link in e.rows()) Text(link.marked("text"), Modifier.clickable { runCatching { opener.openUri(link.getString("url")) } }.padding(vertical = 6.dp), look.accent, style = if (isRow) body else small)
            }
        }
        "go" -> Row(tap { act.open(e.getString("route"), e.params()) }.then(Modifier), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            icons[e.text("icon")]?.let { Glyph(it, if (e.text("icon") == "soon") look.shares.getValue("orange") else look.accent, size = 24) }
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                if (e.rows().isEmpty()) Text(e.marked("text")) else e.rows().forEach { Element(it, act, false) }
                if (e.has("detail")) Text(e.marked("detail"), color = look.faint, style = small)
            }
            if (!e.isNull("isOn")) Glyph(R.drawable.ic_off, look.shares.getValue("orange"), "Tax looks off", 20)
            if (e.has("value")) Column(horizontalAlignment = Alignment.End) {
                Text(e.getString("value"), style = money)
                if (e.text("style") == "estimated") Text("Estimated", color = look.faint, style = note)
            }
            Glyph(R.drawable.ic_next, look.faint.copy(alpha = 0.6f), size = 20)
        }
        "button" -> {
            val onClick = { if (e.has("route")) act.open(e.getString("route"), e.params()) else act.set(e, e.getString("value")) }
            // Inside other text it's a smaller link. On the page itself it's centered.
            Row(if (isRow) tap(onClick) else Modifier.clip(RoundedCornerShape(8.dp)).clickable(onClick = onClick).padding(vertical = 8.dp), Arrangement.spacedBy(if (isRow) 12.dp else 8.dp), Alignment.CenterVertically) {
                icons[e.text("icon")]?.let { Glyph(it, look.accent, size = if (isRow) 22 else 18) }
                Text(e.marked("text"), color = look.accent, style = if (isRow) body else small.copy(fontWeight = FontWeight.Medium))
            }
        }
        "pick" -> Pick(e, act, inset)
        "toggle" -> {
            val isOn = e.getBoolean("isOn")
            Row(Modifier.fillMaxWidth().clickable(role = Role.Switch) { act.set(e, e.getString("value")) }.padding(horizontal = 16.dp, vertical = 8.dp).semantics { toggleableState = if (isOn) androidx.compose.ui.state.ToggleableState.On else androidx.compose.ui.state.ToggleableState.Off },
                Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(e.marked("text"))
                    if (e.has("detail")) Text(e.marked("detail"), color = look.faint, style = small)
                }
                Switch(isOn, null, colors = SwitchDefaults.colors(checkedTrackColor = look.shares.getValue("green"), checkedThumbColor = Color.White))
            }
        }
        "stepper" -> Row(inset, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            val n = e.getInt("number"); val step = e.getInt("step")
            Column(Modifier.weight(1f)) { Text(e.marked("text")); Text(e.marked("detail"), color = look.faint, style = small) }
            Row(Modifier.clip(CircleShape).background(look.box)) {
                Text("−", Modifier.clickable(n > 0, "Less") { act.set(e, "-$step") }.padding(horizontal = 18.dp, vertical = 8.dp).semantics { contentDescription = "Less" }, if (n > 0) look.text else look.faint)
                Text("+", Modifier.clickable(n < 500, "More") { act.set(e, "+$step") }.padding(horizontal = 18.dp, vertical = 8.dp).semantics { contentDescription = "More" }, look.text)
            }
        }
        "iconText" -> Row(inset, Arrangement.spacedBy(16.dp), if (isRow) Alignment.CenterVertically else Alignment.Top) {
            val icon = e.getString("icon")
            Glyph(icons.getValue(icon), when (icon) { "good" -> look.shares.getValue("green"); "off" -> look.shares.getValue("orange"); "unsure" -> look.faint; else -> look.accent })
            Text(e.marked("text"))
        }
        "bar" -> SplitBar(e.getJSONArray("shares").objects(), inset)
        "share" -> ShareRow(e.getJSONArray("shares").getJSONObject(0), inset)
        "chart" -> Chart(e.getJSONArray("bars").objects(), inset)
        "cards" -> Cards(e.getJSONArray("cards").objects())
        "logo" -> androidx.compose.foundation.Image(painterResource(R.drawable.icon_art), null, Modifier.size(88.dp).clip(RoundedCornerShape(20.dp)))
        else -> error("Unknown element ${e.getString("kind")}")
    }
}

private fun JSONObject.rows() = optJSONArray("rows").objects()
private fun JSONObject.params(): Map<String, String> = optJSONObject("params")?.let { p -> p.keys().asSequence().associateWith(p::getString) } ?: emptyMap()

private fun style(name: String?): TextStyle = when (name) {
    "big", "red" -> body.copy(fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum")
    "title" -> body.copy(fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold)
    "title2" -> body.copy(fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold)
    "large" -> body.copy(fontSize = 20.sp, lineHeight = 26.sp)
    "headline" -> body.copy(fontWeight = FontWeight.SemiBold)
    "medium" -> body.copy(fontWeight = FontWeight.Medium)
    "small", "faint" -> small
    "smallMedium" -> small.copy(fontWeight = FontWeight.Medium)
    "smallStrong" -> small.copy(fontWeight = FontWeight.SemiBold)
    "note" -> note
    else -> body
}

@Composable private fun Words(e: JSONObject, modifier: Modifier) {
    val name = e.text("style")
    Text(e.marked("text"), modifier, when (name) { "faint", "note", "gray" -> look.faint; "red" -> look.shares.getValue("red"); else -> look.text }, style = style(name))
}

@Composable private fun PairOf(e: JSONObject, modifier: Modifier) = Row(modifier, Arrangement.spacedBy(12.dp)) {
    val name = e.text("style"); val isStrong = name == "headline" || name == "medium"
    val base = if (isStrong) style(name) else body
    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
        Text(e.marked("text"), color = if (name == "warning") warning else look.text, style = base)
        if (e.has("detail")) Text(e.marked("detail"), color = look.faint, style = small)
    }
    Text(e.getString("value"), color = when (name) { "warning" -> warning; "red" -> look.shares.getValue("red"); null -> look.faint; else -> look.text },
        style = when (name) { "largeValue" -> money.copy(fontSize = 22.sp, lineHeight = 26.sp, fontWeight = FontWeight.Bold); "red" -> money.copy(fontWeight = FontWeight.SemiBold); else -> money.copy(fontWeight = base.fontWeight) })
}

@Composable private fun Badge(isYes: Boolean) = Row(Modifier.background(if (isYes) votedYes else look.box, CircleShape).padding(horizontal = 8.dp, vertical = 4.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    val color = if (isYes) Color.White else look.faint
    Glyph(if (isYes) R.drawable.ic_check_mark else R.drawable.ic_cross, color, size = 13)
    Text(if (isYes) "VOTED YES" else "Voted no", color = color, fontSize = 12.sp, lineHeight = 16.sp, fontWeight = if (isYes) FontWeight.ExtraBold else FontWeight.Medium)
}

@Composable private fun Pick(e: JSONObject, act: Act, modifier: Modifier) {
    var isOpen by remember { mutableStateOf(false) }
    val options = e.getJSONArray("options").objects(); val chosen = e.getString("value")
    Row(Modifier.fillMaxWidth().clickable(role = Role.DropdownList) { isOpen = true }.then(modifier), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(e.marked("text"))
        Text(options.firstOrNull { it.getString("id") == chosen }?.marked("name") ?: marked(null), Modifier.weight(1f), look.accent, textAlign = TextAlign.End)
    }
    if (isOpen) Options(options, chosen, { isOpen = false }) { isOpen = false; if (it != chosen) act.set(e, it) }
}

/** A list to choose from. A long one can be searched. */
@Composable fun Options(options: List<JSONObject>, chosen: String?, close: () -> Unit, pick: (String) -> Unit) = Dialog(close) {
    var search by remember { mutableStateOf("") }
    fun plain(s: String) = java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
    val shown = if (search.isBlank()) options else options.filter { plain(it.marked("name").toString()).contains(plain(search.trim()), ignoreCase = true) }
    Surface(shape = RoundedCornerShape(26.dp), color = look.card, contentColor = look.text) {
        Column {
            if (options.size > 12) BasicTextField(search, { search = it }, Modifier.fillMaxWidth().padding(start = 16.dp, top = 16.dp, end = 16.dp, bottom = 6.dp).background(look.box, CircleShape).padding(horizontal = 16.dp, vertical = 10.dp).semantics { contentDescription = "Search" },
                textStyle = body.copy(color = look.text), singleLine = true, cursorBrush = SolidColor(look.accent), decorationBox = { field -> if (search.isEmpty()) Text("Search", color = look.faint); field() })
            LazyColumn(Modifier.heightIn(max = 520.dp), rememberLazyListState((options.indexOfFirst { it.getString("id") == chosen } - 2).coerceAtLeast(0))) {
                items(shown.size) { i ->
                    val o = shown[i]; val group = o.text("group"); val isChosen = o.getString("id") == chosen
                    if (group != null && group != shown.getOrNull(i - 1)?.text("group")) Text(group, Modifier.padding(start = 20.dp, top = 14.dp).semantics { heading() }, look.faint, style = note)
                    Row(Modifier.fillMaxWidth().clickable { pick(o.getString("id")) }.semantics { selected = isChosen }.padding(horizontal = 20.dp, vertical = 14.dp), Arrangement.spacedBy(8.dp)) {
                        Text(o.marked("name"), Modifier.weight(1f))
                        if (isChosen) Glyph(R.drawable.ic_check_mark, look.accent, size = 20)
                    }
                }
            }
        }
    }
}

/** A bar of each recipient's part. */
@Composable private fun SplitBar(shares: List<JSONObject>, modifier: Modifier) = Row(modifier.height(16.dp).clip(CircleShape), Arrangement.spacedBy(2.dp)) {
    for (s in shares.filter { it.getInt("cents") > 0 }) Box(Modifier.weight(s.getInt("cents").toFloat()).widthIn(min = 2.dp).fillMaxHeight().background(look.shares.getValue(s.getString("color"))))
}
@Composable private fun ShareRow(s: JSONObject, modifier: Modifier) = Row(modifier, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
    Box(Modifier.size(10.dp).background(look.shares.getValue(s.getString("color")), CircleShape))
    Text(s.marked("name"), Modifier.weight(1f))
    Text(s.getString("amount"), style = money)
}

/** One bar a month. The tallest shows its amount until another is touched, and the list below has every amount. */
@Composable private fun Chart(bars: List<JSONObject>, modifier: Modifier) {
    val most = bars.maxOf { it.getInt("cents") }.coerceAtLeast(1)
    var touched by remember(bars.toString()) { mutableStateOf<Int?>(null) }
    val labeled = touched ?: bars.indexOfFirst { it.getInt("cents") == most }
    val line = look.line; val fill = look.accent
    Column(modifier) {
        // Kept inside the card when the month is at either end.
        BoxWithConstraints(Modifier.fillMaxWidth().height(22.dp)) {
            val bar = bars.getOrNull(labeled)
            if (bar != null && bar.getInt("cents") > 0) Text(bar.getString("amount"), Modifier.align(androidx.compose.ui.BiasAlignment((labeled + 0.5f) / bars.size * 2 - 1, 0f)), style = note.copy(fontWeight = FontWeight.SemiBold))
        }
        Row(Modifier.fillMaxWidth().height(140.dp)) {
            bars.forEachIndexed { i, bar ->
                val cents = bar.getInt("cents").coerceAtLeast(0)
                Canvas(Modifier.weight(1f).fillMaxHeight().pointerInput(bars.toString()) { detectTapGestures { touched = if (touched == i) null else i } }
                    .semantics { contentDescription = "${bar.getString("name")}, ${bar.getString("amount")}" }) {
                    drawLine(line, androidx.compose.ui.geometry.Offset(0f, size.height), androidx.compose.ui.geometry.Offset(size.width, size.height), 1.dp.toPx())
                    val h = size.height * cents / most; val w = size.width * 0.6f; val r = 4.dp.toPx()
                    // Round at the top only.
                    if (h > 0) clipRectTo(size.height) { drawRoundRect(fill.copy(alpha = if (touched == null || touched == i) 1f else 0.45f), androidx.compose.ui.geometry.Offset((size.width - w) / 2, size.height - h), androidx.compose.ui.geometry.Size(w, h + r), androidx.compose.ui.geometry.CornerRadius(r)) }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 4.dp).clearAndSetSemantics {}) { for (b in bars) Text(b.getString("letter"), Modifier.weight(1f), look.faint, style = note, textAlign = TextAlign.Center) }
    }
}
private inline fun androidx.compose.ui.graphics.drawscope.DrawScope.clipRectTo(bottom: Float, crossinline draw: androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit) {
    drawContext.canvas.save(); drawContext.canvas.clipRect(0f, 0f, size.width, bottom); draw(); drawContext.canvas.restore()
}
