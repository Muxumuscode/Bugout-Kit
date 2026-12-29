package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Environment
import android.os.StatFs
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.time.Instant
import java.util.concurrent.CopyOnWriteArrayList

/**
 * What lives on this phone (the pocket pack), so the phone can set itself up with no PC:
 * the pocket AI, the first-aid books and the other offline apps, from the internet or from the Bugout drive.
 * Every download is checked against the publisher's checksum when one is published, resumes after a dropped
 * connection, and runs in the background (PocketService). The same list is checked for newer editions.
 */
object Pocket {
    private const val TAG = "BugoutMux"
    private const val UA = "BugoutMux-Android"
    lateinit var app: Context
    var drive: () -> File? = { null }
    var ram: () -> Double = { 0.0 }
    var readsAll: () -> Boolean = { false }
    /** Called after the AI or the books changed, so the engines restart with them. */
    @Volatile var onChanged: (() -> Unit)? = null

    // Which phone app each APK is (to show "installed").
    val pkgs = mapOf("KeePassDX" to listOf("com.kunzisoft.keepass.libre", "com.kunzisoft.keepass.free"), "OrganicMaps" to listOf("app.organicmaps", "app.organicmaps.web"),
        "MaterialFiles" to listOf("me.zhanghai.android.files"), "Meshtastic" to listOf("com.geeksville.mesh"),
        "MeshCoreOpen" to listOf("com.meshcore.meshcore_open", "com.liamcottle.meshcore.android"),
        "Briar" to listOf("org.briarproject.briar.android"), "BugoutMux" to listOf("io.github.muxumuscode.bugoutmux"))
    private val bookNames = mapOf("zimgit-medicine_en_" to ("First aid and medicine" to "Primeros auxilios y medicina"),
        "zimgit-water_en_" to ("Safe water" to "Agua segura"), "zimgit-knots_en_" to ("Knots" to "Nudos"),
        "zimgit-food-preparation_en_" to ("Food preparation" to "Preparación de comida"),
        "wikipedia_es_medicine_nopic_" to ("Medicine in Spanish (Wikipedia)" to "Medicina en español (Wikipedia)"),
        "wikipedia_en_medicine_nopic_" to ("Medicine in English (Wikipedia)" to "Medicina en inglés (Wikipedia)"))
    private val appNames = mapOf("KeePassDX" to ("Password vault (KeePassDX)" to "Bóveda de contraseñas (KeePassDX)"),
        "OrganicMaps" to ("Offline maps (Organic Maps)" to "Mapas sin internet (Organic Maps)"), "MaterialFiles" to ("File manager (Material Files)" to "Archivos (Material Files)"),
        "Meshtastic" to ("Mesh radio texting (Meshtastic)" to "Mensajes por radio mesh (Meshtastic)"),
        "MeshCoreOpen" to ("Mesh radio texting (MeshCore)" to "Mensajes por radio mesh (MeshCore)"),
        "Briar" to ("Messages with no signal (Briar)" to "Mensajes sin señal (Briar)"), "BugoutMux" to ("Bugout Kit (this app)" to "Bugout Kit (esta app)"))

    /** One thing that can live on the phone. */
    class Item(val id: String, val kind: String, val pack: String, val en: String, val es: String, val match: Regex, val src: JSONObject, val size: Long, val needGB: Double = 0.0, val apk: String? = null,
        val extra: Boolean = false, val folder: String = "", val parts: List<String> = emptyList())   // extra: beyond the essentials; folder and parts: a book of several PDFs

    class Job(val id: Int, val item: String, val kind: String, val from: String) {
        @Volatile var state = "queued"; @Volatile var done = 0L; @Volatile var total = 0L; @Volatile var file = ""; @Volatile var msg = ""
        fun json() = JSONObject().put("id", id).put("item", item).put("kind", kind).put("from", from).put("state", state).put("done", done).put("total", total).put("file", file).put("msg", msg)
    }
    private val jobs = CopyOnWriteArrayList<Job>()
    private var nextId = 1
    @Volatile private var cancel = false
    private var worker: Thread? = null
    val busy get() = jobs.any { it.state == "queued" || it.state == "running" || it.state == "checking" }
    /** The AI is answering (set by the page). Android freezes apps that are not on screen, so the same service keeps it going. */
    @Volatile var aiBusyUntil = 0L
    val aiBusy get() = System.currentTimeMillis() < aiBusyUntil
    fun aiWorking(on: Boolean) {
        aiBusyUntil = if (on) System.currentTimeMillis() + 20 * 60_000L else 0L   // at most 20 minutes per answer, in case the page goes away
        if (on) runCatching { app.startForegroundService(Intent(app, PocketService::class.java)) }.onFailure { Log.w(TAG, "no background service", it) }
    }
    fun summary(): String = jobs.firstOrNull { it.state == "running" || it.state == "checking" }?.let { j ->
        val pct = if (j.total > 0) " ${j.done * 100 / j.total}%" else ""; "${j.file}$pct" } ?: "Waiting…"

