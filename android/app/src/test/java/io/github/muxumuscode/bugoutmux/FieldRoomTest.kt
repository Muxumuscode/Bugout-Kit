package io.github.muxumuscode.bugoutmux

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class FieldRoomTest {
    @Test fun retryAndIsolation() {
        if (!BuildConfig.MESH_FIELD) return
        Chat.freshRoom()
        val first = JSONObject(Chat.get(0)).getString("room")
        val payload = JSONObject().put("room", first).put("requestId", "ab".repeat(16))
            .put("name", "José").put("text", "Aquí 👋").toString()
        val receipt = JSONObject(Chat.post(payload, "a")).getLong("id")
        assertEquals(receipt, JSONObject(Chat.post(payload, "a")).getLong("id"))
        val history = JSONObject(Chat.get(0)).getJSONArray("msgs")
        assertEquals(1, history.length())
        assertEquals("Aquí 👋", history.getJSONObject(0).getString("text"))
        Chat.freshRoom()
        assertTrue(JSONObject(Chat.post(payload, "a")).getBoolean("changed"))
        assertEquals(0, JSONObject(Chat.get(0)).getJSONArray("msgs").length())
    }

    @Test fun liveWifiRelay() {
        if (!BuildConfig.MESH_FIELD) return
        Chat.freshRoom()
        val http = MuxHttp(org.robolectric.RuntimeEnvironment.getApplication(), { null }, { emptyList() })
        val loop = java.net.InetAddress.getByName("127.0.0.1")
        fun listen(session: MeshRoom): java.net.ServerSocket {
            val server = java.net.ServerSocket(0,8,loop)
            kotlin.concurrent.thread(isDaemon=true) {
                while (!server.isClosed) {
                    val socket = runCatching { server.accept() }.getOrNull() ?: break
                    runCatching { http.handle(socket,true,session) }
                }
            }
            return server
        }
        fun connect(port: Int, code: String) = MeshLink.connect("test",code) { req ->
            java.net.Socket(loop,port).use { MeshLink.exchange(it,"127.0.0.1",req) }
        }
        listOf("127.0.0.1","8.8.8.8","host","10.0.0.1:80","192.168.1.256").forEach {
            assertTrue(runCatching { MeshLink.address(it) }.isFailure)
        }
        assertEquals("192.168.42.1", MeshLink.address("192.168.42.1").hostAddress)
        val a = MeshRoom()
        listen(a).use { first ->
            assertTrue(runCatching { connect(first.localPort,"000000") }.isFailure)
            val b = MeshRoom(connect(first.localPort,a.code))
            listen(b).use { second ->
                val c = MeshRoom(connect(second.localPort,b.code))
                val room = c.call("read","C","",0).getString("room")
                fun send(relay: MeshRoom, user: String, text: String) = relay.call("send",user,JSONObject()
                    .put("room",room).put("requestId",user.repeat(32)).put("name",user).put("text",text).toString(),0)
                assertTrue(send(c,"c","Aquí 👋").getBoolean("ok"))
                assertEquals(1L,send(c,"c","Aquí 👋").getLong("id"))
                assertEquals("Aquí 👋",a.call("read","A","",0).getJSONArray("msgs").getJSONObject(0).getString("text"))
                assertTrue(send(a,"a","Recibido #1").getBoolean("ok"))
                val back = c.call("read","C","",1)
                assertEquals(2,back.getInt("depth"))
                assertEquals("Recibido #1",back.getJSONArray("msgs").getJSONObject(0).getString("text"))
                b.call("people","B","""{"name":"B"}""",0)
                assertEquals(2,c.call("people","C","""{"name":"C"}""",0).getJSONArray("people").length())
                fun next(parent: MeshRoom) = MeshRoom(MeshLink.connect("test",parent.code) { parent.receive("abc",it) })
                assertTrue(runCatching { next(next(c)) }.isFailure)
                Chat.freshRoom()
                assertTrue(runCatching { send(c,"c","stale") }.isFailure)
                assertEquals(0,JSONObject(Chat.get(0)).getJSONArray("msgs").length())
                first.close()
                assertTrue(runCatching { b.call("read","B","",0) }.isFailure)
            }
        }
    }

    @Test fun interruptedLinkChecksOriginalRoomBeforeAcceptingNewSends() {
        var now = 0L
        val room = java.util.UUID.randomUUID().toString()
        val calls = mutableListOf<String>()
        var available = true
        var responseRoom = room
        var depth = 0
        val link = MeshLink.connect("test", "123456", { now }) { request ->
            calls.add(request.getString("op"))
            if (!available) throw java.io.IOException("offline")
            JSONObject().put("room", responseRoom).put("depth", depth)
        }
        fun attempt(op: String) = runCatching { link.forward(op, "client", "{}", 0) }.isSuccess
        available = false
        assertFalse(attempt("send"))
        for (delay in listOf(1000L, 2000L, 4000L, 8000L, 8000L)) {
            val count = calls.size
            now += delay - 1
            assertFalse(attempt("read"))
            now++
            assertFalse(attempt("people"))
            assertFalse(attempt("send"))
            assertEquals(count, calls.size)
            assertFalse(attempt("read"))
            assertEquals(count + 1, calls.size)
        }
        available = true
        responseRoom = java.util.UUID.randomUUID().toString()
        now += 8000
        assertFalse(attempt("read"))
        assertFalse(attempt("send"))
        responseRoom = room
        depth = 1
        now += 8000
        assertFalse(attempt("read"))
        depth = 0
        now += 8000
        assertTrue(attempt("read"))
        assertEquals(1, calls.count { it == "send" })
        assertTrue(attempt("send"))
        available = false
        assertFalse(attempt("read"))
        available = true
        now += 1000
        assertTrue(attempt("read"))
    }

    @Test fun staleSuccessCannotReopenLinkAndOnlyOneGuestProbes() {
        val room = java.util.UUID.randomUUID().toString()
        var now = 0L
        var reads = 0
        lateinit var link: MeshLink
        fun readRoom() = link.forward("read", "guest", "", 0)
        link = MeshLink.connect("test", "123456", { now }) { request ->
            if (request.getString("op") == "read") {
                // Nested calls model a second guest completing while the first is in flight.
                when (++reads) {
                    1 -> assertTrue(runCatching { readRoom() }.isFailure)
                    2 -> throw java.io.IOException("link dropped")
                    3 -> assertTrue(runCatching { readRoom() }.isFailure)
                    else -> error("unexpected transport call")
                }
            }
            JSONObject().put("room", room).put("depth", 0)
        }
        readRoom()
        assertTrue(runCatching { readRoom() }.isFailure)
        assertEquals(2, reads)
        now = 1000
        readRoom()
        assertEquals(3, reads)
        assertEquals(room, link.forward("people", "guest", "{}", 0).getString("room"))
    }
}
