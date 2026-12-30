package io.github.muxumuscode.bugoutmux

import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Nearby chat: short text messages for everyone on this phone's Wi-Fi or hotspot while sharing is on.
 * Kept in memory and in the app's files (last 300). The same store answers this phone's own screen and the guests.
 */
object Chat {
    private val msgs = ArrayList<JSONObject>()
    private val last = HashMap<String, Long>()
    private var next = 1L
    private val participants = mutableMapOf<String, Pair<String, Long>>()

    @Synchronized fun resetPresence() = participants.clear()

    // One unverified display name per network address. No addresses leave the host.
    @Synchronized fun presence(who: String, body: String): String {
        val now = android.os.SystemClock.elapsedRealtime()
        participants.entries.removeAll { now - it.value.second >= 18000L }
        val name = runCatching { JSONObject(body).getString("name").trim().take(24) }.getOrDefault("")
        if (name.isBlank()) participants.remove(who)
        else if (participants.size < 100 || who in participants) participants[who] = name to now
        return JSONObject().put("people", JSONArray(participants.values.map { it.first })).toString()
    }

    private var file: File? = null

    @Synchronized fun init(f: File) {
        if (file != null) return
        file = f
        runCatching { JSONArray(f.readText()).let { a -> for (i in 0 until a.length()) msgs += a.getJSONObject(i) } }
        next = (msgs.maxOfOrNull { it.optLong("id") } ?: 0L) + 1
    }

    @Synchronized fun get(since: Long): String =
        JSONObject().put("msgs", JSONArray(msgs.filter { it.optLong("id") > since })).put("next", next).toString()

    @Synchronized fun post(body: String, who: String): String {
        val m = runCatching { JSONObject(body) }.getOrNull() ?: return """{"ok":false}"""
        val text = m.optString("text").replace("\r", "").trim().take(500)
        if (text.isEmpty()) return """{"ok":false}"""
        val name = m.optString("name").replace(Regex("[\\r\\n\\t]"), " ").trim().take(24).ifEmpty { "?" }
        val now = System.currentTimeMillis()
        if (now - (last[who] ?: 0L) < 800) return """{"ok":false,"slow":true}"""
        last[who] = now
        msgs += JSONObject().put("id", next++).put("name", name).put("text", text).put("t", now)
        while (msgs.size > 300) msgs.removeAt(0)
        file?.let { f -> runCatching { f.writeText(JSONArray(msgs).toString()) } }
        return """{"ok":true}"""
    }
}