    // ---------- the list ----------
    private fun asset(n: String) = app.assets.open(n).bufferedReader().use { it.readText() }.removePrefix("\uFEFF")
    private fun newerCatalog() = File(app.filesDir, "catalog.json").takeIf { it.isFile }?.let { runCatching { JSONObject(it.readText()) }.getOrNull() }
    private fun catalog(): JSONObject {
        val shipped = JSONObject(asset("web/catalog.json")); val newer = newerCatalog()
        return if (newer != null && newer.optString("version") > shipped.optString("version")) newer else shipped
    }
    fun catalogVersion() = catalog().optString("version")

    fun items(): List<Item> {
        val out = mutableListOf<Item>()
        val packs = catalog().getJSONArray("packs")
        for (i in 0 until packs.length()) {
            val p = packs.getJSONObject(i); val id = p.getString("id"); val files = p.getJSONArray("files")
            when {
                id == "ai-9b" || id == "ai-4b" || id == "ai-lfm3" || id == "ai-2b" -> {   // never the 0.8B: it gave harmful first aid in testing
                    val f = files.getJSONObject(0); val file = f.getJSONObject("src").getString("file")
                    val nm = p.getJSONObject("name")
                    out += Item(id, "ai", id, nm.optString("en"), nm.optString("es"), Regex("^" + Regex.escape(file) + "$"), f.getJSONObject("src"), p.optLong("size"),
                        Engines.TIERS.firstOrNull { it.file == file }?.needGB ?: 99.0)   // phone RAM needed (same rule as Engines.TIERS)
                }
                p.optString("cat") == "library" -> for (k in 0 until files.length()) {   // the same library as on a PC
                    val f = files.getJSONObject(k); val s = f.getJSONObject("src"); val nm = f.optJSONObject("name") ?: p.getJSONObject("name")
                    if (s.optString("type") == "parts") {   // a book of several PDFs, one folder in Books
                        val path = File(f.getString("path")); val ps = s.getJSONArray("parts")
                        out += Item("docs:$id", "docs", id, nm.optString("en"), nm.optString("es"), Regex("^" + Regex.escape(path.name).replace("{p}", "\\E.+\\Q") + "$"), s, p.optLong("size"),
                            extra = true, folder = path.parentFile!!.name, parts = (0 until ps.length()).map { path.name.replace("{p}", ps.getString(it)) })
                        continue
                    }
                    if (s.optString("type") != "kiwix") continue
                    val pre = s.getString("prefix")
                    val n = bookNames[pre] ?: (nm.optString("en") to nm.optString("es"))
                    out += Item("book:" + pre.trimEnd('_'), "book", id, n.first, n.second, Regex("^" + Regex.escape(pre) + "\\d{4}-\\d\\d\\.zim$"), s,
                        f.optLong("size", p.optLong("size") / files.length()), extra = id !in listOf("lib-basics", "lib-es-med", "lib-en-med"))   // each book's own size when the list has it
                }
                id == "phone-apps" || id == "phone-meshcore" -> for (k in 0 until files.length()) {
                    val f = files.getJSONObject(k); val base = File(f.getString("path")).nameWithoutExtension
                    val n = appNames[base] ?: (base to base)
                    out += Item("app:$base", "app", id, n.first, n.second, Regex("^" + Regex.escape(base) + "\\.apk$"), f.getJSONObject("src"), f.optLong("size", p.optLong("size") / files.length()), apk = base)
                }
            }
        }
        // The guide and cheat sheet PDFs are made for each drive: they come only from the drive.
        for ((k, en, es) in listOf(Triple("Guide", "Field guide (PDF)", "Guía de campo (PDF)"), Triple("Cheat Sheet", "Cheat sheet (PDF)", "Hoja resumen (PDF)")))
            out += Item("guide:$k", "guide", "guide", en, es, Regex("^.+ - " + Regex.escape(k) + "\\.pdf$"), JSONObject().put("type", "drive"), 0)
        return out
    }

    // ---------- where things live ----------
    /** With "All files access" the pocket lives in /sdcard/Bugout/pocket (survives reinstalling the app, and the PC's Set up a phone fills the same folder). */
    fun target(): File = (if (readsAll()) File(Environment.getExternalStorageDirectory(), "Bugout/pocket") else app.getExternalFilesDir("pocket")!!).apply { mkdirs() }
    fun dirs(): List<File> = listOfNotNull(app.getExternalFilesDir("pocket"), File(Environment.getExternalStorageDirectory(), "Bugout/pocket")).distinct()
    private fun apkDir() = app.getExternalFilesDir("apks")!!.apply { mkdirs() }

