package io.github.muxumuscode.bugoutmux

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder

/**
 * Serves the Mux screen (assets/web) on 127.0.0.1 so the page can talk to the local engines.
 * When sharing is on, a second, read-only server on the Wi-Fi/hotspot address serves only the cards and the page.
 */
class MuxHttp(private val ctx: Context, private val kbOverride: () -> File?, private val docRoots: () -> List<File>) {
    companion object { const val SHARE_PORT = 8085 }
    var port = 8090; private set
    private var server: ServerSocket? = null
    @Volatile private var shareServer: ServerSocket? = null
    @Volatile internal var mesh: MeshRoom? = null
        private set
    @Volatile var guestConfig: (String) -> String = { "{}" }
    /** Only the app's own screen knows this: other apps on the phone can reach 127.0.0.1 too, so every change needs it. */
    val token: String = java.util.UUID.randomUUID().toString().replace("-", "")
    /** The This phone screen: GET pocket = the state; POST pocket/... = actions (answered by MainActivity). */
    @Volatile var pocketApi: (String, Map<String, String>) -> String = { _, _ -> "{}" }

    fun installer(): File? {
        if (!BuildConfig.MESH_FIELD || !sharing) return null
        val info = ctx.applicationInfo
        if (!info.splitSourceDirs.isNullOrEmpty()) return null
        return File(info.sourceDir).takeIf { it.isFile && it.length() > 0 }
    }

    fun start() {
        if (!BuildConfig.MESH_FIELD) Chat.init(File(ctx.filesDir, "chat.json"))
        for (p in 8090..8099) {
            try { server = ServerSocket(p, 16, InetAddress.getByName("127.0.0.1")); port = p; break } catch (e: Exception) {}
        }
        server?.let { serve(it, guest = false) }
    }
    fun stop() { runCatching { server?.close() }; stopShare() }

    /** Returns the address other devices should open, or null if no Wi-Fi/hotspot address was found. */
    @Synchronized fun startShare(): String? = openShare(null)

    @Synchronized internal fun join(link: MeshLink): String? {
        check(!sharing)
        return openShare(link)
    }

    private fun openShare(link: MeshLink?): String? {
        if (shareServer == null && BuildConfig.MESH_FIELD) {
            Chat.freshRoom()
            mesh = MeshRoom(link)
        }
        if (shareServer == null) shareServer = runCatching { ServerSocket(SHARE_PORT, 32) }.getOrNull()?.also { serve(it, guest = true) }
        if (!sharing) { mesh = null; return null }
        val ip = lanIp()
        if (ip == null) stopShare()
        return ip?.let { "http://$it:$SHARE_PORT/" }
    }
    @Synchronized fun stopShare() { runCatching { shareServer?.close() }; shareServer = null; mesh = null; if (BuildConfig.MESH_FIELD) Chat.freshRoom() else Chat.resetPresence() }
    val sharing get() = shareServer?.isClosed == false

    private fun serve(s: ServerSocket, guest: Boolean) = Thread {
        while (!s.isClosed) {
            val c = try { s.accept() } catch (e: Exception) { if (s.isClosed) break; Thread.sleep(200); continue }   // (a passing error must not turn the page off)
            Thread { runCatching { handle(c, guest) } }.apply { isDaemon = true }.start()
        }
    }.apply { isDaemon = true }.start()

    private val types = mapOf("html" to "text/html; charset=utf-8", "htm" to "text/html; charset=utf-8", "json" to "application/json; charset=utf-8",
        "md" to "text/plain; charset=utf-8", "txt" to "text/plain; charset=utf-8", "js" to "text/javascript", "mjs" to "text/javascript",
        "css" to "text/css", "wasm" to "application/wasm", "woff2" to "font/woff2", "png" to "image/png", "svg" to "image/svg+xml", "pdf" to "application/pdf", "epub" to "application/epub+zip")
    private val guestFiles = Regex("^(index\\.html|cards\\.json|cards-es\\.json|emergency\\.json|vendor/qrcode\\.js)$")
    private val docExt = Regex("(?i).*\\.(pdf|epub|txt|md|html?)$")

