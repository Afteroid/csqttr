package com.csqtt.client

import android.app.Application
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
class CsqttApplication : Application() {
    internal val panelRelay by lazy { PanelRelayRuntime(this) }

    override fun onCreate() {
        super.onCreate()
        DeployManager.init(this)

        // The QS tile and the widgets follow the tunnel from process start, not from MainActivity:
        // a tile or widget tap starts the process too, and the tile is refreshed only on request.
        TunnelManager.initObservers(this)

        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            panelRelay.restore()
            combine(TunnelManager.running, TunnelManager.vpnReady, TunnelManager.stopping, TunnelManager.autoPausedForWifi) {
                running, ready, stopping, paused -> running && ready && !stopping && !paused
            }.collect(panelRelay::setVpnRunning)
        }

        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            if (DomainTemplates.refresh(applicationContext)) {
                TunnelManager.pushLocalRouting(applicationContext)
            }
        }

        val settingsStore = SettingsStore(this)
        CoroutineScope(SupervisorJob() + Dispatchers.Main).launch {
            try {
                settingsStore.loggingEnabled.collect { enabled ->
                    TunnelManager.isLoggingEnabled = enabled
                }
            } catch (e: Exception) {
                Log.e("CsqttApp", "Не удалось отслеживать флаг логирования: ${e.message}")
            }
        }
    }
}
