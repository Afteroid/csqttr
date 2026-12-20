package com.csqtt.client

import android.content.Context
import java.io.ByteArrayOutputStream
import java.io.InputStream
import org.json.JSONArray
import kotlinx.coroutines.flow.MutableStateFlow

/** Host-private pairing. The theme receives only availability and consent status. */
internal class PanelRelayRuntime(context: Context) : AutoCloseable {
    private val app = context.applicationContext
    private val prefs = app.getSharedPreferences("trusted_panel_relay", Context.MODE_PRIVATE)
    private val secret = SecureStringStore(app)
    private val settings = PanelPeerSettings(app)
    private val owners = linkedMapOf<Triple<String, Int, String>, Pair<String, NativePanelRelayRoute>>()
    private fun NativePanelRelayRoute.identity() = Triple(brokerHost, brokerPort, authority)
    private var peer: NativePanelRelayRoute? = null
    private var volunteer: NativePanelRelayVolunteer? = null
    private var consent = false
    private var running = false
    private var closed = false
    val state = MutableStateFlow<Map<String, Any?>>(emptyMap())

    @Synchronized fun restore() {
        if (closed) return
        fun read(role: String) = runCatching {
            secret.decrypt(prefs.getString(role, null))?.byteInputStream()?.use { NativePanelRelayRoute.read(it) }
        }.getOrNull()
        owners.clear()
        val saved = runCatching { JSONArray(prefs.getString("owners", "[]")) }.getOrNull()
        val entries = if (saved != null && saved.length() > 0) {
            (0 until minOf(saved.length(), 8)).mapNotNull { saved.optString(it).takeIf(String::isNotBlank) }
        } else listOfNotNull(prefs.getString("owner", null))
        for (wrapped in entries) {
            val route = runCatching {
                secret.decrypt(wrapped)?.byteInputStream()?.use(NativePanelRelayRoute::read)
            }.getOrNull() ?: continue
            if (route.role == RelayRole.OWNER) owners[route.identity()] = wrapped to route
        }
        peer = read("peer")
        consent = peer != null && prefs.getBoolean("volunteer_consent", false)
        applyStatus()
    }

    @Synchronized fun importRoute(input: InputStream) {
        check(!closed)
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(4096)
        while(true) {
            val n=input.read(buffer)
            if(n<0) break
            require(out.size()+n<=20*1024) { "Файл P2P-маршрута слишком большой" }
            out.write(buffer,0,n)
        }
        val bytes=out.toByteArray()
        try {
            val route=NativePanelRelayRoute.read(bytes.inputStream())
            val role=route.role.wire
            val wrapped=secret.encrypt(bytes.toString(Charsets.UTF_8))
            val edit = prefs.edit()
            val nextOwners = owners.toMutableMap()
            if (role == "peer") {
                edit.putString(role, wrapped).putBoolean("volunteer_consent", false)
            } else {
                nextOwners[route.identity()] = wrapped to route
                require(nextOwners.size <= 8) { "Поддерживается до восьми маршрутов владельца" }
                edit.putString("owners", JSONArray(nextOwners.values.map { it.first }).toString()).remove("owner")
            }
            check(edit.commit()) { "Не удалось сохранить маршрут" }
            if(role=="peer") {
                consent=false
                volunteer?.close()
                volunteer=null
                peer=route
            } else {
                owners.clear()
                owners.putAll(nextOwners)
            }
            applyStatus()
        } finally { bytes.fill(0) }
    }

    @Synchronized fun forget(role:String) {
        check(!closed)
        require(role in setOf("owner","peer")) { "Неизвестный тип маршрута" }
        val edit=prefs.edit().remove(role)
        if (role == "peer") edit.putBoolean("volunteer_consent", false)
        else edit.remove("owners")
        check(edit.commit()) { "Не удалось убрать маршрут" }
        if(role=="peer") {
            consent=false
            volunteer?.close()
            volunteer=null
            peer=null
        } else owners.clear()
        applyStatus()
    }

    @Synchronized fun volunteerTarget(): String? = if(closed) null else peer?.authority
    @Synchronized fun ownerRoutes(): List<NativePanelRelayRoute> =
        if (closed || !settings.enabled) emptyList() else owners.values.map { it.second }

    @Synchronized fun setEnabled(enabled: Boolean) {
        check(!closed)
        settings.setEnabled(enabled)
        applyStatus()
    }

    @Synchronized fun setConsent(value:Boolean) {
        check(!closed)
        require(!value || peer!=null) { "Сначала импортируйте маршрут для раздачи" }
        check(prefs.edit().putBoolean("volunteer_consent",value).commit()) { "Не удалось сохранить разрешение" }
        consent=value
        applyStatus()
    }

    @Synchronized fun setVpnRunning(value:Boolean) {
        if (closed || running==value) return
        running=value
        applyStatus()
    }

    private fun applyStatus() {
        val route=peer
        val enabled = settings.enabled
        if (enabled && route != null && consent && running) {
            val relay=volunteer ?: NativePanelRelayVolunteer(route).also { volunteer=it }
            relay.update(explicitConsent=true,vpnRunning=true)
        } else {
            volunteer?.close()
            volunteer=null
        }
        state.value=mapOf("p2pOwnerAvailable" to (enabled && owners.isNotEmpty()), "p2pOwnerConfigured" to owners.isNotEmpty(),
            "p2pOwnerCount" to owners.size,
            "p2pVolunteerAvailable" to (peer!=null), "p2pConsent" to consent,
            "p2pVolunteerTarget" to peer?.authority,
            "p2pStatus" to when {
                !enabled -> "P2P выключен"
                peer==null -> "Добавьте маршрут для раздачи"
                !consent -> "Раздача выключена"
                !running -> "Ожидает подключения CSQTTR VPN"
                else -> "Раздача разрешена только для закреплённой панели"
            })
    }

    @Synchronized override fun close() {
        closed=true
        volunteer?.close()
        volunteer=null
        owners.clear()
        peer=null
    }
}