    private fun whole(it: Item, d: File): File? = d.takeIf { x -> it.parts.all { p -> File(x, p).isFile } }   // every part is there
    private fun len(f: File): Long = if (f.isDirectory) f.listFiles()?.sumOf { it.length() } ?: 0L else f.length()
    fun local(it: Item): File? = if (it.kind == "docs") dirs().firstNotNullOfOrNull { d -> whole(it, File(d, "Books/${it.folder}")) } else (if (it.kind == "app") listOf(apkDir()) else dirs()).flatMap { d -> d.listFiles()?.toList() ?: emptyList() }
        .filter { f -> f.isFile && it.match.matches(f.name) }.maxByOrNull { it.name }
    fun installed(it: Item) = it.apk != null && (pkgs[it.apk] ?: emptyList()).any { p -> runCatching { app.packageManager.getPackageInfo(p, 0) }.isSuccess }
    // ---------- app versions: Android knows them, however the app was installed ----------
    private class Ver(val name: String?, val code: Long, val size: Long, val pkg: String)
    private val apkVers = java.util.concurrent.ConcurrentHashMap<String, Ver>()
    private fun installedVer(it: Item): Ver? = (pkgs[it.apk] ?: emptyList()).firstNotNullOfOrNull { p -> runCatching { app.packageManager.getPackageInfo(p, 0) }.getOrNull() }
        ?.let { i -> Ver(i.versionName, i.longVersionCode, i.applicationInfo?.sourceDir?.let { s -> File(s).length() } ?: 0L, i.packageName) }
    /** The version inside a downloaded APK (remembered: the screen asks every 2 seconds). */
    private fun apkVer(f: File): Ver? = "${f.path}|${f.length()}|${f.lastModified()}".let { k -> apkVers[k]
        ?: runCatching { app.packageManager.getPackageArchiveInfo(f.path, 0) }.getOrNull()?.let { i -> Ver(i.versionName, i.longVersionCode, f.length(), i.packageName) }?.also { v -> apkVers[k] = v } }
    /** An app against the newest published one. An installed app counts, not the file it came from. */
    private fun appStatus(it: Item, here: Ver?, tag: String?, name: String, size: Long): String = when {
        here == null -> "unknown"
        here.pkg == "com.liamcottle.meshcore.android" -> "current"   // another project's MeshCore app: its own store updates it
        else -> Versions.status(tag, name, size, here.name, here.code, here.size)
    }

    private fun onDrive(it: Item): File? {
        val d = drive() ?: return null
        if (it.kind == "docs") return whole(it, File(d, "Knowledge/Books/${it.folder}"))
        val dir = when (it.kind) { "ai" -> File(d, "AI/models"); "book" -> File(d, "Knowledge"); "guide" -> d; else -> File(d, "Tools/Android/APKs") }
        return dir.listFiles()?.filter { f -> f.isFile && it.match.matches(f.name) }?.maxByOrNull { it.name }
    }

    // ---------- small saved records ----------
    private fun jfile(n: String) = File(app.filesDir, n)
    private fun jread(n: String) = jfile(n).takeIf { it.isFile }?.let { runCatching { JSONObject(it.readText()) }.getOrNull() } ?: JSONObject()
    @Synchronized private fun jwrite(n: String, o: JSONObject) { val t = File(app.filesDir, "$n.tmp"); t.writeText(o.toString()); t.renameTo(jfile(n)) }
    /** Which edition we put there (name + checksum), so updates can tell what is newer. */
    private fun record(id: String, name: String, sha: String?, size: Long) = jwrite("pocket-sources.json", jread("pocket-sources.json").put(id, JSONObject().put("name", name).put("sha", sha ?: JSONObject.NULL).put("size", size)))

    fun online(): Boolean = runCatching { val cm = app.getSystemService(ConnectivityManager::class.java)
        cm.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true }.getOrDefault(false)
    fun metered(): Boolean = runCatching { app.getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered }.getOrDefault(false)

