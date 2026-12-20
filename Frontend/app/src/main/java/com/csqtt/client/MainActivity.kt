package com.csqtt.client

import android.Manifest
import androidx.activity.ComponentActivity
import androidx.activity.enableEdgeToEdge
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.*
import kotlinx.coroutines.flow.MutableStateFlow
import com.csqtt.theme.*
import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialShapes
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

import java.io.File
import org.json.JSONObject

private class ThemeCall(val method: String, private val args: Map<String, Any?>) {
    @Suppress("UNCHECKED_CAST")
    fun <T> argument(key: String): T? = args[key] as? T
    fun text(key:String):String = when(val value=args[key]) {
        is String -> value
        is Number, is Boolean -> value.toString()
        else -> ""
    }
}

class MainActivity : ComponentActivity() {
    companion object {
        @Volatile private var activeActivities = 0
        val isForeground: Boolean get() = activeActivities > 0
    }

    private val accounts by lazy { WebTurnAccounts(this) }
    private var pendingLink: String? = null
    private val links = kotlinx.coroutines.flow.MutableStateFlow<String?>(null)

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        val discard = UpdateLaunchGuard.consumeStaleSavedState(this)
        super.onCreate(if (discard) null else savedInstanceState)
        receiveIntent(intent)
        enableEdgeToEdge()
        startThemeHost()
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
    private var authorizing = false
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
        if(panelSession.isInitialized()) panelSession.value.close()
        super.onDestroy()
    }


    private val themePrefs by lazy { getSharedPreferences("compose_themes_v1", MODE_PRIVATE) }
    private val themes by lazy { ThemeStore(File(filesDir, "themes")) }
    private val selectedTheme = MutableStateFlow<ThemePack?>(null)
    private val themeListing = MutableStateFlow<List<Map<String, Any?>>>(emptyList())
    private val currentSettings = MutableStateFlow<Map<String, Any?>>(emptyMap())
    private val messages = MutableStateFlow<String?>(null)
    private var defaultTheme: ThemePack? = null
    private val panelSession = lazy { NativePanelSession { url ->
        runOnUiThread { startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE)) }
    } }
    private val relayRuntime get() = (application as CsqttApplication).panelRelay
    private val p2pPicker = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if(uri!=null) work.launch {
            try {
                withContext(Dispatchers.IO) {
                    requireNotNull(contentResolver.openInputStream(uri)).use(relayRuntime::importRoute)
                    if(panelSession.isInitialized()) panelSession.value.reset()
                }
                messages.value="P2P-маршрут сохранён. Раздача требует отдельного согласия."
            } catch(e:CancellationException) { throw e }
            catch (_:Exception) { messages.value="Не удалось добавить файл P2P-маршрута" }
        }
    }

    private suspend fun confirmVolunteer(target:String):Boolean = kotlinx.coroutines.suspendCancellableCoroutine { result ->
        val dialog=android.app.AlertDialog.Builder(this)
            .setTitle("Разрешить раздачу?")
            .setMessage("Устройство будет передавать запросы только к панели $target и только пока CSQTTR VPN подключён. Разрешение можно отозвать в настройках.")
            .setPositiveButton("Разрешить") { _,_ -> if(result.isActive) result.resumeWith(Result.success(true)) }
            .setNegativeButton("Отмена") { _,_ -> if(result.isActive) result.resumeWith(Result.success(false)) }
            .setOnDismissListener { if(result.isActive) result.resumeWith(Result.success(false)) }
            .create()
        result.invokeOnCancellation { runOnUiThread { dialog.dismiss() } }
        if(result.isActive) dialog.show()
    }

    private var routingOnlyFile = false
    private var configOut: String? = null
    private val configRead = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) work.launch {
            try {
                val json = withContext(Dispatchers.IO) {
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        val out = java.io.ByteArrayOutputStream()
                        val chunk=ByteArray(8192)
                        while(true) {
                            val size=input.read(chunk); if(size<0) break
                            require(out.size()+size<=2*1024*1024) { "Файл конфигурации слишком большой" }
                            out.write(chunk,0,size)
                        }
                        out.toString(Charsets.UTF_8.name())
                    }
                }
                handle(ThemeCall("importConfig",mapOf("json" to json,"routingOnly" to routingOnlyFile)))
                currentSettings.value=settings()
                messages.value="Настройки импортированы"
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { messages.value=e.message ?: "Не удалось импортировать файл" }
        }
    }
    private val configWrite = registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        val json=configOut;configOut=null
        if(uri!=null && json!=null) work.launch {
            try {
                withContext(Dispatchers.IO) { requireNotNull(contentResolver.openOutputStream(uri)).use { it.write(json.toByteArray()) } }
                messages.value="Файл сохранён"
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { messages.value=e.message ?: "Не удалось сохранить файл" }
        }
    }
    private val qrCaptureFile by lazy { File(cacheDir,"qr-capture/capture.jpg") }
    private val qrCamera = registerForActivityResult(ActivityResultContracts.TakePicture()) { captured ->
        if (captured) decodeQr(android.net.Uri.fromFile(qrCaptureFile)) { qrCaptureFile.delete() }
        else qrCaptureFile.delete()
    }
    private val cameraPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
        if (allowed) launchQrCamera() else messages.value="Для сканирования нужен доступ к камере"
    }
    private fun launchQrCamera() {
        try {
            qrCaptureFile.parentFile?.mkdirs()
            qrCaptureFile.delete()
            qrCaptureFile.createNewFile()
            val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.qr-files", qrCaptureFile)
            qrCamera.launch(uri)
        } catch (_: android.content.ActivityNotFoundException) {
            qrCaptureFile.delete()
            qrRead.launch("image/*")
        }
    }
    private val qrRead = registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if(uri!=null) decodeQr(uri)
    }
    private fun decodeQr(uri:android.net.Uri, cleanup:()->Unit = {}) {
        work.launch {
            try {
                val link=withContext(Dispatchers.IO) {
                    val options=android.graphics.BitmapFactory.Options().apply {inJustDecodeBounds=true}
                    requireNotNull(contentResolver.openInputStream(uri)).use { android.graphics.BitmapFactory.decodeStream(it,null,options) }
                    require(options.outWidth in 1..16000 && options.outHeight in 1..16000) { "Не удалось открыть изображение" }
                    var sample=1
                    while(maxOf(options.outWidth,options.outHeight)/sample>1600) sample*=2
                    options.inJustDecodeBounds=false;options.inSampleSize=sample
                    val image=requireNotNull(contentResolver.openInputStream(uri)).use {
                        requireNotNull(android.graphics.BitmapFactory.decodeStream(it,null,options))
                    }
                    val width=image.width;val height=image.height;val pixels=IntArray(width*height)
                    image.getPixels(pixels,0,width,0,0,width,height);image.recycle()
                    val source=com.google.zxing.RGBLuminanceSource(width,height,pixels)
                    com.google.zxing.qrcode.QRCodeReader().decode(com.google.zxing.BinaryBitmap(
                        com.google.zxing.common.HybridBinarizer(source))).text
                }
                require(parseCsqttLink(link)!=null) { "QR не содержит ссылку CSQTTR" }
                links.value=link
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { messages.value=e.message?.takeIf{it.isNotBlank()} ?: "QR-код не распознан" }
            finally { cleanup() }
        }
    }
    private val themePicker = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) work.launch {
            try {
                withContext(Dispatchers.IO) {
                    requireNotNull(contentResolver.openInputStream(uri)) { "Не удалось открыть ZIP" }.use(themes::install)
                }
                loadThemeList()
                messages.value = "Тема установлена"
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { messages.value = e.message ?: "Не удалось установить тему" }
        }
    }

    private suspend fun loadThemeList() {
        val installed = withContext(Dispatchers.IO) { themes.installed() }
        val stock = requireNotNull(defaultTheme)
        themeListing.value = listOf(mapOf("id" to stock.id, "name" to stock.name, "version" to stock.version, "author" to stock.author)) +
            installed.map { mapOf("id" to it.id, "name" to it.name, "version" to it.version, "author" to it.author) }
    }

    private fun startThemeHost() {
        setContent {
            val pack by selectedTheme.collectAsState()
            val model by currentSettings.collectAsState()
            val relayState by relayRuntime.state.collectAsState()
            val menu by themeListing.collectAsState()
            val running by TunnelManager.running.collectAsState()
            val vpnReady by TunnelManager.vpnReady.collectAsState()
            val starting by TunnelManager.starting.collectAsState()
            val stopping by TunnelManager.stopping.collectAsState()
            val paused by TunnelManager.autoPausedForWifi.collectAsState()
            val uptime by TunnelManager.uptimeSeconds.collectAsState()
            val logEntries by TunnelManager.logSnapshots.collectAsState()
            val stats by TunnelManager.stats.collectAsState()
            val msg by messages.collectAsState()
            val serverNotice by TunnelManager.serverNotice.collectAsState()
            LaunchedEffect(serverNotice) {
                val text = serverNotice ?: return@LaunchedEffect
                val notice = android.app.AlertDialog.Builder(this@MainActivity)
                    .setTitle("Сообщение сервера")
                    .setMessage(text)
                    .setPositiveButton("Закрыть", null)
                    .setOnDismissListener { TunnelManager.dismissServerNotice() }
                    .create()
                try {
                    notice.show()
                    kotlinx.coroutines.awaitCancellation()
                } finally {
                    notice.setOnDismissListener(null)
                    notice.dismiss()
                }
            }
            val link by links.collectAsState()
            val shown = pack
            LaunchedEffect(msg) {
                msg?.let { android.widget.Toast.makeText(this@MainActivity,it,android.widget.Toast.LENGTH_LONG).show() }
                messages.value = null
            }
            if (shown != null) {
                val current = shown.id == "main"
                val phase = when {
                    stopping -> "Отключение"
                    paused -> "Приостановлено"
                    running && vpnReady -> "Подключено"
                    starting || running -> "Подключение"
                    else -> "Отключено"
                }
                val logs = if(current) logEntries.takeLast(250).map { entry ->
                    mapOf("id" to entry.id,"text" to entry.message,"message" to entry.message,
                        "count" to entry.count,"error" to entry.isError,"level" to effectiveLogLevel(entry).name,
                         "category" to when {
                             entry.isError -> "ERR"
                             entry.level?.name == "WARN" || entry.message.startsWith("[WARN]") -> "WARN"
                             else -> "INFO"
                         })
                } else emptyList()
                val profiles = model["profiles"] as? List<*> ?: emptyList<Any?>()
                val profile = profiles.filterIsInstance<Map<*,*>>().find { it["slot"] == model["active"] }
                key(shown) {
                    DocumentTheme(shown, (if(current) model - listOf("flower", "badge") else model.filterKeys {
                        it in setOf("version","theme","owner","showLogs","profiles","active")
                    }) + mapOf(
                        "running" to running,"starting" to starting,"stopping" to stopping,"paused" to paused,"busy" to busy(),
                        "trueFlag" to true, "participantMode" to (model["owner"] != true),
                        "status" to phase,"uptime" to uptime,"stats" to if (current) stats.ifBlank { "Ожидание данных..." } else "",
                        "logs" to logs,"entries" to logs,
                        "logTab" to (model["showLogs"] == true || model["owner"] == true),
                        "themes" to menu.map { info -> info + ("selected" to (info["id"] == shown.id)) },
                        "activeTheme" to shown.id,"currentTheme" to shown.id,
                        "incomingLink" to if(current) link else null,
                        "hasProfile" to (profile != null),
                        "activeProfileName" to (profile?.get("name") ?: "Нет профиля"),
                        "statusDetail" to (if(running) "%02d:%02d".format((uptime ?: 0L)/60,(uptime ?: 0L)%60) else "Нажмите для подключения"),
                        "errorCount" to logs.count{it["category"]=="ERR"},
                        "warningCount" to logs.count{it["category"]=="WARN"},
                        "infoCount" to logs.count{it["category"]=="INFO"}
                    ) + (if(current) relayState else emptyMap()), invoke = { action, args -> themeAction(shown,action,args) },
                    startDialog = if(current && link != null) "importProfile" else null,
                    dismissStartDialog = { links.value = null })
                }
            }
        }
        work.launch {
            try {
                val stock = withContext(Dispatchers.IO) { assets.open("main.zip").use(ThemeArchive::read) }
                defaultTheme = stock
                selectedTheme.value = pickTheme(themePrefs.getString("selected", "main").orEmpty()) ?: stock
                loadThemeList()
                currentSettings.value = settings()
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { messages.value = e.message ?: "Не удалось загрузить встроенную тему" }
        }
    }

    private suspend fun pickTheme(id: String): ThemePack? = if (id == "main") defaultTheme
        else withContext(Dispatchers.IO) { themes.load(id) }

    private suspend fun themeAction(pack: ThemePack, action: String, args: Map<String, Any?>): Any? {
        val bundled = pack === defaultTheme
        fun string(key: String) = args[key]?.toString().orEmpty()
        when (action) {
            "theme.import" -> { themePicker.launch(arrayOf("application/zip", "application/octet-stream", "application/x-zip-compressed")); return null }
            "theme.select" -> {
                val id = string("id").ifBlank { string("value").ifBlank { string("target") } }
                val next = requireNotNull(pickTheme(id)) { "Тема не найдена" }
                selectedTheme.value = next
                themePrefs.edit().putString("selected", next.id).apply()
                return null
            }
            "links.themes" -> { startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://t.me/wdttcommunity/52160"))); return null }
        }
        if (!bundled) {
            require(action in setOf("toggle","selectProfile")) { "Действие доступно только встроенной теме" }
        }
        if (bundled && action == "about.github") {
            val user = string("user")
            require(user.matches(Regex("[A-Za-z0-9-]{1,39}"))) { "Неверное имя GitHub" }
            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://github.com/$user")))
            return null
        }
        val reads = setOf("routing","profile","turn","servers","panelServers","server","vkAccounts","maxBinding","resource","apps")
        val enabled = setOf("toggle","clearLogs","selectProfile","saveProfile","removeProfile","importProfile","dismissImport",
            "setting","saveRouting","ruleCount","turnPing","saveTurn","saveCustomTurnIps",
            "saveServer","deployAction","saveServerGroup","deleteServerGroup","selectServerGroup","openPanelBrowser",
            "repository","communityLink","subscriptionPreview","subscriptionImport","resourceControl","vkSelectAccount","vkRemoveAccount",
            "maxBind","maxUnbind","dionLogin","dionLogout","vkLogin","importConfig","exportConfig","copyLogs") + reads
        if (bundled && action == "panel.client.copy") {
            val link=withContext(Dispatchers.IO){panelSession.value.clientLink(string("id"))}
            val clip=android.content.ClipData.newPlainText("CSQTTR",link)
            clip.description.extras=android.os.PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE",true) }
            (getSystemService(CLIPBOARD_SERVICE) as android.content.ClipboardManager).setPrimaryClip(clip)
            messages.value="Ссылка скопирована"
            return null
        }
        if (bundled && action == "panel.openSaved") {
            val slot = string("slot").toIntOrNull()
                ?.takeIf { it in CsqttConstants.Profiles.MIN_INDEX..CsqttConstants.Profiles.MAX_INDEX }
                ?: error("Выберите сервер")
            val server = deployStore.deployedPanelServers.first().firstOrNull { it["slot"] == slot }
                ?: error("Сервер уже удалён")
            deployStore.saveActiveProfile(slot)
            return withContext(Dispatchers.IO) {
                val session = panelSession.value
                val opened = session.action("panel.open", server)
                val credentials = deployStore.savedPanelCredentials(slot) ?: return@withContext opened
                val login = mapOf("user" to credentials.user, "password" to credentials.password, "p2p" to false)
                try {
                    try {
                        session.action("panel.login", login)
                    } catch (e: NativePanelTlsException) {
                        if (credentials.fingerprint.isEmpty()) throw e
                        session.action("panel.login", login + ("pin" to credentials.fingerprint))
                    }
                } catch (e: NativePanelException) {
                    opened + ("loginError" to e.message.orEmpty())
                }
            }
        }
        if (bundled && action.startsWith("panel.")) {
            return withContext(Dispatchers.IO) {
                panelSession.value.action(action,args,relayRuntime.ownerRoutes())
            }
        }
        if (bundled && action == "p2p.import") {
            p2pPicker.launch(arrayOf("application/json","application/octet-stream"))
            return null
        }
        if (bundled && action == "p2p.forget") {
            withContext(Dispatchers.IO) {
                relayRuntime.forget(string("role").let { if(it=="volunteer") "peer" else it })
                if(panelSession.isInitialized()) panelSession.value.reset()
            }
            return null
        }
        if (bundled && action == "p2p.consent") {
            val wanted = string("value")=="true"
            if(wanted) {
                val target = withContext(Dispatchers.IO) { relayRuntime.volunteerTarget() }
                requireNotNull(target) { "Не добавлен P2P-маршрут для раздачи" }
                if (!confirmVolunteer(target)) return null
            }
            withContext(Dispatchers.IO) { relayRuntime.setConsent(wanted) }
            return null
        }
        if (bundled && action == "accounts.documentation") {
            val url = when(string("provider")) {
                "vk" -> "https://github.com/VKCOM/vkid-android-sdk"
                "max" -> "https://legal.max.ru/openclient-docs"
                "dion" -> "https://faq.dion.vc/ru/deployment-settings/api"
                else -> throw IllegalArgumentException("Неизвестный провайдер")
            }
            startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE))
            return null
        }
        if (bundled && action == "profile.qr.camera") {
            if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) launchQrCamera()
            else cameraPermission.launch(Manifest.permission.CAMERA)
            return null
        }
        if (bundled && action == "profile.qr") { qrRead.launch("image/*"); return null }
        if (bundled && action == "config.import") {
            routingOnlyFile=string("routingOnly")=="true"
            configRead.launch(arrayOf("application/json","application/octet-stream","text/plain")); return null
        }
        if (bundled && action == "config.export") {
            val routing = string("routingOnly")=="true"
            configOut = handle(ThemeCall("exportConfig",mapOf("routingOnly" to routing)))?.toString()
            configWrite.launch(if(routing) "csqttr-routing.json" else "csqttr-config.json")
            return null
        }
        if (bundled && action == "profile.clipboard") {
            val clipboard = getSystemService(CLIPBOARD_SERVICE) as android.content.ClipboardManager
            val link = clipboard.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString().orEmpty().trim()
            require(parseCsqttLink(link) != null) { "В буфере нет ссылки CSQTTR" }
            return link
        }
        val op = when(action) {
            "load" -> string("name").ifBlank { string("target") }
            "panel.open" -> "openPanelBrowser"
            "routing.apps" -> "apps"
            else -> action
        }
        require(op in (if (action == "load") reads else enabled)) { "Действие пока недоступно" }
        val normalized = args.toMutableMap()
        if (op == "selectProfile") normalized["slot"] = string("slot").ifBlank { string("value") }.toIntOrNull()
        listOf("add","routingOnly","templates","white","ack","makeActive","choose").forEach { key ->
            if (normalized[key] == "true" || normalized[key] == "false") normalized[key] = string(key)=="true"
        }
        if (op == "openPanelBrowser" && string("url").isBlank()) {
            val host = string("host")
            require(host.matches(Regex("[A-Za-z0-9.-]{1,253}"))) { "Нужен адрес панели" }
            val port=string("port").toIntOrNull()?.takeIf{it in 1..65535} ?: 443
            normalized["url"]=android.net.Uri.Builder().scheme("https").encodedAuthority("$host:$port")
                .path("/"+string("path").trim('/')).build().toString()
        }
        if (op == "saveRouting") {
            val source = handle(ThemeCall("routing", emptyMap())) as? Map<*, *> ?: emptyMap<Any?, Any?>()
            source.forEach { (k,v) -> if (k is String && v != null) normalized.putIfAbsent(k,v) }
        }
        if (op == "setting" && normalized["value"] in setOf("true","false")) normalized["value"] = string("value") == "true"
        listOf("duration","slot").forEach { k -> if(normalized[k] is String) normalized[k] = normalized[k].toString().toIntOrNull() }
        val result = handle(ThemeCall(op,normalized))
        if (op == "copyLogs" || op == "exportConfig") {
            (getSystemService(CLIPBOARD_SERVICE) as android.content.ClipboardManager).setPrimaryClip(
                android.content.ClipData.newPlainText("CSQTTR", result?.toString().orEmpty()))
            return null
        }
        if (op !in reads && op !in setOf("ruleCount","turnPing","subscriptionPreview")) currentSettings.value = settings()
        return result
    }

    private suspend fun handle(call: ThemeCall): Any? = when (call.method) {
        "settings" -> settings()
        "setting" -> updateSetting(call)
        "toggle" -> toggle()
        "clearLogs" -> TunnelManager.clearLogsForUi()
        "copyLogs" -> TunnelManager.logs.toLogExport(TunnelManager.stats.value)
        "profile" -> {
            val slot = call.argument<Int>("slot") ?: store.activeProfile.first()
            require(slot in store.occupiedProfiles.first()) { "Профиль удалён" }
            val profile = store.readProfileConnectionSettings(slot)
            mapOf("slot" to slot, "name" to store.profileNames.first()[slot].orEmpty(),
                "host" to profile.peer, "port" to profile.serverPeerPort,
                "workers" to profile.workersPerHash,
                "workersMax" to (profile.subscriptionPower.takeIf { it in 10..100 } ?: CsqttConstants.Tunnel.MAX_WORKERS),
                "passwordSet" to profile.connectionPassword.isNotBlank(), "linkMode" to profile.csqttLinkMode)
        }
        "selectProfile" -> {
            require(!busy()) { "Остановите туннель перед сменой профиля" }
            val slot = requireNotNull(call.argument<Int>("slot"))
            require(slot in store.occupiedProfiles.first()) { "Профиль удалён" }
            store.saveActiveProfile(slot)
        }
        "saveProfile" -> saveProfile(call)
        "removeProfile" -> {
            require(!busy()) { "Остановите туннель перед удалением профиля" }
            val slot = requireNotNull(call.argument<Int>("slot"))
            require(slot in store.occupiedProfiles.first()) { "Профиль уже удалён" }
            store.clearProfile(slot)
        }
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
        "deployAction" -> deployAction(call.text("operation"), call.text("slot").toIntOrNull())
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
        "maxBinding" -> mapOf("groupUrl" to accounts.account("max")?.optString("group_id")
            ?.takeIf(String::isNotBlank)?.let { "${WebTurnAccounts.MAX_WEB}/$it" })
        "maxBind" -> { login("max"); handle(ThemeCall("maxBinding", emptyMap())) }
        "maxUnbind" -> { logout("max"); handle(ThemeCall("maxBinding", emptyMap())) }
        "dionLogin" -> login("dion")
        "dionLogout" -> logout("dion")
        "vkAccounts" -> mapOf("ids" to store.savedVkAccountIds.first())
        "vkLogin" -> {
            loginVk(call.argument<Boolean>("choose") == true)
            handle(ThemeCall("vkAccounts", emptyMap()))
        }
        "vkSelectAccount" -> {
            require(!busy()) { "Остановите туннель перед сменой аккаунта" }
            store.selectSavedVkAccount(call.text("id"))
            handle(ThemeCall("vkAccounts", emptyMap()))
        }
        "vkRemoveAccount" -> {
            require(!busy()) { "Остановите туннель перед сменой аккаунта" }
            store.removeSavedVkAccount(call.text("id"))
            handle(ThemeCall("vkAccounts", emptyMap()))
        }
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

    private suspend fun deployAction(operation: String, slot: Int?): String {
        require(operation in setOf("check", "install")) { "Неизвестное действие" }
        require(!DeployManager.isDeploying.value) { "Дождитесь окончания операции" }
        if (slot != null) {
            require(deployStore.deployedPanelServers.first().any { it["slot"] == slot }) { "Сервер уже удалён" }
            deployStore.saveActiveProfile(slot)
        }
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
                onPanelFingerprint = { deployStore.savePanelFingerprint(server.profile, it) },
            )
            check(success) { "Установка не завершена. Подробности в логах." }
            deployStore.saveDeployedServer(server.profile, server.ip, action.peerPort, action.webPort)
            deployStore.saveServerConfigured(true)
            return "Установка завершена."
        } finally {
            DeployManager.stopDeploy()
        }
    }

    private suspend fun saveServer(call: ThemeCall) {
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

    private suspend fun saveServerGroup(call: ThemeCall) {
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

    private suspend fun deleteServerGroup(call: ThemeCall) {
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

    private suspend fun selectServerGroup(call: ThemeCall) {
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

    private suspend fun saveTurn(call: ThemeCall) {
        val limit = call.text("limit")
        require(limit in setOf("ALL", "1", "2", "4", "9"))
        val selected = call.text("selected")
        require(selected.isEmpty() || TurnSubnetRegistry.subnets.any {
            it.id == selected && it.count >= (limit.toIntOrNull() ?: 0)
        }) { "Выберите подсеть с нужным количеством IP" }
        store.saveSelectedTurnSubnet(selected, ipLimit = limit)
    }

    private suspend fun saveCustomTurnIps(call: ThemeCall) {
        val ips = call.text("ips").trim()
        require(!busy()) { "Остановите туннель перед изменением настроек" }
        store.saveCustomTurnIps(ips)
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
                session.attach(view)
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
        val savedAuth = store.vkAuthMode.first()
        val auth = if (linkHasHashes && savedAuth == CsqttConstants.VkAuth.MODE_AUTO_JS) {
            CsqttConstants.VkAuth.MODE_CALLS
        } else savedAuth
        val srtp = store.srtpMode.first()
        val fingerprint = store.selectedFingerprint.first()
        val theme = store.themeMode.first()
        val transport = store.turnTransport.first()
        val vpnDns = store.vpnDns.first()
        val strategy = store.goobyStrategy.first()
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
            "srtp" to srtp,
            "srtpLabel" to if (srtp == "auto") "Авто" else srtp.uppercase(),
            "fingerprint" to fingerprint,
            "fingerprintLabel" to fingerprint.replaceFirstChar(Char::uppercaseChar),
            "peerEnabled" to PanelPeerSettings(this).enabled,
            "dionAuthorized" to (accounts.account("dion") != null),
            "vkAuthorized" to !store.vkAccessToken.first().isNullOrBlank(),
            "tcpAcknowledged" to store.tcpTransportRiskAcknowledged.first(),
            "autoJsAcknowledged" to store.autoJsRiskAcknowledged.first(),
            "showLogs" to store.participantShowLogs.first(),
            "logging" to store.loggingEnabled.first(),
            "theme" to theme,
            "themeLabel" to when (theme) {
                "dark" -> "Тёмная"
                "light" -> "Светлая"
                else -> "Системная"
            },
            "auth" to auth,
            "authLabel" to when (auth) {
                CsqttConstants.VkAuth.MODE_AUTO_JS -> "Авто ВК"
                CsqttConstants.VkAuth.MODE_WORKSPACE -> "VK Workspace"
                CsqttConstants.VkAuth.MODE_MAX -> "MAX"
                CsqttConstants.VkAuth.MODE_DION -> "Дион"
                else -> "Авто"
            },
            "transport" to transport,
            "transportLabel" to if (transport == CsqttConstants.Tunnel.TURN_TRANSPORT_TCP_TLS) "TCP" else "UDP",
            "gooby" to store.goobyEnabled.first(),
            "vpnDns" to vpnDns,
            "vpnDnsLabel" to if (vpnDns == "cloudflare") "Cloudflare" else "Как на сервере",
            "strategy" to strategy,
            "strategyLabel" to when (strategy) {
                "gentle" -> "Мягкая"
                "extended" -> "Расширенная"
                else -> "Текущая"
            },
            "pauseWifi" to store.autoPauseOnWifi.first(),
            "customTurnIps" to store.customTurnIps.first(),
        ) + shapes
    }

    private suspend fun updateSetting(call: ThemeCall) {
        val key = call.text("key")
        fun enabled() = call.argument<Boolean>("value") == true
        fun mode() = call.text("value")
        when (key) {
            "owner" -> store.saveUiOwnerMode(enabled())
            "peerEnabled" -> withContext(Dispatchers.IO) {
                relayRuntime.setEnabled(enabled())
                if (panelSession.isInitialized()) panelSession.value.reset()
            }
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

    private suspend fun saveProfile(call: ThemeCall) {
        require(!busy()) { "Остановите туннель перед изменением профиля" }
        val add = call.argument<Boolean>("add") == true
        val slot = if (add) requireNotNull(store.findFirstFreeProfile()) { "Нет свободных профилей" } else {
            val candidate = requireNotNull(call.argument<Int>("slot")) { "Не указан профиль" }
            require(candidate in store.occupiedProfiles.first()) { "Профиль уже удалён" }
            candidate
        }
        val existing = if (add) null else store.readProfileConnectionSettings(slot)
        if (existing?.csqttLinkMode == true) {
            // Imported/subscribed endpoint and credentials are owned by the link or subscription.
            call.text("workers").toIntOrNull()?.let { workers ->
                val max=existing.subscriptionPower.takeIf { it in 10..100 } ?: CsqttConstants.Tunnel.MAX_WORKERS
                store.saveProfileWorkersPerHash(slot,workers.coerceIn(1,max))
            }
            store.saveProfileName(slot, call.text("name").trim().ifBlank { "Профиль ${slot + 1}" })
            return
        }
        val host = call.text("host").trim()
        require(host.isNotEmpty() && host.length<=253 && ':' !in host && host.none(Char::isWhitespace)) { "Укажите адрес сервера" }
        val port = call.text("port").toIntOrNull()
        require(port != null && port in 1..65535) { "Укажите порт от 1 до 65535" }
        val password = call.text("password").ifEmpty { existing?.connectionPassword.orEmpty() }
        val workers = call.text("workers").toIntOrNull() ?: (existing?.workersPerHash ?: 10)
        store.saveProfileConnectionSettings(slot, host, port, password, workers)
        store.saveProfileName(slot, call.text("name").trim().ifBlank { "Профиль ${slot + 1}" })
        if (add) store.saveActiveProfile(slot)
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

    private suspend fun saveRouting(call: ThemeCall) {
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
        if (TunnelManager.stopping.value || pendingStart != null) return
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

}
