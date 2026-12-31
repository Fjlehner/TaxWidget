package com.flehnerz.cotaxwidget

import android.app.Application
import android.content.Intent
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
import androidx.compose.foundation.ScrollState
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
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.LocalDate

class Pending(val form: JSONObject, val doubts: JSONArray, /** The saved receipt being edited. */ val index: Int?)

/** A message on top of the screen, with one more button if there's something to do about it. */
class Notice(val title: String?, val text: String, val button: String? = null, val action: () -> Unit = {})

/** One open page. It keeps its choices and its place while others are on top. */
class Shown(val route: String, params: Map<String, String>) {
    var params by mutableStateOf(params)
    var page by mutableStateOf<JSONObject?>(null)
    val scroll = ScrollState(0)
    var loading: Job? = null
}

class Model(app: Application) : AndroidViewModel(app) {
    private val store = Store(app)
    val settings = Settings(app)
    var receipts by mutableStateOf(listOf<Receipt>())
        private set
    var choices by mutableStateOf<JSONObject?>(null)
    /** The home page, then every page opened from it. */
    val pages = mutableStateListOf<Shown>()
    var pending by mutableStateOf<Pending?>(null)
    var isReading by mutableStateOf(false)
    var notice by mutableStateOf<Notice?>(null)
    private var day = LocalDate.now()
    private var showsChanges = false

