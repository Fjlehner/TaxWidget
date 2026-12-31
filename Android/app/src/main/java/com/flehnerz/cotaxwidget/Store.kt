package com.flehnerz.cotaxwidget

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** A saved receipt. `addedAt` is in seconds since 2001, as on the iPhone, and tells receipts apart in backups. */
class Receipt(val addedAt: Double, val form: JSONObject) {
    companion object { fun now() = System.currentTimeMillis() / 1000.0 - 978_307_200 }
}

/** Saved receipts, newest first, in one private file. Photos are never kept. */
class Store(context: Context) {
    private val file = AtomicFile(File(context.filesDir, "receipts.json"))

    fun load(): List<Receipt> {
        if (!file.baseFile.exists()) return emptyList()
        val forms = JSONArray(String(file.readFully())).objects()
        val now = Receipt.now()
        // The first versions didn't keep the time, so older receipts get one each, in the same order.
        val receipts = forms.mapIndexed { i, form -> Receipt(form.optDouble("addedAt").takeIf { !it.isNaN() } ?: (now - i), form.copy().apply { remove("addedAt") }) }
        if (forms.any { !it.has("addedAt") }) save(receipts)
        return receipts
    }

    fun save(receipts: List<Receipt>) {
        val text = JSONArray(receipts.map { it.form.copy().put("addedAt", it.addedAt) }).toString().toByteArray()
        val stream = file.startWrite()
        try {
            stream.write(text)
            file.finishWrite(stream)
        } catch (e: Exception) { file.failWrite(stream); throw e }
    }
}

/** Small choices, such as the districts and the city for upcoming changes. */
class Settings(context: Context) {
    private val saved = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    operator fun get(key: String): String? = saved.getString(key, null)
    fun put(values: Map<String, String>) = saved.edit().apply { values.forEach { (k, v) -> if (v.isEmpty()) remove(k) else putString(k, v) } }.apply()
    fun json() = JSONObject(saved.all.filterValues { it is String })
}
