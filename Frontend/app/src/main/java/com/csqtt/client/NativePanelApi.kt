package com.csqtt.client

import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.io.InterruptedIOException
import java.net.Proxy
import java.net.InetSocketAddress
import java.net.URI
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.Base64
import java.util.Locale
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLException
import javax.net.ssl.X509TrustManager

internal open class NativePanelException(message: String, val statusCode: Int? = null) : IOException(message)

internal class NativePanelTlsException : NativePanelException("Не удалось проверить TLS-сертификат панели.")

/**
 * The caller must use an IO dispatcher. One in-memory session per configured
 * HTTPS origin. This client never follows redirects or uses the system proxy.
 */
internal class NativePanelApi(
    base: String,
    certificateFingerprint: String? = null,
    private val relay: NativePanelRelayOwner? = null,
) : Closeable {
    private val origin = validateBase(base)
    private val rootPath = origin.pathSegments.dropLastWhile(String::isEmpty)
    private val http = OkHttpClient.Builder()
        .proxy(if (relay == null) Proxy.NO_PROXY else Proxy(Proxy.Type.HTTP,
            InetSocketAddress("127.0.0.1", relay.port)))
        .followRedirects(false)
        .followSslRedirects(false)
        .retryOnConnectionFailure(false)
        .connectTimeout(8, TimeUnit.SECONDS)
        .callTimeout(15, TimeUnit.SECONDS)
        .apply {
            if (relay != null) {
                require("${origin.host}:${origin.port}" == relay.authority && certificateFingerprint != null) {
                    "Панель не совпадает с закреплённым адресом P2P или отсутствует её проверенный сертификат."
                }
                proxyAuthenticator { _, response ->
                    if (response.request.header("Proxy-Authorization") != null) null
                    else response.request.newBuilder().header("Proxy-Authorization", relay.proxyAuthorization).build()
                }
            }
            if (certificateFingerprint != null) {
                val pin = parseFingerprint(certificateFingerprint)
                val trust = PinnedLeaf(pin)
                val tls = SSLContext.getInstance("TLS")
                tls.init(null, arrayOf(trust), SecureRandom())
                sslSocketFactory(tls.socketFactory, trust)
                // An explicitly verified leaf binds a self-signed panel to this
                // configured endpoint. Host check is still strictly origin-local.
                hostnameVerifier { host, session ->
                    // CONNECT already fixes the logical HTTPS port. A layered TLS
                    // session may report the proxy's physical loopback port.
                    host == origin.host && (relay != null || session.peerPort == origin.port) &&
                        (session.peerCertificates.firstOrNull() as? X509Certificate)?.let(trust::matches) == true
                }
            }
        }
        .build()
    @Volatile private var closed = false
    @Volatile private var cookie: String? = null
    val isAuthenticated: Boolean get() = !closed && cookie != null

    @Synchronized fun login(user: String, password: String) {
        cookie = null
        val response = request("POST", listOf("login"), mapOf(
            "user" to encodeCredential(user), "pass" to encodeCredential(password)
        ), unauthenticated = true)
        val session = response.cookies.firstNotNullOfOrNull { header ->
            SESSION.find(header)?.let { "${it.groupValues[1]}=${it.groupValues[2]}" }
        } ?: throw NativePanelException("Панель не выдала сеанс.")
        if (closed) throw NativePanelException("Соединение с панелью закрыто.")
        cookie = session
    }

    fun cascade(): JSONObject = JSONObject(request("GET", listOf("local-proxy")).bytes.toString(Charsets.UTF_8))
    fun createCascade(body: Map<String, Any?>) { request("POST", listOf("local-proxy"), body) }
    fun activateCascade(id: String) { request("POST", listOf("local-proxy", "activate", id), emptyMap()) }
    fun deactivateCascade() { request("POST", listOf("local-proxy", "deactivate"), emptyMap()) }
    fun deleteCascade(id: String) { request("DELETE", listOf("local-proxy", "profiles", id)) }

    fun clients(): List<Map<String, Any?>> = list("clients")
    fun groups(): List<Map<String, Any?>> = list("groups")
    fun createClient(body: Map<String, Any?>) { request("POST", listOf("clients"), body) }
    fun updateClient(password: String, body: Map<String, Any?>) { request("POST", listOf("clients", password), body) }
    fun deleteClient(password: String) { request("DELETE", listOf("clients", password)) }
    fun toggleClient(password: String) { request("POST", listOf("clients", password, "toggle")) }
    fun extendClient(password: String, days: Int) { request("POST", listOf("clients", password, "extend"), mapOf("days" to days)) }
    fun createGroup(name: String) { request("POST", listOf("groups"), mapOf("name" to name)) }
    fun updateGroup(id: String, name: String) { request("PUT", listOf("groups", id), mapOf("name" to name)) }
    fun deleteGroup(id: String) { request("DELETE", listOf("groups", id)) }
    @Synchronized fun logout() {
        try {
            if (cookie != null) request("POST", listOf("logout"))
        } finally {
            cookie = null
        }
    }

    override fun close() {
        closed = true
        cookie = null
        http.dispatcher.cancelAll()
        http.connectionPool.evictAll()
        relay?.close()
    }

    private fun endpoint(segments: List<String>): HttpUrl {
        if (segments.any { it.isBlank() || it == "." || it == ".." ||
                it.any { c -> c == '/' || c == '\\' || c.isISOControl() } }) {
            throw NativePanelException("Некорректный идентификатор.")
        }
        return origin.newBuilder().encodedPath("/").apply {
            rootPath.forEach { addPathSegment(it) }
            addPathSegment("api")
            segments.forEach { addPathSegment(it) }
        }.build()
    }

    private fun request(method: String, segments: List<String>, body: Map<String, Any?>? = null,
                        unauthenticated: Boolean = false): PanelReply {
        if (closed) throw NativePanelException("Соединение с панелью закрыто.")
        val session = if (unauthenticated) null else cookie
        if (!unauthenticated && session == null) throw NativePanelException("Войдите в панель.", 401)
        val url = endpoint(segments)
        val payload = when {
            body != null -> JSONObject(body).toString().toRequestBody(JSON)
            method == "POST" || method == "PUT" -> ByteArray(0).toRequestBody(null)
            else -> null
        }
        val outgoing = Request.Builder().url(url).header("Accept", "application/json").method(method, payload)
        if (session != null) outgoing.header("Cookie", session)
        try {
            http.newCall(outgoing.build()).execute().use { response ->
                val code = response.code
                if (!response.isSuccessful) {
                    if (code == 401 && cookie == session) cookie = null
                    throw NativePanelException(when (code) {
                        in 300..399 -> "Панель перенаправляет запрос. Проверьте её HTTPS-адрес."
                        400, 422 -> "Панель отклонила данные. Проверьте поля."
                        401, 403 -> "Панель не приняла данные входа или сеанс закончился."
                        404 -> "Запись или API панели не найдены."
                        409 -> "Такая запись уже существует."
                        429 -> "Слишком много попыток. Подождите и повторите."
                        else -> "Ошибка панели (HTTP $code)."
                    }, code)
                }
                val bytes = ByteArrayOutputStream()
                val responseBody = response.body
                if ((responseBody?.contentLength() ?: 0L) > MAX_RESPONSE) {
                    throw NativePanelException("Ответ панели слишком большой.")
                }
                responseBody?.byteStream()?.use { input ->
                    val buffer = ByteArray(8192)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (bytes.size() > MAX_RESPONSE - count) throw NativePanelException("Ответ панели слишком большой.")
                        bytes.write(buffer, 0, count)
                    }
                }
                return PanelReply(bytes.toByteArray(), response.headers("Set-Cookie"))
            }
        } catch (e: NativePanelException) {
            throw e
        } catch (_: SSLException) {
            throw NativePanelTlsException()
        } catch (_: InterruptedIOException) {
            throw NativePanelException("Панель не ответила вовремя.")
        } catch (e: IOException) {
            if (relay != null && e.message == "Unexpected response code for CONNECT: 503") {
                throw NativePanelException("В данный момент нет доступных пиров.")
            }
            throw NativePanelException("Не удалось связаться с панелью.")
        }
    }

    private fun list(name: String): List<Map<String, Any?>> {
        val bytes = request("GET", listOf(name)).bytes
        return try {
            val values = JSONArray(bytes.toString(Charsets.UTF_8))
            (0 until values.length()).map { objectToMap(values.getJSONObject(it), 0) }
        } catch (_: Exception) {
            throw NativePanelException("Панель вернула неподдерживаемый ответ.")
        }
    }

    private class PinnedLeaf(private val expected: ByteArray) : X509TrustManager {
        fun matches(cert: X509Certificate): Boolean = try {
            cert.checkValidity()
            MessageDigest.isEqual(expected, MessageDigest.getInstance("SHA-256").digest(cert.encoded))
        } catch (_: CertificateException) {
            false
        }
        override fun checkServerTrusted(chain: Array<out X509Certificate>, authType: String) {
            val leaf = chain.firstOrNull() ?: throw CertificateException("Missing leaf")
            if (!matches(leaf)) throw CertificateException("Leaf fingerprint mismatch")
        }
        override fun checkClientTrusted(chain: Array<out X509Certificate>, authType: String) {
            throw CertificateException("Client authentication not supported")
        }
        override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
    }

    private class PanelReply(val bytes: ByteArray, val cookies: List<String>)

    companion object {
        private val JSON = "application/json; charset=utf-8".toMediaType()
        private val SESSION = Regex("^([a-zA-Z0-9_-]+_session)=([a-zA-Z0-9_-]{16,128})(?:;|$)")
        private const val MAX_RESPONSE = 4 * 1024 * 1024
        private val BAD_PATH_ENCODING = Regex("(?i)%(?:2f|5c)")

        internal fun validateBase(value: String): HttpUrl {
            val message = "Укажите HTTPS-адрес панели без логина, параметров и якоря."
            val raw = try { URI(value) } catch (_: Exception) { throw NativePanelException(message) }
            if (!raw.scheme.equals("https", ignoreCase = true) || raw.rawAuthority.isNullOrBlank() ||
                raw.rawAuthority.contains('@') || raw.rawQuery != null || raw.rawFragment != null ||
                BAD_PATH_ENCODING.containsMatchIn(raw.rawPath.orEmpty()) || raw.path.orEmpty().split('/').any {
                    it == "." || it == ".." || it.any { c -> c == '\\' || c.isISOControl() }
                }) throw NativePanelException(message)
            return value.toHttpUrlOrNull()?.takeIf { it.isHttps && it.host.isNotEmpty() } ?: throw NativePanelException(message)
        }

        internal fun parseFingerprint(value: String): ByteArray {
            val hex = value.replace(":", "").trim().lowercase(Locale.ROOT)
            if (!hex.matches(Regex("[a-f0-9]{64}"))) throw NativePanelException("Некорректный отпечаток SHA-256.")
            return ByteArray(32) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        }

        internal fun encodeCredential(value: String): String =
            "c1:" + Base64.getEncoder().encodeToString(value.toByteArray(Charsets.UTF_8).map { (it + 47).toByte() }.toByteArray())

        private fun objectToMap(value: JSONObject, depth: Int): Map<String, Any?> {
            check(depth <= 32)
            return value.keys().asSequence().associateWith { normalizeJson(value.get(it), depth + 1) }
        }

        private fun normalizeJson(value: Any?, depth: Int): Any? {
            check(depth <= 32)
            return when (value) {
                null, JSONObject.NULL -> null
                is JSONObject -> objectToMap(value, depth)
                is JSONArray -> (0 until value.length()).map { normalizeJson(value.get(it), depth + 1) }
                else -> value
            }
        }
    }
}

