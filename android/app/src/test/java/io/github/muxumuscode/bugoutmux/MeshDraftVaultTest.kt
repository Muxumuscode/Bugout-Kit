package io.github.muxumuscode.bugoutmux

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.Robolectric
import org.robolectric.shadows.ShadowAlertDialog
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import javax.crypto.KeyGenerator
import java.io.File
import android.view.View
import android.view.ViewGroup
import android.widget.*

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MeshDraftVaultTest {
    @get:Rule val temp = TemporaryFolder()
    private fun identity() = MeshIdentityCard.fromKey(KeyPairGenerator.getInstance("EC").run {
        initialize(ECGenParameterSpec("secp256r1"))
        generateKeyPair().public
    })
    private val own = identity()
    private val other = identity()
    private val third = identity()
    private val secret = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    private fun vault() = MeshDraftVault.open(temp.root, own) { secret }

    @Test fun protectedRestartAndIsolation() {
        val first = vault()
        val keys = first.recipientKeys()
        val draft = "Offline \u00f1and\u00fa 12345"
        first.append(other, draft)
        val reopened = vault()
        assertArrayEquals(keys.public.encoded, reopened.recipientKeys().public.encoded)
        assertArrayEquals(keys.private.encoded, reopened.recipientKeys().private.encoded)
        assertEquals(listOf(draft), reopened.history(other))
        assertTrue(reopened.history(third).isEmpty())
        assertFalse(File(temp.root, other.fingerprint + ".thread").readBytes().decodeToString().contains(draft))
        assertThrows(Exception::class.java) { MeshDraftVault.open(temp.root, third) { secret } }
        assertThrows(Exception::class.java) { MeshDraftVault.open(temp.root, own) { check(!it); secret } }
        assertEquals(listOf(draft), vault().history(other))
    }

    @Test fun damagedAndSwappedFilesStayClosed() {
        val v = vault()
        v.append(other, "alpha")
        val f = File(temp.root, other.fingerprint + ".thread")
        f.copyTo(File(temp.root, third.fingerprint + ".thread"))
        assertThrows(Exception::class.java) { v.history(third) }
        f.appendBytes(byteArrayOf(1))
        assertThrows(Exception::class.java) { v.append(other, "beta") }
        val keyFile = File(temp.root, "recipient.key")
        keyFile.appendBytes(byteArrayOf(1))
        val damaged = keyFile.readBytes()
        assertThrows(Exception::class.java) { vault() }
        assertArrayEquals(damaged, keyFile.readBytes())
    }

    @Test fun limitsNeverEvict() {
        val v = vault()
        assertThrows(Exception::class.java) { v.append(other, " ") }
        assertThrows(Exception::class.java) { v.append(other, "\u00e9".repeat(701)) }
        repeat(32) { v.append(other, "draft $it") }
        assertThrows(Exception::class.java) { v.append(other, "extra") }
        assertEquals("draft 0", vault().history(other).first())
    }

    @Test fun conversationSeparatesExplicitSendFromSavingAndReopening() {
        val activity = Robolectric.buildActivity(android.app.Activity::class.java).setup().get()
        val peer = MeshContactDirectory.Contact("01", "Test", other)
        fun views(v: View): List<View> = if (v is ViewGroup)
            listOf(v) + (0 until v.childCount).flatMap { views(v.getChildAt(it)) } else listOf(v)
        fun screen() = views(ShadowAlertDialog.getLatestAlertDialog().window!!.decorView)
        fun open() = MeshDraftDialog(activity, false, { it() }).also { it.open(own, peer) { vault() } }
        val first = open()
        val buttons = screen().filterIsInstance<Button>()
        val inputs = screen().filterIsInstance<EditText>()
        val message = inputs.single { it.hint.toString() == "Write a test draft" }
        message.setText("Hello")
        if (BuildConfig.MESH_DIRECT) {
            val address = inputs.single { it.hint.toString() == "Other device Wi-Fi address" }
            val send = buttons.single { it.text.toString() == "Send directly" }
            assertTrue(buttons.single { it.text.toString() == "Receive once" }.isEnabled)
            address.setText("invalid")
            send.performClick()
            assertTrue(screen().filterIsInstance<TextView>().any { it.text.toString().startsWith("Unconfirmed") })
            assertEquals("Hello", message.text.toString())
            assertTrue(vault().conversation(other).isEmpty())
        } else {
            assertEquals(1, inputs.size)
            assertFalse(buttons.any { it.text.toString() == "Send directly" })
        }
        buttons.single { it.text.toString() == "Save draft" }.performClick()
        first.close()
        val second = open()
        assertTrue(screen().filterIsInstance<TextView>().any { it.text.toString() == "Unsent\nHello" })
        second.close()
    }
}
