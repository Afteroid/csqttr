package csqttr.quic.amurcanov

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat

internal data class WifiStateSnapshot(
    val connected: Boolean = false,
    val ssid: String? = null,
    val hasLocationPermission: Boolean = false,
    val locationEnabled: Boolean = false,
)

internal class WifiDiscoveryHost(context: Context) {
    private val app = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val connections = linkedMapOf<Network, String?>()

    private var watching = false
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var receiver: BroadcastReceiver? = null

    @Volatile
    var onStateChanged: ((WifiStateSnapshot) -> Unit)? = null

    fun currentSnapshot(): WifiStateSnapshot {
        val cm = app.getSystemService(ConnectivityManager::class.java)
        val networks = runCatching { cm.allNetworks.toList() }.getOrDefault(emptyList())
        val perm = hasLocationPermission()
        val locEnabled = isLocationEnabled()
        var wifiConnected = false
        var capabilitySsid: String? = null
        for (network in networks) {
            val nc = runCatching { cm.getNetworkCapabilities(network) }.getOrNull() ?: continue
            if (nc.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                !nc.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                wifiConnected = true
                if (Build.VERSION.SDK_INT >= 29 && perm) {
                    val s = normalizeSsid((nc.transportInfo as? WifiInfo)?.ssid)
                    if (s != null) capabilitySsid = s
                }
            }
        }
        val ssid = if (wifiConnected && perm && locEnabled) {
            currentWifiSsid() ?: capabilitySsid ?: connections.values.firstOrNull { it != null }
        } else {
            null
        }
        return WifiStateSnapshot(
            connected = wifiConnected,
            ssid = ssid,
            hasLocationPermission = perm,
            locationEnabled = locEnabled,
        )
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun scanVisibleSsids(): List<String> {
        if (!hasLocationPermission() || !isLocationEnabled()) return emptyList()
        val wm = app.getSystemService(WifiManager::class.java) ?: return emptyList()
        val results = runCatching { wm.scanResults }.getOrDefault(emptyList())
        val set = linkedSetOf<String>()
        currentWifiSsid()?.let { set.add(it) }
        for (sr in results) {
            val s = if (Build.VERSION.SDK_INT >= 33) {
                normalizeSsid(sr.wifiSsid?.toString())
            } else {
                normalizeSsid(sr.SSID)
            }
            if (s != null) set.add(s)
        }
        return set.toList()
    }

    fun startWatching() {
        if (watching) return
        watching = true
        val cm = app.getSystemService(ConnectivityManager::class.java)
        val cb = if (Build.VERSION.SDK_INT >= 31) {
            object : ConnectivityManager.NetworkCallback(FLAG_INCLUDE_LOCATION_INFO) {
                override fun onCapabilitiesChanged(network: Network, nc: NetworkCapabilities) {
                    updateNetwork(network, nc)
                    emitSnapshot()
                }

                override fun onLost(network: Network) {
                    connections.remove(network)
                    emitSnapshot()
                }
            }
        } else {
            object : ConnectivityManager.NetworkCallback() {
                override fun onCapabilitiesChanged(network: Network, nc: NetworkCapabilities) {
                    updateNetwork(network, nc)
                    emitSnapshot()
                }

                override fun onLost(network: Network) {
                    connections.remove(network)
                    emitSnapshot()
                }
            }
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        if (runCatching { cm.registerNetworkCallback(request, cb) }.isSuccess) {
            callback = cb
        }
        val br = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                emitSnapshot()
            }
        }
        val filter = IntentFilter().apply {
            addAction(LocationManager.MODE_CHANGED_ACTION)
            addAction(WifiManager.WIFI_STATE_CHANGED_ACTION)
        }
        ContextCompat.registerReceiver(app, br, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        receiver = br
        emitSnapshot()
    }

    fun stopWatching() {
        if (!watching) return
        watching = false
        callback?.let {
            runCatching { app.getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) }
        }
        callback = null
        receiver?.let { runCatching { app.unregisterReceiver(it) } }
        receiver = null
        connections.clear()
    }

    private fun updateNetwork(network: Network, nc: NetworkCapabilities) {
        if (!nc.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            nc.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        ) {
            connections.remove(network)
            return
        }
        val name = if (Build.VERSION.SDK_INT >= 29 && hasLocationPermission()) {
            normalizeSsid((nc.transportInfo as? WifiInfo)?.ssid)
        } else {
            null
        }
        connections[network] = name ?: connections[network]
    }

    private fun emitSnapshot() {
        val snap = currentSnapshot()
        mainHandler.post { onStateChanged?.invoke(snap) }
    }

    fun hasLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(app, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    fun isLocationEnabled(): Boolean {
        val lm = app.getSystemService(LocationManager::class.java) ?: return false
        return LocationManagerCompat.isLocationEnabled(lm)
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun currentWifiSsid(): String? {
        if (!hasLocationPermission() || !isLocationEnabled()) return null
        val wm = app.getSystemService(WifiManager::class.java) ?: return null
        return runCatching { normalizeSsid(wm.connectionInfo?.ssid) }.getOrNull()
    }

    private fun normalizeSsid(raw: String?): String? {
        val value = raw?.trim().orEmpty()
        if (value.isEmpty() || value.any { it == '\n' || it == '\r' || it == '\u0000' }) return null
        if (value.equals("<unknown ssid>", ignoreCase = true)) return null
        val unquoted = if (value.length >= 2 && value.first() == '"' && value.last() == '"') {
            value.substring(1, value.length - 1)
        } else {
            value
        }
        return unquoted.trim().takeIf { it.isNotEmpty() }
    }
}
