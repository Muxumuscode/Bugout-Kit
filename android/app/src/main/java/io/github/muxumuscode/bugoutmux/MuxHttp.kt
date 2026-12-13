package io.github.muxumuscode.bugoutmux

import android.content.Context
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder

/** Serves the Mux screen (assets/web) on 127.0.0.1 so the page can talk to the local engines. */
class MuxHttp(private val ctx: Context, private val kbOverride: () -> File?) {
    var port = 8090; private set
    private var server: ServerSocket? = null

    fun start() {
        for (p in 8090..8099) {
            try { server = ServerSocket(p, 16, InetAddress.getByName("127.0.0.1")); port = p; break } catch (e: Exception) {}
        }
        val s = server ?: return
        Thread {
            while (!s.isClosed) {
                val c = try { s.accept() } catch (e: Exception) { break }
                Thread { handle(c) }.apply { isDaemon = true }.start()
            }
        }.apply { isDaemon = true }.start()
    }
    fun stop() { runCatching { server?.close() } }

    private val types = mapOf("html" to "text/html; charset=utf-8", "json" to "application/json; charset=utf-8",
        "md" to "text/plain; charset=utf-8", "js" to "text/javascript", "css" to "text/css", "png" to "image/png", "svg" to "image/svg+xml")

    private fun handle(c: Socket) = c.use { sock ->
        val line = sock.getInputStream().bufferedReader().readLine() ?: return
        var path = URLDecoder.decode(line.split(" ").getOrElse(1) { "/" }.substringBefore('?'), "UTF-8").trimStart('/')
        if (path.isEmpty()) path = "index.html"
        val body: ByteArray? = when {
            path.contains("..") -> null
            path == "kb.md" && kbOverride() != null -> kbOverride()!!.readBytes()   // the drive's own guide knowledge, if plugged in
            else -> runCatching { ctx.assets.open("web/$path").use { it.readBytes() } }.getOrNull()
        }
        val out = sock.getOutputStream()
        if (body == null) { out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray()); return }
        val type = types[path.substringAfterLast('.', "")] ?: "application/octet-stream"
        out.write("HTTP/1.1 200 OK\r\nContent-Type: $type\r\nContent-Length: ${body.size}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".toByteArray())
        out.write(body); out.flush()
    }
}
