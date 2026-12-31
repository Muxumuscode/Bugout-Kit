package io.github.muxumuscode.bugoutmux

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import java.io.Closeable
import java.io.File

/** Opaque data supplied by a future authenticated/encrypted protocol. No crypto is performed here. */
internal data class MeshRelayEnvelope(
    val id: String,
    val recipient: String,
    val expiresAtMs: Long,
    val hopsLeft: Int,
    val payload: ByteArray
)

/**
 * Bounded, transaction-backed storage for the field experiment. A relay's acceptance
 * is not delivery. No public chat data, network traffic, routing or verified recipient
 * receipts are implemented by this class.
 */
internal class MeshRelaySpool private constructor(
    private val db: SQLiteDatabase,
    private val capacity: Int
) : Closeable {
    enum class Accept { STORED, DUPLICATE, CONFLICT, EXPIRED, LIMIT, INVALID }
    enum class State { QUEUED, RELAY_ACCEPTED }
    private data class Entry(val envelope: MeshRelayEnvelope, val acceptedPeer: String?)

    companion object {
        const val MAX_PAYLOAD = 4096
        const val MAX_HOPS = 3
        const val MAX_CAPACITY = 256
        const val MAX_TTL_MS = 24 * 60 * 60 * 1000L
        const val RETRY_MS = 5000L
        const val MAX_BATCH = 16
        const val MAX_PEERS_PER_MESSAGE = 16
        private val ID = Regex("[0-9a-f]{32}")
        private val PEER = Regex("[0-9a-f]{64}")
        private const val TABLE = "envelope"
        private val COLUMNS = arrayOf("id", "recipient", "expires_ms", "hops_left", "payload", "last_peer")

        internal fun open(file: File, capacity: Int = MAX_CAPACITY): MeshRelaySpool {
            require(capacity in 1..MAX_CAPACITY)
            val parent = requireNotNull(file.parentFile)
            check(parent.isDirectory || parent.mkdirs()) { "Cannot create relay storage" }
            val db = SQLiteDatabase.openOrCreateDatabase(file, null)
            try {
                db.execSQL("""CREATE TABLE IF NOT EXISTS envelope (
                    id TEXT PRIMARY KEY NOT NULL,
                    recipient TEXT NOT NULL,
                    expires_ms INTEGER NOT NULL,
                    hops_left INTEGER NOT NULL,
                    payload BLOB NOT NULL,
                    source_peer TEXT,
                    received_ms INTEGER NOT NULL,
                    last_peer TEXT,
                    last_accept_ms INTEGER NOT NULL DEFAULT 0
                )""")
                db.execSQL("CREATE INDEX IF NOT EXISTS envelope_expiry ON envelope(expires_ms)")
                db.execSQL("""CREATE TABLE IF NOT EXISTS relay_retry (
                    envelope_id TEXT NOT NULL,
                    peer TEXT NOT NULL,
                    accepted_ms INTEGER NOT NULL,
                    PRIMARY KEY (envelope_id, peer)
                )""")
                // Older stores retained only the most recent peer. Safe to repeat on reopen.
                db.execSQL("""INSERT OR IGNORE INTO relay_retry (envelope_id, peer, accepted_ms)
                    SELECT id, last_peer, last_accept_ms FROM envelope WHERE last_peer IS NOT NULL""")
                return MeshRelaySpool(db, capacity)
            } catch (failure: Throwable) {
                db.close()
                throw failure
            }
        }

        fun forApp(context: Context): MeshRelaySpool {
            check(BuildConfig.MESH_FIELD) { "Relay experiments are field-only" }
            return open(File(context.noBackupFilesDir, "mesh-relay-spool-v1.db"))
        }

        private fun entry(c: Cursor) = Entry(MeshRelayEnvelope(
            c.getString(0), c.getString(1), c.getLong(2), c.getInt(3), c.getBlob(4)
        ), if (c.isNull(5)) null else c.getString(5))
    }

    private inline fun <T> transaction(action: () -> T): T {
        db.beginTransaction()
        try {
            val result = action()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    private fun purge(nowMs: Long) {
        require(nowMs > 0)
        db.execSQL("""DELETE FROM relay_retry WHERE envelope_id IN
            (SELECT id FROM envelope WHERE expires_ms <= ?)""", arrayOf(nowMs))
        db.delete(TABLE, "expires_ms <= ?", arrayOf(nowMs.toString()))
    }

    private fun find(id: String): Entry? =
        db.query(TABLE, COLUMNS, "id = ?", arrayOf(id), null, null, null).use { c ->
            if (c.moveToFirst()) entry(c) else null
        }

    /**
     * Only call after future protocol validation/authentication. In particular the
     * caller must bind recipient, ID, expiry and body to authenticated metadata.
     * This storage layer alone cannot distinguish ciphertext from plaintext.
     */
    @Synchronized fun accept(envelope: MeshRelayEnvelope, sourcePeer: String?, nowMs: Long): Accept {
        require(nowMs > 0)
        if (!ID.matches(envelope.id) || !PEER.matches(envelope.recipient) ||
            (sourcePeer != null && !PEER.matches(sourcePeer)) || envelope.hopsLeft !in 0..MAX_HOPS ||
            envelope.payload.size !in 1..MAX_PAYLOAD) return Accept.INVALID
        if (envelope.expiresAtMs <= nowMs) return Accept.EXPIRED
        if (envelope.expiresAtMs - nowMs > MAX_TTL_MS) return Accept.INVALID
        return transaction {
            purge(nowMs)
            val old = find(envelope.id)?.envelope
            if (old != null) {
                // A duplicate must not increase hops or overwrite the original immutable data.
                return@transaction if (old.recipient == envelope.recipient &&
                    old.expiresAtMs == envelope.expiresAtMs && old.payload.contentEquals(envelope.payload))
                    Accept.DUPLICATE else Accept.CONFLICT
            }
            val count = db.rawQuery("SELECT COUNT(*) FROM envelope", null).use { c ->
                check(c.moveToFirst()); c.getInt(0)
            }
            if (count >= capacity) return@transaction Accept.LIMIT
            val values = ContentValues().apply {
                put("id", envelope.id)
                put("recipient", envelope.recipient)
                put("expires_ms", envelope.expiresAtMs)
                put("hops_left", envelope.hopsLeft)
                put("payload", envelope.payload)
                if (sourcePeer == null) putNull("source_peer") else put("source_peer", sourcePeer)
                put("received_ms", nowMs)
            }
            db.insertOrThrow(TABLE, null, values)
            Accept.STORED
        }
    }

    /**
     * Candidate selection only; transport must choose an authorized peer/route.
     * Decrement in the outgoing copy. A lost link or restart cannot consume
     * the stored hop budget or erase the pending envelope.
     */
    @Synchronized fun forRelay(peer: String, nowMs: Long, limit: Int = MAX_BATCH): List<MeshRelayEnvelope> {
        require(PEER.matches(peer) && limit in 1..MAX_BATCH)
        return transaction {
            purge(nowMs)
            // Only this peer's history affects ordering. Never let an old accepted
            // batch monopolize the next window after a long disconnection.
            db.rawQuery("""SELECT e.id, e.recipient, e.expires_ms, e.hops_left, e.payload, e.last_peer
                FROM envelope e LEFT JOIN relay_retry r ON r.envelope_id = e.id AND r.peer = ?
                WHERE e.hops_left > 0 AND (e.source_peer IS NULL OR e.source_peer != ?)
                AND (r.accepted_ms IS NULL OR r.accepted_ms <= ?)
                ORDER BY r.accepted_ms ASC, e.received_ms ASC, e.id ASC LIMIT ?""",
                arrayOf(peer, peer, (nowMs - RETRY_MS).coerceAtLeast(0).toString(), limit.toString())).use { c ->
                buildList {
                    while (c.moveToNext()) {
                        val e = entry(c).envelope
                        add(e.copy(hopsLeft = e.hopsLeft - 1))
                    }
                }
            }
        }
    }

    /** Not a read receipt or delivery proof. Retains the record until expiry for retry/dedup. */
    @Synchronized fun recordNextHopAcceptance(id: String, peer: String, nowMs: Long): Boolean {
        require(ID.matches(id) && PEER.matches(peer))
        return transaction {
            purge(nowMs)
            val values = ContentValues().apply {
                put("last_peer", peer)
                put("last_accept_ms", nowMs)
            }
            if (db.update(TABLE, values, "id = ? AND hops_left > 0 AND (source_peer IS NULL OR source_peer != ?)",
                    arrayOf(id, peer)) != 1) return@transaction false
            db.execSQL("""INSERT OR REPLACE INTO relay_retry (envelope_id, peer, accepted_ms)
                VALUES (?, ?, ?)""", arrayOf(id, peer, nowMs))
            // Always keep the peer just recorded, even on ties or clock rollback.
            db.execSQL("""DELETE FROM relay_retry WHERE envelope_id = ? AND peer IN (
                SELECT peer FROM relay_retry WHERE envelope_id = ? AND peer != ?
                ORDER BY accepted_ms DESC, peer ASC LIMIT -1 OFFSET ?
            )""", arrayOf(id, id, peer, MAX_PEERS_PER_MESSAGE - 1))
            true
        }
    }

    /** Local inbox candidates (caller must supply the authenticated local device identity). */
    @Synchronized fun forRecipient(recipient: String, nowMs: Long, limit: Int = MAX_BATCH): List<MeshRelayEnvelope> {
        require(PEER.matches(recipient) && limit in 1..MAX_BATCH)
        return transaction {
            purge(nowMs)
            db.query(TABLE, COLUMNS, "recipient = ?", arrayOf(recipient), null, null,
                "received_ms ASC, id ASC", limit.toString()).use { c ->
                buildList { while (c.moveToNext()) add(entry(c).envelope) }
            }
        }
    }

    @Synchronized fun state(id: String, nowMs: Long): State? {
        require(ID.matches(id))
        return transaction {
            purge(nowMs)
            find(id)?.let { if (it.acceptedPeer == null) State.QUEUED else State.RELAY_ACCEPTED }
        }
    }

    @Synchronized override fun close() { db.close() }
}
