package com.flehnerz.cotaxwidget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.*
import android.os.Bundle
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.StrikethroughSpan
import android.view.View
import android.widget.RemoteViews
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import org.json.JSONObject
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

/** The home screen widget. It only has the totals the app last saved: no stores, dates or items. */
class TotalsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = ids.forEach { draw(context, manager, it) }
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = draw(context, manager, id)
    override fun onDeleted(context: Context, ids: IntArray) { saved(context).edit().apply { ids.forEach { remove("period$it"); remove("use$it") } }.apply() }

    companion object {
        private fun saved(context: Context) = context.getSharedPreferences("widget", Context.MODE_PRIVATE)
        fun period(context: Context, id: Int) = saved(context).getString("period$id", "all")!!
        /** "all", "personal" or "business". */
        fun use(context: Context, id: Int) = saved(context).getString("use$id", "all")!!
        fun choose(context: Context, id: Int, period: String, use: String) { saved(context).edit().putString("period$id", period).putString("use$id", use).apply(); draw(context, AppWidgetManager.getInstance(context), id) }

        /** Called whenever a receipt changes. */
        fun save(context: Context, totals: JSONObject) { saved(context).edit().putString("totals", totals.toString()).apply(); refresh(context) }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            manager.getAppWidgetIds(ComponentName(context, TotalsWidget::class.java)).forEach { draw(context, manager, it) }
        }

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val today = LocalDate.now(); val period = period(context, id)
            val use = use(context, id)
            val totals = saved(context).getString("totals", null)?.let(::JSONObject).let { if (use == "all") it else it?.optJSONObject("byUse")?.optJSONObject(use) }
            val kind = when (use) { "personal" -> "personal "; "business" -> "small business "; else -> "" }
            val title = when (period) { "month" -> today.month.getDisplayName(TextStyle.FULL, Locale.US); "year" -> today.year.toString(); else -> null }
            val one = when (period) { "month" -> totals?.optJSONObject("periods")?.optJSONObject(today.toString().take(7)); "year" -> totals?.optJSONObject("periods")?.optJSONObject(today.year.toString()); else -> totals?.optJSONObject("all") }
            val views = RemoteViews(context.packageName, R.layout.widget)
            views.setOnClickPendingIntent(R.id.widget, PendingIntent.getActivity(context, 1, Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), PendingIntent.FLAG_IMMUTABLE))
            views.show(R.id.empty, one == null); views.show(R.id.summary, one != null)
            val isWide = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= 230
            views.show(R.id.rows, one != null && isWide)
            if (one == null) {
                views.setTextViewText(R.id.empty_text, if (totals == null) "Open TaxWidget to load your total." else title?.let { "No ${kind}receipts from $it yet." } ?: if (kind.isEmpty()) "Add a receipt to see your running total." else "No ${kind}receipts yet.")
            } else {
                views.show(R.id.title, title != null); views.setTextViewText(R.id.title, title)
                views.setTextViewText(R.id.label, struck(one)); views.setTextViewText(R.id.total, one.getString("total")); views.setTextViewText(R.id.receipts, one.getString("receipts"))
                val shares = one.getJSONArray("shares").objects().filter { it.getInt("cents") > 0 }
                views.show(R.id.bar, shares.isNotEmpty())
                if (shares.isNotEmpty()) views.setImageViewBitmap(R.id.bar, bar(shares))
                views.removeAllViews(R.id.rows)
                if (isWide) for (s in one.getJSONArray("rows").objects()) views.addView(R.id.rows, RemoteViews(context.packageName, R.layout.widget_row).apply {
                    setInt(R.id.dot, "setColorFilter", colors.getValue(s.getString("color")))
                    setTextViewText(R.id.name, struck(s, "name")); setTextViewText(R.id.amount, s.getString("amount"))
                })
            }
            manager.updateAppWidget(id, views)
        }

        private fun RemoteViews.show(id: Int, isShown: Boolean) = setViewVisibility(id, if (isShown) View.VISIBLE else View.GONE)

        private fun struck(o: JSONObject, key: String = "label"): CharSequence = SpannableStringBuilder().apply {
            for (p in o.getJSONArray(key).objects()) { val start = length; append(p.getString("text")); if (p.getBoolean("struck")) setSpan(StrikethroughSpan(), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
        }

        // The app's colors, which read on both the light and the dark widget.
        private val colors = mapOf("indigo" to 0xFF6155F5, "teal" to 0xFF00C3D0, "pink" to 0xFFFF2D55, "purple" to 0xFFCB30E0, "orange" to 0xFFFF8D28, "yellow" to 0xFFFFCC00, "green" to 0xFF34C759,
            "brown" to 0xFFAC7F5E, "red" to 0xFFFF383C, "gray" to 0xFF8E8E93, "blue" to 0xFF0088FF).mapValues { it.value.toInt() }

        /** A widget can't size its own parts, so the bar is a small picture. */
        private fun bar(shares: List<JSONObject>): Bitmap {
            val wide = 480f; val high = 40f; val gap = 5f; val total = shares.sumOf { it.getInt("cents") }.toFloat()
            val image = Bitmap.createBitmap(wide.toInt(), high.toInt(), Bitmap.Config.ARGB_8888); val c = Canvas(image); val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            c.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, wide, high), high / 2, high / 2, Path.Direction.CW) })
            var x = 0f; val room = wide - gap * (shares.size - 1)
            for (s in shares) { val w = room * s.getInt("cents") / total; paint.color = colors.getValue(s.getString("color")); c.drawRect(x, 0f, x + w.coerceAtLeast(2f), high, paint); x += w + gap }
            return image
        }
    }
}

/** Asks which receipts the total covers, when the widget is added or edited. */
class WidgetSetup : ComponentActivity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        enableEdgeToEdge()
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        setResult(RESULT_CANCELED)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) { finish(); return }
        val period = mutableStateOf(TotalsWidget.period(this, id)); val use = mutableStateOf(TotalsWidget.use(this, id))
        fun save() { TotalsWidget.choose(this, id, period.value, use.value); setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)); finish() }
        setContent { AppLook { Page("Tax total", { TextPill("Cancel") { finish() } }, { TextPill("Done", true, true) { save() } }) {
            Choices("Show", null, listOf("all" to "All time", "month" to "This month", "year" to "This year"), period)
            Choices("Receipts", "The tax on your receipts, and who got it. To change this later, touch and hold the widget.", listOf("all" to "Both", "personal" to "Personal", "business" to "Small business"), use)
        } } }
    }
}

@Composable private fun Choices(title: String, footer: String?, choices: List<Pair<String, String>>, chosen: MutableState<String>) =
    Card(AnnotatedString(title), footer?.let(::AnnotatedString), rows = choices.map { (id, name) ->
        { Row(Modifier.fillMaxWidth().clickable { chosen.value = id }.semantics { selected = id == chosen.value }.padding(horizontal = 16.dp, vertical = 14.dp)) {
            Text(name, Modifier.weight(1f)); if (id == chosen.value) Glyph(R.drawable.ic_check_mark, look.accent, size = 22)
        } }
    })
