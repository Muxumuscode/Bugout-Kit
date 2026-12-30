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
}