    init {
        run("The app couldn't start") {
            check(Engine.start { listOf("colorado.json", "statewide.json").map { name -> getApplication<Application>().assets.open(name).use { it.readBytes() } }.reduce { a, b -> a + byteArrayOf(0) + b } }) { "The tax rules could not be loaded." }
            receipts = withContext(Dispatchers.IO) {
                // A photo still being taken or shared is minutes old at most.
                photos().listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 3_600_000 }?.forEach(File::delete)
                store.load()
            }
            choices = Engine.ask("choices")
            add("home", emptyMap())
            if (receipts.isEmpty() && settings["guideSeen"] == null && pending == null && !isReading) add("guide", emptyMap())
            if (showsChanges) { showsChanges = false; showChanges() }
            refreshOutside()
        }
    }

    fun run(title: String, work: suspend () -> Unit) = viewModelScope.launch {
        try { work() } catch (e: CancellationException) { throw e } catch (e: Exception) { Log.w("TaxWidget", title, e); notice = Notice(title, (e as? ScanError)?.message ?: "Something went wrong. Please try again.") }
    }

    private fun forms() = JSONArray(receipts.map { it.form })
    private suspend fun load(shown: Shown) { shown.page = Engine.ask("page", "route" to shown.route, "params" to JSONObject(shown.params), "settings" to settings.json(), "forms" to forms()) }

    private suspend fun add(route: String, params: Map<String, String>) { val shown = Shown(route, params); load(shown); pages.add(shown) }

    fun open(route: String, params: Map<String, String>) {
        // A second tap while the page is still loading doesn't open it twice.
        if (opening?.isActive == true) return
        opening = run("That page couldn't be opened") { add(route, params) }
    }
    private var opening: Job? = null

    fun back() { if (pages.size > 1) pages.removeAt(pages.lastIndex) }
    fun showChanges() { if (pages.isEmpty()) showsChanges = true else if (pages.last().route != "changes") open("changes", emptyMap()) }

    /** Keeps the newest choice when several are made quickly. */
    fun set(shown: Shown, key: String, value: String) {
        shown.params += key to value
        shown.loading?.cancel()
        shown.loading = run("That choice couldn't be used") { load(shown) }
    }

    fun save(values: Map<String, String>) { settings.put(values); run("That choice couldn't be used") { refresh() } }

    private suspend fun refresh() { pages.toList().forEach { load(it) }; refreshOutside() }

    /** The widget and the reminders. */
    private suspend fun refreshOutside() {
        val app = getApplication<Application>()
        TotalsWidget.save(app, Engine.ask("widget", "forms" to forms()))
        Reminders.replace(app, Engine.ask("reminders", "settings" to settings.json(), "forms" to forms()).getJSONArray("list").objects())
    }

    /** Dates move on while the app is in the background. */
    fun resume() {
        if (pages.isEmpty() || day == LocalDate.now()) return
        day = LocalDate.now()
        run("The page couldn't be updated") { refresh() }
    }

    fun photos() = File(getApplication<Application>().cacheDir, "scans").apply { mkdirs() }

    fun takeShared() {
        val file = Shared.waiting.getAndSet(null) ?: return
        if (pending != null || isReading) { file.delete(); notice = Notice("Finish this receipt first", "Then share the other one again.") } else read(Uri.fromFile(file), file)
    }

    fun read(uri: Uri, photo: File? = null) = run("Couldn't read the receipt") {
        isReading = true
        try {
            val start = System.nanoTime()
            val scan = Scanner.read(getApplication(), uri)
            Log.i("TaxWidget", "Read in ${(System.nanoTime() - start) / 1_000_000} ms")
            pending = Pending(scan.getJSONObject("form"), scan.getJSONArray("doubts"), null)
        } finally { isReading = false; photo?.delete() }
    }

    private val openReceipt get() = pages.lastOrNull()?.takeIf { it.route == "receipt" }?.params?.get("index")?.toInt()
    fun editOpen() { openReceipt?.let { pending = Pending(receipts[it].form, JSONArray(), it) } }

    fun save(form: JSONObject) {
        val index = pending?.index
        if (index != null) return change(receipts.mapIndexed { i, r -> if (i == index) Receipt(r.addedAt, form) else r }) { refresh(); pending = null }
        change(listOf(Receipt(Receipt.now(), form)) + receipts) {
            // Opens the new receipt over a home page that shows all of them.
            while (pages.size > 1) pages.removeAt(pages.lastIndex)
            pages[0].params = emptyMap()
            refresh()
            add("receipt", mapOf("index" to "0"))
            pending = null
        }
    }

    fun deleteOpen() { openReceipt?.let { gone -> change(receipts.filterIndexed { i, _ -> i != gone }) { while (pages.size > 1) pages.removeAt(pages.lastIndex); refresh() } } }

    private fun change(new: List<Receipt>, done: suspend () -> Unit) {
        run("Your changes couldn't be saved") {
            withContext(Dispatchers.IO) { store.save(new) }
            receipts = new
            done()
        }
    }

    private fun saved() = JSONArray(receipts.map { JSONObject().put("addedAt", it.addedAt).put("form", it.form) })

    fun saveBackup(to: Uri) = run("The backup wasn't saved") {
        val text = Engine.ask("backup", "saved" to saved(), "settings" to settings.json()).getString("text")
        withContext(Dispatchers.IO) { (getApplication<Application>().contentResolver.openOutputStream(to, "wt") ?: throw ScanError("That file couldn't be opened.")).use { it.write(text.toByteArray()) } }
        notice = Notice("Backup saved", "It has ${receipts.size} ${if (receipts.size == 1) "receipt" else "receipts"}.")
    }

    fun restoreBackup(from: Uri) = run("The backup wasn't restored") {
        val text = withContext(Dispatchers.IO) {
            (getApplication<Application>().contentResolver.openInputStream(from) ?: throw ScanError("That file couldn't be opened.")).use { stream ->
                val most = 30_000_000; val bytes = java.io.ByteArrayOutputStream(); val part = ByteArray(65_536)
                while (true) { val n = stream.read(part); if (n < 0) break; bytes.write(part, 0, n); if (bytes.size() > most) throw ScanError("That file is too large to be a TaxWidget backup. Nothing was changed.") }
                bytes.toString("UTF-8")
            }
        }
        val r = Engine.ask("restore", "text" to text, "times" to JSONArray(receipts.map { it.addedAt }))
        val added = r.getJSONArray("added").objects().map { Receipt(it.getDouble("addedAt"), it.getJSONObject("form")) }
        val new = (receipts + added).sortedByDescending { it.addedAt }
        if (added.isNotEmpty()) withContext(Dispatchers.IO) { store.save(new) }
        receipts = new
        val chosen = r.getJSONObject("choices")
        settings.put(chosen.keys().asSequence().associateWith(chosen::getString))
        refresh()
        notice = Notice(r.getString("title"), r.getString("message"))
    }
}

