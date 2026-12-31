package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.io.FileNotFoundException

/** Stores only explicitly verified public contact keys, independently of chat names or addresses. */
internal class MeshContactPins(private val directory: File) {
    enum class Result { PINNED, ALREADY_PINNED, FINGERPRINT_MISMATCH, KEY_CHANGED }

    companion object {
        private val CONTACT_ID = Regex("[0-9a-f]{32}")
        // All stores in this single-process app share a lock; AtomicFile alone is not a lock.
        private val LOCK = Any()
        fun forApp(context: Context): MeshContactPins {
            check(BuildConfig.MESH_FIELD) { "Contact experiments are field-only" }
            return MeshContactPins(File(context.noBackupFilesDir, "mesh-contact-pins-v1"))
        }
    }

    private fun file(contactId: String): File {
        require(CONTACT_ID.matches(contactId)) { "Invalid local contact ID" }
        return File(directory, "$contactId.card")
    }

    private fun read(file: File): MeshIdentityCard? {
        val atomic = AtomicFile(file)
        return try {
            atomic.openRead().use { input ->
                require(input.channel.size() in 1L..256L) { "Invalid pinned identity size" }
                MeshIdentityCard.parse(String(input.readBytes(), Charsets.US_ASCII))
            }
        } catch (e: FileNotFoundException) {
            // Missing is different from corrupt or inaccessible. Never overwrite a broken pin.
            if ((directory.exists() && (!directory.isDirectory || !directory.canRead())) ||
                file.exists() || File(file.path + ".bak").exists() || File(file.path + ".new").exists()) throw e
            null
        }
    }

    fun find(contactId: String): MeshIdentityCard? = synchronized(LOCK) { read(file(contactId)) }

    /**
     * Caller must obtain confirmedFingerprint from explicit out-of-band verification,
     * never silently copy it from the received card. Key changes are rejected here:
     * a separate, explicit re-verification flow is future work.
     */
    fun verifyAndPin(contactId: String, receivedCard: String, confirmedFingerprint: String): Result = synchronized(LOCK) {
        val target = file(contactId)
        val card = MeshIdentityCard.parse(receivedCard)
        if (!card.matchesFingerprint(confirmedFingerprint)) return@synchronized Result.FINGERPRINT_MISMATCH
        val previous = read(target)
        if (previous != null) {
            return@synchronized if (previous.encoded == card.encoded) Result.ALREADY_PINNED else Result.KEY_CHANGED
        }
        check(directory.isDirectory || directory.mkdirs()) { "Cannot create contact storage" }
        val atomic = AtomicFile(target)
        val out = atomic.startWrite()
        try {
            out.write(card.encoded.toByteArray(Charsets.US_ASCII))
            atomic.finishWrite(out)
        } catch (e: Exception) {
            atomic.failWrite(out)
            throw e
        }
        check(read(target)?.encoded == card.encoded) { "Contact pin was not saved" }
        Result.PINNED
    }
}
