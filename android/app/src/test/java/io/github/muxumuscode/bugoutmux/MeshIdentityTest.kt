package io.github.muxumuscode.bugoutmux

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MeshIdentityTest {
    @get:Rule val temp = TemporaryFolder()
    private val contact = "ab".repeat(16)
    private fun pair(curve: String = "secp256r1") = KeyPairGenerator.getInstance("EC").run {
        initialize(ECGenParameterSpec(curve))
        generateKeyPair()
    }
    private fun card() = MeshIdentityCard.fromKey(pair().public)

    @Test fun identityCardCanonicalAndFingerprint() {
        val a = card()
        val parsed = MeshIdentityCard.parse(a.encoded)
        assertEquals(a.encoded, parsed.encoded)
        assertEquals(a.fingerprint, parsed.fingerprint)
        assertTrue(a.fingerprint.matches(Regex("[a-f0-9]{64}")))
        assertTrue(a.matchesFingerprint(a.fingerprint.chunked(4).joinToString(" ").uppercase()))
        assertFalse(a.matchesFingerprint(a.fingerprint.take(16)))
        assertFalse(a.matchesFingerprint(card().fingerprint))
        for (bad in listOf("", a.encoded + "=", " " + a.encoded, a.encoded.replace(":v1:", ":v2:"),
            a.encoded.dropLast(3), a.encoded + "a", "bugout-mesh-id:v1:" + "a".repeat(400))) {
            assertThrows(Exception::class.java) { MeshIdentityCard.parse(bad) }
        }
        assertThrows(IllegalArgumentException::class.java) { MeshIdentityCard.fromKey(pair("secp384r1").public) }
    }

    @Test fun proofRejectsWrongIdentityChallengeAndMalformedSignature() {
        val a = pair()
        val identityA = MeshIdentityCard.fromKey(a.public)
        val identityB = card()
        val nonce = ByteArray(32) { 7 }
        val proof = MeshIdentityProof.sign(a.private, identityA, nonce)
        assertTrue(MeshIdentityProof.verify(identityA, nonce, proof))
        assertFalse(MeshIdentityProof.verify(identityB, nonce, proof))
        assertFalse(MeshIdentityProof.verify(identityA, ByteArray(32) { 8 }, proof))
        assertFalse(MeshIdentityProof.verify(identityA, ByteArray(31), proof))
        val tampered = proof.clone().also { it[it.lastIndex] = (it.last().toInt() xor 1).toByte() }
        assertFalse(MeshIdentityProof.verify(identityA, nonce, tampered))
        assertFalse(MeshIdentityProof.verify(identityA, nonce, ByteArray(512)))
        assertThrows(IllegalArgumentException::class.java) {
            MeshIdentityProof.sign(a.private, identityA, ByteArray(31))
        }
    }

    @Test fun contactPinPersistsAndRejectsChangedKey() {
        val dir = temp.newFolder("contacts")
        val a = card()
        val impostor = card()
        val first = MeshContactPins(dir)
        assertNull(first.find(contact))
        assertEquals(MeshContactPins.Result.FINGERPRINT_MISMATCH,
            first.verifyAndPin(contact, a.encoded, impostor.fingerprint))
        assertNull(first.find(contact))
        assertEquals(MeshContactPins.Result.PINNED, first.verifyAndPin(contact, a.encoded, a.fingerprint))
        val afterRestart = MeshContactPins(dir)
        assertEquals(a.encoded, afterRestart.find(contact)?.encoded)
        assertEquals(MeshContactPins.Result.ALREADY_PINNED, afterRestart.verifyAndPin(contact, a.encoded, a.fingerprint))
        assertEquals(MeshContactPins.Result.KEY_CHANGED,
            afterRestart.verifyAndPin(contact, impostor.encoded, impostor.fingerprint))
        assertEquals(a.encoded, afterRestart.find(contact)?.encoded)
        assertThrows(IllegalArgumentException::class.java) { afterRestart.find("../outside") }
    }

    @Test fun corruptPinFailsClosed() {
        val dir = temp.newFolder("corrupt")
        val record = File(dir, "$contact.card").apply { writeText("not an identity") }
        val a = card()
        assertThrows(Exception::class.java) { MeshContactPins(dir).verifyAndPin(contact, a.encoded, a.fingerprint) }
        assertEquals("not an identity", record.readText())
    }

    @Test fun concurrentPinsDoNotReplaceOneAnother() {
        val dir = temp.newFolder("concurrent")
        val a = card()
        val b = card()
        val go = CountDownLatch(1)
        val outcomes = java.util.Collections.synchronizedList(mutableListOf<MeshContactPins.Result>())
        val workers = listOf(a, b).map { candidate ->
            thread {
                go.await()
                outcomes += MeshContactPins(dir).verifyAndPin(contact, candidate.encoded, candidate.fingerprint)
            }
        }
        go.countDown()
        workers.forEach { it.join() }
        assertEquals(2, outcomes.size)
        assertTrue(outcomes.contains(MeshContactPins.Result.PINNED))
        assertTrue(outcomes.contains(MeshContactPins.Result.KEY_CHANGED))
        val saved = MeshContactPins(dir).find(contact)?.encoded
        assertTrue(saved == a.encoded || saved == b.encoded)
    }
}