class MainActivity : ComponentActivity() {
    companion object { const val SHOW_CHANGES = "com.flehnerz.cotaxwidget.SHOW_CHANGES" }
    private val model by viewModels<Model>()

    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); if (intent.action == SHOW_CHANGES) model.showChanges() }
    override fun onResume() { super.onResume(); model.resume(); model.takeShared() }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        fitBars()
        if (state == null && intent.action == SHOW_CHANGES) model.showChanges()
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
            catch (e: android.content.ActivityNotFoundException) { photoPath = null; model.notice = Notice(null, "No camera app was found.") }
        },
        AddChoice("Choose photo", R.drawable.ic_photo) { photos.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) },
        AddChoice("Import file", R.drawable.ic_file) { files.launch(arrayOf("application/pdf", "image/*")) },
        AddChoice("Enter by hand", R.drawable.ic_edit) { model.pending = Pending(newForm(), JSONArray(), null) })

    val saveFile = rememberLauncherForActivityResult(CreateDocument("application/json")) { it?.let(model::saveBackup) }
    val openFile = rememberLauncherForActivityResult(OpenDocument()) { it?.let(model::restoreBackup) }
    fun remind(isAllowed: Boolean) {
        if (isAllowed) model.save(mapOf("alerts" to "yes")) else model.notice = Notice("Notifications are off for TaxWidget", "Turn them on in the phone's settings, then try again.", "Open settings") {
            runCatching { context.startActivity(Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, context.packageName)) }
        }
    }
    val permission = rememberLauncherForActivityResult(RequestPermission()) { remind(it) }

    fun act(shown: Shown) = Act({ route, params ->
        when (route) {
            "saveBackup" -> runCatching { saveFile.launch("TaxWidget backup ${LocalDate.now()}.json") }.onFailure { model.notice = Notice(null, "No app for saving files was found.") }
            "openBackup" -> runCatching { openFile.launch(arrayOf("application/json", "application/octet-stream", "text/plain")) }.onFailure { model.notice = Notice(null, "No app for opening files was found.") }
            else -> model.open(route, params)
        }
    }, { e, value ->
        val key = e.getString("key")
        when {
            key == "alerts" && value == "yes" && !Reminders.areAllowed(context) && android.os.Build.VERSION.SDK_INT >= 33 -> permission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            key == "alerts" && value == "yes" -> remind(Reminders.areAllowed(context))
            e.optBoolean("saves") -> model.save(mapOf(key to value))
            // Steps count from the newest number, not the one drawn.
            e.getString("kind") == "stepper" -> model.set(shown, key, ((shown.params[key]?.toInt() ?: e.getInt("number")) + value.toInt()).coerceIn(0, 500).toString())
            // Lists of choices build on the page that's showing, so wait for it.
            e.getString("kind") == "toggle" && shown.loading?.isActive == true -> {}
            else -> model.set(shown, key, value)
        }
    })

    val pending = model.pending; val names = model.choices; val shown = model.pages.lastOrNull(); val page = shown?.page
    when {
        pending != null && names != null -> { BackHandler { model.pending = null }; key(pending) { ReviewScreen(pending.form, pending.doubts, names, { model.pending = null }, model::save) } }
        shown == null || page == null -> {}
        shown.route == "home" -> HomeScreen(page, model.receipts.isEmpty(), shown.scroll, choices, act(shown))
        shown.route == "guide" -> {
            fun close() { model.back(); model.save(mapOf("guideSeen" to "yes")) }
            BackHandler { page.getInt("step").let { if (it > 0) model.set(shown, "step", "${it - 1}") else close() } }
            GuideScreen(page, shown.scroll, act(shown), { model.set(shown, "step", "$it") }, ::close)
        }
        else -> {
            BackHandler { model.back() }
            var isDeleting by remember(shown) { mutableStateOf(false) }
            val isReceipt = shown.route == "receipt"; val red = look.shares.getValue("red")
            key(shown) {
                Page(page.getString("title"), { Pill(model::back) { Glyph(R.drawable.ic_back, look.text, "Back") } }, { if (isReceipt) TextPill("Edit", onClick = model::editOpen) }, shown.scroll) {
                    Sections(page, act(shown))
                    if (isReceipt) Card(rows = listOf({ Action("Delete receipt", color = red) { isDeleting = true } }))
                }
            }
            if (isDeleting) AlertDialog({ isDeleting = false }, { TextButton({ isDeleting = false; model.deleteOpen() }) { Text("Delete", color = red) } },
                dismissButton = { TextButton({ isDeleting = false }) { Text("Cancel") } }, title = { Text("Delete this receipt?") }, text = { Text("This can't be undone.") })
        }
    }
    if (model.isReading) Box(Modifier.fillMaxSize(), Alignment.Center) {
        Surface(shape = RoundedCornerShape(16.dp), color = look.card, contentColor = look.text, shadowElevation = 8.dp) {
            Column(Modifier.padding(24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) { CircularProgressIndicator(color = look.accent); Text("Reading receipt…") }
        }
    }
    model.notice?.let { n ->
        val close = { model.notice = null }
        AlertDialog(close, { TextButton({ close(); n.action() }) { Text(n.button ?: "OK") } }, dismissButton = if (n.button == null) null else ({ TextButton(close) { Text("Cancel") } }),
            title = n.title?.let { { Text(it) } }, text = { Text(n.text) })
    }
}
