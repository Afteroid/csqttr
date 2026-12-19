package com.csqtt.client

import kotlinx.coroutines.flow.first
import java.util.Locale

internal data class ProfileEndpoint(val host: String, val port: Int)

private fun normalizeEndpointHost(raw: String): String =
    raw.trim().removePrefix("[").removeSuffix("]").trimEnd('.').lowercase(Locale.ROOT)

internal fun CsqttLink.endpoint(): ProfileEndpoint =
    ProfileEndpoint(normalizeEndpointHost(host), port)

internal fun ProfileConnectionSnapshot.endpoint(): ProfileEndpoint? {
    parseCsqttLink(csqttLink)?.let { return it.endpoint() }
    val rawPeer = peer.trim()
    if (rawPeer.isEmpty()) return null
    val hostPort = Regex("^(.*):(\\d{1,5})$").matchEntire(rawPeer)
    return if (hostPort != null) {
        val port = hostPort.groupValues[2].toIntOrNull()?.takeIf { it in 1..65535 } ?: return null
        ProfileEndpoint(normalizeEndpointHost(hostPort.groupValues[1]), port)
    } else {
        ProfileEndpoint(normalizeEndpointHost(rawPeer), serverPeerPort)
    }
}

/** Endpoint (host + port) of every occupied profile, mapped to its slot. */
internal suspend fun SettingsStore.knownProfileEndpoints(): Map<ProfileEndpoint, Int> {
    val owners = linkedMapOf<ProfileEndpoint, Int>()
    occupiedProfiles.first().sorted().forEach { profile ->
        readProfileConnectionSettings(profile).endpoint()?.let { owners.putIfAbsent(it, profile) }
    }
    return owners
}

/**
 * Parses any csqtt:// link (plain or encrypted) into separate peer/port, password,
 * VK credentials and worker limit before saving it as a regular owner profile.
 */
internal suspend fun SettingsStore.saveImportedLink(
    profile: Int,
    rawLink: String,
    customName: String? = null,
) {
    val parsed = parseCsqttLink(rawLink) ?: return
    saveImportedConnection(
        profile = profile,
        imported = ImportedConnectionSettings(
            host = parsed.host,
            port = parsed.port,
            password = parsed.password,
            hashes = parsed.hashes,
            vkAccessToken = parsed.vkAccessToken,
            power = parsed.power,
            name = customName?.trim()?.ifBlank { null } ?: parsed.host,
        ),
    )
}

