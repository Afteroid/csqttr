package csqttr.quic.amurcanov

import android.content.Context
import android.net.Uri
import android.util.AtomicFile
import android.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import okio.ByteString.Companion.toByteString
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.InetAddress
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

internal class WebTurnAccounts(context: Context) {
    private val app = context.applicationContext
    private val preferences = app.getSharedPreferences("web_turn_accounts", Context.MODE_PRIVATE)
    private val secrets = SecureStringStore(app)

    fun account(provider: String): JSONObject? = secrets.decrypt(preferences.getString(provider, null))
        ?.let { runCatching { JSONObject(it) }.getOrNull() }

    fun save(provider: String, account: JSONObject) {
        check(preferences.edit().putString(provider, secrets.encrypt(account.toString())).commit())
    }

    suspend fun replace(provider: String, account: JSONObject) = lock.withLock {
        withContext(Dispatchers.IO) {
            save(provider, account)
            File(app.filesDir, "csqtt/$provider-turn.json").delete()
            if (provider == "dion") {
                closeDionConference()
                File(app.filesDir, "csqtt/dion-session.json").delete()
            }
        }
    }

    suspend fun remove(provider: String) = lock.withLock {
        withContext(Dispatchers.IO) {
            check(preferences.edit().remove(provider).commit())
            File(app.filesDir, "csqtt/$provider-turn.json").delete()
            if (provider == "dion") {
                closeDionConference()
                File(app.filesDir, "csqtt/dion-session.json").delete()
            } else {
                File(app.filesDir, "csqtt/max-binding.json").delete()
            }
        }
    }

    suspend fun prepare(provider: String, force: Boolean = false): String = lock.withLock {
        withContext(Dispatchers.IO) {
            val account = checkNotNull(account(provider)) {
                "Сначала войдите в ${provider.uppercase()} в настройках."
            }
            val file = File(app.filesDir, "csqtt/$provider-turn.json")
            val previous = runCatching { JSONObject(file.readText()) }.getOrNull()
                ?.optJSONArray("assignments")?.optJSONObject(0)
            if (!force &&
                (provider == "max" || dionConference.get() != null) &&
                previous?.optLong("expires_at", 0)?.let { it > now() + 60 } == true
            ) {
                return@withContext file.absolutePath
            }
            val assignments = if (provider == "max") maxTurn(account) else dionTurn(account)
            file.parentFile?.mkdirs()
            val atomic = AtomicFile(file)
            val stream = atomic.startWrite()
            try {
                stream.write(JSONObject().put("assignments", assignments).toString().toByteArray())
                atomic.finishWrite(stream)
            } catch (error: Exception) {
                atomic.failWrite(stream)
                throw error
            }
            file.absolutePath
        }
    }

    private fun dionRequest(path: String) = Request.Builder().url(DION_API + path)
        .header("Origin", DION_WEB).header("Referer", "$DION_WEB/")
        .header("User-Agent", MAX_AGENT).header("Accept", "application/json")
        .header("X-Request-Id", UUID.randomUUID().toString())
        .header("d-platform", "web").header("d-browser-type", "Chrome")
        .header("d-browser-version", "144.0.0.0").header("d-device-type", "desktop")
        .header("d-os", "Windows").header("d-os-version", "10.0")

    private fun dionAccess(account: JSONObject): String {
        val token = account.getString("access_token")
        val expires = runCatching {
            val body = Base64.decode(token.split('.')[1], Base64.URL_SAFE or Base64.NO_WRAP)
            JSONObject(String(body, Charsets.UTF_8)).getLong("exp")
        }.getOrDefault(0)
        if (expires > now() + 60) return token
        val refresh = account.optString("refresh_token")
        check(refresh.isNotBlank()) { "Войдите в Дион повторно." }
        val request = dionRequest("/platform/v1/auth/refresh/web")
            .header("Cookie", "vc-access-token=$token; vc-refresh-token=$refresh")
            .post(ByteArray(0).toRequestBody()).build()
        return http.newCall(request).execute().use { response ->
            val json = readJson(response, "Обновление сессии Диона")
            fun cookie(name: String) = response.headers("Set-Cookie").firstNotNullOfOrNull {
                it.substringBefore(';').takeIf { value -> value.startsWith("$name=") }?.substringAfter('=')
            }
            val access = json.optString("access_token").ifBlank {
                cookie("vc-authentication-token") ?: cookie("vc-access-token").orEmpty()
            }
            check(access.isNotBlank()) { "Дион не вернул токен. Войдите повторно." }
            account.put("access_token", access).put(
                "refresh_token",
                json.optString("refresh_token").ifBlank { cookie("vc-refresh-token") ?: refresh },
            )
            save("dion", account)
            access
        }
    }

