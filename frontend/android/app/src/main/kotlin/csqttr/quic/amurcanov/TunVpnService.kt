package csqttr.quic.amurcanov

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.IpPrefix
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.net.VpnService
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.util.Log
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

object VpnEventBridge {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    var listener: ((String) -> Unit)? = null

    fun emit(event: String) {
        mainHandler.post {
            listener?.invoke(event)
        }
    }
}

class TunVpnService : VpnService() {
    companion object {
        private const val TAG = "CsqttrVpn"
        private const val CHANNEL_ID = "csqttr_vpn_channel"
        private const val NOTIFICATION_ID = 1001
        private const val DEFAULT_MTU = 1300

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var batterySaver: Boolean = false
            private set

        @Volatile
        var instance: TunVpnService? = null
            private set
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val interfaceLock = Any()
    private val stopping = AtomicBoolean(false)

    private var vpnInterface: ParcelFileDescriptor? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    @Volatile
    private var lastClientIp: String = "10.66.67.2"
    @Volatile
    private var lastDns: String = "77.88.8.8"
    @Volatile
    private var lastMtu: Int = DEFAULT_MTU
    @Volatile
    private var lastTunUds: String = "csqtt_tun_uds"

    override fun onCreate() {
        super.onCreate()
        instance = this
        ensureNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "START", "RELOAD_ROUTING" -> {
                val isReload = intent.action == "RELOAD_ROUTING"
                if (isReload && !isRunning) {
                    return START_STICKY
                }
                stopping.set(false)
                val clientIp = intent.getStringExtra("client_ip").orEmpty().ifBlank { lastClientIp }
                val dns = intent.getStringExtra("dns").orEmpty().ifBlank { lastDns }
                val mtu = intent.getIntExtra("mtu", lastMtu)
                val tunUds = intent.getStringExtra("tun_uds").orEmpty().ifBlank { lastTunUds }
                lastClientIp = clientIp
                lastDns = dns
                lastMtu = mtu
                lastTunUds = tunUds
                val isWhitelist = intent.getBooleanExtra("is_whitelist", false)
                val appList = intent.getStringArrayListExtra("app_list").orEmpty().toSet()
                val ipIsWhitelist = intent.getBooleanExtra("ip_is_whitelist", false)
                val directIps = intent.getStringArrayListExtra("direct_ips").orEmpty()

                if (!isReload) {
                    startAsForeground()
                }
                acquireLocks()
                executor.execute {
                    establishAndSend(
                        clientIp = clientIp,
                        dns = dns,
                        mtu = mtu,
                        tunUds = tunUds,
                        isWhitelist = isWhitelist,
                        selectedApps = appList,
                        ipIsWhitelist = ipIsWhitelist,
                        directIps = directIps,
                        isRoutingReload = isReload,
                    )
                }
            }

            "BATTERY_SAVER" -> {
                batterySaver = intent.getBooleanExtra("enabled", false)
                onBatterySaverChanged(batterySaver)
            }

            "STOP" -> {
                stopping.set(true)
                executor.execute {
                    closeVpnInterface()
                    releaseLocks()
                    isRunning = false
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                    VpnEventBridge.emit("stopped")
                }
            }

            else -> {
                if (!isRunning) {
                    stopSelf()
                    return START_NOT_STICKY
                }
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        stopping.set(true)
        executor.execute {
            closeVpnInterface()
            releaseLocks()
            isRunning = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            VpnEventBridge.emit("revoked")
        }
        super.onRevoke()
    }

    override fun onDestroy() {
        stopping.set(true)
        closeVpnInterface()
        releaseLocks()
        isRunning = false
        instance = null
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "csqttr VPN",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Статус активного туннеля csqttr"
                setShowBadge(false)
            }
            nm?.createNotificationChannel(channel)
        }
    }

    private fun startAsForeground() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("csqttr")
            .setContentText("Туннель активен")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    @Suppress("DEPRECATION")
    @Synchronized
    private fun acquireLocks() {
        if (!batterySaver && wakeLock?.isHeld != true) {
            val pm = getSystemService(PowerManager::class.java)
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "csqttr:tun_vpn")?.apply {
                setReferenceCounted(false)
                acquire(24 * 60 * 60 * 1000L)
            }
        }
        if (wifiLock?.isHeld != true) {
            val wm = applicationContext.getSystemService(WifiManager::class.java)
            wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "csqttr:tun_wifi")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    @Synchronized
    private fun onBatterySaverChanged(save: Boolean) {
        if (save) {
            runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
            wakeLock = null
        } else if (!stopping.get() && isRunning) {
            acquireLocks()
        }
    }

    private fun releaseLocks() {
        runCatching {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        }
        wakeLock = null
        runCatching {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        }
        wifiLock = null
    }

    private fun closeVpnInterface() {
        synchronized(interfaceLock) {
            runCatching { vpnInterface?.close() }
            vpnInterface = null
        }
    }

