package com.csqtt.client.ui.v2.screens.settings

import com.csqtt.client.ui.v2.dialogs.MaxBindingDialog
import com.csqtt.client.ui.v2.dialogs.DionAuthDialog
import com.csqtt.client.ui.v2.dialogs.V2AutoVkRiskDialog
import com.csqtt.client.ui.v2.dialogs.V2ExtraWorkersInfoDialog
import com.csqtt.client.ui.v2.dialogs.V2ImportExportDialog
import com.csqtt.client.ui.v2.dialogs.V2TcpTransportRiskDialog
import com.csqtt.client.ui.v2.dialogs.V2TurnTransportInfoDialog
import com.csqtt.client.ui.v2.dialogs.V2VkTokenRevokeDialog
import com.csqtt.client.ui.v2.dialogs.V2WifiAutoPauseInfoDialog
import com.csqtt.client.ui.v2.dialogs.V2WorkModeInfoDialog

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.csqtt.client.GoobyPolicy
import com.csqtt.client.CsqttConstants
import com.csqtt.client.SettingsStore
import com.csqtt.client.TunnelAuthSnapshot
import com.csqtt.client.TunnelManager
import com.csqtt.client.showRaisedToast
import com.csqtt.client.shouldConfirmAutoJsMode
import com.csqtt.client.shouldConfirmTcpTransport
import com.csqtt.client.vkAuthModeForHashMode
import com.csqtt.client.ui.v2.dialogs.V2TurnSubnetsDialog
import com.csqtt.client.ui.v2.components.V2ActionSetting
import com.csqtt.client.ui.v2.components.V2DropdownSetting
import com.csqtt.client.ui.v2.components.V2HeroCard
import com.csqtt.client.ui.v2.components.V2PillButton
import com.csqtt.client.ui.v2.components.V2PillStyle
import com.csqtt.client.ui.v2.components.V2SettingRow
import com.csqtt.client.ui.v2.components.V2SwitchSetting
import com.csqtt.client.ui.v2.components.V2TopBar
import com.csqtt.client.ui.v2.design.V2AccentFamily
import com.csqtt.client.ui.v2.design.V2BodyFamily
import com.csqtt.client.ui.v2.design.V2Sizes
import com.csqtt.client.ui.v2.design.V2Spacing
import com.csqtt.client.ui.v2.design.V2Theme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

private val fingerprintLabels = listOf(
    "chrome" to "Chrome",
    "safari" to "Safari",
    "firefox" to "Firefox",
    "edge" to "Edge",
    "opera" to "Opera",
)

