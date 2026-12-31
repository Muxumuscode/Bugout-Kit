package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import org.json.JSONObject
import java.net.*
import java.util.Base64
import java.util.UUID

/** One parent per relay. Only the three public room operations can cross a link. */
internal class MeshLink private constructor(val ip: String, val room: String, val depth: Int,
    private val code: String, private val clock: () -> Long, private val transport: (JSONObject) -> JSONObject) {
    // All browser guests share one parent. Never hold this lock during network I/O.
    private var generation = 0L
    private var delayMs = 0L
    private var retryAt = 0L
    private var probing = false

    @Synchronized private fun begin(action: String): Long {
        if (delayMs != 0L) {
            check(action == "read" && !probing && clock() >= retryAt) { "Relay awaiting room check" }
            probing = true
        }
        return generation
    }

    @Synchronized private fun complete(ticket: Long, success: Boolean) {
        // An older request cannot clear a newer failure or undo a successful probe.
        if (ticket != generation) return
        if (success && !probing) return
        generation++
        probing = false
        delayMs = if (success) 0L else if (delayMs == 0L) 1000L else minOf(8000L, delayMs * 2)
        retryAt = clock() + delayMs
    }

    fun forward(action: String, client: String, body: String, since: Long): JSONObject {
        val request = JSONObject().put("op", action).put("client", client)
            .put("code", code).put("room",room).put("depth",depth-1).put("since",since)
        if (action != "read") request.put("data", JSONObject(body))
        val ticket = begin(action)
        var success = false
        try {
            val result = transport(request)
            check(result.getString("room") == room && result.getInt("depth") == depth-1)
            success = true
            return result.put("depth", depth)
        } finally {
            complete(ticket, success)
        }
    }

    companion object {
        const val LIMIT = 3

        fun connect(ip: String, code: String,
                    clock: () -> Long = { android.os.SystemClock.elapsedRealtime() },
                    transport: (JSONObject) -> JSONObject): MeshLink {
            require(code.matches(Regex("[0-9]{6}")))
            val hello = transport(JSONObject().put("op","join").put("code",code))
            val room = UUID.fromString(hello.getString("room")).toString()
            val depth = hello.getInt("depth")
            require(depth in 0 until LIMIT)
            return MeshLink(ip,room,depth+1,code,clock,transport)
        }

        fun address(ip: String): InetAddress {
            val parts = ip.split('.')
            require(parts.size == 4 && parts.all { it.length in 1..3 && (it.toIntOrNull() ?: -1) in 0..255 && it.toInt().toString()==it })
            return InetAddress.getByAddress(parts.map { it.toInt().toByte() }.toByteArray()).also { require(it.isSiteLocalAddress) }
        }

        // Bind to a directly attached Wi-Fi network, including a hotspot without internet.
        // No DNS, redirects, arbitrary ports, cellular fallback or default-network proxy.
        internal fun sameSubnet(a: ByteArray, b: ByteArray, bits: Int): Boolean =
            bits in 1..32 && (0 until bits).all { i ->
                ((a[i/8].toInt() xor b[i/8].toInt()) and (128 shr (i%8))) == 0
            }

        fun wifi(ctx: Context, ip: String, code: String): MeshLink {
            val addr = address(ip)
            val cm = ctx.getSystemService(ConnectivityManager::class.java)!!
            return connect(ip,code) { request ->
                val net = cm.allNetworks.first { n ->
                    cm.getNetworkCapabilities(n)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)==true &&
                        cm.getLinkProperties(n)?.linkAddresses?.any {
                            it.address is Inet4Address && it.address != addr &&
                                sameSubnet(it.address.address,addr.address,it.prefixLength)
                        } == true
                }
                net.socketFactory.createSocket().use {
                    it.connect(InetSocketAddress(addr, MuxHttp.SHARE_PORT), 1800)
                    exchange(it,ip,request)
                }
            }
        }

        fun exchange(socket: Socket, host: String, request: JSONObject): JSONObject {
            socket.soTimeout = 4000
            val payload = Base64.getEncoder().encode(request.toString().toByteArray())
            require(payload.size <= 12288)
            socket.getOutputStream().apply {
                write(("POST /mesh4 HTTP/1.1\r\nHost: "+host+":8085\r\nContent-Length: "+payload.size+
                    "\r\nContent-Type: application/octet-stream\r\nConnection: close\r\n\r\n").toByteArray())
                write(payload); flush()
            }
            val input = socket.getInputStream().buffered()
            val header = StringBuilder()
            while (!header.endsWith("\r\n\r\n")) {
                val b = input.read()
                require(b >= 0 && header.length < 2048)
                header.append(b.toChar())
            }
            require(header.startsWith("HTTP/1.1 200 "))
            val size = header.lines().first { it.startsWith("Content-Length:",true) }.substringAfter(':').trim().toInt()
            require(size in 2..2097152)
            val bytes = ByteArray(size)
            java.io.DataInputStream(input).readFully(bytes)
            return JSONObject(String(bytes,Charsets.UTF_8))
        }
    }
}

internal class MeshRoom(val parent: MeshLink? = null) {
    val code = java.security.SecureRandom().nextInt(900000).plus(100000).toString()
    val depth = parent?.depth ?: 0
    private val room = parent?.room ?: Chat.roomId()
    private val salt = UUID.randomUUID().toString()
    private val slots = java.util.concurrent.Semaphore(16)

    fun call(op: String, who: String, data: String, since: Long): JSONObject {
        require(op in listOf("read","send","people"))
        if (parent != null) {
            check(slots.tryAcquire())
            try {
                val client = UUID.nameUUIDFromBytes((salt+who).toByteArray()).toString()
                return parent.forward(op,client,data,since)
            } finally { slots.release() }
        }
        return synchronized(Chat) {
            check(room == Chat.roomId())
            val response = when(op) {
                "read" -> Chat.get(since)
                "send" -> Chat.post(data,who)
                else -> Chat.presence(who,data)
            }
            JSONObject(response).put("room",room).put("depth",0)
        }
    }

    fun receive(peer: String, request: JSONObject): JSONObject {
        require(request.getString("code")==code)
        val op = request.getString("op")
        if (op=="join") return JSONObject().put("room",room).put("depth",depth)
        require(request.getInt("depth")==depth && request.getString("room")==room)
        val client = UUID.fromString(request.getString("client"))
        return call(op,"$peer/$client",request.optJSONObject("data")?.toString() ?: "{}",request.optLong("since"))
    }
}