    private fun isPackageInstalled(pkg: String): Boolean {
        return try {
            packageManager.getPackageInfo(pkg, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }

    private fun establishAndSend(
        clientIp: String,
        dns: String,
        mtu: Int,
        tunUds: String,
        isWhitelist: Boolean,
        selectedApps: Set<String>,
        ipIsWhitelist: Boolean,
        directIps: List<String>,
        isRoutingReload: Boolean = false,
    ) {
        if (stopping.get()) return
        if (prepare(this) != null) {
            failVpn("Разрешение Android VPN не выдано")
            return
        }

        try {
            val builder = Builder()
                .setSession("csqttr")
                .setMtu(mtu)
                .addAddress(clientIp, 32)
                .addRoute("0.0.0.0", 0)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setMetered(false)
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !ipIsWhitelist && directIps.isNotEmpty()) {
                directIps.forEach { raw ->
                    val item = raw.trim()
                    if (item.isEmpty()) return@forEach
                    runCatching {
                        val (ipPart, prefix) = if (item.contains('/')) {
                            val parts = item.split('/', limit = 2)
                            parts[0].trim() to parts[1].trim().toInt()
                        } else {
                            item to 32
                        }
                        val addr = InetAddress.getByName(ipPart)
                        if (addr is Inet4Address && prefix in 0..32) {
                            builder.excludeRoute(IpPrefix(addr, prefix))
                        }
                    }
                }
            }

            var validDns = 0
            dns.split(',')
                .map { it.trim() }
                .filter { it.isNotEmpty() && !it.contains(':') }
                .forEach { server ->
                    runCatching {
                        builder.addDnsServer(server)
                        builder.addRoute(server, 32)
                        validDns++
                    }
                }
            if (validDns == 0) {
                builder.addDnsServer("77.88.8.8")
                builder.addRoute("77.88.8.8", 32)
            }

            val transportPackages = setOf(
                applicationContext.packageName,
            )

            if (isWhitelist) {
                val allowed = selectedApps
                    .filter { it !in transportPackages && isPackageInstalled(it) }
                if (allowed.isEmpty()) {
                    failVpn("Белый список приложений пуст")
                    return
                }
                var added = 0
                allowed.forEach { pkg ->
                    runCatching {
                        builder.addAllowedApplication(pkg)
                        added++
                    }
                }
                if (added == 0) {
                    failVpn("Не удалось применить белый список приложений")
                    return
                }
            } else {
                builder.addDisallowedApplication(applicationContext.packageName)
                val excluded = transportPackages.toMutableSet().apply { addAll(selectedApps) }
                excluded
                    .filter { it != applicationContext.packageName && isPackageInstalled(it) }
                    .forEach { pkg ->
                        runCatching { builder.addDisallowedApplication(pkg) }
                    }
            }

            val pfd = builder.establish()
            if (pfd == null) {
                failVpn("Android не создал VPN-интерфейс")
                return
            }

            var previous: ParcelFileDescriptor? = null
            synchronized(interfaceLock) {
                if (stopping.get()) {
                    runCatching { pfd.close() }
                    return
                }
                previous = vpnInterface
                vpnInterface = pfd
            }
            if (previous !== pfd) {
                runCatching { previous?.close() }
            }

            if (!isRoutingReload && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1) {
                runCatching { setUnderlyingNetworks(null) }
            }

            var sent = false
            for (attempt in 1..60) {
                if (stopping.get()) return
                val socket = LocalSocket()
                try {
                    socket.connect(LocalSocketAddress(tunUds, LocalSocketAddress.Namespace.ABSTRACT))
                    socket.setFileDescriptorsForSend(arrayOf(pfd.fileDescriptor))
                    socket.outputStream.write(1)
                    socket.outputStream.flush()
                    socket.soTimeout = 3_000
                    val ack = socket.inputStream.read()
                    if (ack != 1) {
                        throw IllegalStateException("Rust core did not acknowledge TUN FD")
                    }
                    sent = true
                    break
                } catch (e: Exception) {
                    if (attempt == 60) {
                        Log.e(TAG, "Failed to send TUN FD to $tunUds", e)
                    } else {
                        Thread.sleep(100)
                    }
                } finally {
                    runCatching { socket.close() }
                }
            }

            if (!sent) {
                failVpn("Не удалось передать TUN-дескриптор в ядро")
                return
            }

            isRunning = true
            VpnEventBridge.emit(if (isRoutingReload) "routing_reloaded" else "ready")
        } catch (e: Exception) {
            Log.e(TAG, "VPN start failed", e)
            failVpn(e.message ?: e.javaClass.simpleName)
        }
    }

    private fun failVpn(message: String) {
        closeVpnInterface()
        releaseLocks()
        isRunning = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        VpnEventBridge.emit("error:$message")
    }
}
