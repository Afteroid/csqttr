package com.csqtt.client

import android.annotation.SuppressLint
import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.net.toUri
import kotlinx.coroutines.launch
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.compose.ui.platform.LocalContext
import com.csqtt.client.ui.legacy.dialogs.VkAuthDialog
import com.csqtt.client.ui.legacy.utils.parseCsqttLink
import com.csqtt.client.ui.v2.navigation.CsqttV2Root
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlin.math.abs

class MainActivity : ComponentActivity() {
    private val appSettingsStore by lazy { SettingsStore(applicationContext) }
    private var renderUi by mutableStateOf(false)
    private var showVkAuthDialog by mutableStateOf(false)
    private var showVkAccountsDialog by mutableStateOf(false)
    private var chooseVkAccount by mutableStateOf(false)
    private var pendingDeepLink by mutableStateOf<String?>(null)
    private var previewDestination by mutableStateOf<String?>(null)
    private var batteryPromptInFlight = false

    private val batteryLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        batteryPromptInFlight = false
        lifecycleScope.launch {
            appSettingsStore.markBatteryOptimizationPromptHandled()
        }
    }

    private val notificationLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        checkAndRequestBattery()
    }

    companion object {
        @Volatile
        var activeActivities = 0
        val isForeground: Boolean
            get() = activeActivities > 0
    }

    override fun onStart() {
        super.onStart()
        activeActivities++
        WifiDiscovery.setForeground(true)
        WifiDiscovery.acquire(this, this)
        renderUi = true
        ManlCaptchaWebViewManager.checkAndShowPendingCaptcha(this)
    }

    override fun onStop() {
        renderUi = false
        activeActivities = (activeActivities - 1).coerceAtLeast(0)
        WifiDiscovery.release(this)
        WifiDiscovery.setForeground(isForeground)
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        WifiDiscovery.refresh()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val discardStaleUiState = UpdateLaunchGuard.consumeStaleSavedState(this)
        super.onCreate(if (discardStaleUiState) null else savedInstanceState)

        if (BuildConfig.FLUTTER_UI && intent?.getBooleanExtra("csqtt.native_ui", false) != true &&
            opensDefaultUi(intent?.action)
        ) {
            startActivity(Intent().setClassName(this, "com.csqtt.client.FlutterPreviewActivity"))
            finish()
            return
        }

        previewDestination = previewDestination(intent)
        if (previewDestination == "vk") showVkAccountsDialog = true
        importCsqttLink(intent)
        if (intent?.action == WifiDiscoveryNotification.OPEN) WifiDiscovery.openHome.value = true

        TunnelManager.initObservers(this)

        enableEdgeToEdge()

        checkAndRequestNotifications()

        com.csqtt.client.ui.v2.screens.settings.preloadAvatars(this)
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                while (isActive) { SubscriptionSync.refreshDue(appSettingsStore); delay(30_000L) }
            }
        }

        setContent {
            val authContext = LocalContext.current.applicationContext
            val authScope = rememberCoroutineScope()
            val uiStateHolder = rememberSaveableStateHolder()
            val chosenTheme by appSettingsStore.themeMode.collectAsStateWithLifecycle(CsqttConstants.Theme.MODE_LIGHT)
            val dark = when (chosenTheme) {
                CsqttConstants.Theme.MODE_DARK -> true
                CsqttConstants.Theme.MODE_LIGHT -> false
                else -> androidx.compose.foundation.isSystemInDarkTheme()
            }
            if (renderUi) {
                uiStateHolder.SaveableStateProvider("main_ui_v2") {
                    CsqttV2Root(
                        settingsStore = appSettingsStore,
                        onVkAuthRequested = { showVkAccountsDialog = true },
                        previewDestination = previewDestination,
                        onPreviewDestinationOpened = { previewDestination = null },
                    )
                }
            }
            if (showVkAccountsDialog) {
                com.csqtt.client.ui.v2.design.CsqttV2Theme(darkTheme = dark) {
                    com.csqtt.client.ui.v2.dialogs.V2VkAccountsDialog(
                        store = appSettingsStore,
                        onAuthorize = { choose ->
                            chooseVkAccount = choose
                            showVkAccountsDialog = false
                            showVkAuthDialog = true
                        },
                        onDismiss = { showVkAccountsDialog = false },
                    )
                }
            }
            if (showVkAuthDialog) {
                val onToken: (VkAuthPayload) -> Unit = onToken@{ payload ->
                        if (!showVkAuthDialog) return@onToken
                        showVkAuthDialog = false
                        authScope.launch {
                            if (TunnelManager.running.value || TunnelManager.starting.value || TunnelManager.stopping.value) {
                                authContext.showRaisedToast("Остановите туннель перед сменой аккаунта", Toast.LENGTH_LONG)
                                return@launch
                            }
                            try {
                                appSettingsStore.saveVkAccessToken(payload.token, payload.userId)
                                authContext.showRaisedToast("Аккаунт VK подключён", Toast.LENGTH_SHORT)
                            } catch (_: Exception) {
                                authContext.showRaisedToast("Не удалось сохранить аккаунт VK. Остановите туннель и повторите вход", Toast.LENGTH_LONG)
                            }
                        }
                    }
                com.csqtt.client.ui.v2.design.CsqttV2Theme(darkTheme = dark) {
                    VkAuthDialog(onToken, onDismiss = { showVkAuthDialog = false }, chooseAccount = chooseVkAccount)
                }
            }
            val pendingLink = pendingDeepLink
            if (pendingLink != null) {
                com.csqtt.client.ui.v2.design.CsqttV2Theme(darkTheme = dark) {
                com.csqtt.client.ui.v2.dialogs.V2BrowserImportDialog(
                    rawLink = pendingLink,
                    settingsStore = remember { appSettingsStore },
                    onDismiss = { pendingDeepLink = null },
                    onImported = { _, name ->
                        pendingDeepLink = null
                        showRaisedToast("Профиль «$name» успешно импортирован", Toast.LENGTH_SHORT)
                    },
                )
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        previewDestination = previewDestination(intent)
        if (previewDestination == "vk") showVkAccountsDialog = true
        importCsqttLink(intent)
        if (intent.action == WifiDiscoveryNotification.OPEN) WifiDiscovery.openHome.value = true
    }

    private fun previewDestination(intent: Intent?): String? =
        if (BuildConfig.FLUTTER_UI && intent?.getBooleanExtra("csqtt.native_ui", false) == true) {
            intent.getStringExtra("csqtt.native_destination")
        } else null

    private fun importCsqttLink(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val raw = intent.dataString ?: return
        val link = parseCsqttLink(raw)
        if (link == null) {
            showRaisedToast("Неверная ссылка CSQTT", Toast.LENGTH_SHORT)
            return
        }
        pendingDeepLink = raw
    }

    private fun checkAndRequestNotifications() {
        if (Build.VERSION.SDK_INT >= 33) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                notificationLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else {
                checkAndRequestBattery()
            }
        } else {
            checkAndRequestBattery()
        }
    }

    @SuppressLint("BatteryLife")
    private fun checkAndRequestBattery() {
        if (batteryPromptInFlight) return
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        lifecycleScope.launch {
            val shouldRequest = shouldRequestBatteryOptimizationExemption(
                promptHandled = appSettingsStore.isBatteryOptimizationPromptHandled(),
                alreadyExempt = powerManager.isIgnoringBatteryOptimizations(packageName),
            )
            if (!shouldRequest) {
                if (powerManager.isIgnoringBatteryOptimizations(packageName)) {
                    appSettingsStore.markBatteryOptimizationPromptHandled()
                }
                return@launch
            }

            batteryPromptInFlight = true
            val launched = runCatching {
                batteryLauncher.launch(
                    Intent(
                        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        "package:$packageName".toUri(),
                    ),
                )
                true
            }.getOrDefault(false)
            if (!launched) {
                batteryPromptInFlight = false
                appSettingsStore.markBatteryOptimizationPromptHandled()
            }
        }
    }
}

internal fun navigationSwipeProgress(totalDrag: Float, containerWidth: Int): Float =
    if (containerWidth <= 0) 0f else (abs(totalDrag) / (containerWidth.toFloat() * 0.25f)).coerceIn(0f, 1f)

internal fun shouldCommitNavigationSwipe(progress: Float): Boolean = progress > 0.4f

internal fun resolveActiveNavIds(csqttLinkMode: Boolean, participantShowLogs: Boolean): List<Int> {
    val allIds = listOf(0, 1, 2, 3, 4)
    return allIds.filter { id ->
        if (id == 3 && !participantShowLogs) return@filter false
        if (csqttLinkMode) {
            if (id == 2) return@filter false
        }
        true
    }
}

internal fun opensDefaultUi(action: String?): Boolean =
    action == null || action == Intent.ACTION_MAIN ||
        action == "android.service.quicksettings.action.QS_TILE_PREFERENCES" || action == WifiDiscoveryNotification.OPEN