    /** Documents\ and Knowledge\Books\ on the drive: the files Ask Bugout may search. */
    private fun docs(): List<Pair<File, File>> = docRoots().filter { it.isDirectory }.flatMap { r ->
        r.walkTopDown().filter { it.isFile && docExt.matches(it.name) }.map { r to it }.toList() }
        .distinctBy { (r, f) -> r.name + "/" + f.relativeTo(r).path }   // the same book on the phone and the drive: once

    internal fun handle(c: Socket, guest: Boolean, session: MeshRoom? = mesh) = c.use { sock ->
        val peer = if (guest) sock.inetAddress.hostAddress ?: "guest" else "host"
        sock.soTimeout = 5000
        val rd = sock.getInputStream().bufferedReader()
        val line = rd.readLine() ?: return
        var host = ""; var len = 0
        while (true) { val h = rd.readLine() ?: break; if (h.isEmpty()) break
            if (h.startsWith("Host:", true)) host = h.substring(5).trim().substringBefore(':')
            if (h.startsWith("Content-Length:", true)) len = h.substring(15).trim().toIntOrNull() ?: 0 }
        val method = line.substringBefore(' ')
        val target = line.split(" ").getOrElse(1) { "/" }
        require(len in 0..(if (target=="/mesh4") 12288 else 4096))
        fun readAscii(): String {
            val chars = CharArray(len)
            var pos = 0
            while (pos < len) {
                val count = rd.read(chars,pos,len-pos)
                require(count > 0)
                pos += count
            }
            return String(chars)
        }
        val query = target.substringAfter('?', "").split('&').mapNotNull { kv -> kv.split('=', limit = 2).takeIf { it.size == 2 }?.let { it[0] to URLDecoder.decode(it[1], "UTF-8") } }.toMap()
        var path = URLDecoder.decode(target.substringBefore('?'), "UTF-8").trimStart('/')
        if (path.isEmpty()) path = "index.html"
        var type: String? = null; var file: File? = null
        val mine = query["token"] == token   // the app's own page: documents are private, and other apps on the phone can reach this address
        val body: ByteArray? = when {
            path.contains("..") -> null
            !guest && host != "127.0.0.1" && host != "localhost" -> null   // a web site that points its own name at this phone
            guest && method == "GET" && target == "/Bugout-Field.apk" -> installer()?.let {
                file = it
                type = "application/vnd.android.package-archive"
                ByteArray(0)
            }
            guest && BuildConfig.MESH_FIELD && session != null && target == "/mesh4" && method == "POST" -> {
                type = types["json"]
                runCatching {
                    val req = JSONObject(String(java.util.Base64.getDecoder().decode(readAscii()),Charsets.UTF_8))
                    session.receive(peer,req).toString().toByteArray()
                }.getOrNull()
            }
            BuildConfig.MESH_FIELD && (path=="chat" || path=="presence") && (guest || session!=null) -> {
                type = types["json"]
                runCatching {
                    val active = requireNotNull(session)
                    val op = when {
                        path=="presence" && method=="POST" -> "people"
                        path=="chat" && method=="POST" -> "send"
                        path=="chat" && method=="GET" -> "read"
                        else -> error("Unsupported method")
                    }
                    active.call(op,peer,if (method=="POST") readAscii() else "{}", query["since"]?.toLongOrNull() ?: 0L)
                        .toString().toByteArray()
                }.getOrNull()
            }
            path == "presence" && method == "POST" && sharing -> {
                type = types["json"]
                val buf = CharArray(len)
                var got = 0
                while (got < len) {
                    val n = rd.read(buf, got, len - got)
                    if (n <= 0) break
                    got += n
                }
                Chat.presence(if (guest) sock.inetAddress.hostAddress ?: "guest" else "host", String(buf, 0, got)).toByteArray()
            }
            path == "chat" -> { type = types["json"]   // Nearby chat: this phone's screen and the guests share one conversation
                if (method == "POST") { val buf = CharArray(len); var got = 0
                    while (got < len) { val k = rd.read(buf, got, len - got); if (k <= 0) break; got += k }
                    Chat.post(String(buf, 0, got), if (guest) sock.inetAddress?.hostAddress ?: "guest" else "this-phone").toByteArray()
                } else Chat.get(query["since"]?.toLongOrNull() ?: 0L).toByteArray() }
            guest && path == "mux.json" -> { type = types["json"]; guestConfig(host).toByteArray() }
            guest && !guestFiles.matches(path) -> null
            !guest && path == "pocket" -> { type = types["json"]; pocketApi(path, query).toByteArray() }
            !guest && path.startsWith("pocket/") -> { type = types["txt"]
                if (method != "POST" || query["token"] != token) "no".toByteArray() else pocketApi(path, query).toByteArray() }
            path == "catalog.json" -> newerCatalog() ?: runCatching { ctx.assets.open("web/catalog.json").use { it.readBytes() } }.getOrNull()
            path == "kb.md" && kbOverride() != null -> kbOverride()!!.readBytes()   // the drive's own guide knowledge, if plugged in
            path == "docs/list" -> if (!mine) null else { type = types["json"]
                JSONArray(docs().map { (r, f) -> JSONObject().put("name", f.name).put("path", r.name + "/" + f.relativeTo(r).path).put("size", f.length()) }).toString().toByteArray() }
            path == "docs/file" -> if (!mine) null else docFile(query["p"])?.let { type = types[it.extension.lowercase()]; file = it; ByteArray(0) }   // sent in pieces below: a book can be hundreds of MB
            else -> runCatching { ctx.assets.open("web/$path").use { it.readBytes() } }.getOrNull()
        }
        val out = sock.getOutputStream()
        if (body == null) { out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray()); return }
        val t = type ?: types[path.substringAfterLast('.', "")] ?: "application/octet-stream"
        out.write("HTTP/1.1 200 OK\r\nContent-Type: $t\r\nContent-Length: ${file?.length() ?: body.size}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".toByteArray())
        file?.inputStream()?.use { it.copyTo(out, 1 shl 16) } ?: out.write(body)
        out.flush()
    }

    /** A document path from the page must be one of the listed documents. */
    fun docFile(p: String?): File? = p?.let { want -> docs().firstOrNull { (r, f) -> r.name + "/" + f.relativeTo(r).path == want }?.second }

    fun gateway(): String? = runCatching {
        val cm = ctx.getSystemService(android.net.ConnectivityManager::class.java)!!
        cm.allNetworks.filter { cm.getNetworkCapabilities(it)?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI)==true }
            .flatMap { cm.getLinkProperties(it)?.routes.orEmpty() }
            .firstOrNull { it.isDefaultRoute && it.gateway is Inet4Address && it.gateway?.isSiteLocalAddress==true }?.gateway?.hostAddress
    }.getOrNull()

    private fun lanIp(): String? = runCatching {
        NetworkInterface.getNetworkInterfaces().toList().filter { it.isUp && !it.isLoopback }
            .sortedBy { n -> if (Regex("^(ap|swlan|softap|wlan1)").containsMatchIn(n.name)) 0 else if (n.name.startsWith("wlan")) 1 else 2 }   // a hotspot first
            .flatMap { it.inetAddresses.toList() }.firstOrNull { it is Inet4Address && it.isSiteLocalAddress }?.hostAddress
    }.getOrNull()

    /** The download list Updates saved (it also carries the mesh-settings table), when it is newer than the one inside the app. */
    private fun newerCatalog(): ByteArray? = runCatching {
        val f = java.io.File(ctx.filesDir, "catalog.json"); if (!f.isFile) return null
        val shipped = org.json.JSONObject(ctx.assets.open("web/catalog.json").bufferedReader().readText()).optString("version")
        val b = f.readBytes(); if (org.json.JSONObject(String(b)).optString("version") > shipped) b else null
    }.getOrNull()
}
