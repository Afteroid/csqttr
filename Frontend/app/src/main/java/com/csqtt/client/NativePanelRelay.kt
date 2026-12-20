package com.csqtt.client

import java.io.Closeable
import java.io.EOFException
import java.io.InputStream
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.util.Base64
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.Executors
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory
import org.json.JSONObject
import org.json.JSONTokener

/**
 * One explicitly configured panel and one TLS coordinator. Configurations
 * are supplied at runtime by the device owner, never from ZIP themes/APK assets.
 */
internal class NativePanelRelayRoute private constructor(
    val role: RelayRole,
    val panelFingerprint: String?,
    val panelIp: String,
    val brokerHost: String,
    val brokerPort: Int,
    val brokerCertificatePem: String,
    val alias: String,
    private val grant: String,
) {
    val panelAddress: InetAddress = requirePublicPanelIp(panelIp)
    val authority = "$panelIp:443"
    init {
        require(brokerHost.length in 1..253 && brokerHost.matches(Regex("[A-Za-z0-9][A-Za-z0-9.:-]*")) &&
            brokerPort in 1..65535) { "Некорректный адрес P2P-координатора." }
        require(alias.matches(Regex("[a-z0-9][a-z0-9_-]{0,62}")) && grant.matches(Regex("[A-Za-z0-9_-]{43,128}"))) {
            "Некорректное приглашение P2P."
        }
        require(brokerCertificatePem.length in 32..16_384)
        require(if (role == RelayRole.OWNER) panelFingerprint != null else panelFingerprint == null)
        panelFingerprint?.let(NativePanelApi::parseFingerprint)
    }
    private val ssl by lazy {
        val certs = CertificateFactory.getInstance("X.509").generateCertificates(brokerCertificatePem.byteInputStream())
        val cert = certs.singleOrNull() as? X509Certificate ?: throw IOException("Нужен один доверенный сертификат координатора.")
        val store = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null, null)
            setCertificateEntry("explicit-relay", cert)
        }
        val tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(store) }
        SSLContext.getInstance("TLS").apply { init(null, tmf.trustManagers, null) }
    }
    fun connect(track: (Socket) -> Unit): Socket {
        val raw = Socket()
        try {
            track(raw)
            raw.connect(InetSocketAddress(brokerHost, brokerPort), IO_TIMEOUT)
            raw.soTimeout = IO_TIMEOUT
            val socket = ssl.socketFactory.createSocket(raw, brokerHost, brokerPort, true) as SSLSocket
            track(socket)
            socket.sslParameters = socket.sslParameters.apply { endpointIdentificationAlgorithm = "HTTPS" }
            socket.startHandshake()
            socket.sendAscii("${role.wire} $alias $grant\n")
            return socket
        } catch (e: Exception) {
            raw.closeQuietly()
            throw e
        }
    }

    companion object {
        private const val MAX_INVITE_BYTES = 20 * 1024
        fun read(input: InputStream): NativePanelRelayRoute = try {
            val limit = MAX_INVITE_BYTES + 1
            val buffer = ByteArray(limit)
            var length = 0
            while (length < limit) {
                val count = input.read(buffer, length, limit - length)
                if (count < 0) break
                require(count > 0)
                length += count
            }
            require(length in 1..MAX_INVITE_BYTES)
            val raw = buffer.copyOf(length)
            val chars = Charsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(raw)).toString()
            val tokens = JSONTokener(chars)
            val json = tokens.nextValue() as JSONObject
            require(tokens.nextClean().code == 0)
            fun string(key: String) = json.get(key) as String
            val role = when (string("role")) {
                "owner" -> RelayRole.OWNER
                "peer" -> RelayRole.PEER
                else -> error("role")
            }
            val keys = setOf("role","panel_ip","broker_host","broker_port","broker_certificate","alias","grant")
            require(json.keys().asSequence().toSet() == if (role == RelayRole.OWNER)
                keys + "panel_fingerprint" else keys)
            val port = json.get("broker_port")
            require(port is Int && port in 1..65535)
            val route = NativePanelRelayRoute(role,
                if (role == RelayRole.OWNER) string("panel_fingerprint") else null,
                string("panel_ip"), string("broker_host"), port,
                string("broker_certificate"), string("alias"), string("grant"))
            route.ssl // validate the certificate before presenting the invite
            route
        } catch (_: Exception) {
            throw IllegalArgumentException("Некорректное приватное приглашение P2P. Проверьте роль, публичный IP и сертификаты.")
        }
        internal fun requirePublicPanelIp(value: String): InetAddress {
            val parts = value.split('.')
            require(parts.size == 4 && parts.all { it.matches(Regex("0|[1-9][0-9]{0,2}")) }) { "Нужен закреплённый публичный IPv4 панели." }
            val a = parts.map(String::toInt)
            require(a.all { it in 0..255 })
            val (first,second,third) = a
            val prohibited = first in setOf(0,10,127) || first >= 224 ||
                (first == 100 && second in 64..127) || (first == 169 && second == 254) ||
                (first == 172 && second in 16..31) || (first == 192 && (
                    second == 168 || (second == 0 && third in setOf(0,2)) || (second == 88 && third == 99))) ||
                (first == 198 && (second in 18..19 || (second == 51 && third == 100))) ||
                (first == 203 && second == 0 && third == 113)
            require(!prohibited) { "Через P2P разрешён только публичный IPv4 панели." }
            return InetAddress.getByAddress(a.map(Int::toByte).toByteArray())
        }
    }
}

