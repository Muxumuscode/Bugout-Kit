package io.github.muxumuscode.bugoutmux

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MeshRelaySpoolTest {
    @get:Rule val temp = TemporaryFolder()
    private val start = 100000L
    private val a = "aa".repeat(32)
    private val b = "bb".repeat(32)
    private val c = "cc".repeat(32)
    private fun envelope(id: String = "11".repeat(16), hops: Int = 3,
                         recipient: String = c, expiry: Long = start + 60000L) =
        MeshRelayEnvelope(id, recipient, expiry, hops, byteArrayOf(11, 22, 33))
    private fun file(name: String) = File(temp.root, "$name.db")

    @Test fun restartDuplicateConflictAndHopBudget() {
        val path = file("restart")
        val e = envelope(hops = 2)
        MeshRelaySpool.open(path).use { spool ->
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(e, a, start))
            assertEquals(MeshRelaySpool.State.QUEUED, spool.state(e.id, start))
        }
        MeshRelaySpool.open(path).use { spool ->
            assertEquals(MeshRelaySpool.Accept.DUPLICATE, spool.accept(e.copy(hopsLeft = 3), b, start + 1))
            assertEquals(MeshRelaySpool.Accept.CONFLICT, spool.accept(e.copy(recipient = b), a, start + 1))
            assertEquals(MeshRelaySpool.Accept.CONFLICT,
                spool.accept(e.copy(payload = byteArrayOf(2)), a, start + 1))
            assertEquals(MeshRelaySpool.Accept.CONFLICT,
                spool.accept(e.copy(expiresAtMs = e.expiresAtMs + 1), a, start + 1))
            assertEquals(0, spool.forRelay(a, start + 1).size)
            val outgoing = spool.forRelay(b, start + 1).single()
            assertEquals(e.id, outgoing.id)
            assertEquals(1, outgoing.hopsLeft)
            assertArrayEquals(e.payload, outgoing.payload)
            assertEquals(1, spool.forRelay(b, start + 2).single().hopsLeft) // lost link: same budget
        }
    }

    @Test fun relayAcceptanceIsNotRecipientDeliveryAndRetrySurvivesRestart() {
        val path = file("retry")
        val e = envelope()
        MeshRelaySpool.open(path).use { spool ->
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(e, a, start))
            assertFalse(spool.recordNextHopAcceptance(e.id, a, start + 1))
            assertTrue(spool.recordNextHopAcceptance(e.id, b, start + 2))
            assertEquals(MeshRelaySpool.State.RELAY_ACCEPTED, spool.state(e.id, start + 3))
            assertTrue(spool.forRelay(b, start + 3).isEmpty())
            assertEquals(2, spool.forRelay(c, start + 3).single().hopsLeft)
        }
        MeshRelaySpool.open(path).use { spool ->
            assertEquals(MeshRelaySpool.State.RELAY_ACCEPTED, spool.state(e.id, start + 4))
            assertEquals(2, spool.forRelay(b, start + MeshRelaySpool.RETRY_MS + 2).single().hopsLeft)
            assertTrue(spool.forRecipient(a, start + 4).isEmpty())
            assertTrue(spool.forRecipient(b, start + 4).isEmpty())
            assertEquals(e.id, spool.forRecipient(c, start + 4).single().id)
        }
    }

    @Test fun boundsExpiryAndZeroHops() {
        MeshRelaySpool.open(file("bounds"), capacity = 2).use { spool ->
            val e1 = envelope(hops = 0, expiry = start + 10L)
            val e2 = envelope(id = "22".repeat(16), expiry = start + 10L)
            val e3 = envelope(id = "33".repeat(16), expiry = start + 100L)
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(e1, a, start))
            assertTrue(spool.forRelay(b, start).isEmpty())
            assertFalse(spool.recordNextHopAcceptance(e1.id, b, start))
            assertEquals(0, spool.forRecipient(c, start).single().hopsLeft)
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(e2, null, start))
            assertEquals(MeshRelaySpool.Accept.LIMIT, spool.accept(e3, null, start))
            assertEquals(MeshRelaySpool.Accept.DUPLICATE, spool.accept(e2, null, start))
            assertEquals(MeshRelaySpool.Accept.EXPIRED, spool.accept(e2, null, start + 10))
            assertNull(spool.state(e1.id, start + 10))
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(e3, null, start + 10))
            assertEquals(MeshRelaySpool.Accept.INVALID, spool.accept(e3.copy(id = "bad"), null, start))
            assertEquals(MeshRelaySpool.Accept.INVALID, spool.accept(e3.copy(hopsLeft = 4), null, start))
            assertEquals(MeshRelaySpool.Accept.INVALID, spool.accept(e3.copy(payload = ByteArray(4097)), null, start))
            assertEquals(MeshRelaySpool.Accept.INVALID,
                spool.accept(e3.copy(expiresAtMs = start + MeshRelaySpool.MAX_TTL_MS + 1), null, start))
        }
    }

    @Test fun twoPeersKeepIndependentRetryWindowsAcrossRestart() {
        val path = file("alternate")
        val e = envelope()
        MeshRelaySpool.open(path).use { spool ->
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(e, null, start))
            assertTrue(spool.recordNextHopAcceptance(e.id, a, start + 1))
            assertTrue(spool.recordNextHopAcceptance(e.id, b, start + 2))
        }
        MeshRelaySpool.open(path).use { spool ->
            val boundary = start + 1 + MeshRelaySpool.RETRY_MS
            assertTrue(spool.forRelay(a, boundary - 1).isEmpty())
            assertEquals(e.id, spool.forRelay(a, boundary).single().id)
            assertTrue(spool.forRelay(b, boundary).isEmpty())
            assertEquals(e.id, spool.forRelay(b, boundary + 1).single().id)
        }
    }

    @Test fun missedMessagesPrecedeRetriesOnlyForTheSelectedPeer() {
        MeshRelaySpool.open(file("fair")).use { spool ->
            val first = envelope()
            val next = envelope(id = "22".repeat(16))
            spool.accept(first, null, start)
            spool.accept(next, null, start + 1)
            assertTrue(spool.recordNextHopAcceptance(first.id, a, start + 2))
            val later = start + 2 + MeshRelaySpool.RETRY_MS
            assertEquals(next.id, spool.forRelay(a, later, 1).single().id)
            assertEquals(first.id, spool.forRelay(b, later, 1).single().id)
            assertTrue(spool.recordNextHopAcceptance(next.id, a, later))
            assertEquals(first.id, spool.forRelay(a, later + MeshRelaySpool.RETRY_MS, 1).single().id)
        }
    }

    @Test fun evictionAndExpiryDoNotLoseMessagesOrLeakOldRetryTimes() {
        MeshRelaySpool.open(file("bounded")).use { spool ->
            val e = envelope(expiry = start + 1000)
            spool.accept(e, null, start)
            val peers = (0..MeshRelaySpool.MAX_PEERS_PER_MESSAGE).map { it.toString(16).padStart(64, '0') }
            peers.forEachIndexed { i, peer ->
                assertTrue(spool.recordNextHopAcceptance(e.id, peer, start + i))
            }
            assertEquals(e.id, spool.forRelay(peers.first(), start + 100).single().id)
            assertTrue(spool.forRelay(peers.last(), start + 100).isEmpty())
            assertEquals(MeshRelaySpool.Accept.STORED, spool.accept(envelope(), null, start + 1000))
            assertEquals(e.id, spool.forRelay(peers.last(), start + 1000).single().id)
        }
    }

    @Test fun legacyAcceptanceSurvivesUpgrade() {
        val path = file("legacy")
        val e = envelope()
        MeshRelaySpool.open(path).use { spool ->
            spool.accept(e, null, start)
            assertTrue(spool.recordNextHopAcceptance(e.id, a, start + 1))
        }
        android.database.sqlite.SQLiteDatabase.openOrCreateDatabase(path, null).use { db ->
            db.execSQL("DROP TABLE relay_retry")
        }
        MeshRelaySpool.open(path).use { spool ->
            assertTrue(spool.forRelay(a, start + 2).isEmpty())
            assertEquals(e.id, spool.forRelay(b, start + 2).single().id)
        }
    }
}
