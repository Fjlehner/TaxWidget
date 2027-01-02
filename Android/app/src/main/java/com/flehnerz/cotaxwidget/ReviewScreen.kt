package com.flehnerz.cotaxwidget

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import kotlinx.coroutines.delay
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

/** Fixes what the scan got wrong. The engine checks the receipt again after every edit. */
@Composable fun ReviewScreen(start: JSONObject, doubts: JSONArray, choices: JSONObject, cancel: () -> Unit, save: (JSONObject) -> Unit) {
    val isTaxMissing = remember { start.isNull("taxCents") || start.optBoolean("taxIsEstimated") }
    var form by remember { mutableStateOf(start.copy()) }
    var review by remember { mutableStateOf<JSONObject?>(null) }
    var isTaxFromTotal by remember { mutableStateOf(false) }
    var isTaxTyped by remember { mutableStateOf(false) }
    var areTypesChanged by remember { mutableStateOf(false) }
    /** Goes up when the app fills in amounts, so the fields show them. */
    var fills by remember { mutableIntStateOf(0) }
    var picking by remember { mutableStateOf<Picking?>(null) }

    fun edit(change: JSONObject.() -> Unit) { form = form.copy().apply(change) }
    fun setTax(cents: Int?, isEstimated: Boolean = false, isTyped: Boolean = false) {
        isTaxFromTotal = false; isTaxTyped = isTyped
        edit { put("taxCents", cents ?: JSONObject.NULL); if (isEstimated) put("taxIsEstimated", true) else remove("taxIsEstimated") }
        if (!isTyped) fills++
    }
    LaunchedEffect(form) {
        val sent = form
        val r = Engine.ask("review", "form" to sent, "doubts" to doubts, "isTaxMissing" to isTaxMissing, "isTaxFromTotal" to isTaxFromTotal, "isTaxTyped" to isTaxTyped, "areTypesChanged" to areTypesChanged)
        val answer = r.getJSONObject("form")
        areTypesChanged = false
        isTaxFromTotal = r.getBoolean("isTaxFromTotal")
        if (answer.cents("taxCents") != sent.cents("taxCents") || answer.getJSONObject("feeCents").toString() != sent.optJSONObject("feeCents")?.toString()) { form = answer; fills++ }
        review = r
    }

    val r = review
    Page("Check the receipt", { TextPill("Cancel", onClick = cancel) }, { TextPill("Done", r?.getBoolean("canSave") == true, true) {
        // A charge whose amount was cleared was not paid.
        save(form.copy().apply { getJSONObject("feeCents").let { fees -> fees.keys().asSequence().toList().filter { fees.optInt(it) == 0 }.forEach(fees::remove) } })
    } }) {
        if (r == null) return@Page
        val problems = r.getJSONArray("problems")
        Card(AnnotatedString("Please check"), rows = (0 until problems.length()).map { i ->
            { Row(rowPadding, Arrangement.spacedBy(12.dp)) { Glyph(R.drawable.ic_check, warning, size = 22); Text(marked(problems.getJSONArray(i)), color = warning) } }
        })
        Card(footer = r.marked("areaNote"), rows = listOf(
            { Box(rowPadding) { Words("Store name", form.optString("merchant")) { edit { put("merchant", it) } } } },
            { Choose("City", r.marked("placeName").ifEmpty { AnnotatedString("Choose") } as AnnotatedString) { picking = Picking.City } },
            { Choose("Date", AnnotatedString(r.text("dateText") ?: "Choose")) { picking = Picking.Day } }))
        r.text("areaSource")?.let { Box(Modifier.padding(horizontal = 16.dp)) { Links(listOf(JSONObject().put("title", "Source").put("url", it))) } }

        Card(footer = AnnotatedString("Reports and thank-you images can show either kind, or both."), rows = listOf({
            Row(Modifier.fillMaxWidth().padding(4.dp).selectableGroup(), Arrangement.spacedBy(4.dp)) {
                for ((name, isBusiness) in listOf("Personal" to false, "Small business" to true)) {
                    val isChosen = form.optBoolean("isBusiness") == isBusiness
                    Text(name, Modifier.weight(1f).clip(RoundedCornerShape(20.dp)).background(if (isChosen) look.accent else look.card)
                        .selectable(isChosen, role = Role.RadioButton) { edit { if (isBusiness) put("isBusiness", true) else remove("isBusiness") } }.padding(vertical = 12.dp),
                        if (isChosen) look.card else look.text, textAlign = TextAlign.Center)
                }
            }
        }))

        val taxRow: @Composable () -> Unit = { Amount(AnnotatedString("Sales tax"), form.cents("taxCents"), fills) { setTax(it, isTyped = true) } }
        val taxNote = r.marked("taxNote")
        if (isTaxMissing) Card(AnnotatedString("Sales tax"), taxNote, rows = listOfNotNull(taxRow,
            r.text("estimateLabel")?.let { { Action(it) { setTax(r.getInt("estimateCents"), isEstimated = true) } } },
            if (r.getBoolean("offersNoTax")) { { Action("No sales tax was charged") { setTax(0, isTyped = true); fills++ } } } else null))

        val items = form.optJSONArray("items").objects()
        val fuelItems = r.getJSONArray("fuelItems").let { list -> (0 until list.length()).map(list::getInt) }
        Card(AnnotatedString("Items, before tax"), r.marked("itemsNote"), if (r.getBoolean("needsGallons")) warning else look.faint, rows = items.mapIndexed { i, item ->
            @Composable {
                Column(rowPadding, Arrangement.spacedBy(6.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Box(Modifier.weight(1f)) { key(items.size) { Words("Item", item.optString("name")) { text -> edit { getJSONArray("items").getJSONObject(i).put("name", text) } } } }
                        key(items.size) { Dollars("Price", item.cents("cents")?.takeIf { it != 0 }, fills) { cents -> edit { getJSONArray("items").getJSONObject(i).put("cents", cents ?: 0) } } }
                    }
                    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                        Text(choices.name("categories", item.getString("category")), Modifier.clickable { picking = Picking.Type(i) }.padding(vertical = 4.dp), look.accent, style = small)
                        Text("Remove", Modifier.clickable { edit { getJSONArray("items").remove(i) } }.padding(vertical = 4.dp), look.faint, style = small)
                    }
                    if (i in fuelItems) Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                        Text("Gallons", color = look.faint, style = small)
                        key(items.size) { Gallons(item.cents("gallonThousandths")) { n -> edit { getJSONArray("items").getJSONObject(i).put("gallonThousandths", n ?: JSONObject.NULL) } } }
                    }
                }
            }
        } + { Action("Add item", R.drawable.ic_add) { edit { optJSONArray("items")?.put(newItem()) ?: put("items", JSONArray().put(newItem())) } } } + listOfNotNull(r.cents("subtotalCents")?.let { { Sum("Subtotal before tax", it) } }))

        // One that is on screen stays there at zero while its amount is being typed.
        val addable = r.getJSONArray("addableCharges").objects()
        val stateCharges = choices.getJSONArray("stateCharges").let { list -> (0 until list.length()).map(list::getString) }
        val fees = r.getJSONArray("fees").objects().map { fee ->
            @Composable {
                val id = fee.getString("id")
                Amount(fee.marked("name"), form.optJSONObject("feeCents")?.cents(id), fills) { cents ->
                    edit { getJSONObject("feeCents").let { if (cents != null && cents != 0) it.put(id, cents) else if (id in stateCharges) it.put(id, 0) else it.remove(id) } }
                }
            }
        }
        val needsTax = !isTaxMissing && taxNote.isNotEmpty()
        val totalNote = r.marked("totalNote")
        Card(r.marked("chargesTitle"), if (needsTax) taxNote else totalNote.ifEmpty { r.marked("chargesNote") } as AnnotatedString, if (needsTax || totalNote.isNotEmpty()) warning else look.faint,
            (if (isTaxMissing) emptyList() else listOf(taxRow)) + r.optJSONArray("printedTaxes").objects().map { tax -> { Printed(tax.getString("name"), tax.getInt("cents")) } } + fees + listOfNotNull<@Composable () -> Unit>(if (addable.isEmpty()) null else { { Action("Add another tax or charge", R.drawable.ic_add) { picking = Picking.Charge } } },
                r.cents("addedCents")?.let { { Sum("Total with taxes", it) } }) + { Amount(AnnotatedString("Total on the receipt"), form.cents("totalCents"), fills) { edit { put("totalCents", it ?: JSONObject.NULL) } } })
        if (r.has("deliveryNote")) Card(footer = r.marked("deliveryNote"), rows = listOf({
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                Text("This was delivered")
                Switch(form.optBoolean("isDelivery"), { on -> edit { put("isDelivery", on); if (!on) getJSONObject("feeCents").remove("co-retail-delivery") } },
                    colors = SwitchDefaults.colors(checkedTrackColor = look.shares.getValue("green"), checkedThumbColor = androidx.compose.ui.graphics.Color.White))
            }
        }))
    }

    when (val p = picking) {
        Picking.City -> Options(choices.getJSONArray("places").objects(), form.text("placeID"), { picking = null }) { edit { put("placeID", it) }; picking = null }
        is Picking.Type -> Options(choices.getJSONArray("categories").objects(), form.getJSONArray("items").getJSONObject(p.item).getString("category"), { picking = null }) { areTypesChanged = true; edit { getJSONArray("items").getJSONObject(p.item).put("category", it) }; picking = null }
        Picking.Charge -> Options(review?.getJSONArray("addableCharges")?.objects().orEmpty(), null, { picking = null }) { id ->
            val cents = review?.getJSONArray("addableCharges")?.objects()?.first { it.getString("id") == id }?.getInt("cents") ?: 0
            edit { getJSONObject("feeCents").put(id, cents) }; picking = null
        }
        Picking.Day -> Day(form.text("date"), { picking = null }) { edit { put("date", it) }; picking = null }
        null -> {}
    }
}