internal enum class RelayRole(val wire: String) { OWNER("owner"), PEER("peer") }
private class NoPeerAvailable : IOException()

private const val IO_TIMEOUT = 8000
private const val SESSION_TIMEOUT = 120_000L
private fun Socket.sendAscii(text: String) {
    getOutputStream().write(text.toByteArray(Charsets.US_ASCII))
    getOutputStream().flush()
}
private fun Closeable.closeQuietly() { runCatching { close() } }
private fun InputStream.line(limit: Int): String {
    val result = StringBuilder()
    while (true) {
        val byte = read()
        if (byte == -1) throw EOFException()
        if (byte == 10) return result.toString().removeSuffix("\r")
        if (result.length == limit || byte > 127) throw IOException("Invalid relay line")
        result.append(byte.toChar())
    }
}
private fun pump(src: Socket, dst: Socket) {
    val read = src.getInputStream()
    val write = dst.getOutputStream()
    val buffer = ByteArray(8192)
    while (true) {
        val n = read.read(buffer)
        if (n < 0) break
        write.write(buffer,0,n)
        write.flush()
    }
}

/** Loopback transport for one literal IP:443, authenticated so other apps can't use it. */
internal class NativePanelRelayOwner(private val routes: List<NativePanelRelayRoute>) : Closeable {
    constructor(route: NativePanelRelayRoute) : this(listOf(route))

    init {
        require(routes.size in 1..8 && routes.all {
            it.role == RelayRole.OWNER && it.authority == routes.first().authority
        }) { "Нужны приглашения владельца для одной панели." }
    }

    private val discovery = Executors.newFixedThreadPool(routes.size * 2)
    private val pool = Executors.newFixedThreadPool(5)
    private val scheduler = Executors.newSingleThreadScheduledExecutor()
    private val open = ConcurrentHashMap.newKeySet<Socket>()
    private val accepting = Semaphore(2)
    @Volatile private var closed = false
    private val password = ByteArray(32).also { SecureRandom().nextBytes(it) }
    val proxyAuthorization = "Basic " + Base64.getEncoder().encodeToString(
        ("csqtt:" + Base64.getUrlEncoder().withoutPadding().encodeToString(password)).toByteArray(Charsets.US_ASCII))
    private val listener = ServerSocket().apply { bind(InetSocketAddress("127.0.0.1", 0), 4) }
    val port: Int get() = listener.localPort
    val authority: String get() = routes.first().authority

    init {
        pool.execute {
            while (!closed) {
                val local = try { listener.accept() } catch (_: IOException) { break }
                if (!accepting.tryAcquire()) { local.closeQuietly(); continue }
                try { track(local); pool.execute { serve(local) } }
                catch (_: Exception) { release(local); accepting.release() }
            }
        }
    }
    private fun track(socket: Socket) {
        open.add(socket)
        if (closed) { release(socket); throw IOException("Relay stopped") }
    }
    private fun release(socket: Socket) { open.remove(socket); socket.closeQuietly() }
    private fun findPeer(retained: MutableList<Socket>): Socket {
        val result = CompletableFuture<Pair<Int, Socket>>()
        val remaining = AtomicInteger(routes.size)
        val attempts = routes.map { CopyOnWriteArrayList<Socket>() }
        var winner = -1
        try {
            routes.forEachIndexed { index, route ->
                discovery.execute {
                    val sockets = attempts[index]
                    try {
                        val relay = route.connect { socket ->
                            sockets.add(socket)
                            track(socket)
                            if (result.isDone) throw IOException("P2P discovery finished")
                        }
                        if (relay.getInputStream().line(128) != "OK" ||
                            !result.complete(index to relay)
                        ) sockets.forEach(::release)
                    } catch (_: Exception) {
                        sockets.forEach(::release)
                    } finally {
                        if (remaining.decrementAndGet() == 0) {
                            result.completeExceptionally(IOException("No peer available"))
                        }
                    }
                }
            }
            val (index, relay) = try {
                result.get(IO_TIMEOUT.toLong(), TimeUnit.MILLISECONDS)
            } catch (_: java.util.concurrent.ExecutionException) {
                throw NoPeerAvailable()
            } catch (_: java.util.concurrent.TimeoutException) {
                throw NoPeerAvailable()
            }
            winner = index
            retained.addAll(attempts[index])
            return relay
        } finally {
            result.completeExceptionally(IOException("P2P discovery finished"))
            attempts.forEachIndexed { index, sockets -> if (index != winner) sockets.forEach(::release) }
        }
    }

