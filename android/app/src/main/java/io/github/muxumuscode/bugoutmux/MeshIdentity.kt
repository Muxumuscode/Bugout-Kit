package io.github.muxumuscode.bugoutmux

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.AlgorithmParameters
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.PublicKey
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECFieldFp
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import java.util.Locale

/** Internal identity primitive. Not an encryption scheme or an active chat protocol. */
internal class MeshIdentityCard private constructor(
    val encoded: String,
    val publicKey: ECPublicKey
) {
    val fingerprint: String = MessageDigest.getInstance("SHA-256")
        .digest(publicKey.encoded).joinToString("") { "%02x".format(Locale.ROOT, it.toInt() and 255) }

    /** Must be compared with the other person's full fingerprint out of band. */
    fun matchesFingerprint(confirmed: String): Boolean {
        val text = confirmed.trim()
        if (!FINGERPRINT.matches(text) && !GROUPED_FINGERPRINT.matches(text)) return false
        val normalized = text.replace(" ", "").lowercase(Locale.ROOT)
        return MessageDigest.isEqual(fingerprint.toByteArray(Charsets.US_ASCII), normalized.toByteArray(Charsets.US_ASCII))
    }

    companion object {
        private const val PREFIX = "bugout-mesh-id:v1:"
        private val PAYLOAD = Regex("[A-Za-z0-9_-]{40,180}")
        private val FINGERPRINT = Regex("[0-9a-fA-F]{64}")
        private val GROUPED_FINGERPRINT = Regex("[0-9a-fA-F]{4}( [0-9a-fA-F]{4}){15}")
        private val p256 by lazy {
            AlgorithmParameters.getInstance("EC").apply { init(ECGenParameterSpec("secp256r1")) }
                .getParameterSpec(ECParameterSpec::class.java)
        }

        private fun validate(publicKey: PublicKey): ECPublicKey {
            require(publicKey is ECPublicKey) { "Expected an EC public key" }
            val params = publicKey.params
            require(params.curve == p256.curve && params.generator == p256.generator &&
                params.order == p256.order && params.cofactor == p256.cofactor) { "Expected P-256" }
            // Require a finite point on the same prime-field curve; never accept unchecked points.
            val p = (params.curve.field as ECFieldFp).p
            val x = publicKey.w.affineX
            val y = publicKey.w.affineY
            require(x != null && y != null && x.signum() >= 0 && y.signum() >= 0 && x < p && y < p &&
                y.multiply(y).mod(p) == x.multiply(x).multiply(x).add(params.curve.a.multiply(x))
                    .add(params.curve.b).mod(p)) { "Invalid public point" }
            return publicKey
        }

        fun fromKey(publicKey: PublicKey): MeshIdentityCard {
            val key = validate(publicKey)
            val bytes = key.encoded
            require(bytes.size in 1..135) { "Invalid public key encoding" }
            val payload = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
            require(PAYLOAD.matches(payload)) { "Invalid public key length" }
            return MeshIdentityCard(PREFIX + payload, key)
        }

        fun parse(card: String): MeshIdentityCard {
            require(card.length <= 256 && card.startsWith(PREFIX)) { "Unknown identity card version" }
            val payload = card.substring(PREFIX.length)
            require(PAYLOAD.matches(payload)) { "Invalid card alphabet or length" }
            val bytes = Base64.getUrlDecoder().decode(payload)
            val key = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(bytes))
            val identity = fromKey(key)
            require(identity.encoded == card) { "Noncanonical card" }
            return identity
        }
    }
}

/**
 * A proof of key possession for a fresh, single-use verifier challenge.
 * The future protocol must generate/consume the challenge and bind it to the
 * intended verified peer/session. This helper by itself prevents neither replay
 * of an old challenge nor substitution of an unverified peer.
 */
internal object MeshIdentityProof {
    private val DOMAIN = "Bugout Mesh identity possession v1\u0000".toByteArray(Charsets.US_ASCII)

    private fun input(signature: Signature, card: MeshIdentityCard, challenge: ByteArray) {
        require(challenge.size == 32) { "Expected a 32-byte challenge" }
        signature.update(DOMAIN)
        signature.update(card.publicKey.encoded)
        signature.update(challenge)
    }

    fun sign(privateKey: PrivateKey, card: MeshIdentityCard, challenge: ByteArray): ByteArray =
        Signature.getInstance("SHA256withECDSA").run {
            initSign(privateKey)
            input(this, card, challenge)
            sign()
        }

    fun verify(card: MeshIdentityCard, challenge: ByteArray, proof: ByteArray): Boolean {
        if (challenge.size != 32 || proof.size !in 8..80) return false
        return runCatching {
            Signature.getInstance("SHA256withECDSA").run {
                initVerify(card.publicKey)
                input(this, card, challenge)
                verify(proof)
            }
        }.getOrDefault(false)
    }
}

/** Call off the UI thread; never export the private key or replace an existing broken entry. */
internal class MeshDeviceIdentity private constructor(private val keyPair: KeyPair) {
    val card = MeshIdentityCard.fromKey(keyPair.public)
    fun prove(challenge: ByteArray): ByteArray = MeshIdentityProof.sign(keyPair.private, card, challenge)

    companion object {
        internal const val ALIAS = "bugout.mesh.identity.sign.v1"
        @Synchronized fun loadOrCreate(): MeshDeviceIdentity {
            check(BuildConfig.MESH_FIELD) { "Identity experiments are field-only" }
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            val pair = if (store.containsAlias(ALIAS)) {
                val entry = store.getEntry(ALIAS, null) as? KeyStore.PrivateKeyEntry
                    ?: error("Existing Mesh identity is inaccessible")
                KeyPair(entry.certificate.publicKey, entry.privateKey)
            } else {
                KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").run {
                    initialize(KeyGenParameterSpec.Builder(ALIAS,
                        KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                        .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                        // Conscrypt hashes the TLS transcript before invoking Android Keystore.
                        // Only the separate Direct 2 identity needs this authorization.
                        .apply {
                            if (BuildConfig.MESH_DIRECT) setDigests(KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_NONE)
                            else setDigests(KeyProperties.DIGEST_SHA256)
                        }
                        .build())
                    generateKeyPair()
                }
            }
            return MeshDeviceIdentity(pair)
        }
    }
}
