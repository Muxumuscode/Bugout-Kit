package io.github.muxumuscode.bugoutmux

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MeshSealedMessageTest {
    @get:Rule val temp = TemporaryFolder()
    private val now = 100000L
    private val codec = MeshSealedMessage
    private class Device {
        private fun generate() = KeyPairGenerator.getInstance("EC").apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()
        val signing = generate()
        val encryption = generate()
        val identity = MeshIdentityCard.fromKey(signing.public)
        val binding = MeshSealedMessage.bind(signing, MeshIdentityCard.fromKey(encryption.public))
    }
    private val a = Device()
    private val b = Device()
    private val c = Device()
    private val text = "En camino | aqu\u00ed \uD83D\uDC4B\nsegunda l\u00ednea"
    private fun send() = codec.seal(a.signing, b.identity, b.binding, text, now, now + 60000)
    private fun read(e: MeshRelayEnvelope) =
        codec.open(e, a.identity, b.identity, b.binding, b.encryption, now + 1)

    @Test fun offlineRoundTripAndReplyAcrossRestart() {
        val e = send()
        assertFalse(e.payload.decodeToString().contains(text))
        assertNotEquals(e.id, send().id)
        val file = java.io.File(temp.root, "messages.db")
        MeshRelaySpool.open(file).use {
            assertEquals(MeshRelaySpool.Accept.STORED, it.accept(e, a.identity.fingerprint, now))
        }
        MeshRelaySpool.open(file).use {
            assertEquals(MeshRelaySpool.Accept.DUPLICATE, it.accept(e, a.identity.fingerprint, now + 1))
            assertTrue(it.forRecipient(c.identity.fingerprint, now + 1).isEmpty())
            val relayed = it.forRelay(b.identity.fingerprint, now + 1).single()
            assertEquals(e.hopsLeft - 1, relayed.hopsLeft)
            assertEquals(text, read(relayed))
            assertEquals(text, read(it.forRecipient(b.identity.fingerprint, now + 1).single()))
        }
        val reply = codec.seal(b.signing, a.identity, a.binding, "OK", now, now + 60000)
        assertEquals("OK", codec.open(reply, b.identity, a.identity, a.binding, a.encryption, now + 1))
    }

    @Test fun requiresIndependentIdentityAndBoundKeys() {
        val e = send()
        assertThrows(Exception::class.java) { codec.bind(b.signing, b.identity) }
        assertThrows(Exception::class.java) { codec.seal(a.signing, b.identity, c.binding, text, now, now + 5) }
        assertThrows(Exception::class.java) { codec.open(e, c.identity, b.identity, b.binding, b.encryption, now) }
        assertThrows(Exception::class.java) { codec.open(e, a.identity, b.identity, b.binding, c.encryption, now) }
        assertThrows(Exception::class.java) { codec.open(e, a.identity, c.identity, c.binding, c.encryption, now) }
    }

    @Test fun rejectsChangedMetadataPayloadAndExpiry() {
        val e = send()
        assertThrows(Exception::class.java) { read(e.copy(id = "00".repeat(16))) }
        assertThrows(Exception::class.java) { read(e.copy(recipient = c.identity.fingerprint)) }
        assertThrows(Exception::class.java) { read(e.copy(expiresAtMs = e.expiresAtMs + 1)) }
        val bytes = e.payload.clone()
        val mid = bytes.size / 2
        bytes[mid] = if (bytes[mid] == 65.toByte()) 66 else 65
        assertThrows(Exception::class.java) { read(e.copy(payload = bytes)) }
        assertThrows(Exception::class.java) { codec.open(e, a.identity, b.identity, b.binding, b.encryption, e.expiresAtMs) }
        assertThrows(Exception::class.java) { codec.seal(a.signing, b.identity, b.binding, "a".repeat(1401), now, now + 5) }
    }
}