    private suspend fun dionTurn(account: JSONObject): JSONArray {
        val event = dionPost("/conference/v1/events", dionAccess(account), JSONObject().put("type", "temporary"))
        val eventId = event.getString("id")
        val guest = dionPost(
            "/platform/v1/users/register/guest",
            "",
            JSONObject().put("event_id", eventId).put("name", "Guest_${UUID.randomUUID().toString().take(8)}"),
        )
        val session = UUID.randomUUID().toString()
        val ticket = dionPost(
            "/conference/v1/connect/wss",
            guest.getString("access_token"),
            JSONObject().put("session_id", session),
        ).getString("url")
        val uri = Uri.parse(ticket)
        require(
            uri.scheme == "wss" && uri.userInfo == null && uri.port in listOf(-1, 443) &&
                (uri.host == "dion.vc" || uri.host?.endsWith(".dion.vc") == true),
        ) { "Некорректный адрес конференции Диона." }
        val url = ticket.replaceFirst("wss:", "https:").toHttpUrl().newBuilder()
            .setQueryParameter("socket_version", "2.0").build()
        return withTimeout(20_000) {
            exchange(Request.Builder().url(url).header("Origin", DION_WEB).build(), retainDion = true) { socket, messages ->
                check(JSONObject(messages.receive().utf8()).optString("method") == "server:notify:main:connected") {
                    "Дион не подтвердил подключение к конференции."
                }
                check(
                    socket.send(
                        JSONObject().put("jsonrpc", "2.0")
                            .put("method", "client:main:request:subscribe:conference")
                            .put(
                                "params",
                                JSONObject().put("event_id", eventId).put("conf_user_session_id", session)
                                    .put("main_user_session_id", JSONObject.NULL).put("product_version", "6.14.0")
                                    .put("subscription_version", "2.0"),
                            ).toString(),
                    ),
                )
                repeat(64) {
                    val frame = JSONObject(messages.receive().utf8())
                    check(frame.isNull("error") && frame.optString("method") != "server:you_kicked") {
                        "Дион отклонил вход в конференцию."
                    }
                    if (frame.optString("method") == "server:you_joined") {
                        return@exchange DionTurnRelay.assignment(
                            frame.getJSONObject("params").getJSONArray("ice_servers"),
                            now() + 300,
                        )
                    }
                }
                error("Дион не выдал TURN.")
            }
        }
    }

    private fun dionPost(path: String, token: String, body: JSONObject): JSONObject {
        val request = dionRequest(path).post(body.toString().toRequestBody("application/json".toMediaType()))
        if (token.isNotEmpty()) request.header("Authorization", "Bearer $token")
        return http.newCall(request.build()).execute().use { readJson(it, "Дион") }
    }

