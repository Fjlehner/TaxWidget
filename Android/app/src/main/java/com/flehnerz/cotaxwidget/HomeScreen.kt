package com.flehnerz.cotaxwidget

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONObject

class AddChoice(val title: String, val icon: Int, val action: () -> Unit)

const val PAGES = "https://github.com/Fjlehner/TaxWidget-privacy/blob/main/"

@Composable fun HomeScreen(home: JSONObject, isEmpty: Boolean, scroll: ScrollState, choices: List<AddChoice>, act: Act) {
    var isAdding by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().background(look.page).windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))
        .verticalScroll(scroll).padding(horizontal = 16.dp)) {
        Row(Modifier.fillMaxWidth().padding(top = 8.dp).height(44.dp), Arrangement.spacedBy(8.dp, Alignment.End)) {
            Pill({ act.open("legislators", emptyMap()) }) { Glyph(R.drawable.ic_people, look.text, "Your legislators") }
            if (!isEmpty) Box {
                Pill({ isAdding = true }) { Glyph(R.drawable.ic_add, look.text, "Add receipt") }
                DropdownMenu(isAdding, { isAdding = false }, shape = RoundedCornerShape(20.dp), containerColor = look.card) {
                    for (c in choices) DropdownMenuItem({ Text(c.title) }, { isAdding = false; c.action() }, leadingIcon = { Glyph(c.icon, look.text, size = 22) })
                }
            }
        }
        Text("TaxWidget", Modifier.padding(top = 4.dp).semantics { heading() }, fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold)
        if (isEmpty) Empty(choices + AddChoice("See upcoming tax changes", R.drawable.ic_soon) { act.open("changes", emptyMap()) } + AddChoice("Restore a backup", R.drawable.ic_restore) { act.open("backup", emptyMap()) }) else Sections(home, act)
        Version(Modifier.align(if (isEmpty) Alignment.CenterHorizontally else Alignment.Start))
        Text("TaxWidget is not a government app and isn't affiliated with the State of Colorado or any city or county. Its facts come from public records and some news reports, and it links to its sources.",
            Modifier.padding(horizontal = 16.dp), look.faint, textAlign = if (isEmpty) TextAlign.Center else TextAlign.Start, style = small)
        Spacer(Modifier.navigationBarsPadding().height(24.dp))
    }
}

/** Written the way Obtainium shows it, such as 0.1.1. It can be copied into the feedback form. */
@Composable private fun Version(modifier: Modifier) {
    val context = LocalContext.current
    val name = remember { context.packageManager.getPackageInfo(context.packageName, 0).versionName }
    SelectionContainer(modifier.padding(horizontal = 16.dp, vertical = 8.dp)) { Text("TaxWidget version $name", color = look.faint, style = small) }
}

@Composable private fun Empty(choices: List<AddChoice>) = Column(Modifier.fillMaxWidth().padding(top = 40.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
    val opener = LocalUriHandler.current
    Glyph(R.drawable.ic_receipt, look.faint, size = 52)
    Text("See where your tax goes", fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold)
    Text("Add a Colorado receipt to see who got the tax, whether it looks right, and what changed since 2008. You can also share a photo or PDF to TaxWidget from another app. Receipts stay on this phone.",
        Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp), look.faint, textAlign = TextAlign.Center, style = small)
    for (c in choices) Row(Modifier.clip(CircleShape).background(look.box).clickable(onClick = c.action).padding(horizontal = 18.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Glyph(c.icon, look.accent, size = 20)
        Text(c.title, color = look.accent)
    }
    for ((title, page) in listOf("Troubleshooting" to "TROUBLESHOOTING.md", "Contact the developer" to "PRIVACY-Android.md#contacting-the-developer", "Privacy policy" to "PRIVACY-Android.md"))
        Text(title, Modifier.clickable { runCatching { opener.openUri(PAGES + page) } }.padding(10.dp), look.accent)
}

/** The first-time guide, one step at a time. */
@Composable fun GuideScreen(page: JSONObject, scroll: ScrollState, act: Act, go: (Int) -> Unit, close: () -> Unit) {
    val step = page.getInt("step"); val last = page.getInt("lastStep")
    LaunchedEffect(step) { scroll.scrollTo(0) }
    Column(Modifier.fillMaxSize().background(look.page)) {
        Box(Modifier.weight(1f)) {
            Page("", { if (step > 0) TextPill("Back") { go(step - 1) } }, { if (step < last) TextPill("Skip", onClick = close) }, scroll) { Sections(page, act) }
        }
        Column(Modifier.fillMaxWidth().background(look.card).navigationBarsPadding().padding(16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
            Row(Modifier.semantics(true) {}, Arrangement.spacedBy(6.dp)) { repeat(last + 1) { Box(Modifier.size(7.dp).background(if (it == step) look.accent else look.faint.copy(alpha = 0.4f), CircleShape)) } }
            Prominent(page.getString("next")) { if (step < last) go(step + 1) else close() }
        }
    }
}