private sealed interface Picking { data object City : Picking; data object Day : Picking; data object Charge : Picking; data class Type(val item: Int) : Picking }

fun newForm(): JSONObject = JSONObject().put("merchant", "").put("items", JSONArray().put(newItem())).put("feeCents", JSONObject()).put("isDelivery", false)
private fun newItem() = JSONObject().put("name", "").put("cents", 0).put("category", "general")
private fun JSONObject.name(list: String, id: String) = getJSONArray(list).objects().first { it.getString("id") == id }.marked("name")

@Composable private fun Choose(title: String, value: AnnotatedString, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(title)
        Text(value, Modifier.weight(1f), look.accent, textAlign = TextAlign.End)
    }

@Composable private fun Amount(name: AnnotatedString, cents: Int?, fills: Int, change: (Int?) -> Unit) = Row(rowPadding, Arrangement.spacedBy(12.dp)) {
    Text(name, Modifier.weight(1f))
    Dollars(name.text, cents, fills, change)
}

/** Worked out from the fields above it, so it can't be edited. */
@Composable private fun Printed(name: String, cents: Int) = Row(rowPadding.padding(start = 16.dp), Arrangement.spacedBy(12.dp)) {
    Text(name, Modifier.weight(1f), look.faint)
    Text(plain(cents), style = money, color = look.faint)
}

