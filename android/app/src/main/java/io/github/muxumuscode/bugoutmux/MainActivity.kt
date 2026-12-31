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
import android.net.wifi.WifiManager
import android.os.Build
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
    private val meshContactDialog by lazy { MeshContactDialog(this) }
    companion object { private var shared: MuxHttp? = null; fun roomOpen() = shared?.sharing == true }
    private lateinit var engines: Engines
    private lateinit var http: MuxHttp
    private val main = Handler(Looper.getMainLooper())
    private var lastDrive: String? = "unset"

    private val apps = mapOf(
        "vault" to listOf("com.kunzisoft.keepass.free", "com.kunzisoft.keepass.libre"),
        "maps" to listOf("app.organicmaps", "app.organicmaps.web"),   // the GitHub release is the "web" build
        "files" to listOf("me.zhanghai.android.files"),
        "mesh" to listOf("com.geeksville.mesh"),
        "meshcore" to listOf("com.meshcore.meshcore_open", "com.liamcottle.meshcore.android"),   // MeshCore Open, or the official MeshCore app
        "briar" to listOf("org.briarproject.briar.android"))
    @Volatile private var shareUrl: String? = null
    // Nearby chat: a hotspot only for this app (no internet), started with one tap. Its name and password become a Wi-Fi join code.
    private var hotspot: WifiManager.LocalOnlyHotspotReservation? = null
    private var hotspotInfo: JSONObject? = null

    private val meshAction get() = "$packageName.OPEN_MESH"

    private fun pinMesh() {
        val manager = getSystemService(android.content.pm.ShortcutManager::class.java) ?: return
        val shortcut = android.content.pm.ShortcutInfo.Builder(this, "bugout_mesh")
            .setShortLabel("Bugout Mesh")
            .setIcon(android.graphics.drawable.Icon.createWithResource(this, R.mipmap.ic_launcher))
            .setIntent(Intent(this, MainActivity::class.java).setAction(meshAction))
            .build()
        if (!runCatching { manager.requestPinShortcut(shortcut, null) }.getOrDefault(false))
            toast("Shortcut unavailable. Open Talk & signal → Nearby chat.")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == meshAction) {
            web.evaluateJavascript("if(location.hash !== '#chat') location.hash='chat'", null)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        engines = Engines.get(this)
        val first = engines.open(); val app = applicationContext
        // One page server too: a second one would get another address, where the page cannot see what you saved (family info looks empty).
        http = shared ?: MuxHttp(app, { engines.drive?.let { File(it, "AI/webui/kb.md") }?.takeIf { it.isFile } },
            { listOfNotNull(app.getExternalFilesDir("Documents")) + engines.pocketDirs().map { File(it, "Books") } + (engines.drive?.let { d -> listOf(File(d, "Documents"), File(d, "Knowledge/Books")) } ?: emptyList()) })   // this phone's own Documents folder (copy files in by USB) and downloaded books, then the drive's
        http.guestConfig = { host -> JSONObject().put("meshPresence", true).put("meshField", BuildConfig.MESH_FIELD).put("installerBytes", http.installer()?.length() ?: 0L).put("platform", "guest").put("guest", true).put("drive", false).put("llama", JSONObject.NULL)
            .put("title", prefs().getString("title", "Bugout Disk")).put("emergency", prefs().getString("emergency", "911"))
            .put("kiwix", if (engines.shareKiwixOn) "http://$host:${Engines.SHARE_KIWIX_PORT}" else JSONObject.NULL).put("actions", org.json.JSONArray()).toString() }
        // The phone sets itself up (pocket AI, books, apps): from the internet or the drive.
        Pocket.app = applicationContext; Pocket.drive = { engines.drive }; Pocket.ram = { engines.ramGB }; Pocket.readsAll = { engines.canReadDrives() }
        Pocket.onChanged = { main.post { refresh(force = true, reload = true) } }
        http.pocketApi = { path, q -> pocketApi(path, q) }
        if (shared == null) { shared = http; http.start() }
        if (!first && http.sharing) Thread { shareUrl = http.startShare() }.start()
        engines.onRestart = { reloadPage() }
        engines.onSafety = { main.post { if (!isDestroyed) web.evaluateJavascript("window.muxSafety && muxSafety()", null) } }
        web = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.textZoom = 100
            // Android's WebView cannot show a PDF: hand library PDFs to the phone's PDF reader instead of a blank page.
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(v: WebView, r: android.webkit.WebResourceRequest): Boolean = openPdfUrl(r.url.toString()) || openOutside(r.url)
                // Only this phone's own pages load inside the app: a web site here could reach your saved family info.
                override fun shouldInterceptRequest(v: WebView, r: android.webkit.WebResourceRequest): android.webkit.WebResourceResponse? =
                    if (r.url.scheme !in listOf("http", "https") || isLocal(r.url)) null
                    else android.webkit.WebResourceResponse("text/plain", "utf-8", 403, "Outside", emptyMap(), java.io.ByteArrayInputStream(ByteArray(0)))
                // The survival books list their PDFs in boxes where only the small icon is a link: make the whole box open the document.
                override fun onPageFinished(v: WebView, url: String) { if (url.contains("/content/zimgit-")) v.evaluateJavascript(BOX_TAP, null) }
            }
            setDownloadListener { url, _, _, mime, _ -> if (!openPdfUrl(url) && mime?.contains("pdf", true) == true) openPdfUrl(url, force = true) }
            webChromeClient = WebChromeClient()
            addJavascriptInterface(Bridge(), "MuxNative")
        }
        setContentView(web)
        refresh(force = true)
        val route = if (intent.action == meshAction || BuildConfig.MESH_FIELD) "#chat" else ""
        web.loadUrl("http://127.0.0.1:${http.port}/index.html$route")
        registerReceiver(mediaReceiver, IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED); addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_EJECT); addAction(Intent.ACTION_MEDIA_REMOVED); addDataScheme("file")
        })
        if (!BuildConfig.MESH_FIELD && !engines.canReadDrives()) askForDriveAccess()
    }

    private val mediaReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) { main.postDelayed({ refresh(force = false) }, 1500) }
    }

    override fun onResume() { super.onResume(); refresh(force = false) }

    /** Re-check for the drive; restart the engines only if the drive came or went, or if one of them has stopped. */
    // One drive check / engine restart at a time (start-up, resume and plug events can arrive together).
    private val refresher = java.util.concurrent.Executors.newSingleThreadExecutor()
    private fun refresh(force: Boolean, reload: Boolean = !force) {
        refresher.execute {
            val now = engines.findDrive()?.absolutePath
            if (!force && now == lastDrive && engines.healthy()) return@execute
            lastDrive = now
            engines.scan(); engines.start()
            if (reload) reloadPage()
        }
    }
    private fun reloadPage() { main.post { if (!isDestroyed) web.evaluateJavascript("window.muxReload && muxReload()", null) } }

    private fun pocketApi(path: String, q: Map<String, String>): String = when (path) {
        "pocket" -> Pocket.state()
        "pocket/get" -> { askNotify(); Pocket.get((q["ids"] ?: "").split(',').filter { it.isNotBlank() }, q["from"] ?: "net", q["force"] == "1") }
        "pocket/check" -> Pocket.check()
        "pocket/cancel" -> { Pocket.cancel(); "ok" }
        "pocket/remove" -> Pocket.remove(q["id"] ?: "")
        "pocket/catalog" -> Pocket.useCatalog()
        "pocket/install" -> { main.post { installApk(q["id"] ?: "") }; "ok" }
        else -> "unknown"
    }
    /** Progress shows in a notification while downloads run in the background (Android 13+ asks once). */
    private fun askNotify() { if (android.os.Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED)
        main.post { requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7) } }
    /** Hand a downloaded app to Android's installer: Android shows what it is and asks you to confirm. */
    private fun installApk(id: String) {
        val f = Pocket.apkFile(id) ?: return toast("Download it first.")
        if (!packageManager.canRequestPackageInstalls()) {
            toast("Allow Bugout Kit to install apps, then press Install again.")
            runCatching { startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))) }; return
        }
        runCatching { startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(DocProvider.share(f), "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)) }.onFailure { toast("Android could not open the installer: ${it.message}") }
    }

    private fun askForDriveAccess() {
        AlertDialog.Builder(this).setTitle("Let Bugout Kit read your Bugout Disk")
            .setMessage("To use the full library and the bigger AI on the USB drive, Android needs you to allow \"All files access\" once. Bugout Kit only reads the drive; it never changes or uploads anything.")
            .setPositiveButton("Allow") { _, _ ->
                runCatching { startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName"))) }
                    .onFailure { startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)) }
            }
            .setNegativeButton("Not now", null).show()
    }

    private fun installed(pkg: String) = packageManager.getLaunchIntentForPackage(pkg) != null
    private fun launch(key: String) {
        val pkg = apps[key]?.firstOrNull { installed(it) } ?: return toast("Install it first: Tools, This phone.")
        startActivity(packageManager.getLaunchIntentForPackage(pkg)!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
    private fun openPdf(suffix: String) {
        val f = engines.file(suffix) ?: return toast("Not found. Plug in the drive or update the pocket pack.")
        runCatching { startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(DocProvider.share(f), "application/pdf").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
            .onFailure { toast("No PDF reader on this phone.") }
    }
    private val BOX_TAP = "if(!window.muxBoxTap){window.muxBoxTap=1;document.addEventListener('click',function(e){" +
        "if(e.target.closest('a,button,input'))return;var li=e.target.closest('#doc-list li'),a=li&&li.querySelector('a[href]');if(a)a.click();});}"

    private fun isLocal(u: Uri) = u.host == "127.0.0.1" || u.host == "localhost"
    /** A link to the internet (Wikipedia pages have many): the phone's browser opens it, never this app. Returns true if it took over. */
    private fun openOutside(u: Uri): Boolean {
        if (u.scheme in listOf("http", "https") && isLocal(u)) return false
        if (u.scheme !in listOf("http", "https", "mailto", "tel", "geo", "sms")) return u.scheme !in listOf("about", "blob", "data")
        runCatching { startActivity(Intent(Intent.ACTION_VIEW, u)) }.onFailure { toast("No app on this phone can open that link.") }
        return true
    }

    /** A PDF inside the library (a web address on this phone): save it to the cache and open it in the phone's PDF reader. Returns true if it took over. */
    private fun openPdfUrl(url: String, force: Boolean = false): Boolean {
        val u = Uri.parse(url)
        if ((u.scheme != "http" && u.scheme != "https") || !isLocal(u)) return false
        if (!force && u.path?.endsWith(".pdf", true) != true) return false
        toast("Opening the PDF...")
        Thread {
            runCatching {
                val dir = File(cacheDir, "pdf").apply { mkdirs() }
                val name = (u.lastPathSegment ?: "book.pdf").replace(Regex("[^A-Za-z0-9._-]"), "_").let { if (it.endsWith(".pdf", true)) it else "$it.pdf" }
                val f = File(dir, "${Integer.toHexString(url.substringBefore('#').hashCode())}-$name")
                if (!f.isFile || f.length() == 0L) {
                    dir.listFiles()?.filter { it != f }?.sortedBy { it.lastModified() }?.dropLast(4)?.forEach { it.delete() }   // keep the cache small
                    val tmp = File(dir, "${f.name}.part")
                    (java.net.URL(url.substringBefore('#')).openConnection() as java.net.HttpURLConnection).run {
                        connectTimeout = 10000; readTimeout = 30000
                        inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o) } }
                    }
                    if (!tmp.renameTo(f)) throw java.io.IOException("could not save")
                }
                main.post { runCatching { startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(DocProvider.share(f), "application/pdf").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
                    .onFailure { toast("No PDF reader on this phone. Install one (for example Google Drive PDF viewer or Xodo), then try again.") } }
            }.onFailure { toast("Could not open this PDF.") }
        }.start()
        return true
    }
    private fun prefs() = getSharedPreferences("mux", MODE_PRIVATE)

    // Flashlight for the SOS light (no permission needed for the torch).
    private val torchId: String? by lazy { runCatching { (getSystemService(CAMERA_SERVICE) as CameraManager).let { cm ->
        cm.cameraIdList.firstOrNull { cm.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true } } }.getOrNull() }
    private fun torch(on: Boolean) { torchId?.let { id -> runCatching { (getSystemService(CAMERA_SERVICE) as CameraManager).setTorchMode(id, on) } } }

    @Volatile private var joining = false
    private fun joinRoom(arg: String) {
        if (!BuildConfig.MESH_FIELD || http.sharing || joining) return
        joining = true
        Thread {
            val result = runCatching {
                val link = MeshLink.wifi(applicationContext,arg.substringBefore('|'),arg.substringAfter('|'))
                synchronized(http) {
                    check(!isDestroyed && !isFinishing)
                    shareUrl = requireNotNull(http.join(link))
                }
            }
            joining = false
            main.post {
                if (!isDestroyed) {
                    if (result.isSuccess) web.evaluateJavascript("if(location.hash === '#chat') showChat()", null)
                    else toast("Could not link. Check Wi-Fi, Field 4 address and relay code.")
                }
            }
        }.start()
    }

    private fun boost(on: Boolean) {
        if (!BuildConfig.MESH_FIELD) return
        val service = Intent(this, MeshService::class.java)
        if (on && http.sharing) {
            runCatching { startForegroundService(service); askNotify() }
                .onFailure { toast("Keep the app open. Background boost unavailable.") }
        } else stopService(service)
    }

    private fun share(on: Boolean) {
        if (!on) boost(false)
        Thread {
            if (on) { engines.startShareKiwix(); shareUrl = http.startShare()
                toast(shareUrl?.let { "Sharing at $it" } ?: "Turn on Wi-Fi or this phone's hotspot first.") }
            else { http.stopShare(); engines.stopShareKiwix(); shareUrl = null; toast("Sharing off") }
        }.start()
    }

    private fun hotspotPerm() = if (Build.VERSION.SDK_INT >= 33) android.Manifest.permission.NEARBY_WIFI_DEVICES else android.Manifest.permission.ACCESS_FINE_LOCATION
    private fun startHotspot() {
        if (hotspot != null) return
        if (checkSelfPermission(hotspotPerm()) != android.content.pm.PackageManager.PERMISSION_GRANTED) { requestPermissions(arrayOf(hotspotPerm()), 41); return }
        val wm = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
        runCatching {
            wm.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                override fun onStarted(r: WifiManager.LocalOnlyHotspotReservation) {
                    hotspot = r
                    val c = r.softApConfiguration
                    @Suppress("DEPRECATION") val ssid = if (Build.VERSION.SDK_INT >= 33) c.wifiSsid?.toString()?.removeSurrounding("\"") else c.ssid
                    hotspotInfo = JSONObject().put("ssid", ssid ?: "").put("pass", c.passphrase ?: "")
                    Thread { if (http.sharing && http.mesh?.parent == null) http.stopShare(); engines.startShareKiwix(); shareUrl = http.startShare()
                        main.post { if (!isDestroyed) web.evaluateJavascript("if(location.hash === '#chat') showChat()", null) }
                        toast(if (shareUrl != null) "Hotspot on: others can join it now" else "Hotspot on, but sharing did not start") }.start()
                }
                override fun onStopped() {
                    if (hotspot == null) return
                    hotspot = null; hotspotInfo = null
                    if (BuildConfig.MESH_FIELD) {
                        boost(false); http.stopShare(); shareUrl = null
                        if (!isDestroyed) web.evaluateJavascript("if(location.hash === '#chat') showChat()", null)
                    }
                }
                override fun onFailed(reason: Int) { hotspot = null; hotspotInfo = null
                    toast("Could not start the hotspot (turn Wi-Fi on, and the regular hotspot off). Or use the hotspot in Settings and type its name and password.") }
            }, main)
        }.onFailure { toast("Could not start the hotspot: ${it.message}") }
    }
    private fun stopHotspot() { runCatching { hotspot?.close() }; hotspot = null; hotspotInfo = null }
    override fun onRequestPermissionsResult(code: Int, perms: Array<out String>, res: IntArray) {
        super.onRequestPermissionsResult(code, perms, res)
        if (code == 41) { if (res.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED) startHotspot() else toast("Without the nearby-devices permission the app cannot make a hotspot. Use the hotspot in Settings instead.") }
    }

    private fun openDoc(p: String) {
        val f = http.docFile(p) ?: return toast("Document not found.")
        val mime = if (f.extension.equals("pdf", true)) "application/pdf" else if (f.extension.equals("epub", true)) "application/epub+zip" else if (f.extension.startsWith("htm", true)) "text/html" else "text/plain"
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
        if (!BuildConfig.MESH_FIELD) a += "pocket"
        if (getSystemService(android.content.pm.ShortcutManager::class.java)?.isRequestPinShortcutSupported == true)
            a += "meshShortcut"
        if (!BuildConfig.MESH_FIELD && !engines.canReadDrives()) a += "access"
        if (torchId != null) a += "torch"
        if (engines.model != null) a += "lowpower"
        if (BuildConfig.MESH_FIELD5) a += "meshContacts"
        a += "share"; a += "openfile"; a += "hotspot"
        return a
    }

    inner class Bridge {
        @JavascriptInterface fun config(): String {
            val p = getSharedPreferences("mux", MODE_PRIVATE)
            engines.drive?.let { d -> File(d, "Mux/mux.config.json").takeIf { it.isFile }?.let { f -> runCatching {
                val j = JSONObject(f.readText().trimStart('﻿'))
                p.edit().putString("emergency", j.optString("emergency", "911")).putString("title", j.optString("title", "Bugout Disk")).apply() } } }
            val extra = JSONObject().put("docs", true).put("token", http.token).put("pocketApi", !BuildConfig.MESH_FIELD).put("meshPresence", true).put("meshField", BuildConfig.MESH_FIELD)
                .put("pocketEmpty", engines.model == null && engines.zims.isEmpty())
                .put("mesh4",BuildConfig.MESH_FIELD)
                .put("relayCode",http.mesh?.code ?: "")
                .put("relayDepth",http.mesh?.depth ?: 0)
                .put("relayParent",http.mesh?.parent?.ip ?: "")
                .put("share", JSONObject().put("on", http.sharing).put("url", shareUrl ?: JSONObject.NULL))
                .put("hotspot", hotspotInfo ?: JSONObject.NULL)
            return engines.config(actions(), p.getString("emergency", "911")!!, p.getString("title", "Bugout Disk")!!, extra)
        }
        @JavascriptInterface fun wifiGateway(): String = if (BuildConfig.MESH_FIELD) http.gateway() ?: "" else ""
        @JavascriptInterface fun boostLeft(): Long = (MeshService.until - android.os.SystemClock.elapsedRealtime()).coerceAtLeast(0L)
        @JavascriptInterface fun aiBusy(on: Boolean) = Pocket.aiWorking(on)
        @JavascriptInterface fun load(key: String): String = storeFile(key)?.takeIf { it.isFile }?.readText() ?: ""
        @JavascriptInterface fun save(key: String, value: String) { if (value.length < 1_000_000) storeFile(key)?.let { f -> val t = File(f.path + ".tmp"); t.writeText(value); t.renameTo(f) } }   // (never half written)
        @JavascriptInterface fun act(name: String, arg: String) {
            main.post {
                when (name) {
                    "vault", "maps", "files", "mesh", "meshcore", "briar" -> launch(name)
                    "torch" -> torch(arg == "1")
                    "lowpower" -> Thread { engines.lowpower = arg == "1"; if (engines.lowpower) engines.stopAI() else engines.startAI() }.start()
                    "meshShortcut" -> pinMesh()
                    "meshContacts" -> if (BuildConfig.MESH_FIELD5 && !isDestroyed) meshContactDialog.open(arg == "es") else Unit
                    "meshJoin" -> joinRoom(arg)
                    "meshBoost" -> boost(arg == "1")
                    "share" -> share(arg == "1")
                    "hotspot" -> if (arg == "1") startHotspot() else stopHotspot()
                    "openfile" -> openDoc(arg)
                    "guide" -> openPdf("Guide.pdf")
                    "cheatsheet" -> openPdf("Cheat Sheet.pdf")
                    "access" -> askForDriveAccess()
                }
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() { if (web.canGoBack()) web.goBack() else super.onBackPressed() }

    override fun onDestroy() {
        runCatching { unregisterReceiver(mediaReceiver) }
        boost(false)
        stopHotspot()
        if (engines.close()) { http.stop(); shared = null }   // another copy of the screen may still be using them
        meshContactDialog.close()
        web.destroy()
        super.onDestroy()
    }
}
