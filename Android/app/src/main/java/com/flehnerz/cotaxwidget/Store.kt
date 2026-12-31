package com.flehnerz.cotaxwidget

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Saved receipts, newest first, in one private file. Photos are never kept. */
class Store(context: Context) {
    private val file = AtomicFile(File(context.filesDir, "receipts.json"))

    fun load(): List<JSONObject> = if (!file.baseFile.exists()) emptyList() else JSONArray(String(file.readFully())).objects()

    fun save(receipts: List<JSONObject>) {
        val stream = file.startWrite()
        try {
            stream.write(JSONArray(receipts).toString().toByteArray())
            file.finishWrite(stream)
        } catch (e: Exception) { file.failWrite(stream); throw e }
    }
}