    /** Everything the This phone screen shows. */
    fun state(): String {
        val ups = jread("pocket-updates.json"); val upItems = ups.optJSONObject("items") ?: JSONObject()
        val rec = jread("pocket-sources.json"); val r = ram()
        val arr = JSONArray()
        for (it in items()) {
            val f = local(it); val dv = onDrive(it)
            if (it.id == "ai-2b" && f == null) continue   // failed the safety questions: listed only where it still is, so it can be removed
            // Compared again each time: the app may have been installed or updated since the check.
            val inst = if (it.kind == "app") installedVer(it) else null; val dl = if (it.kind == "app") f?.let { x -> apkVer(x) } else null
            val u = upItems.optJSONObject(it.id); val seen = it.kind == "app" && u != null && u.optString("status") != "error"
            if (seen) { u!!.put("status", appStatus(it, inst ?: dl, u.optString("tag"), u.optString("name"), u.optLong("size"))); u.put("ver", Versions.clean(u.optString("tag")) ?: "") }
            // Downloaded and newer than the installed one (and nothing newer still is published): it only needs Android's Install.
            val ready = inst != null && dl != null && inst.pkg == dl.pkg && ((Versions.compare(dl.name, inst.name) ?: 0) > 0 || (Versions.compare(dl.name, inst.name) == 0 && dl.code > inst.code)) &&
                (!seen || appStatus(it, dl, u!!.optString("tag"), u.optString("name"), u.optLong("size")) != "new")
            arr.put(JSONObject().put("id", it.id).put("kind", it.kind).put("pack", it.pack).put("extra", it.extra).put("name", JSONObject().put("en", it.en).put("es", it.es)).put("size", it.size)
                .put("have", f?.let { JSONObject().put("name", it.name).put("size", len(it)).put("mine", it.startsWith(target()) || it.startsWith(apkDir()) ) } ?: JSONObject.NULL)
                .put("net", it.src.optString("type") != "drive")
                .put("drive", dv?.let { JSONObject().put("name", it.name).put("size", len(it)) } ?: JSONObject.NULL)
                .put("installed", inst != null).put("ver", Versions.clean(inst?.name) ?: inst?.name ?: "").put("dlVer", Versions.clean(dl?.name) ?: dl?.name ?: "").put("ready", ready).put("fits", it.kind != "ai" || r >= it.needGB).put("needGB", it.needGB)
                .put("recorded", rec.has(it.id)).put("update", upItems.optJSONObject(it.id) ?: JSONObject.NULL))
        }
        val free = runCatching { StatFs(target().absolutePath).availableBytes }.getOrDefault(0L)
        return JSONObject().put("items", arr).put("ram", "%.1f".format(r)).put("free", free).put("online", online()).put("metered", metered())
            .put("drive", drive() != null).put("readsAll", readsAll()).put("where", target().absolutePath)
            .put("checked", ups.opt("checked") ?: JSONObject.NULL).put("catalog", ups.opt("catalog") ?: JSONObject.NULL).put("catVer", catalogVersion())
            .put("jobs", JSONArray(jobs.map { it.json() })).toString()
    }

    // ---------- actions from the screen ----------
    @Synchronized fun get(ids: List<String>, from: String, force: Boolean = false): String {
        val all = items().associateBy { it.id }
        val pick = ids.mapNotNull { all[it] }
        if (pick.isEmpty()) return "nothing to get"
        if (from == "net" && !online()) return "No internet connection. Connect to Wi-Fi, or plug in the Bugout drive and copy from it."
        // What is still to come: these, plus what already waits in line. Half-finished downloads count only for what is missing.
        val waiting = jobs.filter { it.state in listOf("queued", "running", "checking") }.mapNotNull { all[it.item] }
        val need = (pick.filter { force || local(it) == null || from == "update" } + waiting).distinctBy { it.id }.sumOf { (it.size - partial(it)).coerceAtLeast(0L) }
        val free = StatFs(target().absolutePath).availableBytes
        if (need + 1L * 1073741824 > free) return "Not enough space on the phone: needs %.1f GB plus 1 GB free.".format(need / 1073741824.0)
        for (it in pick) if (jobs.none { j -> j.item == it.id && (j.state == "queued" || j.state == "running" || j.state == "checking") })
            jobs += Job(nextId++, it.id, if (from == "update") "update" else if (from == "drive") "copy" else "download", if (from == "drive") "drive" else "net")
        kick(); return "ok"
    }
    private fun partial(it: Item): Long = if (it.kind == "docs") 0L else (if (it.kind == "app") apkDir() else target()).listFiles()?.filter { f -> f.name.endsWith(".part") && it.match.matches(f.name.removeSuffix(".part")) }?.sumOf { it.length() } ?: 0L
    @Synchronized fun check(): String { if (!online()) return "No internet connection."; if (jobs.none { it.kind == "check" && it.state in listOf("queued", "running") }) jobs += Job(nextId++, "all", "check", "net"); kick(); return "ok" }
    fun cancel() { if (jobs.any { it.state == "running" || it.state == "checking" }) cancel = true; jobs.filter { it.state == "queued" }.forEach { it.state = "cancelled" } }
    // A newer download list may need a newer app ("app" in the list): only offer the ones this app can use.
    private fun appVersion(): String = runCatching { app.packageManager.getPackageInfo(app.packageName, 0).versionName }.getOrNull() ?: ""
    fun useCatalog(): String {
        val t = jread("pocket-updates.json").optString("catText", ""); if (t.isEmpty()) return "no newer list"
        File(app.filesDir, "catalog.json").writeText(t)
        jwrite("pocket-updates.json", jread("pocket-updates.json").apply { remove("catalog"); remove("catText") })   // in use now: stop offering it
        return "ok"
    }
    /** Remove one item from the phone (only files in the pocket folders and our downloaded APKs). */
    fun remove(id: String): String {
        val it = items().firstOrNull { it.id == id } ?: return "unknown"
        if (jobs.any { j -> j.item == id && j.state in listOf("queued", "running", "checking") }) return "It is downloading: stop it first."
        var n = 0
        if (it.kind == "docs") dirs().map { d -> File(d, "Books/${it.folder}") }.forEach { d -> d.listFiles()?.filter { f -> f.isFile && it.match.matches(f.name.removeSuffix(".part")) }?.forEach { f -> if (f.delete()) n++ }; d.delete() }   // (the folder goes only when empty)
        val dirs = if (it.kind == "app") listOf(apkDir()) else dirs()
        dirs.forEach { d -> d.listFiles()?.filter { f -> f.isFile && (it.match.matches(f.name) || it.match.matches(f.name.removeSuffix(".part")) || it.match.matches(f.name.removeSuffix(".safety-phone.json"))) }?.forEach { f -> if (f.delete()) n++ } }
        jwrite("pocket-sources.json", jread("pocket-sources.json").apply { remove(id) })
        if (it.kind != "app") onChanged?.invoke()
        return if (n > 0) "ok" else "nothing to remove"
    }
    fun apkFile(id: String): File? = items().firstOrNull { it.id == id && it.kind == "app" }?.let { local(it) }

