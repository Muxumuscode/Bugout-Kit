package io.github.muxumuscode.bugoutmux

import java.io.File
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], manifest = Config.NONE)
class MeshContactDirectoryTest {
    @get:Rule val root = TemporaryFolder()
    private fun card(): MeshIdentityCard = MeshIdentityCard.fromKey(
        KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }
            .generateKeyPair().public)
    private fun book(limit: Int = 100) = MeshContactDirectory(
        File(root.root, "labels"), MeshContactPins(File(root.root, "pins")), limit)
    private val own = card()
    private val peer = card()

    @Test fun savesOnlyVerifiedContactAndPersists() {
        val b = book()
        assertEquals(MeshContactDirectory.Result.FINGERPRINT_MISMATCH, b.save("Friend", peer.encoded, own.fingerprint, own))
        assertTrue(b.list().isEmpty())
        assertEquals(MeshContactDirectory.Result.SAVED, b.save("  Amigo  ", peer.encoded, peer.fingerprint.chunked(4).joinToString(" "), own))
        val saved = book().list().single()
        assertEquals("Amigo", saved.name)
        assertEquals(peer.encoded, saved.card.encoded)
        assertEquals(MeshContactDirectory.Result.ALREADY_SAVED, book().save("amigo", peer.encoded, peer.fingerprint, own))
        assertEquals(MeshContactDirectory.Result.DUPLICATE_KEY, book().save("Alias", peer.encoded, peer.fingerprint, own))
        assertEquals(1, book().list().size)
    }

    @Test fun refusesChangedKeySelfAndTooManyContacts() {
        val b = book(1)
        val other = card()
        assertEquals(MeshContactDirectory.Result.SELF, b.save("Me", own.encoded, own.fingerprint, own))
        assertEquals(MeshContactDirectory.Result.SAVED, b.save("Contact", peer.encoded, peer.fingerprint, own))
        assertEquals(MeshContactDirectory.Result.KEY_CHANGED, b.save("CONTACT", other.encoded, other.fingerprint, own))
        assertEquals(MeshContactDirectory.Result.FULL, b.save("Other", other.encoded, other.fingerprint, own))
        assertEquals(peer.encoded, book(1).list().single().card.encoded)
    }

    @Test fun malformedAndCorruptRecordsDoNotOverwritePins() {
        val b = book()
        assertThrows(IllegalArgumentException::class.java) { b.save("Contact", "fake", peer.fingerprint, own) }
        assertThrows(IllegalArgumentException::class.java) { b.save("Bad\u202ename", peer.encoded, peer.fingerprint, own) }
        assertEquals(MeshContactDirectory.Result.SAVED, b.save("Contact", peer.encoded, peer.fingerprint, own))
        val saved = b.list().single()
        File(root.root, "labels/"+saved.id+".label").writeText("Other")
        assertThrows(IllegalStateException::class.java) { b.list() }
        assertEquals(peer.encoded, MeshContactPins(File(root.root, "pins")).find(saved.id)?.encoded)
    }
}