    private suspend fun maxTurn(account: JSONObject): JSONArray {
        val device = account.getString("device_id")
        val token = withTimeout(20_000) {
            exchange(
                Request.Builder().url("wss://api.oneme.ru/websocket").header("Origin", MAX_WEB)
                    .header("User-Agent", MAX_AGENT).build(),
            ) { socket, messages ->
                var sequence = 0
                suspend fun command(opcode: Int, body: JSONObject): JSONObject {
                    val seq = ++sequence
                    check(socket.send(MaxWire.encode(seq, opcode, body).toByteString()))
                    repeat(64) {
                        val response = MaxWire.response(messages.receive().toByteArray(), seq, opcode)
                        if (response != null) return response
                    }
                    error("MAX не ответил на запрос.")
                }
                command(
                    6,
                    JSONObject().put("deviceId", device).put("clientSessionId", System.currentTimeMillis())
                        .put(
                            "userAgent",
                            JSONObject().put("deviceType", "WEB").put("pushDeviceType", "WEBPUSH")
                                .put("locale", "ru").put("deviceLocale", "ru").put("osVersion", "Windows")
                                .put("deviceName", "Chrome").put("headerUserAgent", MAX_AGENT).put("isPwa", false)
                                .put("appVersion", "26.12.1").put("screen", "1080x1920 1.0x").put("timezone", "Europe/Moscow"),
                        ),
                )
                val storedToken = account.getString("token")
                val reply = command(
                    19,
                    JSONObject().put("token", storedToken).put("interactive", true)
                        .put("chatsCount", 0).put("chatsSync", 0).put("contactsSync", 0)
                        .put("presenceSync", 0).put("draftsSync", 0),
                )
                val renewed = reply.optJSONObject("tokenAttrs")?.optJSONObject("LOGIN")?.optString("token")
                    ?.takeIf(String::isNotBlank) ?: reply.optString("token")
                if (renewed.isNotBlank() && renewed != storedToken) save("max", account.put("token", renewed))
                command(158, JSONObject()).getString("token").also {
                    check(it.isNotBlank() && it != account.getString("token")) { "MAX не выдал токен звонка." }
                }
            }
        }
        val sessionData = JSONObject().put("auth_token", token).put("client_type", "SDK_JS")
            .put("client_version", "1.1").put("device_id", device).put("version", 3)
        val sessionKey = maxCall("auth.anonymLogin", "session_data" to sessionData.toString()).getString("session_key")
        fun createConversation(): String {
            val id = UUID.randomUUID().toString()
            val payload = JSONObject().put("chat_id", account.getString("group_id")).put("is_video", false)
            return try {
                val started = maxCall(
                    "vchat.startConversation",
                    "session_key" to sessionKey,
                    "conversationId" to id,
                    "isVideo" to "false",
                    "protocolVersion" to "5",
                    "payload" to payload.toString(),
                )
                started.optString("id").ifBlank { started.optString("conversationId", id) }
            } catch (error: MaxCallError) {
                if (error.code != "1114") throw error
                id
            }
        }
        var conversation = account.optString("conversation_id").ifBlank(::createConversation)
        fun parameters() = maxCall("vchat.getConversationParams", "session_key" to sessionKey, "conversationId" to conversation)
        val response = try {
            parameters()
        } catch (error: MaxCallError) {
            if (error.code != "951" && error.code != "300") throw error
            conversation = createConversation()
            parameters()
        }
        val servers = JSONArray()
        response.optJSONObject("turn_server")?.let(servers::put)
        for (field in listOf("turn_servers", "iceServers")) {
            val values = response.optJSONArray(field) ?: continue
            for (index in 0 until values.length()) servers.put(values.optJSONObject(index))
        }
        return turnAssignments(servers, 300).also {
            save("max", account.put("conversation_id", conversation))
        }
    }

