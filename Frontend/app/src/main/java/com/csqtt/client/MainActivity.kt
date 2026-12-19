package com.csqtt.client

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialShapes
import kotlin.math.roundToInt
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

import java.io.File
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    companion object {
        @Volatile private var activeActivities = 0
        val isForeground: Boolean get() = activeActivities > 0
    }

    private val accounts by lazy { WebTurnAccounts(this) }
    private var authorizing = false
    private var pendingLink: String? = null
    private val links = kotlinx.coroutines.flow.MutableStateFlow<String?>(null)

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        val discard = UpdateLaunchGuard.consumeStaleSavedState(this)
        super.onCreate(if (discard) null else savedInstanceState)
        receiveIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receiveIntent(intent)
    }

    private fun receiveIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_VIEW) {
            pendingLink = intent.dataString?.takeIf { parseCsqttLink(it) != null }
            links.value = pendingLink
        }
        if (intent?.action == WifiDiscoveryNotification.OPEN) WifiDiscovery.openHome.value = true
    }
    private val work = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val store by lazy { SettingsStore(applicationContext) }
    private var pendingStart: Intent? = null
    private var subscriptionRefresh: Job? = null
    private var notificationsRequested = false
    private val deployStore by lazy { SettingsStore(applicationContext, deployScope = true) }
    private var subscription: Pair<String, SubscriptionPreview>? = null

    @OptIn(ExperimentalMaterial3ExpressiveApi::class)
    private val shapes by lazy {
        mapOf(
            "flower" to MaterialShapes.SoftBurst,
            "badge" to MaterialShapes.Cookie9Sided,
        ).mapValues { (_, shape) ->
            shape.cubics.flatMap { curve ->
                listOf(curve.anchor0X, curve.anchor0Y, curve.control0X, curve.control0Y,
                    curve.control1X, curve.control1Y, curve.anchor1X, curve.anchor1Y)
            }.map(Float::toDouble).toDoubleArray()
        }
    }

    override fun onStart() {
        super.onStart()
        activeActivities++
        TunnelManager.initObservers(this)
        WifiDiscovery.acquire(this, this)
        WifiDiscovery.setForeground(true)
        ManlCaptchaWebViewManager.checkAndShowPendingCaptcha(this)
        subscriptionRefresh = work.launch {
            while (isActive) {
                SubscriptionSync.refreshDue(store)
                delay(30_000L)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            if (!notificationsRequested) {
                notificationsRequested = true
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 200)
            }
        }
    }

    override fun onStop() {
        subscriptionRefresh?.cancel()
        activeActivities = (activeActivities - 1).coerceAtLeast(0)
        WifiDiscovery.release(this)
        WifiDiscovery.setForeground(isForeground)
        super.onStop()
    }

    override fun onDestroy() {
        work.cancel()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        stream(EventChannel(messenger, "csqtt/import"), links)
        MethodChannel(messenger, "csqtt/android").setMethodCallHandler { call, result ->
            work.launch {
                try {
                    result.success(handle(call))
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (error: IllegalArgumentException) {
                    result.error("invalid", error.message, null)
                } catch (error: IllegalStateException) {
                    result.error("android", error.message, null)
                } catch (_: Exception) {
                    result.error("android", "Не удалось выполнить действие Android", null)
                }
            }
        }
        stream(EventChannel(messenger, "csqtt/state"), combine(
            TunnelManager.running,
            TunnelManager.starting,
            TunnelManager.stopping,
            TunnelManager.autoPausedForWifi,
            TunnelManager.uptimeSeconds,
        ) { running, starting, stopping, paused, uptime ->
            mapOf("running" to running, "starting" to starting, "stopping" to stopping,
                "paused" to paused, "uptime" to uptime)
        })
        stream(EventChannel(messenger, "csqtt/logs"), combine(
            TunnelManager.stats, TunnelManager.logSnapshots,
        ) { stats, logs ->
            mapOf("stats" to stats, "entries" to logs.map { log ->
                mapOf("id" to log.id, "message" to log.message, "count" to log.count,
                    "error" to log.isError, "level" to effectiveLogLevel(log).name)
            })
        })
    }

    private fun stream(channel: EventChannel, flow: Flow<Any?>) {
        channel.setStreamHandler(object : EventChannel.StreamHandler {
            private var producer: Job? = null

            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                producer?.cancel()
                producer = work.launch { flow.collect(events::success) }
            }

            override fun onCancel(arguments: Any?) {
                producer?.cancel()
                producer = null
            }
        })
    }

    private suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "settings" -> settings()
        "peerDirectory" -> withContext(Dispatchers.IO) { PanelPeerSettings(this@MainActivity).readDirectory() }
        "setting" -> updateSetting(call)
        "toggle" -> toggle()
        "clearLogs" -> TunnelManager.clearLogsForUi()
        "copyLogs" -> TunnelManager.logs.toLogExport(TunnelManager.stats.value)
        "profile" -> mapOf("name" to store.profileNames.first()[store.activeProfile.first()].orEmpty(),
            "host" to store.peer.first(), "port" to store.serverPeerPort.first(),
            "workers" to store.workersPerHash.first(),
            "workersMax" to (store.readProfileConnectionSettings(store.activeProfile.first())
                .subscriptionPower.takeIf { it in 10..100 } ?: CsqttConstants.Tunnel.MAX_WORKERS),
            "password" to store.connectionPasswordState.first().value)
        "selectProfile" -> {
            require(!busy()) { "Остановите туннель перед сменой профиля" }
            val slot = requireNotNull(call.argument<Int>("slot"))
            require(slot in store.occupiedProfiles.first()) { "Профиль удалён" }
            store.saveActiveProfile(slot)
        }
        "saveProfile" -> saveProfile(call)
        "importProfile" -> {
            require(!busy()) { "Остановите туннель перед импортом профиля" }
            importLink(call.text("link").trim())
        }
        "dismissImport" -> { pendingLink = null; links.value = null }
        "exportConfig" -> {
            val routingOnly = call.argument<Boolean>("routingOnly") == true
            store.exportConfigJson(!routingOnly, false, true, !routingOnly)
        }
        "importConfig" -> {
            require(!busy()) { "Остановите туннель перед импортом настроек" }
            val routingOnly = call.argument<Boolean>("routingOnly") == true
            require(store.importConfigJson(call.text("json"), !routingOnly, false, true, !routingOnly)) { "Неверный файл настроек CSQTTR" }
        }
        "repository" -> startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(CsqttConstants.Links.REPOSITORY)))
        "routing" -> routing()
        "apps" -> installedApps()
        "server" -> {
            val server = deployStore.deploySettingsSnapshot.first()
            mapOf("name" to server.serverName.ifBlank { server.ip }, "host" to server.ip)
        }
        "saveServer" -> saveServer(call)
        "deployAction" -> deployAction(call.text("operation"))
        "servers" -> listServers()
        "panelServers" -> mapOf("servers" to deployStore.deployedPanelServers.first())
        "openPanelBrowser" -> {
            val url = android.net.Uri.parse(call.text("url"))
            require(url.scheme == "https" && !url.host.isNullOrBlank() &&
                url.userInfo == null && url.query == null && url.fragment == null) { "Нужен HTTPS-адрес панели" }
            startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE))
        }
        "saveServerGroup" -> saveServerGroup(call)
        "deleteServerGroup" -> deleteServerGroup(call)
        "selectServerGroup" -> selectServerGroup(call)
        "turn" -> mapOf(
            "selected" to store.selectedTurnSubnet.first(),
            "limit" to store.turnSubnetIpLimit.first(),
            "subnets" to TurnSubnetRegistry.subnets.map {
                mapOf("id" to it.id, "title" to it.title, "count" to it.count)
            },
        )
        "turnPing" -> {
            val ips = TurnSubnetRegistry.getIpsForSubnet(call.text("id"))
            require(ips.isNotEmpty()) { "Неизвестная подсеть" }
            withContext(Dispatchers.IO) { measureSubnetRtt(ips)?.roundToInt() }
        }
        "saveTurn" -> saveTurn(call)
        "saveCustomTurnIps" -> saveCustomTurnIps(call)
        "swapAssets" -> swapAssets(call)
        "maxBinding" -> mapOf("groupUrl" to accounts.account("max")?.optString("group_id")
            ?.takeIf(String::isNotBlank)?.let { "${WebTurnAccounts.MAX_WEB}/$it" })
        "maxBind" -> login("max")
        "maxUnbind" -> logout("max")
        "dionLogin" -> login("dion")
        "dionLogout" -> logout("dion")
        "vkAccounts" -> mapOf("ids" to store.savedVkAccountIds.first())
        "vkSelectAccount" -> {
            require(!busy()) { "Остановите туннель перед сменой аккаунта" }
            store.selectSavedVkAccount(call.text("id"))
        }
        "vkRemoveAccount" -> {
            require(!busy()) { "Остановите туннель перед сменой аккаунта" }
            store.removeSavedVkAccount(call.text("id"))
        }
        "vkLogin" -> loginVk(call.argument<Boolean>("choose") == true)
        "subscriptionPreview" -> previewSubscription(call.text("url"))
        "subscriptionImport" -> importSubscription(call.text("url"))
        "resource" -> resources()
        "resourceControl" -> when (call.text("mode")) {
            "start" -> ResourceMonitor.startMeasurement()
            "stop" -> ResourceMonitor.stopMeasurement()
            "reset" -> ResourceMonitor.resetMeasurement()
            else -> throw IllegalArgumentException("Неизвестный режим замера")
        }
        "communityLink" -> {
            val url = when (call.text("link")) {
                "configs" -> "https://t.me/endlad_new"
                "community" -> "https://t.me/wdttcommunity"
                else -> throw IllegalArgumentException("Неизвестная ссылка")
            }
            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
        }
        "ruleCount" -> when (call.text("kind")) {
            "ip" -> parseIpsFromText(call.text("text")).size
            "domain" -> parseDomainsFromText(call.text("text")).size
            else -> 0
        }
        "saveRouting" -> saveRouting(call)
        else -> throw IllegalArgumentException("Неизвестная команда")
    }.let { if (it == Unit) null else it }

    private suspend fun deployAction(operation: String): String {
        require(operation in setOf("check", "install")) { "Неизвестное действие" }
        require(!DeployManager.isDeploying.value) { "Дождитесь окончания операции" }
        val server = deployStore.deploySettingsSnapshot.first()
        require(server.isLoaded && server.ip.isNotBlank()) { "Выберите сервер" }
        val port = server.sshPort.toIntOrNull() ?: CsqttConstants.Network.DEFAULT_SSH_PORT
        val key = server.sshPrivateKey.takeIf { server.sshKeysMode }.orEmpty()
        val passphrase = server.sshKeyPassphrase.takeIf { server.sshKeysMode }.orEmpty()
        val password = server.sshPassword.takeUnless { server.sshKeysMode }.orEmpty()
        DeployManager.startDeploy()
        try {
            val inventory = performServerCheck(this, server.ip, server.sshLogin, password, port, key, passphrase)
            val plan = planDeploy(
                inventory,
                if (server.manualPortsEnabled) EffectiveServerPorts(port, server.serverPeerPort, server.serverWebPort) else null,
                server.serverPeerPort, server.dockerInstall, BuildConfig.VERSION_NAME,
            )
            if (operation == "check") {
                return (plan.servers.map { describeServer(it, server.serverPeerPort).toList().joinToString(" · ") } +
                    plan.notes).joinToString("\n").ifBlank { "Сервер доступен. CSQTTR ещё не установлен." }
            }
            val action = requireNotNull(plan.actions.firstOrNull { !it.destructive }) {
                plan.notes.joinToString("\n").ifBlank { "Нет доступной установки для этого сервера." }
            }
            deployStore.ensureDeployProfileDefaults(server.profile)
            val settings = deployStore.deploySettingsSnapshot.first()
            val mode = if (action.kind == PlanKind.UPDATE) DeployActionMode.Update else DeployActionMode.Install
            val success = performDeploy(
                this, server.ip, server.sshLogin, password, port, settings.mainPassword, settings.webLogin,
                settings.webPassword, action.peerPort, action.webPort, DeployManager::updateProgress, key,
                passphrase, server.sshCertificate, server.dockerInstall,
                if (server.secretPathEnabled && mode != DeployActionMode.Update) settings.secretPathUuid else "",
                mode, action.instance,
            )
            check(success) { "Установка не завершена. Подробности в логах." }
            deployStore.saveServerConfigured(true)
            return "Установка завершена."
        } finally {
            DeployManager.stopDeploy()
        }
    }

    private suspend fun saveServer(call: MethodCall) {
        require(!DeployManager.isDeploying.value) { "Дождитесь окончания установки" }
        val host = call.text("host").trim()
        require(host.isNotBlank() && host.none(Char::isWhitespace)) { "Укажите адрес сервера" }
        val port = call.text("port").ifBlank { "22" }.toIntOrNull()
        require(port != null && port in 1..65535) { "Укажите SSH-порт от 1 до 65535" }
        val profile = requireNotNull(deployStore.findFirstFreeDeployProfile()) { "Нет свободных профилей" }
        val keys = call.argument<Boolean>("keys") == true
        val privateKey = call.text("privateKey").trim()
        require(!keys || privateKey.isNotEmpty()) { "Укажите приватный ключ SSH" }
        val connection = deployStore.saveDeployProfileDraft(DeploySettingsSnapshot(
            profile = profile,
            ip = host,
            serverName = call.text("name").trim().ifBlank { host },
            sshLogin = call.text("login").trim().ifBlank { "root" },
            sshPassword = sanitizeSshPassword(call.text("password")),
            sshPort = port.toString(),
            sshKeysMode = keys,
        ), restoreConnection = true)
        if (keys) deployStore.saveSshKeys(privateKey, call.text("passphrase"), "", forProfile = profile)
        deployStore.saveActiveProfile(profile)
        if (!busy() && connection != null) store.saveActiveProfile(connection)
    }

    private suspend fun listServers(): Map<String, Any?> {
        val groupsFile = File(filesDir, "csqtt/server_groups.json")
        val groups = if (groupsFile.exists()) {
            try {
                val json = JSONObject(groupsFile.readText())
                val arr = json.optJSONArray("groups")
                if (arr != null) {
                    (0 until arr.length()).map { i ->
                        val obj = arr.optJSONObject(i)
                        mapOf(
                            "id" to obj.optString("id", ""),
                            "name" to obj.optString("name", ""),
                            "host" to obj.optString("host", ""),
                            "port" to obj.optInt("port", 22),
                            "login" to obj.optString("login", "root"),
                            "duration" to obj.optInt("duration", 0),
                            "active" to obj.optBoolean("active", false),
                        )
                    }
                } else emptyList()
            } catch (_: Exception) {
                emptyList()
            }
        } else emptyList()
        return mapOf("groups" to groups, "activeGroupId" to runCatching { activeGroupId(groupsFile.readText()) }.getOrNull())
    }

    private fun activeGroupId(content: String): String? {
        return try {
            JSONObject(content).optString("activeGroupId").takeIf { it.isNotBlank() }
        } catch (_: Exception) { null }
    }

    private suspend fun saveServerGroup(call: MethodCall) {
        val id = call.text("id").trim().ifBlank { java.util.UUID.randomUUID().toString() }
        val name = call.text("name").trim()
        require(name.isNotBlank()) { "Укажите имя сервера" }
        val host = call.text("host").trim()
        require(host.isNotBlank()) { "Укажите адрес сервера" }
        val port = call.argument<Any>("port")?.toString()?.toIntOrNull() ?: 22
        require(port in 1..65535) { "Порт от 1 до 65535" }
        val login = call.text("login").trim().ifBlank { "root" }
        val duration = call.argument<Any>("duration")?.toString()?.toIntOrNull() ?: 0
        require(duration >= 0) { "Длительность не может быть отрицательной" }
        val makeActive = call.argument<Boolean>("active") == true

        val groupsFile = File(filesDir, "csqtt/server_groups.json")
        groupsFile.parentFile?.mkdirs()
        var groups: MutableList<Map<String, Any?>> = if (groupsFile.exists()) {
            try {
                val json = JSONObject(groupsFile.readText())
                val arr = json.optJSONArray("groups")
                if (arr != null) {
                    (0 until arr.length()).mapNotNull { i ->
                        val obj = arr.optJSONObject(i)
                        if (obj == null) null else mapOf(
                            "id" to obj.optString("id", ""),
                            "name" to obj.optString("name", ""),
                            "host" to obj.optString("host", ""),
                            "port" to obj.optInt("port", 22),
                            "login" to obj.optString("login", "root"),
                            "duration" to obj.optInt("duration", 0),
                            "active" to obj.optBoolean("active", false),
                        )
                    }.toMutableList()
                } else mutableListOf()
            } catch (_: Exception) {
                mutableListOf()
            }
        } else mutableListOf()

        val existingIndex = groups.indexOfFirst { it["id"] == id }
        val group = mapOf(
            "id" to id,
            "name" to name,
            "host" to host,
            "port" to port,
            "login" to login,
            "duration" to duration,
            "active" to makeActive,
        )
        if (existingIndex >= 0) {
            groups[existingIndex] = group
        } else {
            groups.add(group)
        }

        if (makeActive) {
            groups = groups.map { it + ("active" to (it["id"] == id)) }.toMutableList()
        }

        val out = JSONObject().put("groups", org.json.JSONArray(groups.map { JSONObject(it) }))
        if (makeActive) out.put("activeGroupId", id)
        groupsFile.writeText(out.toString())
    }

    private suspend fun deleteServerGroup(call: MethodCall) {
        val id = call.text("id").trim()
        require(id.isNotBlank()) { "Укажите ID группы" }
        val groupsFile = File(filesDir, "csqtt/server_groups.json")
        if (!groupsFile.exists()) return
        try {
            val json = JSONObject(groupsFile.readText())
            val arr = json.optJSONArray("groups")
            if (arr == null) return
            val newArr = org.json.JSONArray()
            var wasActive = false
            (0 until arr.length()).forEach { i ->
                val obj = arr.optJSONObject(i)
                if (obj != null) {
                    if (obj.optString("id", "") == id) {
                        wasActive = obj.optBoolean("active", false)
                    } else {
                        newArr.put(obj)
                    }
                }
            }
            val out = JSONObject().put("groups", newArr)
            if (wasActive && newArr.length() > 0) {
                out.put("activeGroupId", newArr.optJSONObject(0).optString("id", ""))
                newArr.optJSONObject(0)?.put("active", true)
            }
            groupsFile.writeText(out.toString())
        } catch (_: Exception) {}
    }

    private suspend fun selectServerGroup(call: MethodCall) {
        val id = call.text("id").trim()
        require(id.isNotBlank()) { "Укажите ID группы" }
        val groupsFile = File(filesDir, "csqtt/server_groups.json")
        if (!groupsFile.exists()) return
        try {
            val json = JSONObject(groupsFile.readText())
            val arr = json.optJSONArray("groups")
            if (arr == null) return
            var found = false
            (0 until arr.length()).forEach { i ->
                val obj = arr.optJSONObject(i)
                if (obj != null && obj.optString("id", "") == id) {
                    obj.put("active", true)
                    found = true
                } else if (obj != null) {
                    obj.put("active", false)
                }
            }
            if (found) {
                json.put("groups", arr)
                json.put("activeGroupId", id)
                groupsFile.writeText(json.toString())
            }
        } catch (_: Exception) {}
    }

    private suspend fun saveTurn(call: MethodCall) {
        val limit = call.text("limit")
        require(limit in setOf("ALL", "1", "2", "4", "9"))
        val selected = call.text("selected")
        require(selected.isEmpty() || TurnSubnetRegistry.subnets.any {
            it.id == selected && it.count >= (limit.toIntOrNull() ?: 0)
        }) { "Выберите подсеть с нужным количеством IP" }
        store.saveSelectedTurnSubnet(selected, ipLimit = limit)
    }

    private suspend fun saveCustomTurnIps(call: MethodCall) {
        val ips = call.text("ips").trim()
        require(!busy()) { "Остановите туннель перед изменением настроек" }
        store.saveCustomTurnIps(ips)
    }

    private suspend fun swapAssets(call: MethodCall) {
        require(!busy()) { "Остановите туннель перед заменой ассетов" }
        // Copy assets from UI_TEST to app's files directory
        withContext(Dispatchers.IO) {
            try {
                val sourceDir = File("/home/endlad/Рабочий стол/PROJECT/UI_TEST/Frontend/flutter_ui/assets")
                val destDir = File(filesDir, "flutter_assets")
                if (sourceDir.exists() && sourceDir.isDirectory) {
                    copyDirectory(sourceDir, destDir)
                    // Also save a marker file
                    File(filesDir, "assets_swapped.marker").writeText(System.currentTimeMillis().toString())
                }
            } catch (e: Exception) {
                throw IllegalArgumentException("Failed to swap assets: ${e.message}")
            }
        }
    }

    private fun copyDirectory(source: File, dest: File) {
        if (!dest.exists()) dest.mkdirs()
        source.listFiles()?.forEach { file ->
            val destFile = File(dest, file.name)
            if (file.isDirectory) {
                copyDirectory(file, destFile)
            } else {
                file.copyTo(destFile, overwrite = true)
            }
        }
    }

    private suspend fun importLink(link: String) {
        val parsed = requireNotNull(parseCsqttLink(link)) { "Неверная ссылка CSQTT" }
        val existing = store.knownProfileEndpoints()[parsed.endpoint()]
        val slot = existing ?: requireNotNull(store.findFirstFreeProfile()) { "Нет свободных профилей" }
        if (existing == null) store.saveImportedLink(slot, link)
        store.saveActiveProfile(slot)
    }

    private suspend fun login(provider: String): String? {
        require(!busy() && !authorizing) { "Остановите туннель перед входом" }
        authorizing = true
        try {
            val account = WebTurnLogin.open(this, provider) ?: return null
            accounts.replace(provider, account)
            return account.optString("group_id", provider)
        } finally {
            authorizing = false
        }
    }

    private suspend fun logout(provider: String) {
        require(!busy() && !authorizing) { "Остановите туннель перед выходом" }
        accounts.remove(provider)
        WebTurnLogin.clear(provider)
    }

    private suspend fun loginVk(choose: Boolean) {
        require(!busy() && !authorizing) { "Остановите туннель перед входом" }
        authorizing = true
        val view = VkAuthWebViewManager.acquire(this)
        val dialog = android.app.Dialog(this)
        val content = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            addView(android.widget.Button(this@MainActivity).apply {
                text = "Закрыть"
                setOnClickListener { dialog.dismiss() }
            })
            addView(view, android.widget.LinearLayout.LayoutParams(-1, 0, 1f))
        }
        var session: VkAuthSession? = null
        try {
            val token = kotlinx.coroutines.suspendCancellableCoroutine<VkAuthPayload?> { result ->
                dialog.setOnDismissListener { if (result.isActive) result.resumeWith(Result.success(null)) }
                session = VkAuthSession(
                    onUiReady = {},
                    onToken = { if (result.isActive) result.resumeWith(Result.success(it)) },
                    onError = { if (result.isActive) result.resumeWith(Result.failure(IllegalArgumentException(it))) },
                    chooseAccount = choose,
                )
                dialog.setContentView(content)
                dialog.show()
                dialog.window?.setLayout(-1, -1)
                session?.attach(view)
            }
            if (token != null) store.saveVkAccessToken(token.token, token.userId)
        } finally {
            session?.stop()
            dialog.dismiss()
            VkAuthWebViewManager.release(view)
            authorizing = false
        }
    }

    private suspend fun previewSubscription(input: String): Map<String, Any> {
        require(!busy()) { "Остановите туннель перед импортом подписки" }
        val url = normalizeSubscriptionUrl(input)
        subscription = null
        return when (val result = SubscriptionImporter.fetch(url)) {
            is SubscriptionFetchResult.Failure -> throw IllegalArgumentException(result.message)
            is SubscriptionFetchResult.Success -> {
                subscription = url to result.preview
                mapOf("title" to result.preview.title, "nodes" to result.preview.nodes.map { it.name },
                    "skipped" to result.preview.skipped)
            }
        }
    }

    private suspend fun importSubscription(input: String): String {
        require(!busy()) { "Остановите туннель перед импортом подписки" }
        val (url, preview) = requireNotNull(subscription?.takeIf { it.first == normalizeSubscriptionUrl(input) }) {
            "Сначала загрузите подписку"
        }
        val result = SubscriptionImporter.importNodes(store, url, preview)
        requireNotNull(result.firstProfile) { "Все узлы уже добавлены или нет свободных профилей" }
        store.saveActiveProfile(result.firstProfile)
        subscription = null
        return result.message()
    }

    private fun resources(): Map<String, Any> {
        val snapshot = ResourceMonitor.snapshot.value
        val session = ResourceMonitor.session.value
        return mapOf(
            "cpu" to snapshot.cpuPercent.toDouble(), "ram" to snapshot.ramMb.toDouble(),
            "rx" to snapshot.rxSpeedKbps.toDouble(), "tx" to snapshot.txSpeedKbps.toDouble(),
            "workers" to snapshot.activeWorkers, "active" to session.isActive,
            "elapsed" to session.elapsedSeconds, "peakCpu" to session.peakCpuPercent.toDouble(),
            "peakRam" to session.peakRamMb.toDouble(), "bytes" to session.totalBytesTransferred,
        )
    }

    private suspend fun settings(): Map<String, Any?> {
        val names = store.profileNames.first()
        val participant = store.csqttLinkMode.first()
        val linkHasHashes = participant && !parseCsqttLink(store.csqttLink.first())?.hashes.isNullOrEmpty()
        val auth = store.vkAuthMode.first()
        return mapOf(
            "version" to BuildConfig.VERSION_NAME.substringBefore("-"),
            "active" to store.activeProfile.first(),
            "profiles" to store.occupiedProfiles.first().sorted().map {
                mapOf("slot" to it, "name" to (names[it] ?: "Профиль ${it + 1}"))
            },
            "owner" to store.uiOwnerMode.first(),
            "participant" to participant,
            "linkHasHashes" to linkHasHashes,
            "extraWorkers" to store.extraWorkers.first(),
            "srtp" to store.srtpMode.first(),
            "fingerprint" to store.selectedFingerprint.first(),
            "peerEnabled" to PanelPeerSettings(this).enabled,
            "dionAuthorized" to (accounts.account("dion") != null),
            "vkAuthorized" to !store.vkAccessToken.first().isNullOrBlank(),
            "tcpAcknowledged" to store.tcpTransportRiskAcknowledged.first(),
            "autoJsAcknowledged" to store.autoJsRiskAcknowledged.first(),
            "showLogs" to store.participantShowLogs.first(),
            "logging" to store.loggingEnabled.first(),
            "theme" to store.themeMode.first(),
            "auth" to if (linkHasHashes && auth == CsqttConstants.VkAuth.MODE_AUTO_JS) {
                CsqttConstants.VkAuth.MODE_CALLS
            } else auth,
            "transport" to store.turnTransport.first(),
            "gooby" to store.goobyEnabled.first(),
            "vpnDns" to store.vpnDns.first(),
            "strategy" to store.goobyStrategy.first(),
            "pauseWifi" to store.autoPauseOnWifi.first(),
            "customTurnIps" to store.customTurnIps.first(),
            "assetsSwapped" to File(filesDir, "assets_swapped.marker").exists(),
        ) + shapes
    }

    private suspend fun updateSetting(call: MethodCall) {
        val key = call.text("key")
        fun enabled() = call.argument<Boolean>("value") == true
        fun mode() = call.text("value")
        when (key) {
            "owner" -> store.saveUiOwnerMode(enabled())
            "peerEnabled" -> withContext(Dispatchers.IO) { PanelPeerSettings(this@MainActivity).setEnabled(enabled()) }
            "showLogs" -> store.saveParticipantShowLogs(enabled())
            "logging" -> {
                store.saveLoggingEnabled(enabled())
                TunnelManager.isLoggingEnabled = enabled()
            }
            "theme" -> store.saveThemeMode(mode())
            "auth" -> {
                require(!busy()) { "Остановите туннель перед сменой режима" }
                require(mode() in setOf(CsqttConstants.VkAuth.MODE_CALLS,
                    CsqttConstants.VkAuth.MODE_AUTO_JS, CsqttConstants.VkAuth.MODE_WORKSPACE, CsqttConstants.VkAuth.MODE_MAX, CsqttConstants.VkAuth.MODE_DION))
                if (mode() == CsqttConstants.VkAuth.MODE_AUTO_JS) {
                    require(!store.csqttLinkMode.first() ||
                        parseCsqttLink(store.csqttLink.first())?.hashes.isNullOrEmpty()
                    ) { "Для этого профиля используются хеши из ссылки" }
                    if (call.argument<Boolean>("ack") == true) store.saveAutoJsRiskAcknowledged(true)
                }
                store.saveVkAuthMode(mode())
            }
            "transport" -> {
                require(!busy()) { "Остановите туннель перед сменой транспорта" }
                if (mode() == CsqttConstants.Tunnel.TURN_TRANSPORT_TCP_TLS && call.argument<Boolean>("ack") == true) {
                    store.saveTcpTransportRiskAcknowledged(true)
                }
                store.saveTurnTransport(mode())
            }
            "extraWorkers" -> store.saveExtraWorkers(enabled())
            "srtp" -> store.saveSrtpMode(mode())
            "fingerprint" -> store.saveFingerprint(mode())
            "gooby" -> store.saveGoobyEnabled(enabled())
            "strategy" -> store.saveGoobyStrategy(mode())
            "vpnDns" -> {
                require(!busy()) { "Остановите туннель перед сменой DNS" }
                store.saveVpnDns(mode())
            }
            "pauseWifi" -> store.saveAutoPauseOnWifi(enabled())
            else -> throw IllegalArgumentException("Неизвестная настройка")
        }
    }

    private suspend fun saveProfile(call: MethodCall) {
        require(!busy()) { "Остановите туннель перед изменением профиля" }
        val slot = if (call.argument<Boolean>("add") == true) {
            requireNotNull(store.findFirstFreeProfile()) { "Нет свободных профилей" }
        } else store.activeProfile.first()
        val host = call.text("host").trim()
        require(host.isNotEmpty() && ':' !in host && host.none(Char::isWhitespace)) { "Укажите адрес сервера" }
        val port = call.text("port").toIntOrNull()
        require(port != null && port in 1..65535) { "Укажите порт от 1 до 65535" }
        val password = call.text("password")
        val workers = call.text("workers").toIntOrNull() ?: 10
        store.saveProfileConnectionSettings(slot, host, port, password, workers)
        store.saveProfileName(slot, call.text("name").trim().ifBlank { "Профиль ${slot + 1}" })
        store.saveActiveProfile(slot)
    }

    private suspend fun routing(): Map<String, Any?> = mapOf(
        "server" to TunnelManager.serverRoutingActive.value,
        "appWhite" to store.isWhitelist.first(),
        "appBlackList" to store.excludedApps.first(),
        "appWhiteList" to store.whitelistApps.first(),
        "ipWhite" to store.ipIsWhitelist.first(),
        "ipBlackList" to store.directIpsBlack.first(),
        "ipWhiteList" to store.directIpsWhite.first(),
        "domainWhite" to store.domainIsWhitelist.first(),
        "domainBlackList" to store.directDomainsBlack.first(),
        "domainWhiteList" to store.directDomainsWhite.first(),
        "templates" to store.templateDomainsEnabled.first(),
        "templateCount" to withContext(Dispatchers.IO) {
            DomainTemplates.read(applicationContext).lineSequence().count { it.isNotBlank() && !it.trimStart().startsWith('#') }
        },
    )

    private suspend fun installedApps() = withContext(Dispatchers.IO) {
        val installed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getInstalledApplications(0)
        }
        installed.filter { it.packageName != packageName }
            .map { app ->
                val system = app.flags and ApplicationInfo.FLAG_SYSTEM != 0
                mapOf("package" to app.packageName, "label" to app.loadLabel(packageManager).toString(),
                    "system" to system)
            }
            .sortedBy { it["label"].toString().lowercase() }
    }

    private suspend fun saveRouting(call: MethodCall) {
        val kind = call.text("kind")
        require(kind == "app" || !TunnelManager.serverRoutingActive.value) { "Правила управляются сервером" }
        val white = call.argument<Boolean>("white") == true
        val blackList = call.text("blackList")
        val whiteList = call.text("whiteList")
        when (kind) {
            "app" -> {
                require(!white || !TunnelManager.serverRoutingActive.value) {
                    "Белый список приложений задан сервером"
                }
                store.saveAppRoutingLists(blackList, whiteList, white)
                TunnelManager.reloadVpn()
            }
            "ip" -> {
                store.saveDirectIpsBlack(parseIpsFromText(blackList).joinToString(","))
                store.saveDirectIpsWhite(parseIpsFromText(whiteList).joinToString(","))
                store.saveIpIsWhitelist(white)
                store.saveIpRoutingEnabled(true)
                TunnelManager.pushLocalRouting(this)
            }
            "domain" -> {
                store.saveDirectDomainsBlack(parseDomainsFromText(blackList).joinToString(","))
                store.saveDirectDomainsWhite(parseDomainsFromText(whiteList).joinToString(","))
                store.saveDomainIsWhitelist(white)
                store.saveTemplateDomainsEnabled(call.argument<Boolean>("templates") == true)
                store.saveDomainRoutingEnabled(true)
                TunnelManager.pushLocalRouting(this)
            }
            else -> throw IllegalArgumentException("Неизвестный вид правил")
        }
    }

    private fun busy() = TunnelManager.running.value || TunnelManager.starting.value ||
        TunnelManager.stopping.value || TunnelManager.autoPausedForWifi.value

    private suspend fun toggle() {
        if (TunnelManager.stopping.value || pendingStart != null || authorizing) return
        if (busy()) {
            startService(Intent(this, TunnelService::class.java).apply { action = QuickTunnelAction.STOP })
            return
        }
        val start = requireNotNull(buildQuickStartIntent(this)) { "Настройте профиль подключения" }
        start.putExtra("client_ids", store.activeClientIds.first())
        start.putExtra("generation_id", System.currentTimeMillis() / 1000L)
        start.putExtra("session_salt", newTunnelSessionId())
        TunnelManager.isLoggingEnabled = store.loggingEnabled.first()
        val consent = VpnService.prepare(this)
        if (consent == null) {
            startForegroundService(start)
        } else {
            pendingStart = start
            @Suppress("DEPRECATION")
            startActivityForResult(consent, 710)
        }
    }

    @Deprecated("Flutter's embedding dispatches activity results here.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 710) return
        val start = pendingStart
        pendingStart = null
        if (start != null && resultCode == Activity.RESULT_OK && VpnService.prepare(this) == null) {
            runCatching { startForegroundService(start) }.onFailure {
                TunnelManager.updateLog("foreground_request_error", "Android отклонил запуск VPN", 99, true)
            }
        }
    }

    private fun MethodCall.text(key: String) = argument<String>(key).orEmpty()
}
