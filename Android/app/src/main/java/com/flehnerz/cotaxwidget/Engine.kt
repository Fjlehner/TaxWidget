package com.flehnerz.cotaxwidget

import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

/** The Swift tax engine. It takes one call at a time, so everything goes through one thread. */
object Engine {
    init { System.loadLibrary("TaxBridge") }
    private val thread = Executors.newSingleThreadExecutor().asCoroutineDispatcher()

    private external fun load(json: ByteArray): Boolean
    private external fun call(json: ByteArray): ByteArray

    suspend fun start(rules: () -> ByteArray): Boolean = withContext(thread) { load(rules()) }

    suspend fun ask(op: String, vararg parts: Pair<String, Any?>): JSONObject = withContext(thread) {
        val request = JSONObject().put("op", op)
        for ((key, value) in parts) request.put(key, value)
        val answer = JSONObject(String(call(request.toString().toByteArray())))
        check(!answer.has("error")) { answer.getString("error") }
        answer
    }
}

fun JSONArray?.objects(): List<JSONObject> = if (this == null) emptyList() else List(length()) { getJSONObject(it) }
fun JSONObject.copy() = JSONObject(toString())
fun JSONObject.text(key: String): String? = if (isNull(key)) null else getString(key)
fun JSONObject.cents(key: String): Int? = if (isNull(key)) null else getInt(key)