    @Synchronized private fun nextJob(): Job? = jobs.firstOrNull { it.state == "queued" }.also { if (it == null) worker = null }   // (locked: a job added right as the worker ends still starts)
    @Synchronized private fun kick() {
        if (worker?.isAlive == true) return
        runCatching { app.startForegroundService(Intent(app, PocketService::class.java)) }.onFailure { Log.w(TAG, "no background service", it) }
        worker = Thread { work() }.apply { isDaemon = true; start() }
    }
    private fun work() {
        while (true) {
            val j = nextJob() ?: break
            cancel = false; j.state = "running"
            try {
                if (j.kind == "check") runCheck(j) else runGet(j)
                j.state = "done"
            } catch (e: Exception) {
                if (cancel) { j.state = "cancelled"; j.msg = "" } else { j.state = "error"; j.msg = e.message ?: e.toString() }
                Log.w(TAG, "pocket job ${j.item}", e)
            }
        }
        // keep the finished list short
        while (jobs.size > 12) jobs.firstOrNull { it.state !in listOf("queued", "running", "checking") }?.let { jobs.remove(it) } ?: break
    }

    // ---------- finding the newest edition online ----------
    class Src(val url: String, val name: String, val sha: String?, val size: Long, val tag: String? = null)
    private fun http(u: String, method: String = "GET"): HttpURLConnection = (URL(u).openConnection() as HttpURLConnection).apply {
        requestMethod = method; connectTimeout = 15000; readTimeout = 30000; instanceFollowRedirects = true; setRequestProperty("User-Agent", UA) }
    private fun text(u: String): String = http(u).run { if (responseCode == 404) throw FileNotFoundException(u)
        if (u.startsWith("https://api.github.com/") && (responseCode == 403 || responseCode == 429)) throw Exception("GitHub allows 60 lookups an hour from one connection and they are used up. Try again in an hour.")
        if (responseCode >= 400) throw Exception("$u: HTTP $responseCode"); inputStream.bufferedReader().readText() }
    private fun sizeOf(u: String): Long = runCatching { http(u, "HEAD").run { contentLengthLong } }.getOrDefault(-1L)
    private fun shaIn(t: String, name: String): String? = (t.lines().firstOrNull { it.contains(name) } ?: t.lines().firstOrNull())?.let { Regex("[0-9a-fA-F]{64}").find(it)?.value?.lowercase() }