/**
 * UI adapter. Never returns panel passwords, hashes, cookies, or backend IDs
 * used as credentials; actions receive only per-session random handles.
 * Invoke from a serialized IO coroutine and close on host destruction.
 */
internal class NativePanelSession(
    private val openBrowser: (String) -> Unit,
) : Closeable {
    private var name = ""
    private var address = ""
    private var user = ""
    private var relaySession = false
    @Volatile private var dead = false
    @Volatile private var api: NativePanelApi? = null
    private var clients = emptyMap<String, Map<String, Any?>>()
    private var groups = emptyMap<String, Map<String, Any?>>()
    private var cascade: Map<String, Any?> = emptyMap()
    private var cascadeSelected = false

    @Synchronized fun action(
        op: String,
        args: Map<String, Any?>,
        ownerRoutes: List<NativePanelRelayRoute> = emptyList(),
    ): Map<String, Any?> {
        check(!dead) { "Соединение с панелью закрыто." }
        fun field(key: String) = args[key]?.toString().orEmpty()
        fun handle() = field("id").ifBlank { field("target") }
        fun requireApi(): NativePanelApi = api?.takeIf(NativePanelApi::isAuthenticated)
            ?: throw NativePanelException("Войдите в панель.", 401)
        fun configured() = field("url").trim().ifBlank { address }
        fun matchingRoutes(url: String): List<NativePanelRelayRoute> {
            if (ownerRoutes.isEmpty() || url.isBlank()) return emptyList()
            val https = NativePanelApi.validateBase(url)
            return ownerRoutes.filter {
                it.role == RelayRole.OWNER && "${https.host}:${https.port}" == it.authority
            }
        }
        fun selectedClient(): Map<String, Any?> = requireNotNull(clients[handle()]) { "Обновите список конфигов." }
        fun selectedGroup(): Map<String, Any?> = requireNotNull(groups[handle()]) { "Обновите список групп." }
        fun groupName(): String = field("name").trim().also {
            require(it.toByteArray(Charsets.UTF_8).size in 1..64) { "Название группы: от 1 до 64 байт." }
        }
        try {
            when (op) {
                "panel.open" -> {
                    val host = field("host").trim()
                    val hostPart = if (host.contains(':') && !host.startsWith('[')) "[$host]" else host
                    val port = field("port").toIntOrNull()?.let { ":$it" }.orEmpty()
                    val path = field("path").trim('/').let { if (it.isNotBlank()) "/$it" else "" }
                    val url = field("url").trim().ifBlank { if (host.isBlank()) "" else "https://$hostPart$port$path" }
                    val validated = if (url.isBlank()) "" else NativePanelApi.validateBase(url).toString()
                    dropSession()
                    address = validated
                    name = field("name").ifBlank { host }
                    user = field("user").ifBlank { field("username") }
                }
                "panel.browser" -> openBrowser(NativePanelApi.validateBase(configured()).toString())
                "panel.login" -> {
                    val url = NativePanelApi.validateBase(configured()).toString()
                    val login = field("user").ifBlank { user }
                    val password = field("password")
                    require(login.isNotEmpty() && password.isNotEmpty()) { "Введите логин и пароль панели." }
                    dropSession()
                    val routes = matchingRoutes(url)
                    val useRelay = args["p2p"]?.toString()?.toBooleanStrictOrNull() ?: routes.isNotEmpty()
                    val fingerprint = if (useRelay) {
                        require(routes.isNotEmpty()) { "Импортируйте приглашение владельца P2P для этой панели." }
                        val pins = routes.map { NativePanelApi.parseFingerprint(requireNotNull(it.panelFingerprint)).toList() }
                        require(pins.distinct().size == 1) { "Приглашения P2P содержат разные отпечатки панели." }
                        routes.first().panelFingerprint
                    } else field("pin").trim().takeIf(String::isNotBlank)
                    val relay = if (useRelay) NativePanelRelayOwner(routes) else null
                    val candidate = try {
                        NativePanelApi(url, fingerprint, relay)
                    } catch (e: Exception) {
                        relay?.close()
                        throw e
                    }
                    api = candidate
                    try {
                        check(!dead) { "Соединение с панелью закрыто." }
                        candidate.login(login, password)
                        refresh(candidate)
                        relaySession=useRelay
                        address = url
                        user = login
                    } catch (e: Exception) {
                        dropSession()
                        throw e
                    }
                }
                "panel.cascade.load" -> {
                    refreshCascade(requireApi())
                    cascadeSelected = true
                }
                "panel.configs" -> cascadeSelected = false
                "panel.cascade.create" -> {
                    val port = field("port").toIntOrNull()?.takeIf { it in 1..65535 }
                        ?: error("Укажите порт SOCKS5 от 1 до 65535")
                    val session = requireApi()
                    session.createCascade(mapOf("name" to field("name"), "port" to port,
                        "username" to field("user"), "password" to field("password")))
                    refreshCascade(session)
                }
                "panel.cascade.activate", "panel.cascade.delete", "panel.cascade.deactivate" -> {
                    val session = requireApi()
                    when (op) {
                        "panel.cascade.activate" -> session.activateCascade(handle())
                        "panel.cascade.delete" -> session.deleteCascade(handle())
                        else -> session.deactivateCascade()
                    }
                    refreshCascade(session)
                }
                "panel.refresh" -> refresh(requireApi())
                "panel.logout" -> try {
                    api?.logout()
                } finally {
                    dropSession()
                }
                "panel.group.save" -> {
                    val session = requireApi()
                    if (handle().isBlank()) session.createGroup(groupName())
                    else session.updateGroup(rawGroupId(selectedGroup()), groupName())
                    refresh(session)
                }
                "panel.group.delete" -> {
                    val session = requireApi()
                    session.deleteGroup(rawGroupId(selectedGroup()))
                    refresh(session)
                }
                "panel.client.save" -> {
                    val session = requireApi()
                    val previous = if (handle().isBlank()) null else selectedClient()
                    val incomingName = field("name").trim()
                    val daysInput = field("days").trim()
                    val remaining = remainingDays(previous?.get("expires"))
                    val days = (if (daysInput.isEmpty() && previous != null) remaining else daysInput.toIntOrNull())
                    val workers = field("workers").ifBlank { "0" }.toIntOrNull()
                    require(incomingName.length in 1..128 && days != null && days in 0..3650 && workers != null &&
                        (workers == 0 || workers in 3..100)) { "Проверьте имя, срок (0–3650) и потоки (0 или 3–100)." }
                    val groupHandle = field("groupId").ifBlank { field("group") }
                    val groupId = if (groupHandle.isEmpty()) "" else rawGroupId(
                        requireNotNull(groups[groupHandle]) { "Выберите установленную группу." })
                    val payload = mutableMapOf<String, Any?>(
                        "name" to incomingName, "days" to days, "workers" to workers, "group_id" to groupId,
                    )
                    if (previous != null) {
                        payload["hash"] = previous["vk_hashes"] ?: previous["vk_hash"] ?: ""
                        payload["vk_token"] = previous["vk_token"] == true
                        (previous["peer_port"] as? Number)?.takeIf { it.toInt() > 0 }?.let { payload["peer_port"] = it }
                        (previous["local_port"] as? Number)?.let { payload["local_port"] = it }
                        payload["preserve_expiry"] = daysInput.isEmpty()
                        session.updateClient(rawPassword(previous), payload)
                    } else session.createClient(payload)
                    refresh(session)
                }
                "panel.client.toggle","panel.client.delete","panel.client.extend" -> {
                    val session = requireApi()
                    val password = rawPassword(selectedClient())
                    when (op) {
                        "panel.client.toggle" -> session.toggleClient(password)
                        "panel.client.delete" -> session.deleteClient(password)
                        else -> {
                            val days = field("days").toIntOrNull()
                            require(days != null && days in 1..3650) { "Срок: от 1 до 3650 дней." }
                            session.extendClient(password, days)
                        }
                    }
                    refresh(session)
                }
                else -> throw IllegalArgumentException("Неизвестное действие панели.")
            }
            return snapshot() + ("relayPreferred" to matchingRoutes(address).isNotEmpty())
        } catch (e: NativePanelException) {
            if (e.statusCode == 401) dropSession()
            throw e
        }
    }

    /** Only for an explicit clipboard action in the trusted host. */
    @Synchronized fun clientLink(id: String): String {
        if (api?.isAuthenticated != true || dead) throw NativePanelException("Войдите в панель.", 401)
        val link = clients[id]?.get("link") as? String
        return requireNotNull(link?.takeIf { it.isNotBlank() && it.length <= 65_536 }) {
            "У конфига нет ссылки."
        }
    }

    private fun snapshot(): Map<String, Any?> {
        val groupIds = groups.entries.associate { rawGroupId(it.value) to it.key }
        return mapOf(
            "relayEnabled" to relaySession,
            "cascade" to cascade,
            "cascadeSelected" to cascadeSelected,
        "authorized" to (api?.isAuthenticated == true),
            "name" to name,"url" to address,"user" to user,
            "clients" to clients.map { (id, row) ->
                val group = row["group_id"]?.toString().orEmpty()
                val opaqueGroup = groupIds[group].orEmpty()
                mapOf("id" to id,"name" to row["name"]?.toString().orEmpty(),
                    "workers" to ((row["workers"] as? Number)?.toInt() ?: 0),
                    "days" to remainingDays(row["expires"]), "expires" to row["expires"], "groupId" to opaqueGroup,
                    "groupName" to groups[opaqueGroup]?.get("name"), "active" to (row["active"] == true),
                    "hasLink" to ((row["link"] as? String)?.isNotBlank() == true),
                )
            },
            "groups" to groups.map { (id,row) ->
                mapOf("id" to id,"name" to row["name"]?.toString().orEmpty(),
                    "member_count" to ((row["member_count"] as? Number)?.toInt() ?: 0))
            },
        )
    }

    private fun refreshCascade(session: NativePanelApi) {
        val data = session.cascade()
        val active = data.optString("active_profile_id")
        val profiles = data.optJSONArray("profiles")
        cascade = mapOf(
            "active" to active.isNotBlank(),
            "routeActive" to data.optBoolean("route_active"),
            "profiles" to (0 until (profiles?.length() ?: 0)).mapNotNull { index ->
                val row = profiles?.optJSONObject(index) ?: return@mapNotNull null
                val id = row.optString("id")
                mapOf("id" to id, "name" to row.optString("name"), "port" to row.optInt("port"),
                    "active" to (id == active))
            },
        )
    }

    private fun refresh(session: NativePanelApi) {
        val newClients = session.clients().filter { it["password"] is String }
        val newGroups = session.groups().filter { it["id"] is String || it["id"] is Number }
        clients = mergeHandles(clients, newClients, ::rawPassword)
        groups = mergeHandles(groups, newGroups, ::rawGroupId)
    }

    private fun mergeHandles(old: Map<String, Map<String, Any?>>, new: List<Map<String, Any?>>,
                             nativeId: (Map<String, Any?>) -> String): Map<String, Map<String, Any?>> {
        val byNative = old.entries.associate { nativeId(it.value) to it.key }
        return new.associateBy { byNative[nativeId(it)] ?: java.util.UUID.randomUUID().toString() }
    }

    private fun rawPassword(row: Map<String, Any?>) = row["password"] as String
    private fun rawGroupId(row: Map<String, Any?>) = row["id"].toString()
    private fun remainingDays(expiry: Any?): Int {
        val expires = (expiry as? Number)?.toLong() ?: 0
        if (expires <= 0) return 0
        val now = System.currentTimeMillis() / 1000L
        return (((expires.coerceAtMost(now + 3660L * 86400) - now) + 86399L) / 86400L).coerceIn(1,3650).toInt()
    }

    private fun dropSession() {
        api?.close()
        api = null
        relaySession=false
        clients = emptyMap()
        groups = emptyMap()
        cascade = emptyMap()
        cascadeSelected = false
    }

    fun reset() {
        api?.close()
        synchronized(this) { dropSession(); name=""; address=""; user="" }
    }

    override fun close() {
        dead = true
        api?.close()
        synchronized(this) { dropSession() }
    }
}
