// SPDX-License-Identifier: Apache-2.0
//
// Dion OAuth WebView dialog for CSQTTR Android app.
//
// Opens dion.ru/auth in a WebView, intercepts the redirect to
// csqtt://dion-callback, exchanges the authorization code for
// an access token via Dion API, and saves the session.

package com.csqtt.client.ui.v2.dialogs

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilledButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.csqtt.client.CsqttConstants
import com.csqtt.client.DionAuthWebViewManager
import com.csqtt.client.DionAuthWebViewManager.DionAuthPayload
import com.csqtt.client.SettingsStore
import com.csqtt.client.showRaisedToast
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder

@Composable
fun DionAuthDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val settingsStore = SettingsStore(context)
    val webViewManager = DionAuthWebViewManager

    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var webViewContainer by remember { mutableStateOf<ViewGroup?>(null) }
    var webView by remember { mutableStateOf<WebView?>(null) }

    // Clean up on dismiss
    LaunchedEffect(Unit) {
        // Acquire WebView when dialog shows
        val view = webViewManager.acquire(context)
        webView = view

        onDispose {
            if (webView != null) {
                webViewManager.release(webView!!)
            }
        }
    }

    fun startAuth() {
        loading = true
        error = null

        val view = webView ?: return
        webViewManager.startAuth(
            view = view,
            onToken = { payload ->
                loading = false
                scope.launch {
                    try {
                        // Save Dion session
                        val sessionFile = File(context.filesDir, "csqtt/dion-session.json")
                        sessionFile.parentFile?.mkdirs()
                        val sessionJson = JSONObject().apply {
                            put("authorization_id", payload.authorizationId)
                            put("token", payload.token)
                            put("expires_at", System.currentTimeMillis() + payload.expiresIn * 1000)
                            put("user_id", payload.userId)
                        }
                        sessionFile.writeText(sessionJson.toString())

                        // Update SettingsStore
                        settingsStore.dataStore.edit { prefs ->
                            val profile = prefs[SettingsStore.ACTIVE_PROFILE] ?: 0
                            prefs[SettingsStore.getProfileKey(SettingsStore.DION_AUTHORIZATION_ID, profile)] = payload.authorizationId
                            prefs[SettingsStore.getProfileKey(SettingsStore.DION_TOKEN, profile)] = payload.token
                            prefs[SettingsStore.getProfileKey(SettingsStore.DION_EXPIRES_AT, profile)] = System.currentTimeMillis() + payload.expiresIn * 1000
                            prefs[SettingsStore.getProfileKey(SettingsStore.DION_USER_ID, profile)] = payload.userId
                        }

                        showRaisedToast(context, "Dion: вход выполнен")
                        onDismiss()
                    } catch (e: Exception) {
                        error = "Ошибка сохранения сессии: ${e.message}"
                        Log.e("DionAuthDialog", "Save session failed", e)
                    }
                }
            },
            onError = { message ->
                loading = false
                error = message
                Log.e("DionAuthDialog", "Auth failed: $message")
            },
        )
    }

    // Start auth immediately when dialog opens
    LaunchedEffect(Unit) {
        startAuth()
    }

    AlertDialog(
        onDismissRequest = { onDismiss() },
        dismissButton = {
            TextButton(onClick = { onDismiss() }) {
                Text("Закрыть")
            }
        },
        confirmButton = if (loading) {
            TextButton(onClick = { /* disabled */ }) {
                Text("Подождите...")
            }
        } else if (error != null) {
            FilledButton(onClick = { startAuth() }) {
                Text("Повторить")
            }
        } else {
            FilledButton(onClick = { onDismiss() }) {
                Text("Готово")
            }
        },
        properties = androidx.compose.material3.DialogProperties(
            usePlatformDefaultWidth = false,
        ),
    ) {
        Column(
            modifier = Modifier.padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = "Вход в Dion",
                fontWeight = FontWeight.Bold,
                fontSize = 20.sp,
            )
            Spacer(Modifier.height(16.dp))

            if (loading) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    androidx.compose.material3.CircularProgressIndicator(
                        modifier = Modifier.size(48.dp),
                    )
                    Spacer(Modifier.height(16.dp))
                    Text(
                        "Открываем Dion для авторизации...",
                        textAlign = TextAlign.Center,
                        fontSize = 14.sp,
                        overflow = TextOverflow.Ellipsis,
                        maxLines = 2,
                    )
                }
            } else if (error != null) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = error!!,
                        color = MaterialTheme.colorScheme.error,
                        textAlign = TextAlign.Center,
                        fontSize = 14.sp,
                        maxLines = 4,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(16.dp))
                }
            } else {
                Text(
                    text = "Авторизация успешно завершена. Сессия Dion сохранена.",
                    textAlign = TextAlign.Center,
                    fontSize = 14.sp,
                )
            }
        }
    }
}
