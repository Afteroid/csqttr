package com.csqtt.client

import org.json.JSONArray
import org.json.JSONObject
import java.net.Inet4Address
import java.net.InetAddress
import java.net.URI
import java.util.Locale

internal object DionTurnRelay {
    private data class Endpoint(val host: String, val port: Int, val query: String?)

    fun assignment(
        servers: JSONArray,
        expiresAt: Long,
        resolve: (String) -> Inet4Address? = { host ->
            InetAddress.getAllByName(host).firstNotNullOfOrNull { it as? Inet4Address }
        },
    ): JSONArray {
        for (index in 0 until servers.length()) {
            val server = servers.optJSONObject(index) ?: continue
            val username = server.optString("username")
            val credential = server.optString("credential")
            if (username.isBlank() || credential.isBlank()) continue
            val endpoints = urls(server).mapNotNull(::parseEndpoint)
            val host = endpoints.firstOrNull()?.host ?: continue
            val address = checkNotNull(resolve(host)?.hostAddress) { "Не найден IPv4 TURN-сервера Диона." }
            val urls = endpoints.filter { it.host == host }.map { endpoint ->
                val query = endpoint.query?.let { "?$it" }.orEmpty()
                "turn:$address:${endpoint.port}$query"
            }.distinct()
            return JSONArray().put(JSONObject()
                .put("username", username)
                .put("password", credential)
                .put("urls", JSONArray(urls))
                .put("expires_at", expiresAt))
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
        if (!url.startsWith("turn:")) return null
        val parsed = runCatching { URI("turn://${url.removePrefix("turn:").removePrefix("//")}") }.getOrNull()
            ?: return null
        val host = parsed.host?.lowercase(Locale.ROOT)?.takeIf { it.endsWith(".dion.vc") } ?: return null
        if (parsed.userInfo != null || parsed.fragment != null || !parsed.path.isNullOrEmpty()) return null
        val port = if (parsed.port == -1) 3478 else parsed.port.takeIf { it in 1..65535 } ?: return null
        val query = parsed.rawQuery
        if (query != null && query !in setOf("transport=udp", "transport=tcp")) return null
        return Endpoint(host, port, query)
    }
}