    suspend fun enrichProfile(provider: String, account: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        if (provider == "dion") {
            runCatching {
                val token = dionAccess(account)
                var name = ""
                var avatar = ""
                val jwtParts = token.split('.')
                if (jwtParts.size >= 2) {
                    val claims = runCatching {
                        val decoded = Base64.decode(jwtParts[1], Base64.URL_SAFE or Base64.NO_WRAP)
                        JSONObject(String(decoded, Charsets.UTF_8))
                    }.getOrNull()
                    if (claims != null) {
                        val full = listOf(claims.optString("given_name"), claims.optString("family_name"))
                            .filter { it.isNotBlank() }.joinToString(" ").trim()
                        name = claims.optString("preferred_username").ifBlank {
                            claims.optString("name").ifBlank {
                                full.ifBlank { claims.optString("email").substringBefore('@') }
                            }
                        }
                        avatar = claims.optString("picture")
                    }
                }
                for (path in listOf("/platform/v1/users/me", "/platform/v2/users/me")) {
                    val req = dionRequest(path).header("Authorization", "Bearer $token").get().build()
                    val me = runCatching { http.newCall(req).execute().use { if (it.isSuccessful) readJson(it, "Дион") else null } }.getOrNull()
                    if (me != null) {
                        val userObj = me.optJSONObject("user") ?: me.optJSONObject("data") ?: me
                        val full = listOf(userObj.optString("first_name"), userObj.optString("last_name"))
                            .filter { it.isNotBlank() }.joinToString(" ").trim()
                        val apiName = userObj.optString("username").ifBlank {
                            userObj.optString("name").ifBlank {
                                full.ifBlank { userObj.optString("email").substringBefore('@') }
                            }
                        }
                        if (apiName.isNotBlank()) name = apiName
                        val apiAvatar = userObj.optString("avatar_url").ifBlank {
                            userObj.optString("avatar").ifBlank {
                                userObj.optString("photo_url").ifBlank { userObj.optString("picture") }
                            }
                        }
                        if (apiAvatar.isNotBlank()) avatar = apiAvatar
                        break
                    }
                }
                if (name.isNotBlank()) account.put("display_name", name)
                if (avatar.isNotBlank()) account.put("avatar_url", avatar)
                save("dion", account)
            }
        } else if (provider == "max") {
            runCatching {
                val device = account.getString("device_id")
                val storedToken = account.getString("token")
                val reply = withTimeout(12_000) {
                    exchange(
                        Request.Builder().url("wss://api.oneme.ru/websocket").header("Origin", MAX_WEB)
                            .header("User-Agent", MAX_AGENT).build(),
                    ) { socket, messages ->
                        var sequence = 0
                        suspend fun command(opcode: Int, body: JSONObject): JSONObject {
                            val seq = ++sequence
                            check(socket.send(MaxWire.encode(seq, opcode, body).toByteString()))
                            repeat(32) {
                                val response = MaxWire.response(messages.receive().toByteArray(), seq, opcode)
                                if (response != null) return response
                            }
                            error("MAX timeout")
                        }
                        command(
                            6,
                            JSONObject().put("deviceId", device).put("clientSessionId", System.currentTimeMillis())
                                .put(
                                    "userAgent",
                                    JSONObject().put("deviceType", "WEB").put("pushDeviceType", "WEBPUSH")
                                        .put("locale", "ru").put("deviceLocale", "ru").put("osVersion", "Windows")
                                        .put("deviceName", "Chrome").put("headerUserAgent", MAX_AGENT).put("isPwa", false)
                                        .put("appVersion", "26.12.1").put("screen", "1080x1920 1.0x").put("timezone", "Europe/Moscow"),
                                ),
                        )
                        command(
                            19,
                            JSONObject().put("token", storedToken).put("interactive", true)
                                .put("chatsCount", 0).put("chatsSync", 0).put("contactsSync", 0)
                                .put("presenceSync", 0).put("draftsSync", 0),
                        )
                    }
                }
                val profile = reply.optJSONObject("profile")
                val contact = profile?.optJSONObject("contact") ?: reply.optJSONObject("contact") ?: profile
                if (contact != null) {
                    val link = contact.optString("link").trim()
                    val handle = link.substringAfterLast('/').trim().takeIf { it.isNotBlank() }?.let {
                        if (it.startsWith("@")) it else "@$it"
                    }
                    val namesArr = contact.optJSONArray("names")
                    val firstEntry = namesArr?.optJSONObject(0)
                    val fullName = firstEntry?.let { n ->
                        val combined = listOf(n.optString("firstName"), n.optString("lastName"))
                            .filter { it.isNotBlank() }.joinToString(" ").trim()
                        n.optString("name").ifBlank { combined }
                    }.orEmpty().ifBlank { contact.optString("name") }
                    val display = handle ?: fullName
                    val avatar = contact.optString("baseUrl").ifBlank {
                        contact.optString("baseRawUrl").ifBlank {
                            contact.optString("photoUrl").ifBlank { contact.optString("avatarUrl") }
                        }
                    }
                    if (display.isNotBlank()) account.put("display_name", display)
                    if (avatar.isNotBlank()) account.put("avatar_url", avatar)
                    save("max", account)
                }
            }
        }
        account
    }

    private class MaxCallError(val code: String) : IllegalStateException("Сервис звонков MAX отклонил запрос ($code).")

