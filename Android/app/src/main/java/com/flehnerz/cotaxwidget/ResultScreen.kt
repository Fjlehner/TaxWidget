package com.flehnerz.cotaxwidget

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONObject

@Composable fun ResultScreen(r: JSONObject, back: () -> Unit, edit: () -> Unit, delete: () -> Unit) {
    var isDeleting by remember { mutableStateOf(false) }
    Page(r.getString("title"), { Pill(back) { Glyph(R.drawable.ic_back, look.text, "Back") } }, { TextPill("Edit", onClick = edit) }) {
        val problem = r.text("problem")
        if (problem != null) Card(rows = listOf({ Text(problem, rowPadding) })) else Receipt(r)
        Card(rows = listOf({ Action("Delete receipt", color = look.shares.getValue("red")) { isDeleting = true } }))
    }
    if (isDeleting) AlertDialog({ isDeleting = false }, { TextButton({ isDeleting = false; delete() }) { Text("Delete", color = look.shares.getValue("red")) } },
        dismissButton = { TextButton({ isDeleting = false }) { Text("Cancel") } }, title = { Text("Delete this receipt?") }, text = { Text("This can't be undone.") })
}

@Composable private fun Receipt(r: JSONObject) {
    val summary: List<@Composable () -> Unit> = listOf({
        Column(rowPadding, Arrangement.spacedBy(4.dp)) {
            Text(r.marked("place"), color = look.faint, style = small)
            Text(r.getString("total"), fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold, style = money.copy(textAlign = TextAlign.Start))
            Text(r.marked("charges"), color = look.faint)
        }
    })
    Card(rows = summary + r.getJSONArray("lines").objects().map { line -> { Pair(line.marked("name"), line.getString("value")) } } + {
        Row(rowPadding, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            when (r.getString("verdictKind")) {
                "good" -> Glyph(R.drawable.ic_good, look.shares.getValue("green"))
                "off" -> Glyph(R.drawable.ic_off, look.shares.getValue("orange"))
                else -> Glyph(R.drawable.ic_unsure, look.faint)
            }
            Text(r.marked("verdict"))
        }
    })

    val shares = r.getJSONArray("shares").objects()
    val split = if (shares.isEmpty()) listOf<@Composable () -> Unit>({ Text(r.getString("noTaxNote"), rowPadding, look.faint) }) else splitRows(shares)
    val extra = listOfNotNull<@Composable () -> Unit>(
        r.optJSONObject("unexplained")?.let { { Pair(it.marked("name"), it.getString("value"), warning, warning) } },
        r.optJSONObject("groceries")?.let { { Charge(it) } })
    Card(AnnotatedString("Who got the sales tax"), r.marked("splitFooter"), rows = split + extra)

    for (s in r.getJSONArray("sections").objects()) Card(s.marked("title"), s.marked("footer"), rows = s.getJSONArray("rows").objects().map { { Charge(it) } })
    Card(AnnotatedString("Less certain"), rows = (0 until r.getJSONArray("lessCertain").length()).map { i ->
        { Text(marked(r.getJSONArray("lessCertain").getJSONArray(i)), rowPadding, look.faint, style = small) }
    })
}

/** A charge with the law behind it and how lawmakers voted. */
@Composable private fun Charge(row: JSONObject) = Column(rowPadding, Arrangement.spacedBy(4.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(row.marked("name"), Modifier.weight(1f))
        Text(row.getString("value"), color = look.faint, style = money)
    }
    val details = row.getJSONArray("details")
    for (i in 0 until details.length()) Text(marked(details.getJSONArray(i)), color = look.faint, style = small)
    for (law in row.getJSONArray("laws").objects()) {
        val text = law.getJSONArray("text"); val votes = law.getJSONArray("votes")
        Spacer(Modifier.height(4.dp))
        for (i in 0 until text.length()) Text(marked(text.getJSONArray(i)), style = small)
        Links(law.getJSONArray("links").objects())
        if (votes.length() > 0) Column(Modifier.fillMaxWidth().background(look.box, RoundedCornerShape(10.dp)).padding(10.dp), Arrangement.spacedBy(4.dp)) {
            for (i in 0 until votes.length()) Text(marked(votes.getJSONArray(i)), style = small, fontWeight = if (i == 0) FontWeight.Medium else FontWeight.Normal)
            Links(law.getJSONArray("voteLinks").objects())
        }
    }
}
