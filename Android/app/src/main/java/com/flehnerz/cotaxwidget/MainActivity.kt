package com.flehnerz.cotaxwidget

import android.app.Application
import android.net.Uri
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.activity.viewModels
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

class Pending(val form: JSONObject, val doubts: JSONArray, /** The saved receipt being edited. */ val index: Int?)

class Model(app: Application) : AndroidViewModel(app) {
    private val store = Store(app)
    private var receipts = listOf<JSONObject>()
    var choices by mutableStateOf<JSONObject?>(null)
    var home by mutableStateOf<JSONObject?>(null)
    var open by mutableStateOf<Int?>(null)
    var result by mutableStateOf<JSONObject?>(null)
    var pending by mutableStateOf<Pending?>(null)
    var isReading by mutableStateOf(false)
    var problem by mutableStateOf<String?>(null)

    init {
        run("The app couldn't start") {
            check(Engine.start { getApplication<Application>().assets.open("colorado.json").use { it.readBytes() } }) { "The tax rules could not be loaded." }
            receipts = withContext(Dispatchers.IO) { photos().listFiles()?.forEach(File::delete); store.load() }
            choices = Engine.ask("choices")
            refresh()
        }
    }

    private fun run(title: String, work: suspend () -> Unit) = viewModelScope.launch {
        try { work() } catch (e: CancellationException) { throw e } catch (e: Exception) { Log.w("TaxWidget", title, e); problem = "$title. ${(e as? ScanError ?: e).message ?: ""}".trim() }
    }

    private suspend fun refresh() {
        home = Engine.ask("home", "forms" to JSONArray(receipts))
        result = open?.let { receipts.getOrNull(it) }?.let { Engine.ask("result", "form" to it) }
    }

    fun show(index: Int?) = run("That receipt couldn't be opened") { open = index; refresh() }

    fun photos() = File(getApplication<Application>().cacheDir, "scans").apply { mkdirs() }

    fun read(uri: Uri, photo: File? = null) = run("Couldn't read the receipt") {
        isReading = true
        try {
            val start = System.nanoTime()
            val scan = Scanner.read(getApplication(), uri)
            Log.i("TaxWidget", "Read in ${(System.nanoTime() - start) / 1_000_000} ms")
            pending = Pending(scan.getJSONObject("form"), scan.getJSONArray("doubts"), null)
        } finally { isReading = false; photo?.delete() }
    }

    fun editOpen() { open?.let { pending = Pending(receipts[it], JSONArray(), it) } }

    fun save(form: JSONObject) {
        val index = pending?.index
        change(if (index == null) listOf(form) + receipts else receipts.mapIndexed { i, r -> if (i == index) form else r }, index ?: 0) { pending = null }
    }

    fun deleteOpen() { open?.let { gone -> change(receipts.filterIndexed { i, _ -> i != gone }, null) } }

    private fun change(new: List<JSONObject>, show: Int?, done: () -> Unit = {}) = run("Your changes couldn't be saved") {
        withContext(Dispatchers.IO) { store.save(new) }
        receipts = new; open = show
        refresh()
        done()
    }
}

class MainActivity : ComponentActivity() {
    private val model by viewModels<Model>()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        fitBars()
        // For tests, and only in a debug build: reads a sample already copied into the app's own cache.
        if (state == null && applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            intent.getStringExtra("sample")?.let { model.read(Uri.fromFile(File(cacheDir, File(it).name))) }
        }
        setContent { AppLook { Box(Modifier.fillMaxSize().background(look.page)) { App(model) } } }
    }

    /** Switches the phone's own buttons and clock between light and dark. */
    override fun onConfigurationChanged(new: android.content.res.Configuration) { super.onConfigurationChanged(new); fitBars() }

    private fun fitBars() {
        enableEdgeToEdge()
        if (android.os.Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        val isDark = resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK == android.content.res.Configuration.UI_MODE_NIGHT_YES
        androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = !isDark
    }
}

@Composable private fun App(model: Model) {
    val context = androidx.compose.ui.platform.LocalContext.current
    // Outlives this screen, which Android may close while the camera is open.
    var photoPath by rememberSaveable { mutableStateOf<String?>(null) }
    val camera = rememberLauncherForActivityResult(TakePicture()) { taken ->
        val file = photoPath?.let(::File)
        photoPath = null
        if (file != null) { if (taken) model.read(Uri.fromFile(file), file) else file.delete() }
    }
    val photos = rememberLauncherForActivityResult(PickVisualMedia()) { it?.let(model::read) }
    val files = rememberLauncherForActivityResult(OpenDocument()) { it?.let(model::read) }
    val choices = listOf(
        AddChoice("Scan receipt", R.drawable.ic_camera) {
            val file = File(model.photos(), "${System.currentTimeMillis()}.jpg")
            photoPath = file.path
            try { camera.launch(FileProvider.getUriForFile(context, "${context.packageName}.scans", file)) }
            catch (e: android.content.ActivityNotFoundException) { photoPath = null; model.problem = "No camera app was found." }
        },
        AddChoice("Choose photo", R.drawable.ic_photo) { photos.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) },
        AddChoice("Import file", R.drawable.ic_file) { files.launch(arrayOf("application/pdf", "image/*")) },
        AddChoice("Enter by hand", R.drawable.ic_edit) { model.pending = Pending(newForm(), JSONArray(), null) })

    val pending = model.pending; val names = model.choices; val result = model.result; val home = model.home
    when {
        pending != null && names != null -> { BackHandler { model.pending = null }; key(pending) { ReviewScreen(pending.form, pending.doubts, names, { model.pending = null }, model::save) } }
        result != null -> { BackHandler { model.show(null) }; ResultScreen(result, { model.show(null) }, model::editOpen, model::deleteOpen) }
        home != null -> HomeScreen(home, choices) { model.show(it) }
    }
    if (model.isReading) Box(Modifier.fillMaxSize(), Alignment.Center) {
        Surface(shape = RoundedCornerShape(16.dp), color = look.card, contentColor = look.text, shadowElevation = 8.dp) {
            Column(Modifier.padding(24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) { CircularProgressIndicator(color = look.accent); Text("Reading receipt…") }
        }
    }
    model.problem?.let { AlertDialog({ model.problem = null }, { TextButton({ model.problem = null }) { Text("OK") } }, text = { Text(it) }) }
}
