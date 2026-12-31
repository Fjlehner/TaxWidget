package com.flehnerz.cotaxwidget

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONArray
import org.json.JSONObject

// The iPhone app's look: gray page, rounded white cards, thin dividers, teal links and large totals.

class Palette(val page: Color, val card: Color, val text: Color, val faint: Color, val line: Color, val box: Color, val accent: Color, val shares: Map<String, Color>)

private fun shades(vararg hex: Long) = listOf("indigo", "teal", "pink", "purple", "orange", "yellow", "green", "brown", "red", "gray", "blue").zip(hex.map { Color(0xFF000000 or it) }).toMap()
private val light = Palette(Color(0xFFF2F2F7), Color.White, Color.Black, Color(0xFF6C6C72), Color(0x4A3C3C43), Color(0x1F767680), Color(0xFF0D6B66),
    shades(0x6155F5, 0x00C3D0, 0xFF2D55, 0xCB30E0, 0xFF8D28, 0xFFCC00, 0x34C759, 0xAC7F5E, 0xFF383C, 0x8E8E93, 0x0088FF))
private val dark = Palette(Color.Black, Color(0xFF1C1C1E), Color.White, Color(0xFF9A9AA1), Color(0x99545458), Color(0x3D767680), Color(0xFF59C7BD),
    shades(0x6D7CFF, 0x00D2E0, 0xFF375F, 0xDB34F2, 0xFF9230, 0xFFD600, 0x30D158, 0xB78A66, 0xFF4245, 0x8E8E93, 0x0091FF))

val LocalPalette = staticCompositionLocalOf { light }
val look: Palette @Composable get() = LocalPalette.current
/** Dark enough to read on white, unlike the plain orange. */
val warning: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFFFF9230) else Color(0xFFB85000)

val body = TextStyle(fontSize = 17.sp, lineHeight = 22.sp)
val small = TextStyle(fontSize = 15.sp, lineHeight = 20.sp)
val note = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
/** Digits of equal width, so amounts line up. */
val money = body.copy(fontFeatureSettings = "tnum", textAlign = TextAlign.End)

@Composable fun AppLook(content: @Composable () -> Unit) {
    val p = if (isSystemInDarkTheme()) dark else light
    val base = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()
    MaterialTheme(base.copy(primary = p.accent, onPrimary = p.card, secondary = p.accent, background = p.page, surface = p.card, onSurface = p.text, onSurfaceVariant = p.faint,
        surfaceContainer = p.card, surfaceContainerHigh = p.card, surfaceContainerHighest = p.box, primaryContainer = p.accent, onPrimaryContainer = p.card, outline = p.line, outlineVariant = p.line)) {
        CompositionLocalProvider(LocalPalette provides p, LocalContentColor provides p.text, LocalTextStyle provides body, content = content)
    }
}

/** Text from the engine, with "fee" struck out where it says so. */
fun marked(parts: JSONArray?): AnnotatedString = buildAnnotatedString {
    parts.objects().forEach {
        if (it.getBoolean("struck")) withStyle(SpanStyle(textDecoration = TextDecoration.LineThrough)) { append(it.getString("text")) } else append(it.getString("text"))
    }
}
fun JSONObject.marked(key: String): AnnotatedString = marked(optJSONArray(key))

/** A page with a title bar like an iPhone's: round buttons at the sides and the title in the middle. */
@Composable fun Page(title: String, left: @Composable () -> Unit, right: @Composable () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().background(look.page).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)).imePadding()) {
        Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp).heightIn(min = 44.dp)) {
            Box(Modifier.align(Alignment.CenterStart)) { left() }
            Text(title, Modifier.align(Alignment.Center).padding(horizontal = 88.dp).semantics { heading() }, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            Box(Modifier.align(Alignment.CenterEnd)) { right() }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            content()
            Spacer(Modifier.height(24.dp).navigationBarsPadding())
        }
    }
}

@Composable fun Pill(onClick: () -> Unit, isOn: Boolean = true, content: @Composable RowScope.() -> Unit) {
    Row(Modifier.clip(CircleShape).background(look.card).clickable(enabled = isOn, onClick = onClick).defaultMinSize(44.dp, 44.dp).padding(horizontal = 10.dp),
        Arrangement.Center, Alignment.CenterVertically) { content() }
}
@Composable fun TextPill(text: String, isOn: Boolean = true, isStrong: Boolean = false, onClick: () -> Unit) = Pill(onClick, isOn) {
    Text(text, Modifier.padding(horizontal = 6.dp), color = if (isOn) look.text else look.faint.copy(alpha = 0.5f), fontWeight = if (isStrong) FontWeight.SemiBold else FontWeight.Normal)
}

@Composable fun Glyph(id: Int, color: Color, label: String? = null, size: Int = 24) = Icon(painterResource(id), label, Modifier.size(size.dp), color)

/** A titled card. Rows are separated by thin lines. */
@Composable fun Card(title: AnnotatedString? = null, footer: AnnotatedString? = null, footerColor: Color = look.faint, rows: List<@Composable () -> Unit>) {
    if (rows.isEmpty()) return
    Column(Modifier.fillMaxWidth().padding(top = if (title == null) 20.dp else 24.dp)) {
        if (title != null) Text(title, Modifier.padding(start = 16.dp, bottom = 8.dp).semantics { heading() }, look.faint, fontWeight = FontWeight.SemiBold)
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(look.card)) {
            rows.forEachIndexed { i, row ->
                if (i > 0) HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.5.dp, look.line)
                Box(Modifier.fillMaxWidth()) { row() }
            }
        }
        if (footer != null && footer.isNotEmpty()) Text(footer, Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp), footerColor, style = note)
    }
}
val rowPadding = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp)

@Composable fun Pair(name: AnnotatedString, value: String, color: Color = look.text, valueColor: Color = look.faint) = Row(rowPadding, Arrangement.spacedBy(12.dp)) {
    Text(name, Modifier.weight(1f), color)
    Text(value, color = valueColor, style = money)
}

@Composable fun Action(text: String, icon: Int? = null, color: Color = look.accent, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        if (icon != null) Glyph(icon, color, size = 22)
        Text(text, color = color)
    }

@Composable fun Links(links: List<JSONObject>) {
    if (links.isEmpty()) return
    val opener = LocalUriHandler.current
    FlowRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        for (link in links) Text(link.getString("title"), Modifier.clickable { runCatching { opener.openUri(link.getString("url")) } }.padding(vertical = 6.dp), look.accent, style = small)
    }
}

/** A bar of each recipient's part, then a row for each. */
fun splitRows(shares: List<JSONObject>): List<@Composable () -> Unit> {
    val shown = shares.filter { it.getInt("cents") > 0 }
    val bar: @Composable () -> Unit = {
        Row(Modifier.padding(16.dp).fillMaxWidth().height(16.dp).clip(CircleShape), Arrangement.spacedBy(2.dp)) {
            for (s in shown) Box(Modifier.weight(s.getInt("cents").toFloat()).widthIn(min = 2.dp).fillMaxHeight().background(look.shares.getValue(s.getString("color"))))
        }
    }
    return (if (shown.isEmpty()) emptyList() else listOf(bar)) + shares.map { s ->
        {
            Row(rowPadding, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).background(look.shares.getValue(s.getString("color")), CircleShape))
                Text(s.marked("name"), Modifier.weight(1f))
                Text(s.getString("amount"), style = money)
            }
        }
    }
}
