package io.github.muxumuscode.bugoutmux

import android.app.ActivityManager
import android.content.Context
import android.os.Environment
import android.os.storage.StorageManager
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL

/**
 * Finds the Bugout Disk and the pocket pack, picks the most accurate AI this phone can hold,
 * and runs the two offline engines (llama.cpp server + kiwix-serve) on 127.0.0.1.
 */
class Engines private constructor(private val ctx: Context) {
    companion object {
        // One set of engines for the whole app. Android can briefly run two copies of the screen (seen right after an update): with one set each,
        // the second AI could not get its port, the first was stopped with its screen, and the AI stayed off.
        @Volatile private var one: Engines? = null
        fun get(c: Context): Engines = one ?: synchronized(this) { one ?: Engines(c.applicationContext).also { one = it } }

        const val LLAMA_PORT = 8080
        const val KIWIX_PORT = 8081
        private const val TAG = "BugoutMux"

        /** Most accurate first. needGB = total phone RAM needed (model + context + Android itself).
         *  The 2B is left out on purpose: it failed the safety questions. The LFM3 never writes an answer: it points at a line of the card, the guide
         *  or a book, and the screen shows that line word for word (pointer() in index.html). "4 GB" phones report about 3.6. */
        data class Tier(val file: String, val name: String, val needGB: Double, val ctx: Int)
        val TIERS = listOf(
            Tier("Qwen3.5-9B-Q4_K_M.gguf", "Qwen3.5-9B (strong)", 11.0, 8192),
            Tier("Qwen3.5-4B-Q4_K_M.gguf", "Qwen3.5-4B (good)", 7.0, 6144),
            Tier("LFM3-1.7B-QAD-Q4_0.gguf", "LFM3-1.7B (finds the line)", 3.5, 4096)
        )
        // The pocket pack: small enough to live on the phone, useful without the drive.
        val POCKET_ZIMS = listOf("zimgit-medicine", "zimgit-water", "zimgit-knots", "wikipedia_es_medicine_nopic")
        const val SHARE_KIWIX_PORT = 8082
    }

    private val libDir = File(ctx.applicationInfo.nativeLibraryDir)
    var drive: File? = null; private set
    var model: File? = null; private set
    var tier: Tier? = null; private set
    var zims: List<File> = emptyList(); private set
    private var llama: Process? = null
    private var kiwix: Process? = null
    private var shareKiwix: Process? = null
    /** Low power: the AI is stopped to save battery; cards and the library keep working. */
    @Volatile var lowpower = false

    /** How many screens are using the engines: they stop when the last one closes. */
    private var users = 0
    /** Returns true for the first screen. */
    @Synchronized fun open(): Boolean { if (users++ == 0) lowpower = false; return users == 1 }
    /** Returns true when the last screen closed. */
    @Synchronized fun close(): Boolean { if (users > 0 && --users == 0) { stop(); return true }; return false }
    /** Tells the screen that the AI was started again after it stopped by itself. */
    @Volatile var onRestart: () -> Unit = {}
    private var restarts = 0
    /** False when something that should be running is not. */
    @Synchronized fun healthy() = (zims.isEmpty() || kiwix?.isAlive == true) && (lowpower || model == null || llama?.isAlive == true)

    /** Where the pocket pack lives: the app's own folder (no permission needed), or /sdcard/Bugout/pocket. */
    fun pocketDirs(): List<File> = listOfNotNull(ctx.getExternalFilesDir("pocket"),
        File(Environment.getExternalStorageDirectory(), "Bugout/pocket"))
    fun pocketTarget(): File = ctx.getExternalFilesDir("pocket")!!.apply { mkdirs() }

