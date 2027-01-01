package csqttr.quic.amurcanov

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_VPN_PERMISSION = 1001
        private const val REQ_VK_AUTH = 1002
        private const val REQ_CAPTCHA = 1003
        private const val REQ_NOTIFICATIONS = 1004
        private const val REQ_WIFI_LOCATION = 1005
        private const val REQ_SERVER_MEDIA = 1006
        private const val REQ_BACKUP_SAVE = 1007
        private const val REQ_BACKUP_LOAD = 1008
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val bgExecutor = Executors.newSingleThreadExecutor()
    private val activityScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val maxTurnBridge by lazy { MaxTurnBridge(this) }

    private var deepLinkChannel: MethodChannel? = null
    private var initialDeepLink: String? = null

    private var pendingVpnPrepareResult: MethodChannel.Result? = null
    private var pendingVkAuthResult: MethodChannel.Result? = null
    private var pendingCaptchaResult: MethodChannel.Result? = null
    private var pendingNotifResult: MethodChannel.Result? = null
    private var pendingLocationResult: MethodChannel.Result? = null
    private var pendingMediaResult: MethodChannel.Result? = null
    private var pendingMediaServerId: String = ""
    private var pendingBackupSaveResult: MethodChannel.Result? = null
    private var pendingBackupBytes: ByteArray? = null
    private var pendingBackupLoadResult: MethodChannel.Result? = null
    private var wifiHost: WifiDiscoveryHost? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureDeepLink(intent, dispatch = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureDeepLink(intent, dispatch = true)
    }

    private fun captureDeepLink(intent: Intent?, dispatch: Boolean) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val link = intent.dataString ?: return
        if (dispatch && deepLinkChannel != null) {
            mainHandler.post {
                deepLinkChannel?.invokeMethod("onLink", link)
            }
        } else {
            initialDeepLink = link
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        deepLinkChannel = MethodChannel(messenger, "csqttr/deep_link").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> {
                        val link = initialDeepLink
                        initialDeepLink = null
                        result.success(link)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(messenger, "csqttr/vpn").setMethodCallHandler { call, result ->
            when (call.method) {
                "prepare" -> {
                    val prepareIntent = VpnService.prepare(this)
                    if (prepareIntent == null) {
                        result.success(true)
                    } else {
                        pendingVpnPrepareResult?.error("cancelled", "Superseded", null)
                        pendingVpnPrepareResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(prepareIntent, REQ_VPN_PERMISSION)
                    }
                }

                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        pendingNotifResult?.success(false)
                        pendingNotifResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_NOTIFICATIONS,
                        )
                    } else {
                        result.success(true)
                    }
                }

                "start", "reloadRouting" -> {
                    val isReload = call.method == "reloadRouting"
                    val clientIp = call.argument<String>("clientIp") ?: "10.66.67.2"
                    val dns = call.argument<String>("dns") ?: "77.88.8.8"
                    val mtu = call.argument<Int>("mtu") ?: 1300
                    val tunUds = call.argument<String>("tunUds") ?: "csqtt_tun_uds"
                    val isWhitelist = call.argument<Boolean>("isWhitelist") ?: false
                    val appList = ArrayList(call.argument<List<String>>("appList").orEmpty())
                    val ipIsWhitelist = call.argument<Boolean>("ipIsWhitelist") ?: false
                    val directIps = ArrayList(call.argument<List<String>>("directIps").orEmpty())

                    val svcIntent = Intent(this, TunVpnService::class.java).apply {
                        action = if (isReload) "RELOAD_ROUTING" else "START"
                        putExtra("client_ip", clientIp)
                        putExtra("dns", dns)
                        putExtra("mtu", mtu)
                        putExtra("tun_uds", tunUds)
                        putExtra("is_whitelist", isWhitelist)
                        putStringArrayListExtra("app_list", appList)
                        putExtra("ip_is_whitelist", ipIsWhitelist)
                        putStringArrayListExtra("direct_ips", directIps)
                    }
                    if (isReload) {
                        runCatching { startService(svcIntent) }
                    } else {
                        ContextCompat.startForegroundService(this, svcIntent)
                    }
                    result.success(true)
                }

                "setBatterySaver" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val svcIntent = Intent(this, TunVpnService::class.java).apply {
                        action = "BATTERY_SAVER"
                        putExtra("enabled", enabled)
                    }
                    runCatching { startService(svcIntent) }
                    result.success(true)
                }

                "stop" -> {
                    WebTurnAccounts.closeDionConference()
                    maxTurnBridge.stop()
                    val svcIntent = Intent(this, TunVpnService::class.java).apply {
                        action = "STOP"
                    }
                    runCatching { startService(svcIntent) }
                    result.success(true)
                }

                "isRunning" -> result.success(TunVpnService.isRunning)

                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "csqttr/vpn_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    VpnEventBridge.listener = { event -> events?.success(event) }
                }

                override fun onCancel(arguments: Any?) {
                    VpnEventBridge.listener = null
                }
            },
        )

        MethodChannel(messenger, "csqttr/apps").setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledApps" -> {
                    bgExecutor.execute {
                        val apps = loadInstalledApps()
                        mainHandler.post { result.success(apps) }
                    }
                }
                "getInstalledPackageSignature" -> {
                    bgExecutor.execute {
                        val sig = computeInstalledPackagesSignature()
                        mainHandler.post { result.success(sig) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "csqttr/webview").setMethodCallHandler { call, result ->
            when (call.method) {
                "vkAuth" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val title = call.argument<String>("title").orEmpty()
                    pendingVkAuthResult?.success(null)
                    pendingVkAuthResult = result
                    val intent = Intent(this, VkWebAuthActivity::class.java).apply {
                        putExtra(VkWebAuthActivity.EXTRA_MODE, VkWebAuthActivity.MODE_VK_AUTH)
                        putExtra(VkWebAuthActivity.EXTRA_URL, url)
                        putExtra(VkWebAuthActivity.EXTRA_TITLE, title)
                        putExtra(VkWebAuthActivity.EXTRA_TIMEOUT_SEC, 300)
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_VK_AUTH)
                }

                "solveCaptcha" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val title = call.argument<String>("title").orEmpty()
                    val timeoutSec = call.argument<Int>("timeoutSec") ?: 60
                    pendingCaptchaResult?.success("error:busy")
                    pendingCaptchaResult = result
                    val intent = Intent(this, VkWebAuthActivity::class.java).apply {
                        putExtra(VkWebAuthActivity.EXTRA_MODE, VkWebAuthActivity.MODE_CAPTCHA)
                        putExtra(VkWebAuthActivity.EXTRA_URL, url)
                        putExtra(VkWebAuthActivity.EXTRA_TITLE, title)
                        putExtra(VkWebAuthActivity.EXTRA_TIMEOUT_SEC, timeoutSec)
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_CAPTCHA)
                }

                "clearCookies" -> {
                    VkWebAuthActivity.clearAllCookies()
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "csqttr/browser").setMethodCallHandler { call, result ->
            when (call.method) {
                "openUrl" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val ok = runCatching {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addCategory(Intent.CATEGORY_BROWSABLE)
                        }
                        startActivity(intent)
                        true
                    }.getOrDefault(false)
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }

        val webTurnAccounts = WebTurnAccounts(this)
        MethodChannel(messenger, "csqttr/web_turn").setMethodCallHandler { call, result ->
            val provider = call.argument<String>("provider").orEmpty()
            if (call.method !in setOf("closeDionConference", "isDionConferenceActive") &&
                provider !in setOf("dion", "max")
            ) {
                result.error("invalid_provider", "Unknown provider: $provider", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "hasAccount" -> {
                    bgExecutor.execute {
                        val has = webTurnAccounts.account(provider) != null
                        mainHandler.post { result.success(has) }
                    }
                }
                "accountInfo" -> {
                    activityScope.launch {
                        val info = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                            var acct = webTurnAccounts.account(provider)
                            if (acct != null && acct.optString("display_name").isBlank()) {
                                acct = webTurnAccounts.enrichProfile(provider, acct)
                            }
                            val groupId = acct?.optString("group_id")?.takeIf { it.isNotBlank() }
                            val displayName = acct?.optString("display_name")?.takeIf { it.isNotBlank() }
                            val avatarUrl = acct?.optString("avatar_url")?.takeIf { it.isNotBlank() }
                            mapOf(
                                "signedIn" to (acct != null),
                                "groupId" to groupId,
                                "displayName" to displayName,
                                "avatarUrl" to avatarUrl,
                            )
                        }
                        result.success(info)
                    }
                }
                "login" -> {
                    activityScope.launch {
                        try {
                            // Keep MAX's WebView session when changing the
                            // bound group; explicit sign-out clears it below.
                            if (provider != "max") WebTurnLogin.clear(provider)
                            val account = WebTurnLogin.open(this@MainActivity, provider)
                            if (account == null) {
                                result.success(false)
                            } else {
                                webTurnAccounts.replace(provider, account)
                                if (provider != "max") {
                                    runCatching { webTurnAccounts.enrichProfile(provider, account) }
                                }
                                result.success(true)
                            }
                        } catch (e: Throwable) {
                            result.error("web_turn_login", e.message ?: e.javaClass.simpleName, null)
                        }
                    }
                }
                "removeAccount" -> {
                    activityScope.launch {
                        try {
                            if (provider == "max") maxTurnBridge.stop()
                            webTurnAccounts.remove(provider)
                            WebTurnLogin.clear(provider)
                            result.success(true)
                        } catch (e: Throwable) {
                            result.error("web_turn_remove", e.message ?: e.javaClass.simpleName, null)
                        }
                    }
                }
                "prepare" -> {
                    val force = call.argument<Boolean>("force") ?: false
                    activityScope.launch {
                        try {
                            val filePath = if (provider == "max") {
                                val host = findViewById<ViewGroup>(android.R.id.content)
                                    ?: error("Не найдено окно приложения для MAX.")
                                maxTurnBridge.prepare(
                                    host,
                                    force,
                                )
                            } else {
                                webTurnAccounts.prepare(provider, force)
                            }
                            result.success(filePath)
                        } catch (e: Throwable) {
                            result.error("web_turn_prepare", e.message ?: e.javaClass.simpleName, null)
                        }
                    }
                }
                "isDionConferenceActive" -> {
                    result.success(WebTurnAccounts.isDionConferenceActive())
                }
                "closeDionConference" -> {
                    WebTurnAccounts.closeDionConference()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        val wifi = WifiDiscoveryHost(this).also { wifiHost = it }
        MethodChannel(messenger, "csqttr/wifi").setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> {
                    val snap = wifi.currentSnapshot()
                    result.success(
                        mapOf(
                            "connected" to snap.connected,
                            "ssid" to snap.ssid,
                            "hasLocationPermission" to snap.hasLocationPermission,
                            "locationEnabled" to snap.locationEnabled,
                        ),
                    )
                }
                "scanSsids" -> {
                    bgExecutor.execute {
                        val ssids = wifi.scanVisibleSsids()
                        mainHandler.post { result.success(ssids) }
                    }
                }
                "requestLocationPermission" -> {
                    if (wifi.hasLocationPermission()) {
                        result.success(true)
                    } else {
                        pendingLocationResult?.success(false)
                        pendingLocationResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.ACCESS_FINE_LOCATION,
                                Manifest.permission.ACCESS_COARSE_LOCATION,
                            ),
                            REQ_WIFI_LOCATION,
                        )
                    }
                }
                "startWatching" -> {
                    wifi.startWatching()
                    result.success(true)
                }
                "stopWatching" -> {
                    wifi.stopWatching()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "csqttr/wifi_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    wifi.onStateChanged = { snap ->
                        events?.success(
                            mapOf(
                                "connected" to snap.connected,
                                "ssid" to snap.ssid,
                                "hasLocationPermission" to snap.hasLocationPermission,
                                "locationEnabled" to snap.locationEnabled,
                            ),
                        )
                    }
                    wifi.startWatching()
                }

                override fun onCancel(arguments: Any?) {
                    wifi.onStateChanged = null
                }
            },
        )

        MethodChannel(messenger, "csqttr/resources").setMethodCallHandler { call, result ->
            when (call.method) {
                "sample" -> {
                    val detailed = call.argument<Boolean>("detailed") ?: false
                    bgExecutor.execute {
                        val snap = ResourceSampler.sample(detailed)
                        mainHandler.post { result.success(snap) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "csqttr/deploy_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    DeployEngine.eventSink = { payload -> events?.success(payload) }
                }

                override fun onCancel(arguments: Any?) {
                    DeployEngine.eventSink = null
                }
            },
        )

        MethodChannel(messenger, "csqttr/media").setMethodCallHandler { call, result ->
            when (call.method) {
                "pickMedia" -> {
                    val serverId = call.argument<String>("serverId").orEmpty()
                    pendingMediaResult?.success(null)
                    pendingMediaResult = result
                    pendingMediaServerId = serverId
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_SERVER_MEDIA)
                }
                "deleteMedia" -> {
                    val path = call.argument<String>("path").orEmpty()
                    bgExecutor.execute {
                        ServerMediaHost.deleteMedia(this@MainActivity, path)
                        mainHandler.post { result.success(true) }
                    }
                }
                "createVideoTexture" -> {
                    val path = call.argument<String>("path").orEmpty()
                    val playing = call.argument<Boolean>("playing") ?: true
                    ServerMediaHost.createVideoTexture(
                        flutterEngine.renderer,
                        bgExecutor,
                        path,
                        playing,
                    ) { res ->
                        result.success(res)
                    }
                }
                "setVideoPlaying" -> {
                    val id = (call.argument<Number>("textureId"))?.toLong() ?: -1L
                    val delta = (call.argument<Number>("delta"))?.toInt() ?: 0
                    if (id >= 0L && delta != 0) {
                        ServerMediaHost.setVideoPlaying(id, delta)
                    }
                    result.success(true)
                }
                "disposeVideoTexture" -> {
                    val id = (call.argument<Number>("textureId"))?.toLong() ?: -1L
                    val wasPlaying = call.argument<Boolean>("wasPlaying") ?: true
                    if (id >= 0L) {
                        ServerMediaHost.disposeVideoTexture(id, wasPlaying)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "csqttr/deploy").setMethodCallHandler { call, result ->
            when (call.method) {
                "bundledVersion" -> {
                    result.success(DeployEngine.bundledServerVersion(this))
                }
                "getState" -> {
                    result.success(DeployEngine.snapshotState())
                }
                "clearResult" -> {
                    DeployEngine.clearResult()
                    result.success(true)
                }
                "cancelDeploy" -> {
                    DeployEngine.cancelDeploy()
                    result.success(true)
                }
                "clearHostKey" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    SshHostKeyStore.clear(this, host, port)
                    result.success(true)
                }
                "inspectServer" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val webPort = call.argument<Int>("webPort") ?: 46002
                    val panelSecretPath = call.argument<String>("panelSecretPath").orEmpty()
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val res = DeployEngine.inspectServer(
                            this@MainActivity, host, user, pass, port, webPort,
                            panelSecretPath, privateKey, keyPassphrase, certificate,
                        )
                        result.success(res)
                    }
                }
                "checkServer" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        try {
                            val inv = DeployEngine.checkServerInventory(
                                this@MainActivity, host, user, pass, port,
                                privateKey, keyPassphrase, certificate,
                            )
                            result.success(inv)
                        } catch (e: Throwable) {
                            result.error("deploy_check", e.message ?: e.javaClass.simpleName, null)
                        }
                    }
                }
                "startDeploy" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val mainPass = call.argument<String>("mainPass").orEmpty()
                    val webLogin = call.argument<String>("webLogin").orEmpty()
                    val webPass = call.argument<String>("webPass").orEmpty()
                    val peerPort = call.argument<Int>("peerPort") ?: 46000
                    val webPort = call.argument<Int>("webPort") ?: 46002
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    val installInDocker = call.argument<Boolean>("installInDocker") == true
                    val secretPath = call.argument<String>("secretPath").orEmpty()
                    val mode = call.argument<String>("mode").orEmpty().ifBlank { "install" }
                    val instance = call.argument<String>("instance").orEmpty().ifBlank { "main" }
                    val seedWebEnv = call.argument<Boolean>("seedWebEnv") == true
                    val seedDeployOverrides = call.argument<Boolean>("seedDeployOverrides") == true
                    val enableWebPanel = call.argument<Boolean>("enableWebPanel") != false
                    DeployEngine.startDeploy(
                        this, host, user, pass, port, mainPass, webLogin, webPass,
                        peerPort, webPort, privateKey, keyPassphrase, certificate,
                        installInDocker, secretPath, mode, instance, seedWebEnv, seedDeployOverrides,
                        enableWebPanel,
                    ) { ok, msg, hint ->
                        result.success(mapOf("success" to ok, "result" to msg, "hint" to hint))
                    }
                }
                "startUninstall" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val peerPort = call.argument<Int>("peerPort") ?: 46000
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    val instance = call.argument<String>("instance").orEmpty().ifBlank { "main" }
                    DeployEngine.startUninstall(
                        this, host, user, pass, port, peerPort,
                        privateKey, keyPassphrase, certificate, instance,
                    ) { ok, msg ->
                        result.success(mapOf("success" to ok, "result" to msg))
                    }
                }
                "readPanelCredentials" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val creds = DeployEngine.readPanelCredentials(
                            this@MainActivity, host, user, pass, port,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(creds)
                    }
                }
                "restartService" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val isDocker = call.argument<Boolean>("isDocker") == true
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, msg) = DeployEngine.restartService(
                            this@MainActivity, host, user, pass, port, isDocker,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(mapOf("success" to ok, "message" to msg))
                    }
                }
                "controlService" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val action = call.argument<String>("action").orEmpty()
                    val isDocker = call.argument<Boolean>("isDocker") == true
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, msg) = DeployEngine.controlService(
                            this@MainActivity, host, user, pass, port, action, isDocker,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(mapOf("success" to ok, "message" to msg))
                    }
                }
                "fetchServiceLogs" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val lines = call.argument<Int>("lines") ?: 120
                    val source = call.argument<String>("source").orEmpty().ifBlank { "service" }
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, text) = DeployEngine.fetchServiceLogs(
                            this@MainActivity, host, user, pass, port, lines, source,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(mapOf("success" to ok, "logs" to text))
                    }
                }
                "checkPorts" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val peerPort = call.argument<Int>("peerPort") ?: 46000
                    val webPort = call.argument<Int>("webPort") ?: 46002
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val res = DeployEngine.checkPorts(
                            this@MainActivity, host, user, pass, port, peerPort, webPort,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(res)
                    }
                }
                "renewTlsCert" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, msg) = DeployEngine.renewTlsCert(
                            this@MainActivity, host, user, pass, port,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(mapOf("success" to ok, "message" to msg))
                    }
                }
                "exportBackup" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, bytes) = DeployEngine.exportServerBackup(
                            this@MainActivity, host, user, pass, port,
                            privateKey, keyPassphrase, certificate,
                        )
                        if (!ok || bytes == null) {
                            result.success(mapOf("success" to false, "cancelled" to false))
                        } else {
                            pendingBackupSaveResult?.success(mapOf("success" to false, "cancelled" to true))
                            pendingBackupSaveResult = result
                            pendingBackupBytes = bytes
                            val cleanHost = host.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/gzip"
                                putExtra(Intent.EXTRA_TITLE, "csqttr-backup-$cleanHost.tar.gz")
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, REQ_BACKUP_SAVE)
                        }
                    }
                }
                "pickBackupToRestore" -> {
                    pendingBackupLoadResult?.success(null)
                    pendingBackupLoadResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_BACKUP_LOAD)
                }
                "restoreBackup" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, msg) = DeployEngine.restoreServerBackup(
                            this@MainActivity, host, user, pass, port, bytes,
                            privateKey, keyPassphrase, certificate,
                        )
                        result.success(mapOf("success" to ok, "message" to msg))
                    }
                }
                "changeSecretPath" -> {
                    val host = call.argument<String>("host").orEmpty()
                    val user = call.argument<String>("user").orEmpty()
                    val pass = call.argument<String>("pass").orEmpty()
                    val port = call.argument<Int>("port") ?: 22
                    val webPort = call.argument<Int>("webPort") ?: 46002
                    val newSecretPath = call.argument<String>("newSecretPath").orEmpty()
                    val privateKey = call.argument<String>("privateKey").orEmpty()
                    val keyPassphrase = call.argument<String>("keyPassphrase").orEmpty()
                    val certificate = call.argument<String>("certificate").orEmpty()
                    activityScope.launch {
                        val (ok, msg) = DeployEngine.changeWebSecretPath(
                            this@MainActivity, host, user, pass, port, webPort,
                            newSecretPath, privateKey, keyPassphrase, certificate,
                        )
                        result.success(mapOf("success" to ok, "message" to msg))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun computeInstalledPackagesSignature(): String {
        val pm = packageManager
        val list = pm.getInstalledApplications(0)
        val names = list.asSequence()
            .filter { it.packageName != packageName }
            .map { it.packageName }
            .sorted()
            .joinToString("\n")
        val digest = java.security.MessageDigest.getInstance("SHA-256")
            .digest(names.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    private fun loadInstalledApps(): List<Map<String, Any?>> {
        val pm = packageManager
        val list = pm.getInstalledApplications(PackageManager.GET_META_DATA)
        return list.asSequence()
            .filter { app -> app.packageName != packageName }
            .map { app ->
                val isSystem = (app.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                val label = runCatching { app.loadLabel(pm).toString() }.getOrDefault(app.packageName)
                val iconBytes = runCatching {
                    drawableToPng(app.loadIcon(pm), 72)
                }.getOrNull()
                mapOf(
                    "name" to label,
                    "packageName" to app.packageName,
                    "isSystem" to isSystem,
                    "icon" to iconBytes,
                )
            }
            .sortedWith(compareBy<Map<String, Any?>> { it["isSystem"] == true }.thenBy {
                (it["name"] as? String).orEmpty().lowercase()
            })
            .toList()
    }

    private fun drawableToPng(drawable: Drawable, sizePx: Int): ByteArray {
        val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
            Bitmap.createScaledBitmap(drawable.bitmap, sizePx, sizePx, true)
        } else {
            val out = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            drawable.setBounds(0, 0, sizePx, sizePx)
            drawable.draw(canvas)
            out
        }
        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
        return stream.toByteArray()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_VPN_PERMISSION -> {
                val res = pendingVpnPrepareResult
                pendingVpnPrepareResult = null
                res?.success(resultCode == Activity.RESULT_OK && VpnService.prepare(this) == null)
            }
            REQ_VK_AUTH -> {
                val res = pendingVkAuthResult
                pendingVkAuthResult = null
                res?.success(if (resultCode == Activity.RESULT_OK) data?.getStringExtra("result") else null)
            }
            REQ_CAPTCHA -> {
                val res = pendingCaptchaResult
                pendingCaptchaResult = null
                res?.success(data?.getStringExtra("result") ?: "error:closed")
            }
            REQ_SERVER_MEDIA -> {
                val res = pendingMediaResult
                val serverId = pendingMediaServerId
                pendingMediaResult = null
                pendingMediaServerId = ""
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                if (uri == null || res == null) {
                    res?.success(null)
                } else {
                    bgExecutor.execute {
                        val copied = runCatching {
                            ServerMediaHost.copyPickedMedia(this@MainActivity, uri, serverId)
                        }.getOrNull()
                        mainHandler.post { res.success(copied) }
                    }
                }
            }
            REQ_BACKUP_SAVE -> {
                val res = pendingBackupSaveResult
                val bytes = pendingBackupBytes
                pendingBackupSaveResult = null
                pendingBackupBytes = null
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                if (res == null || bytes == null) {
                    res?.success(mapOf("success" to false, "cancelled" to true))
                } else if (uri == null) {
                    res.success(mapOf("success" to false, "cancelled" to true))
                } else {
                    bgExecutor.execute {
                        val ok = runCatching {
                            contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return@runCatching false
                            true
                        }.getOrDefault(false)
                        mainHandler.post { res.success(mapOf("success" to ok, "cancelled" to false)) }
                    }
                }
            }
            REQ_BACKUP_LOAD -> {
                val res = pendingBackupLoadResult
                pendingBackupLoadResult = null
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                if (res == null || uri == null) {
                    res?.success(null)
                } else {
                    bgExecutor.execute {
                        val bytes = runCatching {
                            contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        }.getOrNull()
                        mainHandler.post { res.success(bytes) }
                    }
                }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIFICATIONS) {
            val res = pendingNotifResult
            pendingNotifResult = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            res?.success(granted)
        } else if (requestCode == REQ_WIFI_LOCATION) {
            val res = pendingLocationResult
            pendingLocationResult = null
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            res?.success(granted)
        }
    }

    override fun onStart() {
        super.onStart()
        ServerMediaHost.setHostStopped(false)
    }

    override fun onStop() {
        ServerMediaHost.setHostStopped(true)
        super.onStop()
    }

    override fun onDestroy() {
        maxTurnBridge.stop()
        ServerMediaHost.releaseAll()
        wifiHost?.stopWatching()
        activityScope.cancel()
        bgExecutor.shutdownNow()
        super.onDestroy()
    }
}
