package com.flehnerz.cotaxwidget

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONObject

class AddChoice(val title: String, val icon: Int, val action: () -> Unit)

@Composable fun HomeScreen(home: JSONObject, choices: List<AddChoice>, open: (Int) -> Unit) {
    val rows = home.getJSONArray("rows").objects()
    var isAdding by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().background(look.page).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))
        .verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
        Box(Modifier.fillMaxWidth().padding(top = 8.dp).height(44.dp)) {
            if (rows.isNotEmpty()) Box(Modifier.align(Alignment.CenterEnd)) {
                Pill({ isAdding = true }) { Glyph(R.drawable.ic_add, look.text, "Add receipt") }
                DropdownMenu(isAdding, { isAdding = false }, shape = RoundedCornerShape(20.dp), containerColor = look.card) {
                    for (c in choices) DropdownMenuItem({ Text(c.title) }, { isAdding = false; c.action() }, leadingIcon = { Glyph(c.icon, look.text, size = 22) })
                }
            }
        }
        Text("TaxWidget", Modifier.padding(top = 4.dp).semantics { heading() }, fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold)
        if (rows.isEmpty()) Empty(choices) else {
            Card(rows = listOf<@Composable () -> Unit>({
                Column(rowPadding, Arrangement.spacedBy(4.dp)) {
                    Text(home.marked("label"), color = look.faint, style = small)
                    Text(home.getString("total"), fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold, style = money.copy(textAlign = TextAlign.Start))
                }
            }) + splitRows(home.getJSONArray("shares").objects()))
            Card(AnnotatedString("Receipts"), rows = rows.mapIndexed { i, row -> { ReceiptRow(row) { open(i) } } })
        }
        Spacer(Modifier.height(24.dp).navigationBarsPadding())
    }
}

@Composable private fun ReceiptRow(row: JSONObject, open: () -> Unit) =
    Row(Modifier.fillMaxWidth().clickable(onClick = open).padding(start = 16.dp, end = 10.dp, top = 12.dp, bottom = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(row.getString("title"))
            Text(row.marked("detail"), color = look.faint, style = small)
        }
        if (row.getBoolean("isOff")) Glyph(R.drawable.ic_off, look.shares.getValue("orange"), "Tax looks off", 20)
        Column(horizontalAlignment = Alignment.End) {
            Text(row.getString("amount"), style = money)
            if (row.getBoolean("isEstimated")) Text("Estimated", color = look.faint, style = note)
        }
        Glyph(R.drawable.ic_next, look.faint.copy(alpha = 0.6f), size = 20)
    }

@Composable private fun Empty(choices: List<AddChoice>) = Column(Modifier.fillMaxWidth().padding(top = 56.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
    Glyph(R.drawable.ic_receipt, look.faint, size = 52)
    Text("See where your tax goes", fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold)
    Text("Add a Colorado receipt to see who got the tax and whether it looks right. Receipts stay on this phone.",
        Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp), look.faint, textAlign = TextAlign.Center, style = small)
    for (c in choices) Row(Modifier.clip(RoundedCornerShape(50)).background(look.box).clickable(onClick = c.action).padding(horizontal = 18.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Glyph(c.icon, look.accent, size = 20)
        Text(c.title, color = look.accent)
    }
}