    val ramGB: Double get() {
        val mi = ActivityManager.MemoryInfo(); (ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(mi)
        return mi.totalMem / 1073741824.0
    }
    fun canReadDrives(): Boolean = Environment.isExternalStorageManager()

    /** A USB drive counts as a Bugout Disk if it has the Knowledge or AI\models folder. */
    fun findDrive(): File? {
        val sm = ctx.getSystemService(Context.STORAGE_SERVICE) as StorageManager
        for (v in sm.storageVolumes) {
            if (v.isPrimary || v.state != Environment.MEDIA_MOUNTED) continue
            val dir = v.directory ?: continue
            if (File(dir, "Knowledge").isDirectory || File(dir, "AI/models").isDirectory) return dir
        }
        return null
    }

    fun scan() {
        if (BuildConfig.MESH_FIELD) return // The isolated field build ships without engines.
        drive = findDrive()
        val found = mutableListOf<File>()
        drive?.let { d -> File(d, "Knowledge").listFiles { f -> f.name.endsWith(".zim") }?.let { found += it } }
        pocketDirs().forEach { p -> p.listFiles { f -> f.name.endsWith(".zim") }?.let { found += it } }
        // Each book once: the newest edition, from the drive or the phone.
        zims = found.groupBy { it.name.replace(Regex("_\\d{4}-\\d\\d\\.zim$"), "") }.values.map { g -> g.maxByOrNull { it.name }!! }.sortedBy { it.name }
        // Best model that fits this phone's memory, from the drive or the pocket pack.
        val places = listOfNotNull(drive?.let { File(it, "AI/models") }) + pocketDirs()
        val ram = ramGB
        tier = null; model = null
        for (t in TIERS) {
            if (ram < t.needGB) continue
            val f = places.map { File(it, t.file) }.firstOrNull { it.isFile && it.canRead() } ?: continue
            tier = t; model = f; break
        }
        refreshSafety()
        Log.i(TAG, "drive=$drive ram=${"%.1f".format(ram)} model=$model zims=${zims.size}")
    }

    private var kiwixKey: String? = null
    private var llamaKey: String? = null
    /** When the AI last started: the page reads the knowledge base into the AI's memory once per start. */
    @Volatile var aiStarted = 0L; private set

    /** Start what is not running, and restart only what changed: a new book restarts the library, not the AI
     *  (restarting the AI reloads 2-3 GB and forgets the knowledge base it had already read). */
    @Synchronized fun start() {
        if (users == 0) return   // the last screen closed while this was waiting its turn
        val zk = zims.joinToString("|") { "${it.absolutePath}:${it.length()}" }
        if (zk != kiwixKey || kiwix?.isAlive != true) {
            kiwix?.let { it.destroy(); runCatching { it.waitFor() } }; kiwix = null
            if (zims.isNotEmpty()) kiwix = run("libkiwixserve.so", listOf("--address=127.0.0.1", "--port=$KIWIX_PORT") + zims.map { it.absolutePath })
            if (shareKiwix?.isAlive == true) { stopShareKiwix(); startShareKiwix() }
            kiwixKey = zk
        }
        val ak = model?.let { "${it.absolutePath}:${it.length()}:${tier?.ctx}" }
        if (ak != llamaKey || (llama?.isAlive != true && !lowpower)) { stopAI(); llamaKey = ak; startAI() }
    }

    /** The phone's fast cores: the AI runs best on those alone (slow "little" cores hold the fast ones back). */
    private fun fastCores(): Int = runCatching {
        val f = (0 until Runtime.getRuntime().availableProcessors()).mapNotNull { File("/sys/devices/system/cpu/cpu$it/cpufreq/cpuinfo_max_freq").takeIf { it.canRead() }?.readText()?.trim()?.toLongOrNull() }
        if (f.size < 2 || f.min() == f.max()) null else f.count { it > f.min() }
    }.getOrNull()?.coerceIn(2, 6) ?: 4

    @Synchronized fun startAI() {
        if (users == 0 || lowpower || llama?.isAlive == true) return
        val m = model; val t = tier
        if (m != null && t != null) {
            val threads = fastCores()
            Log.i(TAG, "AI ${m.name} ctx=${t.ctx} threads=$threads")
            // The page saves the AI's memory of the knowledge base here (~340 MB) and reloads it in about a second at the next start,
            // instead of the AI reading it again for minutes. Only the newest one is kept (a changed model or knowledge base makes a new one).
            val slots = File(ctx.filesDir, "slots").apply { mkdirs() }
            slots.listFiles()?.sortedByDescending { it.lastModified() }?.drop(1)?.forEach { it.delete() }
            llama = run("libllamaserver.so", listOf("-m", m.absolutePath, "--host", "127.0.0.1", "--port", "$LLAMA_PORT",
                "-c", "${t.ctx}", "-np", "1", "-t", "$threads", "--slot-save-path", slots.absolutePath,
                // No copies of earlier questions: with the 4B each one took about 100 MB, and after some 20 Android closed the app.
                // The page reloads the knowledge base from its file before each question instead (llm in index.html).
                "--cache-ram", "0", "--ctx-checkpoints", "0"))   // one slot: requests queue, full context each
            aiStarted = System.currentTimeMillis()
            llama?.let { watch(it, aiStarted) }
        }
    }

    /** If the AI stops by itself (its port was still busy, or Android took its memory), start it again: 3 times, then wait for the app to be opened again. */
    private fun watch(p: Process, since: Long) = Thread {
        runCatching { p.waitFor() }
        if (System.currentTimeMillis() - since > 120_000) synchronized(this) { restarts = 0 }
        Thread.sleep(2000)
        val again = synchronized(this) {
            if (llama !== p || users == 0 || lowpower || restarts >= 3) false
            else { restarts++; Log.w(TAG, "the AI stopped by itself, starting it again ($restarts)"); startAI(); true } }
        if (again) onRestart()
    }.apply { isDaemon = true }.start()

    /** The phone safety-test result for this model file: the one that came with it (made on a PC: by Set up a phone, or with the online
     *  catalog), or the download list's when that one is missing or from an older test (see refreshSafety). */
    fun safety(): JSONObject? { val m = model ?: return null; return listSafety?.takeIf { it.first == fileKey(m) }?.second ?: sidecar(m) }
    private fun fileKey(m: File) = "${m.absolutePath}:${m.length()}:${m.lastModified()}"
    @Volatile private var listSafety: Pair<String, JSONObject>? = null
    @Volatile private var safetyFor: String? = null
    /** Tells the screen that a newer safety result was found. */
    @Volatile var onSafety: () -> Unit = {}
    /** An app update can bring a new safety test: the AI already here then uses the result shipped in the download list, if it is for this
     *  exact file. Reading 2-3 GB for the checksum waits until the AI is ready, and is done once (Pocket remembers it). */
    private fun refreshSafety() {
        val m = model ?: return; val key = fileKey(m)
        synchronized(this) { if (safetyFor == key || listSafety?.first == key) return; safetyFor = key }
        Thread {
            var n = 0
            if (!Pocket.shaKnown(m)) while (n++ < 150 && model == m && !(llama?.isAlive == true && llamaReady())) Thread.sleep(2000)
            val r = if (model == m && n <= 150) runCatching { Pocket.listSafety(m, sidecar(m)) }.getOrNull() else null
            if (r != null) { listSafety = key to r.put("modelId", "${m.name}:${m.length()}"); Log.i(TAG, "safety result from the download list: ${r.optString("evalVersion")}"); onSafety() }
            synchronized(this) { if (safetyFor == key) safetyFor = null }
        }.apply { isDaemon = true }.start()
    }
    private fun sidecar(m: File): JSONObject? {
        val f = File(m.parentFile, m.name + ".safety-phone.json").takeIf { it.isFile } ?: return null
        return runCatching { JSONObject(f.readText().removePrefix("﻿")).put("modelId", "${m.name}:${m.length()}") }.getOrNull()
    }

    private fun run(exe: String, args: List<String>): Process? = try {
        val pb = ProcessBuilder(listOf(File(libDir, exe).absolutePath) + args).redirectErrorStream(true).directory(ctx.filesDir)
        pb.environment()["LD_LIBRARY_PATH"] = libDir.absolutePath
        pb.environment()["HOME"] = ctx.filesDir.absolutePath
        pb.start().also { p -> Thread { runCatching { p.inputStream.bufferedReader().forEachLine { Log.d(TAG, "[$exe] $it") } } }.apply { isDaemon = true }.start() }   // the stream closes when the engine is stopped: not an error
    } catch (e: Exception) { Log.e(TAG, "cannot start $exe", e); null }

    @Synchronized fun stopAI() { llama?.let { it.destroy(); runCatching { it.waitFor() } }; llama = null }

    /** A second library server on all addresses, only while sharing with nearby devices. */
    @Synchronized fun startShareKiwix(): Boolean {
        if (shareKiwix?.isAlive == true) return true
        if (zims.isEmpty()) return false
        shareKiwix = run("libkiwixserve.so", listOf("--address=0.0.0.0", "--port=$SHARE_KIWIX_PORT") + zims.map { it.absolutePath })
        return shareKiwix != null
    }
    @Synchronized fun stopShareKiwix() { shareKiwix?.destroy(); shareKiwix = null }

    @Synchronized fun stop() {
        listOfNotNull(llama, kiwix, shareKiwix).forEach { it.destroy() }
        listOfNotNull(llama, kiwix, shareKiwix).forEach { runCatching { it.waitFor() } }
        llama = null; kiwix = null; shareKiwix = null; kiwixKey = null; llamaKey = null
    }
    val shareKiwixOn get() = shareKiwix?.isAlive == true

    private fun portOpen(port: Int) = try { Socket().use { it.connect(InetSocketAddress("127.0.0.1", port), 250); true } } catch (e: Exception) { false }
    private fun llamaReady() = try {
        (URL("http://127.0.0.1:$LLAMA_PORT/health").openConnection() as HttpURLConnection).run { connectTimeout = 300; readTimeout = 600; responseCode == 200 }
    } catch (e: Exception) { false }

    fun file(name: String): File? {
        val roots = listOfNotNull(drive) + pocketDirs()
        return roots.flatMap { r -> r.listFiles()?.toList() ?: emptyList() }.firstOrNull { it.isFile && it.name.endsWith(name) }
    }

    /** The config the shared Mux screen reads (same fields as the PC launcher's mux.json). */
    /** The encrypted vault: the plugged-in drive's copy first, then the one the PC copied to this phone. */
    fun vaultFile(): File? = (listOfNotNull(drive?.let { File(it, "Vault") }) + pocketDirs())
        .firstNotNullOfOrNull { d -> d.listFiles { f -> f.isFile && f.name.endsWith(".kdbx", true) }?.firstOrNull() }

    fun config(actions: List<String>, emergency: String, title: String, extra: JSONObject = JSONObject()): String {
        val ready = llama?.isAlive == true && llamaReady()
        return JSONObject().apply {
            put("platform", "android"); put("title", title); put("emergency", emergency)
            put("drive", drive != null)
            put("llama", if (ready) "http://127.0.0.1:$LLAMA_PORT" else JSONObject.NULL)
            put("llamaLoading", !lowpower && llama?.isAlive == true && !ready)
            put("kiwix", if (kiwix?.isAlive == true && portOpen(KIWIX_PORT)) "http://127.0.0.1:$KIWIX_PORT" else JSONObject.NULL)
            put("model", tier?.name ?: JSONObject.NULL)
            put("modelId", model?.let { "${it.name}:${it.length()}" } ?: JSONObject.NULL)   // a new or updated model file gets its own safety test
            put("speed", if (drive != null && model?.startsWith(drive!!) == true) "from the drive" else "on this phone")
            put("ctx", tier?.ctx ?: 4096); put("excerpts", 2); put("aiStarted", aiStarted)
            put("safety", safety() ?: JSONObject.NULL)
            vaultFile().let { put("vaultReady", it != null); put("vaultName", it?.name ?: JSONObject.NULL); put("vaultOnDrive", it != null && drive != null && it.startsWith(drive!!)) }
            put("ram", "%.1f".format(ramGB)); put("weak", ramGB < TIERS.last().needGB); put("oldAi", pocketDirs().any { File(it, "Qwen3.5-2B-Q4_K_M.gguf").isFile }); put("canReadDrives", canReadDrives())
            put("actions", JSONArray(actions)); put("lowpower", lowpower)
            extra.keys().forEach { k -> put(k, extra.get(k)) }
        }.toString()
    }
}
