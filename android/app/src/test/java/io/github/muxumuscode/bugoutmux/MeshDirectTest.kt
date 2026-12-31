package io.github.muxumuscode.bugoutmux

import org.junit.*
import org.junit.Assert.*
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import java.net.*
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.*
import javax.crypto.KeyGenerator

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MeshDirectTest {
    @get:Rule val temp = TemporaryFolder()
    private val pool = Executors.newSingleThreadExecutor()
    @After fun finish() { pool.shutdownNow() }
    private val loop = InetAddress.getByName("127.0.0.1")
    private inner class Endpoint(name: String) {
        val identity: KeyStore.PrivateKeyEntry
        val card: MeshIdentityCard
        val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        val root = File(temp.root, name)
        init {
            val password = "test-only".toCharArray()
            val store = KeyStore.getInstance("PKCS12")
            File(System.getenv("MESH_TEST_KEYS"), "$name.p12").inputStream().use { store.load(it, password) }
            identity = store.getEntry("test", KeyStore.PasswordProtection(password)) as KeyStore.PrivateKeyEntry
            card = MeshIdentityCard.fromKey(identity.certificate.publicKey)
        }
        fun vault() = MeshDraftVault.open(root, card) { key }
        fun link(peer: Endpoint) = MeshDirect(identity, peer.card, vault())
    }

    private fun exchange(a: Endpoint, b: Endpoint, text: String, id: UUID = UUID.randomUUID(),
                         expectedA: Endpoint = a, expectedB: Endpoint = b): Boolean {
        ServerSocket(0, 1, loop).use { server ->
            val result = pool.submit(Callable {
                runCatching { b.link(expectedA).use { it.receive(server) {} } }.isSuccess
            })
            val sent = runCatching {
                a.link(expectedB).use { it.send(Socket(), InetSocketAddress(loop, server.localPort), text, id) }
            }.isSuccess
            val received = result.get(12, TimeUnit.SECONDS)
            return sent && received
        }
    }

    @Test fun directReplyRestartDuplicateAndConflict() {
        val a = Endpoint("a")
        val b = Endpoint("b")
        val id = UUID.randomUUID()
        val text = "Aqu\u00ed \uD83D\uDC4B"
        assertTrue(exchange(a, b, text, id))
        assertTrue(exchange(a, b, text, id))
        assertFalse(exchange(a, b, "different", id))
        assertEquals(MeshDraftVault.Entry(id, text, true), b.vault().conversation(a.card).single())
        assertEquals(MeshDraftVault.Entry(id, text, false), a.vault().conversation(b.card).single())
        assertTrue(exchange(b, a, "OK"))
        assertEquals("OK", a.vault().conversation(b.card).last().text)
        assertTrue(a.vault().history(b.card).isEmpty())
    }

    @Test fun wrongPinOnEitherSideNeverStoresText() {
        val a = Endpoint("a")
        val b = Endpoint("b")
        val c = Endpoint("c")
        assertFalse(exchange(a, b, "test", expectedA = c))
        assertFalse(exchange(a, b, "test", expectedB = c))
        assertTrue(b.vault().conversation(a.card).isEmpty())
        assertTrue(b.vault().conversation(c.card).isEmpty())
        assertTrue(a.vault().conversation(b.card).isEmpty())
    }

    @Test fun closeCancelsOneShotReceiver() {
        val a = Endpoint("a")
        val b = Endpoint("b")
        val ready = CountDownLatch(1)
        val link = b.link(a)
        val server = ServerSocket(0, 1, loop)
        val stopped = pool.submit(Callable { runCatching { link.receive(server) { ready.countDown() } }.isFailure })
        assertTrue(ready.await(5, TimeUnit.SECONDS))
        link.close()
        assertTrue(stopped.get(5, TimeUnit.SECONDS))
        assertTrue(server.isClosed)
    }

    @Test fun fullReceiverCannotConfirmStorage() {
        val a = Endpoint("a")
        val b = Endpoint("b")
        val vault = b.vault()
        repeat(32) { vault.record(a.card, UUID.randomUUID(), "sample", true) }
        assertFalse(exchange(a, b, "extra"))
        assertTrue(a.vault().conversation(b.card).isEmpty())
        assertEquals(32, b.vault().conversation(a.card).size)
    }
}