    private fun maxCall(method: String, vararg fields: Pair<String, String>): JSONObject {
        val body = FormBody.Builder().add("method", method).add("format", "JSON")
            .add("application_key", "CNHIJPLGDIHBABABA")
        fields.forEach { (key, value) -> body.add(key, value) }
        val request = Request.Builder().url("https://calls.okcdn.ru/fb.do").header("Origin", MAX_WEB).post(body.build())
        return http.newCall(request.build()).execute().use {
            val json = readJson(it, "Звонки MAX")
            val nested = json.optJSONObject("error")
            val code = nested?.optString("error_code") ?: json.optString("error_code")
            if (nested != null || code !in setOf("", "0", "null") ||
                json.optString("error") !in setOf("", "0", "null", "false")
            ) throw MaxCallError(code)
            json
        }
    }

    private fun turnAssignments(servers: JSONArray, seconds: Long): JSONArray {
        val assignments = JSONArray()
        for (index in 0 until servers.length()) {
            val server = servers.optJSONObject(index) ?: continue
            val username = server.optString("username")
            val password = server.optString("credential").ifBlank { server.optString("password") }
            val urls = when (val value = server.opt("urls")) {
                is JSONArray -> (0 until value.length()).map { value.optString(it) }
                is String -> listOf(value)
                else -> listOf(server.optString("url"))
            }.filter { it.startsWith("turn:") || it.startsWith("turns:") }
            if (username.isBlank() || password.isBlank() || urls.isEmpty()) continue
            assignments.put(
                JSONObject().put("username", username).put("password", password)
                    .put("urls", JSONArray(urls)).put("expires_at", now() + seconds),
            )
        }
        check(assignments.length() > 0) { "Сервис не выдал TURN." }
        return assignments
    }

    private suspend fun <T> exchange(
        request: Request,
        retainDion: Boolean = false,
        block: suspend (WebSocket, Channel<ByteString>) -> T,
    ): T {
        val messages = Channel<ByteString>(32)
        val retained = AtomicBoolean(false)
        val socket = http.newWebSocket(request, object : WebSocketListener() {
            override fun onMessage(webSocket: WebSocket, text: String) =
                onMessage(webSocket, text.toByteArray().toByteString())

            override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                if (retained.get()) return
                if (request.url.host == "api.oneme.ru" && bytes.size >= 10 &&
                    bytes[0] == 10.toByte() && bytes[1] == 0.toByte()
                ) return
                if (bytes.size > 4 * 1024 * 1024 || messages.trySend(bytes).isFailure) {
                    messages.close(IllegalStateException("Некорректный ответ сервиса."))
                    webSocket.cancel()
                }
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                if (retainDion) dionConference.compareAndSet(webSocket, null)
                messages.close(IllegalStateException("Сервис закрыл соединение."))
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (retainDion) dionConference.compareAndSet(webSocket, null)
                messages.close(IllegalStateException("Не удалось подключиться к сервису."))
            }
        })
        try {
            val result = block(socket, messages)
            if (retainDion) {
                retained.set(true)
                dionConference.getAndSet(socket)?.cancel()
            }
            return result
        } finally {
            if (!retained.get()) socket.cancel()
            messages.cancel()
        }
    }

    private fun readJson(response: Response, service: String): JSONObject {
        check(response.isSuccessful) { "$service: HTTP ${response.code}." }
        val source = checkNotNull(response.body).source()
        check(!source.request(1_048_577)) { "$service: слишком большой ответ." }
        val raw = source.readUtf8()
        return runCatching { JSONObject(raw) }.getOrElse { error("$service: непонятный ответ.") }
    }

    companion object {
        const val DION_WEB = "https://dion.vc"
        const val DION_API = "https://api.dion.vc"
        const val MAX_WEB = "https://web.max.ru"
        const val MAX_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36"
        private val lock = Mutex()
        private val dionConference = AtomicReference<WebSocket?>()

        fun isDionConferenceActive(): Boolean = dionConference.get() != null

        fun closeDionConference() {
            dionConference.getAndSet(null)?.cancel()
        }

        private val http = OkHttpClient.Builder().followRedirects(false).followSslRedirects(false)
            .connectTimeout(10, TimeUnit.SECONDS).callTimeout(15, TimeUnit.SECONDS).build()

        private fun now() = System.currentTimeMillis() / 1000L
    }
}
