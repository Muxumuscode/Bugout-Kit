package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.security.MessageDigest
import java.text.Normalizer
import java.util.Locale

/** Local nicknames only. Neither names nor pinned keys are exposed through HTTP. */
internal class MeshContactDirectory(
    private val directory: File,
    private val pins: MeshContactPins,
    private val capacity: Int = 100
) {
    data class Contact(val id: String, val name: String, val card: MeshIdentityCard)
    enum class Result { SAVED, ALREADY_SAVED, FINGERPRINT_MISMATCH, KEY_CHANGED, SELF, DUPLICATE_KEY, FULL }

    companion object {
        private val LOCK = Any()
        private val LABEL_FILE = Regex("([0-9a-f]{32})\\.label(?:\\.bak)?")
        fun forApp(context: Context) = MeshContactDirectory(
            File(context.noBackupFilesDir, "mesh-contact-labels-v1"), MeshContactPins.forApp(context))

        private fun name(raw: String): String {
            val normalized = Normalizer.normalize(raw.trim(), Normalizer.Form.NFC)
            require(normalized.length in 1..40 && normalized.none {
                Character.isISOControl(it) || Character.getType(it) == Character.FORMAT.toInt()
            }) { "Use a unique nickname of 1–40 characters" }
            return normalized
        }

        private fun id(name: String): String = MessageDigest.getInstance("SHA-256")
            .digest(name.lowercase(Locale.ROOT).toByteArray(Charsets.UTF_8))
            .take(16).joinToString("") { "%02x".format(Locale.ROOT, it.toInt() and 255) }
    }

    fun list(): List<Contact> = synchronized(LOCK) {
        if (!directory.exists()) return@synchronized emptyList()
        val files = directory.listFiles() ?: error("Cannot read contact labels")
        val ids = files.mapNotNull { LABEL_FILE.matchEntire(it.name)?.groupValues?.get(1) }.distinct()
        check(ids.size <= capacity) { "Contact limit exceeded" }
        ids.map { key ->
            val label = AtomicFile(File(directory, "$key.label")).openRead().use { input ->
                require(input.channel.size() in 1L..160L) { "Invalid contact label" }
                name(String(input.readBytes(), Charsets.UTF_8))
            }
            check(id(label) == key) { "Invalid contact label" }
            Contact(key, label, pins.find(key) ?: error("Missing contact pin"))
        }.sortedBy { it.name.lowercase(Locale.ROOT) }
    }

    /** The fingerprint must be independently compared by the person, not derived from their pasted card. */
    fun save(rawName: String, rawCard: String, confirmedFingerprint: String, own: MeshIdentityCard): Result = synchronized(LOCK) {
        val label = name(rawName)
        val key = id(label)
        val card = MeshIdentityCard.parse(rawCard.trim())
        if (!card.matchesFingerprint(confirmedFingerprint)) return@synchronized Result.FINGERPRINT_MISMATCH
        if (card.encoded == own.encoded) return@synchronized Result.SELF
        val saved = list()
        val existing = saved.firstOrNull { it.id == key }
        if (existing != null && existing.card.encoded != card.encoded) return@synchronized Result.KEY_CHANGED
        if (saved.any { it.id != key && it.card.encoded == card.encoded }) return@synchronized Result.DUPLICATE_KEY
        if (existing != null) return@synchronized Result.ALREADY_SAVED
        if (saved.size >= capacity) return@synchronized Result.FULL
        when (pins.verifyAndPin(key, card.encoded, confirmedFingerprint)) {
            MeshContactPins.Result.KEY_CHANGED -> return@synchronized Result.KEY_CHANGED
            MeshContactPins.Result.FINGERPRINT_MISMATCH -> return@synchronized Result.FINGERPRINT_MISMATCH
            else -> Unit
        }
        // Pin first; if the label write fails, retrying the same nickname can recover
        // it, but never replace that pin with another key.
        check(directory.isDirectory || directory.mkdirs()) { "Cannot create contact directory" }
        val atomic = AtomicFile(File(directory, "$key.label"))
        val out = atomic.startWrite()
        try {
            out.write(label.toByteArray(Charsets.UTF_8))
            atomic.finishWrite(out)
        } catch (e: Exception) {
            atomic.failWrite(out)
            throw e
        }
        check(list().any { it.id == key && it.card.encoded == card.encoded }) { "Contact not saved" }
        Result.SAVED
    }
}