    fun resolve(it: Item): Src? {
        val s = it.src
        return when (s.getString("type")) {
            "hf" -> {
                val tree = JSONArray(text("https://huggingface.co/api/models/${s.getString("repo")}/tree/main"))
                val x = (0 until tree.length()).map { tree.getJSONObject(it) }.firstOrNull { it.optString("path") == s.getString("file") } ?: throw Exception("${s.getString("file")} is no longer published")
                Src("https://huggingface.co/${s.getString("repo")}/resolve/main/${s.getString("file")}", s.getString("file"), x.optJSONObject("lfs")?.optString("oid")?.lowercase(), x.optLong("size"))
            }
            "kiwix" -> {
                val base = "https://download.kiwix.org/zim/${s.getString("dir")}/"
                val re = Regex("^" + Regex.escape(s.getString("prefix")) + "\\d{4}-\\d\\d\\.zim$")
                val n = Regex("href=\"([^\"]+)\"").findAll(text(base)).map { it.groupValues[1] }.filter { re.matches(it) }.maxOrNull()
                    ?: throw Exception("No ${s.getString("prefix")} file found on download.kiwix.org")
                Src(base + n, n, runCatching { shaIn(text("$base$n.sha256"), n) }.getOrNull(), sizeOf(base + n))
            }
            "github" -> {
                val rel = try { JSONObject(text("https://api.github.com/repos/${s.getString("repo")}/releases/latest")) } catch (e: FileNotFoundException) { return null }   // nothing published yet
                val re = Regex(s.getString("asset")); val assets = rel.getJSONArray("assets")
                val a = (0 until assets.length()).map { assets.getJSONObject(it) }.firstOrNull { re.containsMatchIn(it.getString("name")) } ?: return null
                Src(a.getString("browser_download_url"), a.getString("name"), a.optString("digest").takeIf { it.startsWith("sha256:") }?.substring(7)?.lowercase(), a.optLong("size"), rel.optString("tag_name"))
            }
            "drive" -> null
            "url" -> { val u = s.getString("url")
                // A link with no version in it (Briar): F-Droid publishes the same project's newest version number.
                val v = s.optString("fdroid").takeIf { it.isNotEmpty() }?.let { p -> runCatching { val o = JSONObject(text("https://f-droid.org/api/v1/packages/$p")); val a = o.getJSONArray("packages")
                    (0 until a.length()).map { a.getJSONObject(it) }.firstOrNull { it.optLong("versionCode") == o.optLong("suggestedVersionCode") }?.optString("versionName") }.getOrNull() }
                Src(u, File(URL(u).path).name, null, sizeOf(u), v) }
            else -> throw Exception("unknown source")
        }
    }

    // ---------- download, copy and update ----------
    private fun runGet(j: Job) {
        val it = items().firstOrNull { x -> x.id == j.item } ?: throw Exception("not in the list any more")
        if (it.kind == "docs") { getParts(j, it); return }
        val dest = if (it.kind == "app") apkDir() else target()
        if (j.from == "drive") {
            val src = onDrive(it) ?: throw Exception("Not on the drive. Plug in the Bugout drive, or download it.")
            if (it.kind == "guide") dest.listFiles()?.filter { f -> it.match.matches(f.name) && f.name != src.name }?.forEach { it.delete() }   // the drive was renamed
            val sha = driveSha(src)
            val final = File(dest, if (it.kind == "app") "${it.apk}.apk" else src.name)
            copy(j, src, final, sha)
            record(it.id, src.name, sha ?: if (it.kind == "app") sha256(final) else null, src.length())   // (an app is compared by checksum)
            // The PC's phone safety-test result travels with the AI model file.
            if (it.kind == "ai") File(src.parentFile, src.name + ".safety-phone.json").takeIf { it.isFile }?.copyTo(File(dest, final.name + ".safety-phone.json"), true)
        } else {
            j.file = "Looking up the newest edition…"
            val s = resolve(it) ?: throw Exception("Not published yet.")
            val final = File(dest, if (it.kind == "app") "${it.apk}.apk" else s.name)
            download(j, s, final)
            record(it.id, s.name, s.sha ?: sha256(final), final.length())
            if (it.kind == "app" && s.tag != null) jwrite("pocket-sources.json", jread("pocket-sources.json").apply { optJSONObject(it.id)?.put("tag", s.tag) })
            if (it.kind == "ai") catalogSafety(it, s.sha ?: sha256(final), final)
        }
        // An older edition of the same book is replaced (only in our own folder).
        if (it.kind == "book") dest.listFiles()?.filter { f -> it.match.matches(f.name) }?.sortedBy { it.name }?.dropLast(1)?.forEach { it.delete() }
        // The update screen's notice for this item is answered now.
        // (an app: only once Android has installed it, see state)
        if (it.kind != "app") jwrite("pocket-updates.json", jread("pocket-updates.json").apply { optJSONObject("items")?.remove(it.id) })
        if (it.kind != "app") onChanged?.invoke()
    }

    /** A book of several PDFs, one file at a time. What is already here is skipped, so it resumes. */
    private fun getParts(j: Job, it: Item) {
        val dir = File(target(), "Books/${it.folder}").apply { mkdirs() }
        val from = if (j.from == "drive") onDrive(it) ?: throw Exception("Not on the drive. Plug in the Bugout drive, or download it.") else null
        val ids = it.src.getJSONArray("parts")
        it.parts.forEachIndexed { k, name ->
            val final = File(dir, name)
            if (cancel) throw Exception("cancelled")
            if (final.isFile && final.length() > 0) return@forEachIndexed
            if (from != null) copy(j, File(from, name), final, null)
            else { j.total = 0; download(j, Src(it.src.getString("url").replace("{p}", ids.getString(k)), name, null, 0), final) }
        }
        onChanged?.invoke()
    }

