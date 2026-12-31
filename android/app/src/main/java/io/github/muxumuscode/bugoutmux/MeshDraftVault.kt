package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.*
import java.security.spec.*
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONArray

/** Field 5 only. Disk operations and Keystore calls belong off the main thread. */
internal class MeshDraftVault private constructor(
    private val root: File, private val owner: String, private val key: SecretKey
) {
    companion object {
        const val LIMIT = 32
        private const val ALIAS = "bugout.mesh.local.v1"
        private val lock = Any()

        fun forApp(context: Context, identity: MeshIdentityCard): MeshDraftVault {
            check(BuildConfig.MESH_FIELD5)
            val root = File(context.noBackupFilesDir, "mesh-local-v1")
            return open(root, identity) { existing ->
                val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                if (store.containsAlias(ALIAS)) {
                    store.getKey(ALIAS, null) as SecretKey
                } else {
                    check(!existing) { "Missing local vault key" }
                    KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
                        init(KeyGenParameterSpec.Builder(ALIAS,
                            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                            .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
                        generateKey()
                    }
                }
            }
        }

        internal fun open(root: File, identity: MeshIdentityCard,
                          load: (Boolean) -> SecretKey): MeshDraftVault = synchronized(lock) {
            check(root.isDirectory || root.mkdirs())
            val existing = checkNotNull(root.list()).isNotEmpty()
            val vault = MeshDraftVault(root, identity.fingerprint, load(existing))
            val name = "recipient.key"
            if (!existing) {
                val pair = KeyPairGenerator.getInstance("EC").run {
                    initialize(ECGenParameterSpec("secp256r1"))
                    generateKeyPair()
                }
                val encoded = pair.private.encoded
                try {
                    val pub = pair.public.encoded
                    val raw = java.nio.ByteBuffer.allocate(4 + encoded.size + pub.size)
                        .putInt(encoded.size).put(encoded).put(pub).array()
                    try { vault.write(name, raw) } finally { raw.fill(0) }
                } finally { encoded.fill(0) }
            }
            vault.recipientKeys()
            vault
        }
    }

    private fun context(name: String) = "mesh-local-v1|$owner|$name".toByteArray()
    private fun write(name: String, bytes: ByteArray) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        check(cipher.iv.size == 12)
        cipher.updateAAD(context(name))
        val sealed = cipher.iv + cipher.doFinal(bytes)
        val file = AtomicFile(File(root, name))
        val stream = file.startWrite()
        try {
            stream.write(sealed)
            file.finishWrite(stream)
        } catch (e: Throwable) {
            file.failWrite(stream)
            throw e
        }
        check(file.readFully().contentEquals(sealed))
    }

    private fun read(name: String): ByteArray {
        val bytes = AtomicFile(File(root, name)).openRead().use {
            require(it.channel.size() in 29L..300000L)
            it.readBytes()
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
        cipher.updateAAD(context(name))
        return cipher.doFinal(bytes, 12, bytes.size - 12)
    }

    /** Separate from the signing identity. Never return this pair to UI or browser code. */
    internal fun recipientKeys(): KeyPair = synchronized(lock) {
        val raw = read("recipient.key")
        try {
            val input = java.nio.ByteBuffer.wrap(raw)
            val size = input.int
            require(size in 1..1024 && input.remaining() > size)
            val factory = KeyFactory.getInstance("EC")
            val privateKey = factory.generatePrivate(PKCS8EncodedKeySpec(raw.copyOfRange(4, 4 + size)))
            val publicKey = factory.generatePublic(X509EncodedKeySpec(raw.copyOfRange(4 + size, raw.size)))
            check(MeshIdentityCard.fromKey(publicKey).fingerprint != owner)
            KeyPair(publicKey, privateKey)
        } finally { raw.fill(0) }
    }

    private fun path(peer: MeshIdentityCard): String {
        require(peer.fingerprint != owner)
        return peer.fingerprint + ".thread"
    }

    private fun validate(text: String) {
        require(text.isNotBlank() && text.length <= 1400 &&
            text.encodeToByteArray(throwOnInvalidSequence = true).size <= 1400)
    }

    fun history(peer: MeshIdentityCard): List<String> = synchronized(lock) {
        val name = path(peer)
        if (!File(root, name).exists() && !File(root, "$name.bak").exists()) return@synchronized emptyList()
        val rows = JSONArray(read(name).decodeToString(throwOnInvalidSequence = true))
        require(rows.length() in 1..LIMIT)
        List(rows.length()) { (rows.get(it) as String).also(::validate) }
    }

    fun append(peer: MeshIdentityCard, text: String): List<String> = synchronized(lock) {
        validate(text)
        val rows = history(peer)
        check(rows.size < LIMIT)
        val updated = rows + text
        write(path(peer), JSONArray(updated).toString().toByteArray())
        updated
    }

    data class Entry(val id: java.util.UUID, val text: String, val incoming: Boolean)

    fun conversation(peer: MeshIdentityCard): List<Entry> = synchronized(lock) {
        val name = path(peer) + ".direct"
        if (!File(root, name).exists() && !File(root, "$name.bak").exists()) return@synchronized emptyList()
        val rows = JSONArray(read(name).decodeToString(throwOnInvalidSequence = true))
        require(rows.length() in 1..LIMIT)
        List(rows.length()) {
            val row = rows.getJSONArray(it)
            Entry(java.util.UUID.fromString(row.getString(0)), row.getString(1).also(::validate), row.getBoolean(2))
        }
    }

    fun record(peer: MeshIdentityCard, id: java.util.UUID, text: String, incoming: Boolean) = synchronized(lock) {
        validate(text)
        val entries = conversation(peer)
        val next = Entry(id, text, incoming)
        entries.find { it.id == id }?.let {
            check(it == next)
            return@synchronized
        }
        check(entries.size < LIMIT)
        val data = JSONArray()
        for (row in entries + next) data.put(JSONArray().put(row.id.toString()).put(row.text).put(row.incoming))
        write(path(peer) + ".direct", data.toString().toByteArray())
    }
}
