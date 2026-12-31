package io.github.muxumuscode.bugoutmux

import com.nimbusds.jose.*
import com.nimbusds.jose.crypto.*
import com.nimbusds.jose.jwk.Curve
import com.nimbusds.jose.jwk.ECKey
import java.security.KeyPair
import java.security.interfaces.ECPrivateKey
import java.util.UUID

/** Isolated experiment. No production key store, network entry point or plaintext fallback. */
internal object MeshSealedMessage {
    private const val BINDING = "bugout-key-v1"
    private const val MESSAGE = "bugout-message-v1"
    private val idPattern = Regex("[0-9a-f]{32}")
    private fun signed(kind: String, data: String, keys: KeyPair): String {
        val header = JWSHeader.Builder(JWSAlgorithm.ES256).type(JOSEObjectType(kind)).build()
        return JWSObject(header, Payload(data)).apply {
            sign(ECDSASigner(keys.private as ECPrivateKey))
        }.serialize()
    }

    private fun verified(kind: String, compact: String, pinned: MeshIdentityCard): String {
        val jws = JWSObject.parse(compact)
        require(jws.header.algorithm == JWSAlgorithm.ES256 && jws.header.type == JOSEObjectType(kind))
        require(jws.header.includedParams == setOf("alg", "typ"))
        require(jws.verify(ECDSAVerifier(pinned.publicKey)))
        return jws.payload.toBytes().decodeToString(throwOnInvalidSequence = true)
    }

    // A binding is meaningful only against an independently pinned identity.
    fun bind(identity: KeyPair, encryption: MeshIdentityCard): String {
        require(MeshIdentityCard.fromKey(identity.public).fingerprint != encryption.fingerprint)
        return signed(BINDING, encryption.encoded, identity)
    }

    private fun resolve(pinned: MeshIdentityCard, binding: String): MeshIdentityCard {
        require(binding.length in 1..1024)
        val key = MeshIdentityCard.parse(verified(BINDING, binding, pinned))
        require(key.fingerprint != pinned.fingerprint)
        return key
    }

    private fun prefix(sender: MeshIdentityCard, recipient: MeshIdentityCard, key: MeshIdentityCard,
                       id: String, expires: Long, now: Long): String {
        require(sender.fingerprint != recipient.fingerprint && idPattern.matches(id))
        require(now > 0 && expires > now && expires - now <= MeshRelaySpool.MAX_TTL_MS)
        return listOf(sender.fingerprint, recipient.fingerprint, key.fingerprint, id, expires.toString())
            .joinToString("|", postfix = "|")
    }

    fun seal(sender: KeyPair, recipient: MeshIdentityCard, binding: String,
             text: String, now: Long, expires: Long): MeshRelayEnvelope {
        require(text.isNotBlank() && text.length <= 1400 &&
            text.encodeToByteArray(throwOnInvalidSequence = true).size <= 1400)
        val key = resolve(recipient, binding)
        val id = UUID.randomUUID().toString().replace("-", "")
        val meta = prefix(MeshIdentityCard.fromKey(sender.public), recipient, key, id, expires, now)
        val inner = signed(MESSAGE, meta + text, sender)
        val header = JWEHeader.Builder(JWEAlgorithm.ECDH_ES, EncryptionMethod.A256GCM)
            .contentType(MESSAGE).build()
        val payload = JWEObject(header, Payload(inner)).apply {
            encrypt(ECDHEncrypter(key.publicKey))
        }.serialize().toByteArray(Charsets.US_ASCII)
        require(payload.size <= MeshRelaySpool.MAX_PAYLOAD)
        return MeshRelayEnvelope(id, recipient.fingerprint, expires, MeshRelaySpool.MAX_HOPS, payload)
    }

    /** Caller selects the pinned sender independently. Never infer trust from a header. */
    fun open(envelope: MeshRelayEnvelope, sender: MeshIdentityCard, recipient: MeshIdentityCard,
             binding: String, keys: KeyPair, now: Long): String {
        require(envelope.recipient == recipient.fingerprint)
        require(envelope.payload.size in 1..MeshRelaySpool.MAX_PAYLOAD)
        val key = resolve(recipient, binding)
        require(MeshIdentityCard.fromKey(keys.public).fingerprint == key.fingerprint)
        val expected = prefix(sender, recipient, key, envelope.id, envelope.expiresAtMs, now)
        val jwe = JWEObject.parse(envelope.payload.decodeToString(throwOnInvalidSequence = true))
        val header = jwe.header
        require(header.algorithm == JWEAlgorithm.ECDH_ES && header.encryptionMethod == EncryptionMethod.A256GCM)
        require(header.contentType == MESSAGE && header.includedParams == setOf("alg", "enc", "cty", "epk"))
        val ephemeral = header.ephemeralPublicKey as ECKey
        require(ephemeral.curve == Curve.P_256 && !ephemeral.isPrivate)
        jwe.decrypt(ECDHDecrypter(keys.private as ECPrivateKey))
        val data = verified(MESSAGE, jwe.payload.toString(), sender)
        require(data.startsWith(expected))
        val text = data.substring(expected.length)
        require(text.isNotBlank() && text.toByteArray().size <= 1400)
        return text
    }
}
