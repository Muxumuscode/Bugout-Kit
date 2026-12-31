package io.github.muxumuscode.bugoutmux

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.io.*
import java.net.*
import java.security.*
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference
import javax.net.ssl.*

/** No shared room, proxy, DNS or relay. Each operation owns one fresh TLS context. */
internal class MeshDirect(
    private val identity: KeyStore.PrivateKeyEntry,
    private val peer: MeshIdentityCard,
    private val vault: MeshDraftVault
) : Closeable {
    companion object {
        const val PORT = 18086
        private const val MAGIC = 0x424d4401

        fun device(own: MeshIdentityCard, peer: MeshIdentityCard, vault: MeshDraftVault): MeshDirect {
            check(BuildConfig.MESH_DIRECT)
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            val entry = store.getEntry(MeshDeviceIdentity.ALIAS, null) as KeyStore.PrivateKeyEntry
            check(MeshIdentityCard.fromKey(entry.certificate.publicKey).fingerprint == own.fingerprint)
            return MeshDirect(entry, peer, vault)
        }

        fun wifi(context: Context, target: InetAddress? = null): Pair<android.net.Network, InetAddress> {
            val cm = context.getSystemService(ConnectivityManager::class.java)!!
            return cm.allNetworks.flatMap { network ->
                val caps = cm.getNetworkCapabilities(network)
                if (caps == null || !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) emptyList()
                else cm.getLinkProperties(network)?.linkAddresses.orEmpty().filter {
                    val local = it.address
                    local is Inet4Address && local.isSiteLocalAddress && local != target &&
                        (target == null || MeshLink.sameSubnet(local.address, target.address, it.prefixLength))
                }.map { network to it.address }
            }.single()
        }
    }

    private val active = AtomicReference<Closeable?>()
    @Volatile private var closed = false
    override fun close() {
        closed = true
        active.getAndSet(null)?.close()
    }

    private fun track(socket: Closeable) {
        active.set(socket)
        check(!closed)
    }

    private fun tls(): SSLContext {
        val keys = object : X509ExtendedKeyManager() {
            override fun getPrivateKey(alias: String?) = if (alias == "self") identity.privateKey else null
            override fun getCertificateChain(alias: String?) = if (alias == "self")
                identity.certificateChain.map { it as X509Certificate }.toTypedArray() else null
            override fun getClientAliases(type: String?, issuers: Array<out Principal>?) =
                if (type == "EC") arrayOf("self") else null
            override fun getServerAliases(type: String?, issuers: Array<out Principal>?) = getClientAliases(type, issuers)
            override fun chooseClientAlias(types: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?) =
                if (types?.contains("EC") == true) "self" else null
            override fun chooseServerAlias(type: String?, issuers: Array<out Principal>?, socket: Socket?) =
                if (type == "EC") "self" else null
            override fun chooseEngineClientAlias(types: Array<out String>?, issuers: Array<out Principal>?, engine: SSLEngine?) =
                chooseClientAlias(types, issuers, null)
            override fun chooseEngineServerAlias(type: String?, issuers: Array<out Principal>?, engine: SSLEngine?) =
                chooseServerAlias(type, issuers, null)
        }
        val trust = object : X509TrustManager {
            override fun getAcceptedIssuers() = emptyArray<X509Certificate>()
            private fun checkPin(chain: Array<out X509Certificate>?) {
                val leaf = chain?.firstOrNull() ?: throw CertificateException("Missing peer")
                if (!MessageDigest.isEqual(leaf.publicKey.encoded, peer.publicKey.encoded))
                    throw CertificateException("Unexpected peer")
            }
            override fun checkServerTrusted(chain: Array<out X509Certificate>?, type: String?) = checkPin(chain)
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, type: String?) = checkPin(chain)
        }
        return SSLContext.getInstance("TLS").apply { init(arrayOf(keys), arrayOf(trust), null) }
    }

    private fun exchange(raw: Socket, server: Boolean, action: (DataInputStream, DataOutputStream) -> Unit) {
        track(raw)
        // A read timeout alone resets on each byte. Bound the whole handshake and transfer.
        val deadline = java.util.Timer(true)
        deadline.schedule(object : java.util.TimerTask() {
            override fun run() { runCatching { raw.close() } }
        }, 15000L)
        try {
            val host = raw.inetAddress.hostAddress!!
            (tls().socketFactory.createSocket(raw, host, raw.port, true) as SSLSocket).use { socket ->
                socket.useClientMode = !server
                socket.enabledProtocols = arrayOf("TLSv1.3")
                if (server) socket.needClientAuth = true
                socket.soTimeout = 6000
                socket.startHandshake()
                check(!closed && socket.session.protocol == "TLSv1.3")
                check(MessageDigest.isEqual(socket.session.peerCertificates.first().publicKey.encoded, peer.publicKey.encoded))
                action(DataInputStream(socket.inputStream), DataOutputStream(socket.outputStream))
            }
        } finally { deadline.cancel() }
    }

    fun send(raw: Socket, address: InetSocketAddress, text: String, id: UUID = UUID.randomUUID()) {
        val bytes = text.encodeToByteArray(throwOnInvalidSequence = true)
        require(text.isNotBlank() && bytes.size in 1..1400)
        raw.use {
            track(it)
            it.connect(address, 5000)
            exchange(it, false) { input, output ->
                output.writeInt(MAGIC)
                output.writeLong(id.mostSignificantBits)
                output.writeLong(id.leastSignificantBits)
                output.writeInt(bytes.size)
                output.write(bytes)
                output.flush()
                check(input.readInt() == MAGIC && UUID(input.readLong(), input.readLong()) == id)
                vault.record(peer, id, text, false)
            }
        }
    }

    fun receive(server: ServerSocket, ready: () -> Unit) {
        server.use {
            track(it)
            it.soTimeout = 30000
            ready()
            it.accept().use { raw ->
                exchange(raw, true) { input, output ->
                    require(input.readInt() == MAGIC)
                    val id = UUID(input.readLong(), input.readLong())
                    val size = input.readInt()
                    require(size in 1..1400)
                    val text = ByteArray(size).also { input.readFully(it) }.decodeToString(throwOnInvalidSequence = true)
                    check(!closed)
                    vault.record(peer, id, text, true)
                    output.writeInt(MAGIC)
                    output.writeLong(id.mostSignificantBits)
                    output.writeLong(id.leastSignificantBits)
                    output.flush()
                }
            }
        }
    }
}