@Composable
fun V2SettingsScreen(
    settingsStore: SettingsStore,
    version: String,
    onBack: () -> Unit,
    onAbout: () -> Unit,
    onVkAuthRequested: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current.applicationContext
    val scope = rememberCoroutineScope()
    val colors = V2Theme.colors

    val tunnelAuthSettings by settingsStore.tunnelAuthSnapshot.collectAsStateWithLifecycle(
        initialValue = TunnelAuthSnapshot(),
    )
    val activeProfile = tunnelAuthSettings.profile
    val csqttLinkMode = tunnelAuthSettings.csqttLinkMode
    val participantMode = csqttLinkMode
    val ownerMode by settingsStore.uiOwnerMode.collectAsStateWithLifecycle(false)

    val activeFingerprint by settingsStore.selectedFingerprint.collectAsStateWithLifecycle(
        initialValue = CsqttConstants.Tunnel.DEFAULT_FINGERPRINT,
    )
    val savedHashMode by settingsStore.vkHashMode.collectAsStateWithLifecycle(initialValue = SettingsStore.cachedVkHashMode)
    val savedVkAccessToken by settingsStore.vkAccessToken.collectAsStateWithLifecycle(initialValue = SettingsStore.cachedVkAccessToken)
    val autoJsRiskAcknowledged by settingsStore.autoJsRiskAcknowledged.collectAsStateWithLifecycle(initialValue = false)
    val tcpTransportRiskAcknowledged by settingsStore.tcpTransportRiskAcknowledged.collectAsStateWithLifecycle(initialValue = false)
    val turnTransport by settingsStore.turnTransport.collectAsStateWithLifecycle(
        initialValue = SettingsStore.cachedTurnTransport ?: CsqttConstants.Tunnel.DEFAULT_TURN_TRANSPORT,
    )
    val goobyEnabled by settingsStore.goobyEnabled.collectAsStateWithLifecycle(SettingsStore.cachedGoobyEnabled)
    val dionAuthorized by settingsStore.dionAuthorized.collectAsStateWithLifecycle(false)
    val activePeer by settingsStore.peer.collectAsStateWithLifecycle("")
    val goobyStrategy by settingsStore.goobyStrategy.collectAsStateWithLifecycle(GoobyPolicy.DEFAULT_STRATEGY)
    val srtpMode by settingsStore.srtpMode.collectAsStateWithLifecycle(
        initialValue = SettingsStore.cachedSrtpMode ?: CsqttConstants.SrtpMode.DEFAULT,
    )
    val loggingEnabled by settingsStore.loggingEnabled.collectAsStateWithLifecycle(initialValue = true)
    val themeMode by settingsStore.themeMode.collectAsStateWithLifecycle(initialValue = CsqttConstants.Theme.MODE_SYSTEM)
    val autoPauseOnWifi by settingsStore.autoPauseOnWifi.collectAsStateWithLifecycle(initialValue = false)
    val participantShowLogs by settingsStore.participantShowLogs.collectAsStateWithLifecycle(initialValue = false)
    val extraWorkers by settingsStore.extraWorkers.collectAsStateWithLifecycle(
        initialValue = SettingsStore.cachedExtraWorkers ?: false,
    )
    val selectedTurnSubnet by settingsStore.selectedTurnSubnet.collectAsStateWithLifecycle(initialValue = "")
    val turnSubnetIpLimit by settingsStore.turnSubnetIpLimit.collectAsStateWithLifecycle(initialValue = "ALL")
    val tunnelRunning by TunnelManager.running.collectAsStateWithLifecycle()
    val tunnelStarting by TunnelManager.starting.collectAsStateWithLifecycle()
    val tunnelStopping by TunnelManager.stopping.collectAsStateWithLifecycle()
    val tunnelBusy = tunnelRunning || tunnelStarting || tunnelStopping

    var vkAuthMode by rememberSaveable { mutableStateOf(CsqttConstants.VkAuth.MODE_CALLS) }
    var initialized by rememberSaveable(activeProfile) { mutableStateOf(false) }

    // dialogs
    var showImportExportDialog by rememberSaveable { mutableStateOf(false) }
    var showVkRevokeDialog by rememberSaveable { mutableStateOf(false) }
    var showWorkModeGeneralDialog by rememberSaveable { mutableStateOf(false) }
    var showWorkModeDetailDialog by rememberSaveable { mutableStateOf<String?>(null) }
    var showTurnTransportGeneralDialog by rememberSaveable { mutableStateOf(false) }
    var showTurnTransportDetailDialog by rememberSaveable { mutableStateOf<String?>(null) }
    var showAutoPauseInfoDialog by rememberSaveable { mutableStateOf(false) }
    var showExtraWorkersInfoDialog by rememberSaveable { mutableStateOf(false) }
    var showTurnSubnetsDialog by rememberSaveable { mutableStateOf(false) }
    var showMaxBindingDialog by rememberSaveable { mutableStateOf(false) }
    var showDionAuthDialog by remember { mutableStateOf(false) }
    var showAutoJsRiskDialog by remember { mutableStateOf(false) }
    var showTcpTransportRiskDialog by remember { mutableStateOf(false) }
    var pendingAutoJsSelection by remember { mutableStateOf<(() -> Unit)?>(null) }
    var pendingTcpTransportSelection by remember { mutableStateOf<(() -> Unit)?>(null) }

    LaunchedEffect(activeProfile) {
        vkAuthMode = settingsStore.vkAuthMode.first()
        initialized = true
    }

    val parsedCsqttLink = remember(tunnelAuthSettings.csqttLink) {
        com.csqtt.client.ui.legacy.utils.parseCsqttLink(tunnelAuthSettings.csqttLink)
    }
    val linkHashes = parsedCsqttLink?.hashes.orEmpty()
    val linkVkAccessToken = parsedCsqttLink?.vkAccessToken.orEmpty()
    val linkTokenActive = participantMode && linkVkAccessToken.isNotEmpty()

    val effectiveVkAuthMode = if (
        participantMode && linkHashes.isNotEmpty() && vkAuthMode == CsqttConstants.VkAuth.MODE_AUTO_JS
    ) {
        CsqttConstants.VkAuth.MODE_CALLS
    } else {
        vkAuthMode
    }
    val vkTokenActive = savedVkAccessToken?.isNotBlank() == true

    val workModeOptions = if (participantMode && linkHashes.isNotEmpty()) {
        listOf("Авто", "VK Workspace", "MAX", "Dion")
    } else {
        listOf("Авто", "Авто ВК", "VK Workspace", "MAX", "Dion")
    }

    fun workModeKey(label: String): String = when (label) {
        "VK Workspace" -> CsqttConstants.VkAuth.MODE_WORKSPACE
        "MAX" -> CsqttConstants.VkAuth.MODE_MAX
        "Dion" -> CsqttConstants.VkAuth.MODE_DION
        "Авто" -> CsqttConstants.VkAuth.MODE_CALLS
        "Авто ВК" -> CsqttConstants.VkAuth.MODE_AUTO_JS
        else -> CsqttConstants.VkAuth.MODE_CALLS
    }

    fun workModeLabel(mode: String): String = when (mode) {
        CsqttConstants.VkAuth.MODE_WORKSPACE -> "VK Workspace"
        CsqttConstants.VkAuth.MODE_MAX -> "MAX"
        CsqttConstants.VkAuth.MODE_DION -> "Dion"
        CsqttConstants.VkAuth.MODE_CALLS -> "Авто"
        CsqttConstants.VkAuth.MODE_AUTO_JS -> "Авто ВК"
        else -> "Выбрать"
    }

    fun transportKey(label: String): String = if (label == "TCP") {
        CsqttConstants.Tunnel.TURN_TRANSPORT_TCP_TLS
    } else {
        CsqttConstants.Tunnel.DEFAULT_TURN_TRANSPORT
    }

    fun applyWorkMode(mode: String) {
        vkAuthMode = mode
        scope.launch { settingsStore.saveVkAuthMode(mode) }
    }

    fun applyHashMode(mode: String) {
        val nextWorkMode = vkAuthModeForHashMode(mode, vkAuthMode)
        vkAuthMode = nextWorkMode
        scope.launch { settingsStore.saveVkHashMode(mode) }
    }

    fun requestWorkMode(mode: String) {
        if (shouldConfirmAutoJsMode(vkAuthMode, mode, autoJsRiskAcknowledged)) {
            pendingAutoJsSelection = { applyWorkMode(mode) }
            showAutoJsRiskDialog = true
        } else {
            applyWorkMode(mode)
        }
    }
    fun applyTurnTransport(transport: String) {
        scope.launch { settingsStore.saveTurnTransport(transport) }
    }

    fun requestTurnTransport(transport: String) {
        if (shouldConfirmTcpTransport(turnTransport, transport, tcpTransportRiskAcknowledged)) {
            pendingTcpTransportSelection = { applyTurnTransport(transport) }
            showTcpTransportRiskDialog = true
        } else {
            applyTurnTransport(transport)
        }
    }

    LaunchedEffect(effectiveVkAuthMode, extraWorkers) {
        if (effectiveVkAuthMode == CsqttConstants.VkAuth.MODE_AUTO_JS && extraWorkers) {
            settingsStore.saveExtraWorkers(false)
        }
    }

    LaunchedEffect(initialized, participantMode, linkHashes, linkTokenActive, vkAuthMode, savedHashMode) {
        if (!initialized || !participantMode || vkAuthMode == CsqttConstants.VkAuth.MODE_WORKSPACE || vkAuthMode == CsqttConstants.VkAuth.MODE_MAX) return@LaunchedEffect
        when {
            linkHashes.isNotEmpty() && vkAuthMode == CsqttConstants.VkAuth.MODE_AUTO_JS ->
                applyWorkMode(CsqttConstants.VkAuth.MODE_CALLS)
            linkTokenActive && savedHashMode == CsqttConstants.VkAutoHash.MODE_MANUAL ->
                applyHashMode(CsqttConstants.VkAutoHash.MODE_AUTO_API)
        }
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = V2Sizes.ScreenPadding),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        V2TopBar(
            onBack = onBack,
            title = "Настройки",
        )
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .widthIn(max = 480.dp)
                .verticalScroll(rememberScrollState())
                .padding(bottom = V2Spacing.Xxl),
            verticalArrangement = Arrangement.spacedBy(V2Spacing.Sm),
        ) {
            V2HeroCard(
                title = "CSQTTR",
                version = version,
                showGithub = true,
                onGithubClick = {
                    val url = CsqttConstants.Links.REPOSITORY
                    runCatching {
                        android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(url))
                            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                            .let { context.startActivity(it) }
                    }
                },
            )

            V2SettingsSection("Подключение")

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(V2Spacing.Sm),
            ) {
                V2PillButton(
                    text = "Владелец",
                    onClick = {
                        if (!ownerMode) {
                            scope.launch { settingsStore.saveUiOwnerMode(true) }
                        }
                    },
                    style = if (!ownerMode) V2PillStyle.Outline else V2PillStyle.Contrast,
                    modifier = Modifier.weight(1f),
                    height = 44.dp,
                )
                V2PillButton(
                    text = "Участник",
                    onClick = {
                        if (ownerMode) {
                            scope.launch { settingsStore.saveUiOwnerMode(false) }
                        }
                    },
                    style = if (!ownerMode) V2PillStyle.Contrast else V2PillStyle.Outline,
                    modifier = Modifier.weight(1f),
                    height = 44.dp,
                )
            }

            if (participantMode) {
                if (linkHashes.isNotEmpty()) {
                    V2SettingRow(title = "VK хеши получены: ${linkHashes.size}")
                } else if (linkTokenActive) {
                    V2SettingRow(title = "VK токен активен")
                }
            }

            if (!ownerMode) {
                V2SwitchSetting(
                    title = "Логи участника",
                    checked = participantShowLogs,
                    onCheckedChange = { checked ->
                        scope.launch { settingsStore.saveParticipantShowLogs(checked) }
                    },
                )
            }

            if (effectiveVkAuthMode != CsqttConstants.VkAuth.MODE_AUTO_JS) {
                V2SwitchSetting(
                    title = "Экстра потоки",
                    checked = extraWorkers,
                    enabled = !tunnelRunning,
                    onCheckedChange = { checked ->
                        scope.launch { settingsStore.saveExtraWorkers(checked) }
                    },
                    onInfoClick = { showExtraWorkersInfoDialog = true },
                )
            }
            if (effectiveVkAuthMode != CsqttConstants.VkAuth.MODE_WORKSPACE && !linkTokenActive &&
                (vkTokenActive || effectiveVkAuthMode == CsqttConstants.VkAuth.MODE_AUTO_JS)
            ) {
                if (vkTokenActive) {
                    V2ActionSetting(
                        title = "Сбросить VK токен",
                        action = "Сбросить",
                        onAction = { showVkRevokeDialog = true },
                    )
                } else {
                    V2ActionSetting(title = "VK авторизация", action = "Войти", onAction = onVkAuthRequested)
                }
            }

            // Режим работы
            V2DropdownSetting(
                title = "Режим работы",
                value = workModeLabel(effectiveVkAuthMode),
                options = workModeOptions,
                enabled = !tunnelBusy,
                onTitleInfo = { showWorkModeGeneralDialog = true },
                onInfo = { label -> showWorkModeDetailDialog = workModeKey(label) },
                onSelected = { label -> requestWorkMode(workModeKey(label)) },
            )

            // Маскировка
            V2DropdownSetting(
                title = "Маскировка",
                value = when (srtpMode) {
                    CsqttConstants.SrtpMode.WRAP -> "WRAP-SRTP"
                    CsqttConstants.SrtpMode.DTLS -> "DTLS-SRTP"
                    else -> "Авто"
                },
                options = listOf("WRAP-SRTP", "DTLS-SRTP", "Авто"),
                onSelected = { label ->
                    val mode = when (label) {
                        "WRAP-SRTP" -> CsqttConstants.SrtpMode.WRAP
                        "DTLS-SRTP" -> CsqttConstants.SrtpMode.DTLS
                        else -> CsqttConstants.SrtpMode.AUTO
                    }
                    scope.launch { settingsStore.saveSrtpMode(mode) }
                },
            )

            // Транспорт
            V2DropdownSetting(
                title = "Транспорт",
                value = if (turnTransport == CsqttConstants.Tunnel.TURN_TRANSPORT_TCP_TLS) "TCP" else "UDP",
                options = listOf("UDP", "TCP"),
                onTitleInfo = { showTurnTransportGeneralDialog = true },
                onInfo = { label -> showTurnTransportDetailDialog = transportKey(label) },
                onSelected = { label -> requestTurnTransport(transportKey(label)) },
            )

            if (turnTransport == CsqttConstants.Tunnel.TURN_TRANSPORT_TCP_TLS) {
                V2SettingRow(title = "Gooby", enabled = !tunnelBusy) {
                    com.csqtt.client.ui.v2.components.V2Switch(
                        checked = goobyEnabled,
                        enabled = !tunnelBusy,
                        modifier = Modifier.testTag("gooby-switch"),
                        onCheckedChange = { enabled ->
                            scope.launch { settingsStore.saveGoobyEnabled(enabled, forProfile = activeProfile) }
                        },
                    )
                }
                if (goobyEnabled) {
                    V2DropdownSetting(
                        title = "Стратегия Gooby",
                        value = GoobyPolicy.strategyLabel(goobyStrategy),
                        options = GoobyPolicy.strategies.map { it.second },
                        enabled = !tunnelBusy,
                        onSelected = { label ->
                            val strategy = GoobyPolicy.strategies.first { it.second == label }.first
                            scope.launch { settingsStore.saveGoobyStrategy(strategy, forProfile = activeProfile) }
                        },
                    )
                }
            }

            if (effectiveVkAuthMode == CsqttConstants.VkAuth.MODE_MAX) {
                V2ActionSetting(
                    title = "Привязка MAX",
                    action = "Настроить",
                    onAction = { showMaxBindingDialog = true },
                )
            }
            if (effectiveVkAuthMode == CsqttConstants.VkAuth.MODE_DION) {
                V2ActionSetting(
                    title = "Вход в Dion",
                    action = if (dionAuthorized) "Аккаунты" else "Войти",
                    onAction = { showDionAuthDialog = true },
                )
            }

            if (!participantMode) {
                V2ActionSetting(
                    title = "TURN подсети",
                    action = "Настроить",
                    onAction = { showTurnSubnetsDialog = true },
                )
            }

            // Отпечаток
            V2DropdownSetting(
                title = "Отпечаток",
                value = fingerprintLabels.firstOrNull { it.first == activeFingerprint }?.second ?: "Firefox",
                options = fingerprintLabels.map { it.second },
                onSelected = { label ->
                    fingerprintLabels.firstOrNull { it.second == label }?.first?.let { key ->
                        scope.launch { settingsStore.saveFingerprint(key) }
                    }
                },
            )

            V2SwitchSetting(
                title = "Автопауза при Wi-Fi",
                checked = autoPauseOnWifi,
                onCheckedChange = { checked ->
                    scope.launch { settingsStore.saveAutoPauseOnWifi(checked) }
                },
                onInfoClick = { showAutoPauseInfoDialog = true },
            )

            V2SettingsSection("Приложение")

            V2SwitchSetting(
                title = "Логи",
                checked = loggingEnabled,
                onCheckedChange = { checked ->
                    TunnelManager.isLoggingEnabled = checked
                    scope.launch { settingsStore.saveLoggingEnabled(checked) }
                },
            )

            V2DropdownSetting(
                title = "Тема оформления",
                value = when (themeMode) {
                    CsqttConstants.Theme.MODE_LIGHT -> "Светлая"
                    CsqttConstants.Theme.MODE_DARK -> "Тёмная"
                    else -> "Системная"
                },
                options = listOf("Системная", "Тёмная", "Светлая"),
                onSelected = { label ->
                    val mode = when (label) {
                        "Светлая" -> CsqttConstants.Theme.MODE_LIGHT
                        "Тёмная" -> CsqttConstants.Theme.MODE_DARK
                        else -> CsqttConstants.Theme.MODE_SYSTEM
                    }
                    scope.launch { settingsStore.saveThemeMode(mode) }
                },
            )

            V2ActionSetting(
                title = "Импорт и экспорт",
                action = "Открыть",
                onAction = { showImportExportDialog = true },
            )

            V2SettingRow(
                title = "О проекте",
                onClick = onAbout,
            ) {
                com.csqtt.client.ui.v2.components.V2Chevron()
            }

            Spacer(modifier = Modifier.height(V2Spacing.Xl))

            LuminescqEasterEgg(colors = colors)
        }
    }

    if (showImportExportDialog) {
        V2ImportExportDialog(
            settingsStore = settingsStore,
            onDismissRequest = { showImportExportDialog = false },
        )
    }

    if (showVkRevokeDialog) {
        V2VkTokenRevokeDialog(
            onCancel = { showVkRevokeDialog = false },
            onCopyToken = {
                val token = savedVkAccessToken.orEmpty()
                if (token.isNotBlank()) {
                    val clipboard = context.getSystemService(ClipboardManager::class.java)
                    if (clipboard != null) {
                        clipboard.setPrimaryClip(ClipData.newPlainText("VK token", token))
                        context.showRaisedToast("Токен VK скопирован", Toast.LENGTH_SHORT)
                    }
                }
            },
            onRevokeToken = {
                showVkRevokeDialog = false
                scope.launch { settingsStore.clearVkAccessToken() }
            },
        )
    }

    if (showWorkModeGeneralDialog) {
        V2WorkModeInfoDialog(mode = null, onDismiss = { showWorkModeGeneralDialog = false })
    }
    showWorkModeDetailDialog?.let { mode ->
        V2WorkModeInfoDialog(mode = mode, onDismiss = { showWorkModeDetailDialog = null })
    }
    if (showAutoPauseInfoDialog) {
        V2WifiAutoPauseInfoDialog(onDismiss = { showAutoPauseInfoDialog = false })
    }
    if (showExtraWorkersInfoDialog) {
        V2ExtraWorkersInfoDialog(onDismiss = { showExtraWorkersInfoDialog = false })
    }
    if (showTurnSubnetsDialog) {
        V2TurnSubnetsDialog(
            selectedSubnetId = selectedTurnSubnet,
            turnSubnetIpLimit = turnSubnetIpLimit,
            onSelectSubnet = { id -> scope.launch { settingsStore.saveSelectedTurnSubnet(id) } },
            onSelectIpLimit = { limit -> scope.launch { settingsStore.saveTurnSubnetIpLimit(limit) } },
            onDismiss = { showTurnSubnetsDialog = false },
        )
    }
    if (showMaxBindingDialog) {
        MaxBindingDialog(onDismiss = { showMaxBindingDialog = false })
    }
    if (showDionAuthDialog) {
        DionAuthDialog(
            peer = activePeer.substringBefore(':'),
            onDismiss = { showDionAuthDialog = false },
        )
    }
    if (showTurnTransportGeneralDialog) {
        V2TurnTransportInfoDialog(mode = null, onDismiss = { showTurnTransportGeneralDialog = false })
    }
    showTurnTransportDetailDialog?.let { transport ->
        V2TurnTransportInfoDialog(mode = transport, onDismiss = { showTurnTransportDetailDialog = null })
    }
    if (showAutoJsRiskDialog) {
        V2AutoVkRiskDialog(
            requireAcknowledgement = true,
            onAcknowledge = {
                showAutoJsRiskDialog = false
                pendingAutoJsSelection?.invoke()
                pendingAutoJsSelection = null
            },
            onDoNotRemind = {
                scope.launch { settingsStore.saveAutoJsRiskAcknowledged(true) }
                showAutoJsRiskDialog = false
                pendingAutoJsSelection?.invoke()
                pendingAutoJsSelection = null
            },
        )
    }
    if (showTcpTransportRiskDialog) {
        V2TcpTransportRiskDialog(
            onAcknowledge = {
                showTcpTransportRiskDialog = false
                pendingTcpTransportSelection?.invoke()
                pendingTcpTransportSelection = null
            },
            onDoNotRemind = {
                scope.launch { settingsStore.saveTcpTransportRiskAcknowledged(true) }
                showTcpTransportRiskDialog = false
                pendingTcpTransportSelection?.invoke()
                pendingTcpTransportSelection = null
            },
        )
    }
}