    private fun serve(local: Socket) {
        var remote: Socket? = null
        val tracked = mutableListOf<Socket>()
        var sent = false
        val timer = scheduler.schedule({ local.closeQuietly(); remote?.closeQuietly() }, SESSION_TIMEOUT, TimeUnit.MILLISECONDS)
        try {
            local.soTimeout = IO_TIMEOUT
            val input = local.getInputStream()
            val method = input.line(1024)
            if (method != "CONNECT $authority HTTP/1.1" && method != "CONNECT $authority HTTP/1.0") {
                local.sendAscii("HTTP/1.1 403 Forbidden\r\nConnection: close\r\nContent-Length: 0\r\n\r\n")
                return
            }
            var budget = 8192
            var authorization: String? = null
            while (true) {
                val header = input.line(1024)
                budget -= header.length + 2
                if (budget < 0) throw IOException("Oversized CONNECT")
                if (header.isEmpty()) break
                val key = header.substringBefore(':')
                if (key.equals("Proxy-Authorization", true)) {
                    if (authorization != null) throw IOException("Duplicate proxy auth")
                    authorization = header.substringAfter(':').trim()
                }
            }
            if (!MessageDigest.isEqual(proxyAuthorization.toByteArray(), authorization.orEmpty().toByteArray())) {
                local.sendAscii("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"CSQTTR\"\r\nConnection: close\r\nContent-Length: 0\r\n\r\n")
                return
            }
            val relay = try {
                findPeer(tracked)
            } catch (_: NoPeerAvailable) {
                local.sendAscii("HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\nContent-Length: 0\r\n\r\n")
                return
            }
            remote = relay
            relay.soTimeout = 0
            local.soTimeout = 0
            local.sendAscii("HTTP/1.1 200 Connection Established\r\n\r\n")
            sent = true
            pool.execute { try { pump(local, relay) } catch (_: IOException) {} finally { local.closeQuietly(); relay.closeQuietly() } }
            pump(relay, local)
        } catch (_: Exception) {
            if (!sent) runCatching { local.sendAscii("HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\nContent-Length: 0\r\n\r\n") }
        } finally {
            timer.cancel(false)
            release(local)
            tracked.forEach(::release)
            accepting.release()
        }
    }
    override fun close() {
        closed = true
        listener.closeQuietly()
        open.toList().forEach(::release)
        pool.shutdownNow()
        discovery.shutdownNow()
        scheduler.shutdownNow()
    }
}

/**
 * Explicit volunteer for this exact public panel only. Opt-in is process
 * local; callers must report every VPN state change including suspension.
 */
internal class NativePanelRelayVolunteer(private val route: NativePanelRelayRoute) : Closeable {
    init { require(route.role == RelayRole.PEER) { "Нужно приглашение участника P2P." } }
    private val executor = Executors.newFixedThreadPool(2)
    private val timer = Executors.newSingleThreadScheduledExecutor()
    private val sockets = ConcurrentHashMap.newKeySet<Socket>()
    @Volatile private var generation = 0L
    @Volatile private var active = false
    @Volatile private var closed = false

    @Synchronized fun update(explicitConsent: Boolean, vpnRunning: Boolean) {
        val enabled = explicitConsent && vpnRunning && !closed
        if (enabled == active) return
        generation++
        active = enabled
        sockets.toList().forEach { it.closeQuietly() }
        val epoch = generation
        if (enabled) executor.execute { serve(epoch) }
    }
    private fun valid(epoch: Long) = active && !closed && epoch == generation
    private fun serve(epoch: Long) {
        while (valid(epoch)) {
            val owned = mutableListOf<Socket>()
            fun track(socket: Socket) {
                owned += socket
                sockets.add(socket)
                if (!valid(epoch)) { socket.closeQuietly(); throw IOException("Sharing disabled") }
            }
            try {
                val relay = route.connect(::track)
                relay.soTimeout = SESSION_TIMEOUT.toInt()
                if (relay.getInputStream().line(128) != "OK" || !valid(epoch)) throw IOException("Relay is not available")
                // No target supplied by relay. No name lookup for the panel.
                val panel = Socket().apply { track(this) }
                try {
                    panel.connect(InetSocketAddress(route.panelAddress, 443), IO_TIMEOUT)
                } catch (e: IOException) {
                    if (valid(epoch)) runCatching { relay.sendAscii("REJECTED\n") }
                    throw e
                }
                if (!valid(epoch)) throw IOException("Sharing disabled")
                relay.soTimeout = 0
                relay.sendAscii("OK\n")
                val deadline = timer.schedule({ panel.closeQuietly(); relay.closeQuietly() }, SESSION_TIMEOUT, TimeUnit.MILLISECONDS)
                try {
                    executor.execute { try { pump(panel,relay) } catch (_: IOException) {} finally { panel.closeQuietly(); relay.closeQuietly() } }
                    pump(relay,panel)
                } finally { deadline.cancel(false) }
            } catch (_: Exception) {
                // Logs must not disclose invite grants or the panel address.
            } finally { owned.forEach { sockets.remove(it); it.closeQuietly() } }
            if (valid(epoch)) try { Thread.sleep(1000L) } catch (_: InterruptedException) { return }
        }
    }
    @Synchronized override fun close() {
        closed = true
        update(false, false)
        executor.shutdownNow()
        timer.shutdownNow()
    }
}