@Composable private fun Sum(name: String, cents: Int) = Row(rowPadding, Arrangement.spacedBy(12.dp)) {
    Text(name, Modifier.weight(1f), fontWeight = FontWeight.SemiBold)
    Text(plain(cents), style = money, fontWeight = FontWeight.SemiBold)
}

@Composable private fun Words(hint: String, start: String, change: (String) -> Unit) {
    var text by remember { mutableStateOf(start) }
    BasicTextField(text, { text = it; change(it) }, Modifier.fillMaxWidth().semantics { contentDescription = hint }, textStyle = body.copy(color = look.text), singleLine = true, cursorBrush = SolidColor(look.accent),
        decorationBox = { field -> if (text.isEmpty()) Text(hint, color = look.faint); field() })
}

/** Typing replaces the old amount instead of landing in the middle of it. Waits for the tap to place its cursor, which would undo the selection. */
@Composable private fun SelectAll(isFocused: Boolean, select: () -> Unit) = LaunchedEffect(isFocused) { if (isFocused) { delay(80); select() } }

/** Edits an amount in dollars and passes on whole cents with every keystroke. */
@Composable private fun Dollars(label: String, cents: Int?, fills: Int, change: (Int?) -> Unit) {
    var text by remember(fills) { mutableStateOf(TextFieldValue(cents?.let(::plain) ?: "")) }
    var isFocused by remember { mutableStateOf(false) }
    SelectAll(isFocused) { text = text.copy(selection = TextRange(0, text.text.length)) }
    BasicTextField(text, { new ->
        val isEdit = new.text != text.text
        text = new
        if (isEdit) change(parse(new.text))
    }, Modifier.width(110.dp).semantics { contentDescription = label }.onFocusChanged {
        if (!it.isFocused && isFocused) text = TextFieldValue(cents?.let(::plain) ?: "")
        isFocused = it.isFocused
    }, textStyle = money.copy(color = look.text), singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), cursorBrush = SolidColor(look.accent),
        decorationBox = { field -> Box(Modifier.fillMaxWidth(), Alignment.CenterEnd) { if (text.text.isEmpty()) Text("$0.00", color = look.faint, style = money); field() } })
}

