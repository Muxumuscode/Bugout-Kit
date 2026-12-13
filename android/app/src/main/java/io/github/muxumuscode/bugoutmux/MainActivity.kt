package io.github.muxumuscode.bugoutmux

import android.app.Activity
import android.app.AlertDialog
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.Settings
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import org.json.JSONObject
import java.io.File

class MainActivity : Activity() {
    private lateinit var web: WebView
    private lateinit var engines: Engines
    private lateinit var http: MuxHttp
    private val main = Handler(Looper.getMainLooper())
    private var lastDrive: String? = "unset"
    @Volatile private var copying = false

    private val apps = mapOf(
        "vault" to listOf("com.kunzisoft.keepass.free", "com.kunzisoft.keepass.libre"),
        "maps" to listOf("app.organicmaps"),
        "files" to listOf("me.zhanghai.android.files"),
        "mesh" to listOf("com.geeksville.mesh"),
        "briar" to listOf("org.briarproject.briar.android"))
    private var shareUrl: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        engines = Engines(this)
        http = MuxHttp(this, { engines.drive?.let { File(it, "AI/webui/kb.md") }?.takeIf { it.isFile } },
            { engines.drive?.let { d -> listOf(File(d, "Documents"), File(d, "Knowledge/Books")) } ?: emptyList() })
        http.guestConfig = { host -> JSONObject().put("platform", "guest").put("guest", true).put("drive", false).put("llama", JSONObject.NULL)
            .put("title", prefs().getString("title", "Bugout Disk")).put("emergency", prefs().getString("emergency", "911"))
            .put("kiwix", if (engines.shareKiwixOn) "http://$host:${Engines.SHARE_KIWIX_PORT}" else JSONObject.NULL).put("actions", org.json.JSONArray()).toString() }
        http.start()
        web = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.textZoom = 100
            webViewClient = object : WebViewClient() {}
            webChromeClient = WebChromeClient()
            addJavascriptInterface(Bridge(), "MuxNative")
        }
        setContentView(web)
        refresh(force = true)
        web.loadUrl("http://127.0.0.1:${http.port}/index.html")
        registerReceiver(mediaReceiver, IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED); addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_EJECT); addAction(Intent.ACTION_MEDIA_REMOVED); addDataScheme("file")
        })
        if (!engines.canReadDrives()) askForDriveAccess()
    }

    private val mediaReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) { main.postDelayed({ refresh(force = false) }, 1500) }
    }

    override fun onResume() { super.onResume(); refresh(force = false) }

    /** Re-check for the drive; restart the engines only if the drive came or went. */
    private fun refresh(force: Boolean) {
        Thread {
            val now = engines.findDrive()?.absolutePath
            if (!force && now == lastDrive) return@Thread
            lastDrive = now
            engines.scan(); engines.start()
            main.post { if (!force) web.evaluateJavascript("window.muxReload && muxReload()", null) }
        }.start()
    }

    private fun askForDriveAccess() {
        AlertDialog.Builder(this).setTitle("Let Bugout Mux read your Bugout Disk")
            .setMessage("To use the full library and the bigger AI on the USB drive, Android needs you to allow \"All files access\" once. Bugout Mux only reads the drive; it never changes or uploads anything.")
            .setPositiveButton("Allow") { _, _ ->
                runCatching { startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName"))) }
                    .onFailure { startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)) }
            }
            .setNegativeButton("Not now", null).show()
    }

    private fun installed(pkg: String) = packageManager.getLaunchIntentForPackage(pkg) != null
    private fun launch(key: String) {
        val pkg = apps[key]?.firstOrNull { installed(it) } ?: return toast("Install it first with Prepare my phone on the Bugout Disk.")
        startActivity(packageManager.getLaunchIntentForPackage(pkg)!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
    private fun openPdf(suffix: String) {
        val f = engines.file(suffix) ?: return toast("Not found. Plug in the drive or update the pocket pack.")
        runCatching { startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(DocProvider.share(f), "application/pdf").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
            .onFailure { toast("No PDF reader on this phone.") }
    }
    private fun prefs() = getSharedPreferences("mux", MODE_PRIVATE)

    // Flashlight for the SOS light (no permission needed for the torch).
    private val torchId: String? by lazy { runCatching { (getSystemService(CAMERA_SERVICE) as CameraManager).let { cm ->
        cm.cameraIdList.firstOrNull { cm.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true } } }.getOrNull() }
    private fun torch(on: Boolean) { torchId?.let { id -> runCatching { (getSystemService(CAMERA_SERVICE) as CameraManager).setTorchMode(id, on) } } }

    private fun share(on: Boolean) {
        Thread {
            if (on) { engines.startShareKiwix(); shareUrl = http.startShare()
                toast(shareUrl?.let { "Sharing at $it" } ?: "Turn on Wi-Fi or this phone's hotspot first.") }
            else { http.stopShare(); engines.stopShareKiwix(); shareUrl = null; toast("Sharing off") }
        }.start()
    }

    private fun openDoc(p: String) {
        val f = http.docFile(p) ?: return toast("Document not found.")
        val mime = if (f.extension.equals("pdf", true)) "application/pdf" else if (f.extension.startsWith("htm", true)) "text/html" else "text/plain"
        runCatching { startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(DocProvider.share(f), mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
            .onFailure { toast("No app on this phone can open ${f.extension} files.") }
    }

    // Small saved settings for the page (family info, checklist, safety-test results): files in the app's private storage.
    private fun storeFile(key: String) = if (Regex("^[a-z]{1,16}$").matches(key)) File(filesDir, "store/$key.json").apply { parentFile?.mkdirs() } else null

    private fun toast(msg: String) { main.post { web.evaluateJavascript("window.muxToast && muxToast(${JSONObject.quote(msg)})", null) } }

    private fun actions(): List<String> {
        val a = mutableListOf("boot")
        apps.forEach { (k, pkgs) -> if (pkgs.any { installed(it) }) a += k }
        if (engines.file("Guide.pdf") != null) a += "guide"
        if (engines.file("Cheat Sheet.pdf") != null) a += "cheatsheet"
        if (engines.drive != null) a += "pocket"
        if (!engines.canReadDrives()) a += "access"
        if (torchId != null) a += "torch"
        if (engines.model != null) a += "lowpower"
        a += "share"; a += "openfile"
        return a
    }

    /** Copy the pocket pack from the drive: the pocket AI (4B, or 2B on small phones), the pocket library, the guides. */
    private fun updatePocket() {
        val d = engines.drive ?: return toast("Plug in the Bugout Disk first.")
        if (copying) return toast("Already copying…")
        copying = true
        Thread {
            try {
                val dest = engines.pocketTarget()
                val ram = engines.ramGB
                val ai = listOf("Qwen3.5-4B-Q4_K_M.gguf" to 7.0, "Qwen3.5-2B-Q4_K_M.gguf" to 4.0).firstOrNull { ram >= it.second }?.first
                val files = mutableListOf<File>()
                ai?.let { File(d, "AI/models/$it").takeIf { f -> f.isFile }?.let(files::add) }
                File(d, "Knowledge").listFiles()?.filter { z -> Engines.POCKET_ZIMS.any { z.name.startsWith(it) } }?.let(files::addAll)
                d.listFiles()?.filter { it.name.endsWith(".pdf") }?.let(files::addAll)
                val need = files.filter { !File(dest, it.name).let { o -> o.isFile && o.length() == it.length() } }
                val bytes = need.sumOf { it.length() }
                val free = StatFs(dest.absolutePath).availableBytes
                if (bytes + 2L * 1073741824 > free) { toast("Not enough space: needs ${bytes / 1048576} MB plus 2 GB free. Free up space and try again."); return@Thread }
                // Remove an older, bigger pocket AI if we're switching models.
                dest.listFiles()?.filter { it.name.endsWith(".gguf") && it.name != ai }?.forEach { it.delete() }
                var done = 0L
                for (f in need) {
                    val tmp = File(dest, f.name + ".part")
                    f.inputStream().use { i -> tmp.outputStream().use { o ->
                        val buf = ByteArray(1 shl 20); var n: Int; var last = 0L
                        while (i.read(buf).also { n = it } > 0) { o.write(buf, 0, n); done += n
                            if (done - last > 50L * 1048576) { last = done; toast("Copying pocket pack… ${done * 100 / bytes.coerceAtLeast(1)}%") } }
                    } }
                    tmp.renameTo(File(dest, f.name))
                }
                toast(if (need.isEmpty()) "Pocket pack is already up to date." else "Pocket pack ready: ${bytes / 1048576} MB copied. It works without the drive now.")
            } catch (e: Exception) { toast("Copy failed: ${e.message}") } finally { copying = false }
        }.start()
    }

    inner class Bridge {
        @JavascriptInterface fun config(): String {
            val p = getSharedPreferences("mux", MODE_PRIVATE)
            engines.drive?.let { d -> File(d, "Mux/mux.config.json").takeIf { it.isFile }?.let { f -> runCatching {
                val j = JSONObject(f.readText().trimStart('﻿'))
                p.edit().putString("emergency", j.optString("emergency", "911")).putString("title", j.optString("title", "Bugout Disk")).apply() } } }
            val extra = JSONObject().put("docs", engines.drive != null)
                .put("share", JSONObject().put("on", http.sharing).put("url", shareUrl ?: JSONObject.NULL))
            return engines.config(actions(), p.getString("emergency", "911")!!, p.getString("title", "Bugout Disk")!!, extra)
        }
        @JavascriptInterface fun load(key: String): String = storeFile(key)?.takeIf { it.isFile }?.readText() ?: ""
        @JavascriptInterface fun save(key: String, value: String) { if (value.length < 1_000_000) storeFile(key)?.writeText(value) }
        @JavascriptInterface fun act(name: String, arg: String) {
            main.post {
                when (name) {
                    "vault", "maps", "files", "mesh", "briar" -> launch(name)
                    "torch" -> torch(arg == "1")
                    "lowpower" -> Thread { engines.lowpower = arg == "1"; if (engines.lowpower) engines.stopAI() else engines.startAI() }.start()
                    "share" -> share(arg == "1")
                    "openfile" -> openDoc(arg)
                    "guide" -> openPdf("Guide.pdf")
                    "cheatsheet" -> openPdf("Cheat Sheet.pdf")
                    "pocket" -> updatePocket()
                    "access" -> askForDriveAccess()
                }
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() { if (web.canGoBack()) web.goBack() else super.onBackPressed() }

    override fun onDestroy() {
        runCatching { unregisterReceiver(mediaReceiver) }
        engines.stop(); http.stop(); web.destroy()
        super.onDestroy()
    }
}
