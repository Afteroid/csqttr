package csqttr.quic.amurcanov

import org.json.JSONArray
import org.json.JSONObject
import java.net.Inet4Address
import java.net.InetAddress
import java.net.URI
import java.util.Locale

internal object DionTurnRelay {
    private data class Endpoint(val secure: Boolean, val host: String, val port: Int, val query: String?)

    fun assignment(
        servers: JSONArray,
        expiresAt: Long,
        resolve: (String) -> Inet4Address? = { host ->
            InetAddress.getAllByName(host).firstNotNullOfOrNull { it as? Inet4Address }
        },
    ): JSONArray {
        val resolvedIps = HashMap<String, String?>()
        for (index in 0 until servers.length()) {
            val server = servers.optJSONObject(index) ?: continue
            val username = server.optString("username")
            val credential = server.optString("credential")
            if (username.isBlank() || credential.isBlank()) continue
            val endpoints = urls(server).mapNotNull(::parseEndpoint)
            val urls = endpoints.mapNotNull { endpoint ->
                val query = endpoint.query?.let { "?$it" }.orEmpty()
                if (endpoint.secure) {
                    "turns:${endpoint.host}:${endpoint.port}$query"
                } else {
                    val ip = resolvedIps.getOrPut(endpoint.host) { resolve(endpoint.host)?.hostAddress }
                        ?: return@mapNotNull null
                    "turn:$ip:${endpoint.port}$query"
                }
            }.distinct()
            if (urls.isEmpty()) continue
            return JSONArray().put(
                JSONObject()
                    .put("username", username)
                    .put("password", credential)
                    .put("urls", JSONArray(urls))
                    .put("expires_at", expiresAt),
            )
        }
        if (resolvedIps.isNotEmpty() && resolvedIps.values.all { it == null }) {
            error("Не найден IPv4 TURN-сервера Диона.")
        }
        error("Дион не выдал логин TURN.")
    }

    private fun urls(server: JSONObject): List<String> = when (val value = server.opt("urls")) {
        is String -> listOf(value)
        is JSONArray -> (0 until value.length()).mapNotNull { value.opt(it) as? String }
        else -> emptyList()
    }

    private fun parseEndpoint(raw: String): Endpoint? {
        val url = raw.trim()
        val secure = when {
            url.startsWith("turns:") -> true
            url.startsWith("turn:") -> false
            else -> return null
        }
        val scheme = if (secure) "turns" else "turn"
        val body = url.removePrefix("$scheme:").removePrefix("//")
        val parsed = runCatching { URI("$scheme://$body") }.getOrNull()
            ?: return null
        val host = parsed.host?.lowercase(Locale.ROOT)?.takeIf { it.endsWith(".dion.vc") } ?: return null
        if (parsed.userInfo != null || parsed.fragment != null || !parsed.path.isNullOrEmpty()) return null
        val defaultPort = if (secure) 5349 else 3478
        val port = if (parsed.port == -1) defaultPort else parsed.port.takeIf { it in 1..65535 } ?: return null
        val query = parsed.rawQuery
        if (query != null) {
            if (secure && query != "transport=tcp") return null
            if (!secure && query !in setOf("transport=udp", "transport=tcp")) return null
        }
        return Endpoint(secure, host, port, query)
    }
}
