package com.w3converter.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Collections
import java.util.concurrent.Executors

/**
 * The Flutter screen plus the phone-side half of lib/engine/native_engine.dart: picking and
 * saving files, the PDF tools (PdfOps), the document scanner, "open with" / "share to"
 * W3Converter, and Google Play's update prompt. One method channel, "w3c/engine".
 */
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    /** PDF jobs, two at a time. */
    private val jobs = Executors.newFixedThreadPool(2)

    /** Page pictures: PdfRenderer is used from this one thread only. */
    private val pictures = Executors.newSingleThreadExecutor()

    private val cancelled = Collections.synchronizedSet(HashSet<String>())

    private var pendingPick: MethodChannel.Result? = null
    private var pendingSave: Pair<MethodChannel.Result, String>? = null
    private var pendingScan: MethodChannel.Result? = null
    private var incoming: MutableList<Uri> = mutableListOf()

    private val pickFiles = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        val result = pendingPick ?: return@registerForActivityResult
        pendingPick = null
        jobs.execute {
            val files = uris.mapNotNull { copyIn(it) }
            main.post { result.success(files) }
        }
    }

    private val saveFile = registerForActivityResult(ActivityResultContracts.CreateDocument("application/pdf")) { uri ->
        val (result, path) = pendingSave ?: return@registerForActivityResult
        pendingSave = null
        if (uri == null) {
            result.success(false)
            return@registerForActivityResult
        }
        jobs.execute {
            val ok = try {
                contentResolver.openOutputStream(uri, "w")?.use { out -> File(path).inputStream().use { it.copyTo(out) } }
                true
            } catch (e: Exception) {
                false
            }
            main.post { result.success(ok) }
        }
    }

    private val scanLauncher = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { res ->
        val result = pendingScan ?: return@registerForActivityResult
        pendingScan = null
        val scan = if (res.resultCode == Activity.RESULT_OK) {
            GmsDocumentScanningResult.fromActivityResultIntent(res.data)
        } else {
            null
        }
        val pdf = scan?.pdf
        if (pdf == null) {
            result.success(null)
            return@registerForActivityResult
        }
        jobs.execute {
            val file = copyIn(pdf.uri, "Scan.pdf", fromScanner = true)
            main.post { result.success(file?.plus(mapOf("pages" to pdf.pageCount))) }
        }
    }

    private val updateLauncher = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { }

    private lateinit var updates: AppUpdateManager
    private val installListener = InstallStateUpdatedListener { state ->
        when (state.installStatus()) {
            InstallStatus.DOWNLOADED -> send("updateDownloaded", null)
            InstallStatus.DOWNLOADING -> send(
                "updateProgress",
                mapOf("done" to state.bytesDownloaded(), "total" to state.totalBytesToDownload())
            )
            InstallStatus.FAILED, InstallStatus.CANCELED -> send("updateFailed", null)
            else -> {}
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        PdfOps.init(this)
        PdfExtras.init(this)
        updates = AppUpdateManagerFactory.create(this)
        updates.registerListener(installListener)
        clearOldPicks()
        takeIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeIntent(intent)
        if (incoming.isNotEmpty()) send("incoming", null)
    }

    override fun onResume() {
        super.onResume()
        // An immediate update the user left half-way must be finished before they go on;
        // a flexible one that finished downloading in the background is offered again.
        if (!::updates.isInitialized) return
        updates.appUpdateInfo.addOnSuccessListener { info ->
            if (info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS &&
                info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)
            ) {
                updates.startUpdateFlowForResult(info, updateLauncher, AppUpdateOptions.newBuilder(AppUpdateType.IMMEDIATE).build())
            } else if (info.installStatus() == InstallStatus.DOWNLOADED) {
                send("updateDownloaded", null)
            }
        }
    }

    override fun onDestroy() {
        if (::updates.isInitialized) updates.unregisterListener(installListener)
        pictures.execute { PdfOps.closeRenderer() }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "w3c/engine").apply {
            setMethodCallHandler { call, result -> handle(call, result) }
        }
    }

    private fun send(method: String, args: Any?) {
        main.post { channel?.invokeMethod(method, args) }
    }

    // ---------------------------------------------------------------- calls from the app

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(call, result)
            "saveAs" -> {
                val path = call.argument<String>("path") ?: return result.error("args", "path", null)
                val name = call.argument<String>("name") ?: File(path).name
                pendingSave?.first?.success(false)
                pendingSave = result to path
                try {
                    saveFile.launch(name)
                } catch (e: ActivityNotFoundException) {
                    pendingSave = null
                    result.error("unavailable", "No app can save files here", null)
                }
            }
            "share" -> share(call.argument<List<String>>("paths") ?: emptyList(), result)
            "openWith" -> openWith(call.argument<String>("path") ?: "", result)
            "openUrl" -> {
                try {
                    val url = Uri.parse(call.argument<String>("url") ?: "")
                    // Only web pages: never intents, files or other apps' private links.
                    if (url.scheme != "https" || url.host.isNullOrEmpty()) {
                        result.success(false)
                        return
                    }
                    startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "scan" -> scan(result)
            "takeIncoming" -> {
                val uris = incoming.toList()
                incoming.clear()
                jobs.execute {
                    val files = uris.mapNotNull { copyIn(it) }
                    main.post { result.success(files) }
                }
            }
            "render" -> {
                val path = call.argument<String>("path") ?: return result.error("args", "path", null)
                val page = call.argument<Int>("page") ?: 0
                val width = call.argument<Int>("width") ?: 360
                pictures.execute {
                    try {
                        val bytes = PdfOps.renderPage(path, page, width)
                        main.post { result.success(bytes) }
                    } catch (e: PasswordException) {
                        main.post { result.error("password", "This file is locked with a password", null) }
                    } catch (e: Throwable) {
                        // Broken or hostile PDFs: report, never crash (includes OutOfMemoryError
                        // and StackOverflowError from deeply nested files).
                        main.post { result.error("bad_pdf", null, null) }
                    }
                }
            }
            "info" -> runJob(null, result) { _ -> PdfOps.info(arg(call, "path")) }
            "fields" -> runJob(null, result) { _ -> PdfExtras.formFields(arg(call, "path")) }
            "run" -> {
                val id = call.argument<String>("job") ?: ""
                val op = call.argument<String>("op") ?: ""
                val args = call.argument<Map<String, Any?>>("args") ?: emptyMap()
                runJob(id, result) { control -> runOp(op, args, control) }
            }
            "cancel" -> {
                call.argument<String>("job")?.let { cancelled.add(it) }
                result.success(null)
            }
            "checkUpdate" -> checkUpdate(result)
            "startUpdate" -> startUpdate(call.argument<Boolean>("immediate") == true, result)
            "completeUpdate" -> {
                updates.completeUpdate()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun arg(call: MethodCall, name: String): String =
        call.argument<String>(name) ?: throw IllegalArgumentException("missing $name")

    @Suppress("UNCHECKED_CAST")
    private fun runOp(op: String, a: Map<String, Any?>, job: JobControl): Map<String, Any> {
        fun s(k: String) = a[k] as? String ?: throw IllegalArgumentException("missing $k")
        fun i(k: String, d: Int) = (a[k] as? Number)?.toInt() ?: d
        fun f(k: String) = (a[k] as? Number)?.toFloat() ?: throw IllegalArgumentException("missing $k")
        return when (op) {
            "merge" -> PdfOps.merge(a["inputs"] as List<String>, s("output"), job)
            "pages" -> PdfOps.pages(s("input"), s("output"), a["pages"] as List<Map<String, Any>>, job)
            "images" -> PdfOps.imagesToPdf(
                a["inputs"] as List<String>, s("output"), a["size"] as? String ?: "a4",
                (a["margin"] as? Number)?.toFloat() ?: 24f, i("quality", 85), job
            )
            "compress" -> PdfOps.compress(s("input"), s("output"), i("quality", 60), i("maxSide", 1600), job)
            "protect" -> PdfOps.protect(s("input"), s("output"), s("password"))
            "unlock" -> PdfOps.unlock(s("input"), s("output"), s("password"))
            "stamp" -> PdfOps.stamp(
                s("input"), s("output"), i("page", 0), s("image"),
                f("x"), f("y"), f("w"), f("h"), a["password"] as? String
            )
            "ocr" -> PdfExtras.ocr(s("input"), s("output"), a["hindi"] == true, job)
            "redact" -> PdfExtras.redact(s("input"), s("output"), a["boxes"] as List<Map<String, Any>>, job)
            "fill" -> PdfExtras.fillForm(
                s("input"), s("output"), a["values"] as? Map<String, Any?> ?: emptyMap(), a["flatten"] == true
            )
            "clean" -> PdfExtras.clean(s("input"), s("output"), job)
            "numbers" -> PdfExtras.pageNumbers(
                s("input"), s("output"), a["position"] as? String ?: "bottom-center",
                a["format"] as? String ?: "n", i("start", 1), a["skipFirst"] == true,
                (a["size"] as? Number)?.toFloat() ?: 11f, job
            )
            "watermark" -> PdfExtras.watermark(
                s("input"), s("output"), s("text"), (a["opacity"] as? Number)?.toFloat() ?: 0.25f,
                (a["scale"] as? Number)?.toFloat() ?: 0.6f, a["diagonal"] != false,
                a["color"] as? String ?: "grey", job
            )
            else -> throw IllegalArgumentException("unknown tool $op")
        }
    }

    private fun runJob(id: String?, result: MethodChannel.Result, work: (JobControl) -> Map<String, Any>) {
        val control = object : JobControl {
            override fun progress(done: Int, total: Int) {
                if (id != null) send("progress", mapOf("job" to id, "done" to done, "total" to total))
            }

            override fun checkCancelled() {
                if (id != null && cancelled.contains(id)) throw CancelledException()
            }
        }
        jobs.execute {
            try {
                val out = work(control)
                main.post { result.success(out) }
            } catch (e: CancelledException) {
                main.post { result.error("cancelled", "Cancelled", null) }
            } catch (e: PasswordException) {
                main.post { result.error("password", "This file is locked with a password", null) }
            } catch (e: OutOfMemoryError) {
                main.post { result.error("memory", "The phone ran out of memory for this file", null) }
            } catch (e: Throwable) {
                // Includes StackOverflowError from deeply nested (possibly hostile) PDFs.
                main.post { result.error("failed", e.javaClass.simpleName, null) }
            } finally {
                if (id != null) cancelled.remove(id)
            }
        }
    }

    // ---------------------------------------------------------------- files in and out

    private fun pick(call: MethodCall, result: MethodChannel.Result) {
        val kind = call.argument<String>("kind") ?: "pdf"
        pendingPick?.success(emptyList<Any>())
        pendingPick = result
        try {
            pickFiles.launch(if (kind == "images") arrayOf("image/*") else arrayOf("application/pdf"))
        } catch (e: ActivityNotFoundException) {
            pendingPick = null
            result.error("unavailable", "No file picker on this phone", null)
        }
    }

    private fun pickedDir() = File(cacheDir, "picked").apply { mkdirs() }

    /** Picked files are copies; they are cleared a day after they were made. */
    private fun clearOldPicks() {
        jobs.execute {
            val dayAgo = System.currentTimeMillis() - 24L * 3600 * 1000
            pickedDir().listFiles()?.forEach { if (it.lastModified() < dayAgo) it.deleteRecursively() }
            File(cacheDir, "pdfbox").listFiles()?.forEach { it.delete() }
        }
    }

    private fun displayName(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }
    } catch (e: Exception) {
        null
    }

    /**
     * Whether a link another app handed us is safe to read. Only content:// links from other
     * apps: a file:// link or a link to our own FileProvider could trick the app into copying
     * its own private files (for example a saved signature) out to the sender.
     */
    private fun isForeignContent(uri: Uri): Boolean {
        if (uri.scheme != "content") return false
        val authority = uri.authority ?: return false
        return authority != "$packageName.files" && !authority.startsWith("$packageName.")
    }

    /** Copies a file the user handed over into the app's own cache, keeping its name. */
    private fun copyIn(uri: Uri, fallbackName: String = "Document", fromScanner: Boolean = false): Map<String, Any>? {
        // The scanner's result comes straight from Google Play services' callback (often a
        // file:// link in our own cache), not from another app, so it skips the check.
        if (!fromScanner && !isForeignContent(uri)) return null
        val folder = File(pickedDir(), System.nanoTime().toString())
        return try {
            val raw = (if (uri.scheme == "content") displayName(uri) else null) ?: uri.lastPathSegment ?: fallbackName
            var name = raw.replace(Regex("[\\\\/:*?\"<>|\\x00-\\x1F]"), "_").trim().take(120)
            if (name.isBlank() || name.all { it == '.' }) name = fallbackName
            folder.mkdirs()
            val file = File(folder, name)
            // Never write outside the folder made for this file.
            if (file.canonicalFile.parentFile != folder.canonicalFile) return null
            val copied = contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { out -> copyLimited(input, out) }
            } ?: return null
            if (!copied) {
                folder.deleteRecursively()
                return null
            }
            val mime = contentResolver.getType(uri) ?: ""
            mapOf("path" to file.absolutePath, "name" to name, "bytes" to file.length(), "mime" to mime)
        } catch (e: Exception) {
            folder.deleteRecursively()
            null
        }
    }

    /** Copies at most [MAX_INPUT_BYTES]; false if the file is bigger (it is not kept). */
    private fun copyLimited(input: java.io.InputStream, out: java.io.OutputStream): Boolean {
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        while (true) {
            val n = input.read(buffer)
            if (n < 0) return true
            total += n
            if (total > MAX_INPUT_BYTES) return false
            out.write(buffer, 0, n)
        }
    }

    companion object {
        /** Biggest file W3Converter takes in: keeps a hostile or mistaken share from filling the phone. */
        const val MAX_INPUT_BYTES = 1024L * 1024 * 1024
    }

    private fun shareUri(path: String): Uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))

    private fun share(paths: List<String>, result: MethodChannel.Result) {
        try {
            val uris = ArrayList(paths.map { shareUri(it) })
            val send = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
            send.type = "application/pdf"
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(Intent.createChooser(send, null))
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }

    private fun openWith(path: String, result: MethodChannel.Result) {
        try {
            val view = Intent(Intent.ACTION_VIEW).setDataAndType(shareUri(path), "application/pdf")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(Intent.createChooser(view, null))
            result.success(true)
        } catch (e: Exception) {
            result.success(false)
        }
    }

    @Suppress("DEPRECATION")
    private fun takeIntent(intent: Intent?) {
        if (intent == null) return
        when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.let { incoming.add(it) }
            Intent.ACTION_SEND -> {
                val uri: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                uri?.let { incoming.add(it) }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val uris: List<Uri>? = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                }
                uris?.let { incoming.addAll(it) }
            }
        }
        incoming.retainAll { isForeignContent(it) }
        // Handled once: a screen rotation must not hand the same files over again.
        intent.action = null
    }

    // ---------------------------------------------------------------- scanner

    private fun scan(result: MethodChannel.Result) {
        val options = GmsDocumentScannerOptions.Builder()
            .setGalleryImportAllowed(true)
            .setPageLimit(100)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_PDF)
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
            .build()
        pendingScan?.success(null)
        pendingScan = result
        GmsDocumentScanning.getClient(options).getStartScanIntent(this)
            .addOnSuccessListener { sender -> scanLauncher.launch(IntentSenderRequest.Builder(sender).build()) }
            .addOnFailureListener { e ->
                pendingScan = null
                result.error("scan_unavailable", e.message ?: "The scanner is not available on this phone", null)
            }
    }

    // ---------------------------------------------------------------- Google Play updates

    private fun checkUpdate(result: MethodChannel.Result) {
        updates.appUpdateInfo
            .addOnSuccessListener { info ->
                result.success(
                    mapOf(
                        "available" to (info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE),
                        "inProgress" to (info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS),
                        "downloaded" to (info.installStatus() == InstallStatus.DOWNLOADED),
                        "priority" to info.updatePriority(),
                        "staleDays" to (info.clientVersionStalenessDays() ?: -1),
                        "flexible" to info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE),
                        "immediate" to info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE),
                        "version" to info.availableVersionCode()
                    )
                )
            }
            // Not installed from Google Play, or the Play Store is missing: no update prompt.
            .addOnFailureListener { result.success(mapOf("available" to false)) }
    }

    private fun startUpdate(immediate: Boolean, result: MethodChannel.Result) {
        val type = if (immediate) AppUpdateType.IMMEDIATE else AppUpdateType.FLEXIBLE
        updates.appUpdateInfo
            .addOnSuccessListener { info ->
                val ok = info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE && info.isUpdateTypeAllowed(type)
                if (ok) updates.startUpdateFlowForResult(info, updateLauncher, AppUpdateOptions.newBuilder(type).build())
                result.success(ok)
            }
            .addOnFailureListener { result.success(false) }
    }
}