/** Edits gallons, to a thousandth as pumps print them. */
@Composable private fun Gallons(thousandths: Int?, change: (Int?) -> Unit) {
    fun plain(n: Int?) = n?.let { "${it / 1000}.${(it % 1000).toString().padStart(3, '0')}" } ?: ""
    var text by remember { mutableStateOf(TextFieldValue(plain(thousandths))) }
    var isFocused by remember { mutableStateOf(false) }
    SelectAll(isFocused) { text = text.copy(selection = TextRange(0, text.text.length)) }
    BasicTextField(text, { new ->
        val isEdit = new.text != text.text
        text = new
        if (isEdit) change(new.text.replace(',', '.').toBigDecimalOrNull()?.takeIf { it.signum() > 0 && it < 1000.toBigDecimal() }?.movePointRight(3)?.setScale(0, java.math.RoundingMode.HALF_UP)?.toInt())
    }, Modifier.width(110.dp).semantics { contentDescription = "Gallons" }.onFocusChanged {
        if (!it.isFocused && isFocused) text = TextFieldValue(plain(thousandths))
        isFocused = it.isFocused
    }, textStyle = money.copy(color = look.text), singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), cursorBrush = SolidColor(look.accent),
        decorationBox = { field -> Box(Modifier.fillMaxWidth(), Alignment.CenterEnd) { if (text.text.isEmpty()) Text("0.000", color = look.faint, style = money); field() } })
}

private fun plain(cents: Int) = (if (cents < 0) "-" else "") + "$" + Math.abs(cents) / 100 + "." + (Math.abs(cents) % 100).toString().padStart(2, '0')

private fun parse(typed: String): Int? {
    // Some keyboards type a comma as the decimal point.
    val text = if ('.' !in typed && Regex(",\\d{1,2}$").containsMatchIn(typed)) typed.replace(',', '.') else typed
    val value = text.filter { it in '0'..'9' || it == '.' || it == '-' }.toBigDecimalOrNull() ?: return null
    return if (value.abs() < 1_000_000.toBigDecimal()) value.movePointRight(2).setScale(0, java.math.RoundingMode.HALF_UP).toInt() else null
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun Day(start: String?, close: () -> Unit, pick: (String) -> Unit) {
    val today = LocalDate.now()
    val state = rememberDatePickerState((start?.let(LocalDate::parse) ?: today).atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli(), selectableDates = object : SelectableDates {
        override fun isSelectableDate(utcTimeMillis: Long) = !Instant.ofEpochMilli(utcTimeMillis).atZone(ZoneOffset.UTC).toLocalDate().isAfter(today)
        override fun isSelectableYear(year: Int) = year in 2008..today.year
    })
    DatePickerDialog(close, { TextButton({ state.selectedDateMillis?.let { pick(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString()) } }) { Text("Done") } },
        dismissButton = { TextButton(close) { Text("Cancel") } }) { DatePicker(state) }
}