    /** A model downloaded from the internet: the catalog lists the phone safety-test result the PC made for that exact file
     *  (matched by its SHA-256). It is written beside the model, the same way Set up a phone delivers it. */
    private fun catalogSafety(it: Item, sha: String, model: File) {
        val sidecar = File(model.parentFile, model.name + ".safety-phone.json"); sidecar.delete()
        val packs = catalog().getJSONArray("packs")
        val p = (0 until packs.length()).map { i -> packs.getJSONObject(i) }.firstOrNull { p -> p.optString("id") == it.pack } ?: return
        val s = p.optJSONObject("safety")?.optJSONObject("phone") ?: return
        if (s.optString("sha256").equals(sha, true)) sidecar.writeText(s.toString())
    }

    /** The download list's safety result for this exact model file (same SHA-256), for the test this app uses. Null when the result that
     *  came with the file ("have") is already for that test, or the list has none. */
    fun listSafety(m: File, have: JSONObject?): JSONObject? {
        val test = JSONObject(asset("web/eval.json")).optString("version")
        if (have?.optString("evalVersion") == test) return null
        for (c in listOfNotNull(JSONObject(asset("web/catalog.json")), newerCatalog())) {
            val packs = c.getJSONArray("packs")
            for (i in 0 until packs.length()) {
                val s = packs.getJSONObject(i).optJSONObject("safety")?.optJSONObject("phone") ?: continue
                if (s.optString("evalVersion") == test && s.optString("modelId") == "${m.name}:${m.length()}" && s.optString("sha256").equals(sha256(m), true)) return s
            }
        }
        return null
    }

    /** The drive's own record of a file's checksum (written by the PC app), else hash the drive's copy. */
    private fun driveSha(f: File): String? {
        val d = drive() ?: return null
        val rec = File(d, "Mux/data/sources.json").takeIf { it.isFile }?.let { runCatching { JSONObject(it.readText().trimStart('﻿')) }.getOrNull() }
        rec?.keys()?.forEach { k -> val o = rec.optJSONObject(k); if (o != null && o.optString("name") == f.name && o.optLong("size", -1) in listOf(-1L, f.length()) && o.optString("sha").length == 64) return o.getString("sha").lowercase() }
        return null   // no record: the copy is checked by size; the drive's own Check the drive verifies its files
    }

    private fun copy(j: Job, src: File, final: File, sha: String?) {
        val part = File(final.parentFile, final.name + ".part")
        j.total = src.length(); j.done = 0; j.file = src.name
        if (final.isFile && final.length() == src.length() && (sha == null || sha256(final, j) == sha)) { j.done = j.total; return }
        val md = MessageDigest.getInstance("SHA-256")
        src.inputStream().use { i -> part.outputStream().use { o ->
            val buf = ByteArray(1 shl 20); var n: Int
            while (i.read(buf).also { n = it } > 0) { if (cancel) throw Exception("cancelled"); o.write(buf, 0, n); md.update(buf, 0, n); j.done += n }
        } }
        if (part.length() != src.length()) { part.delete(); throw Exception("The copy is incomplete. Check the cable and try again.") }
        if (sha != null && hex(md.digest()) != sha) { part.delete(); throw Exception("The copy does not match the drive's checksum. The drive may be damaged: run Check the drive on a PC.") }
        swap(part, final)
    }