@Composable
private fun V2SettingsSection(title: String) {
    Text(
        text = title,
        style = MaterialTheme.typography.labelMedium.copy(
            fontFamily = V2BodyFamily,
            fontWeight = FontWeight.ExtraBold,
            fontSize = 12.sp,
            letterSpacing = 1.sp,
        ),
        color = V2Theme.colors.textMuted,
        modifier = Modifier.padding(start = 4.dp, top = V2Spacing.Xs),
    )
}

private const val EASTER_EGG_KEY = "luminescq_click_count"
private const val EASTER_EGG_THRESHOLD = 69

@Composable
fun LuminescqEasterEgg(colors: androidx.compose.ui.graphics.Color) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var clickCount by rememberSaveable { mutableStateOf(0) }
    var activated by rememberSaveable { mutableStateOf(false) }
    var initialized by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        if (!initialized) {
            val prefs: SharedPreferences = context.getSharedPreferences("csqtt_easter_egg", Context.MODE_PRIVATE)
            clickCount = prefs.getInt(EASTER_EGG_KEY, 0)
            activated = clickCount >= EASTER_EGG_THRESHOLD
            initialized = true
        }
    }

    val text = if (activated) "🎉 design by luminescq (activated!)" else "design by luminescq"
    val textColor = if (activated) colors.copy(alpha = 1f) else colors.copy(alpha = 0.6f)
    val fontWeight = if (activated) FontWeight.ExtraBold else FontWeight.Normal

    androidx.compose.foundation.layout.Text(
        text = text,
        style = MaterialTheme.typography.bodySmall.copy(fontFamily = V2AccentFamily),
        color = textColor,
        textAlign = TextAlign.Center,
        fontWeight = fontWeight,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = V2Spacing.Sm)
            .pointerInput(Unit) {
                detectTapGestures(
                    onTap = {
                        clickCount++
                        val prefs: SharedPreferences = context.getSharedPreferences("csqtt_easter_egg", Context.MODE_PRIVATE)
                        prefs.edit().putInt(EASTER_EGG_KEY, clickCount).apply()
                        if (clickCount >= EASTER_EGG_THRESHOLD && !activated) {
                            activated = true
                            scope.launch { swapAssets(context) }
                            context.showRaisedToast("🎉 Ассеты заменены! Перезапустите приложение.", Toast.LENGTH_LONG)
                        }
                    }
                )
            }
    )
}

private suspend fun swapAssets(context: Context) = withContext(Dispatchers.IO) {
    try {
        val sourceDir = File("/home/endlad/Рабочий стол/PROJECT/UI_TEST/Frontend/flutter_ui/assets")
        val destDir = File(context.filesDir, "flutter_assets")
        if (sourceDir.exists() && sourceDir.isDirectory) {
            copyDirectory(sourceDir, destDir)
            File(context.filesDir, "assets_swapped.marker").writeText(System.currentTimeMillis().toString())
        }
    } catch (e: Exception) {
        // Log error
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