    private fun download(j: Job, s: Src, final: File) {
        val part = File(final.parentFile, final.name + ".part")
        j.file = s.name; j.total = s.size.coerceAtLeast(0)
        if (final.isFile && s.sha != null && final.length() == s.size && sha256(final, j) == s.sha) { j.done = j.total; return }   // already the newest
        if (part.isFile && s.size > 0 && part.length() > s.size) part.delete()
        var tries = 0; var from = 0L
        while (true) {
            try {
                val have = if (part.isFile) part.length() else 0L
                if (s.size > 0 && have == s.size) break
                val c = http(s.url).apply { if (have > 0) setRequestProperty("Range", "bytes=$have-") }
                val code = c.responseCode
                if (code >= 400) throw Exception("Download failed: HTTP $code")
                val append = code == 206 && have > 0
                if (j.total <= 0) j.total = (if (append) have else 0) + c.contentLengthLong
                j.done = if (append) have else 0; from = j.done
                c.inputStream.use { i -> java.io.FileOutputStream(part, append).use { o ->
                    val buf = ByteArray(1 shl 16); var n: Int
                    while (i.read(buf).also { n = it } > 0) { if (cancel) throw InterruptedException("cancelled"); o.write(buf, 0, n); j.done += n }
                } }
                break
            } catch (e: InterruptedException) { throw Exception("cancelled")
            } catch (e: Exception) {
                if (e.message?.contains("ENOSPC") == true || e.cause?.message?.contains("ENOSPC") == true) throw Exception("The phone is full. Free some space, then try again: it resumes where it stopped.")
                // A dropped connection: wait and resume where it stopped. A big book can drop many times, so only drops in a row count (up to 12).
                if (j.done - from > 1_000_000L) tries = 0
                if (cancel || ++tries > 12 || e.message?.startsWith("Download failed") == true) throw e
                j.file = "${s.name}: connection lost, retrying ($tries/12)…"
                for (w in 1..minOf(60, 5 * tries)) { if (cancel) throw Exception("cancelled"); Thread.sleep(1000L) }
                j.file = s.name
            }
        }
        if (s.size > 0 && part.length() != s.size) throw Exception("The download is incomplete (${part.length()} of ${s.size} bytes). Try again: it resumes.")
        if (s.sha != null) {
            j.state = "checking"
            val got = sha256(part, j)
            if (got != s.sha) { part.delete(); throw Exception("The download does not match the publisher's checksum and was deleted. Try again.") }
            j.state = "running"
        }
        swap(part, final)
    }
    private fun swap(part: File, final: File) {
        if (final.exists() && !final.delete()) throw Exception("Cannot replace ${final.name}.")
        if (!part.renameTo(final)) throw Exception("Cannot save ${final.name}.")
    }

    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }
    private fun hashKey(f: File) = "${f.absolutePath}|${f.length()}|${f.lastModified()}"
    fun shaKnown(f: File) = jread("pocket-hashes.json").optString(hashKey(f)).length == 64
    /** SHA-256 of a file, remembered by name, size and date so a 2.7 GB model is hashed once. */
    fun sha256(f: File, j: Job? = null): String {
        val key = hashKey(f)
        jread("pocket-hashes.json").optString(key).takeIf { it.length == 64 }?.let { return it }
        val md = MessageDigest.getInstance("SHA-256")
        j?.let { it.done = 0; it.total = f.length() }
        f.inputStream().use { i -> val buf = ByteArray(1 shl 20); var n: Int
            while (i.read(buf).also { n = it } > 0) { if (cancel && Thread.currentThread() === worker) throw Exception("cancelled"); md.update(buf, 0, n); j?.let { it.done += n } } }
        val h = hex(md.digest())
        if (!f.name.endsWith(".part")) synchronized(this) { jwrite("pocket-hashes.json", jread("pocket-hashes.json").put(key, h)) }
        return h
    }

    // ---------- updates ----------
    private fun newerVer(a: String, b: String): Boolean {   // "v2026.12.14" vs "2026.12.13"
        val x = a.trimStart('v').split('.').map { it.toIntOrNull() ?: 0 }; val y = b.trimStart('v').split('.').map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(x.size, y.size)) { val d = x.getOrElse(i) { 0 } - y.getOrElse(i) { 0 }; if (d != 0) return d > 0 }
        return false
    }
    private fun runCheck(j: Job) {
        val out = JSONObject(); val rec = jread("pocket-sources.json")
        val list = items().filter { it.kind != "docs" && local(it) != null || (it.kind == "app" && installed(it)) }
        j.total = list.size.toLong(); j.done = 0
        for (it in list) {
            if (cancel) throw Exception("cancelled")
            j.file = it.en
            val r = try { resolve(it) } catch (e: Exception) { out.put(it.id, JSONObject().put("status", "error").put("msg", e.message)); j.done++; continue }
            if (r == null) { j.done++; continue }   // not published (yet)
            val f = local(it); val mine = rec.optJSONObject(it.id)
            val status = when {
                it.kind == "book" -> if (f != null && r.name > f.name) "new" else "current"
                it.kind == "ai" -> { val sha = mine?.optString("sha")?.takeIf { it.length == 64 && mine.optString("name") == f?.name } ?: f?.let { x -> j.state = "checking"; sha256(x).also { j.state = "running" } }
                    if (r.sha == null) "current" else if (sha == r.sha) "current" else "new" }
                else -> appStatus(it, installedVer(it) ?: f?.let { x -> apkVer(x) }, r.tag, r.name, r.size)
            }
            out.put(it.id, JSONObject().put("status", status).put("name", r.name).put("size", r.size).put("tag", r.tag ?: ""))
            j.done++
        }
        // A newer list of downloads (new books, new AI models) published with the app.
        val o = jread("pocket-updates.json").put("items", out).put("checked", Instant.now().toString())
        runCatching {
            val url = catalog().optString("catalogUrl"); if (url.isNotEmpty()) { val t = text(url); val c = JSONObject(t)
                if (c.optString("version") > catalogVersion() && !newerVer(c.optString("app"), appVersion())) o.put("catalog", c.optString("version")).put("catText", t) else { o.remove("catalog"); o.remove("catText") } }
        }
        jwrite("pocket-updates.json", o)
    }
}
