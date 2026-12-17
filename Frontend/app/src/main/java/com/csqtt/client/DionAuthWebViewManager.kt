// SPDX-License-Identifier: Apache-2.0
//
// Dion OAuth WebView manager for CSQTTR Android app.
//
// Handles the full OAuth flow: opens dion.ru/auth in WebView,
// intercepts the redirect to csqtt://dion-callback, exchanges
// the authorization code for access token via Dion API.

package com.csqtt.client

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.net.toUri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.URLDecoder

internal data class DionAuthPayload(
    val authorizationId: String,
    val token: String,
    val expiresIn: Long,
    val userId: String,
)

internal object DionAuthWebViewManager {
    private val mainHandler = Handler(Looper.getMainLooper())
    private const val REDIRECT_SCHEME = "csqtt"
    private const val REDIRECT_HOST = "dion-callback"

    fun acquire(context: Context): WebView = createWebView(context)

    fun clearDionSessionCookies(onComplete: (Boolean) -> Unit = {}) {
        mainHandler.post {
            try {
                val origins = listOf("https://dion.ru", "https://api.dion.ru")
                origins.forEach { android.webkit.WebStorage.getInstance().deleteOrigin(it.trimEnd('/')) }
                val manager = CookieManager.getInstance()
                origins.forEach { origin ->
                    manager.setCookie(origin, "", { _ -> })
                }
                manager.flush()
                onComplete(true)
            } catch (_: Exception) {
                onComplete(false)
            }
        }
    }

    fun release(view: WebView) {
        mainHandler.post {
            runCatching { CookieManager.getInstance().flush() }
            runCatching {
                (view.parent as? ViewGroup)?.removeView(view)
                view.stopLoading()
                view.webViewClient = WebViewClient()
                view.loadUrl("about:blank")
                view.clearHistory()
                view.destroy()
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun createWebView(context: Context): WebView {
        val view = WebView(context)
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            javaScriptCanOpenWindowsAutomatically = true
            useWideViewPort = true
            loadWithOverviewMode = true
            setSupportZoom(false)
            builtInZoomControls = false
        }
        runCatching {
            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
        }
        return view
    }

    /**
     * Starts Dion OAuth flow in the provided WebView.
     *
     * @param view WebView to use (from [acquire])
     * @param onToken Called with [DionAuthPayload] when token is obtained
     * @param onError Called with error message if authentication fails
     */
    fun startAuth(
        view: WebView,
        onToken: (DionAuthPayload) -> Unit,
        onError: (String) -> Unit,
    ) {
        mainHandler.post {
            // Build OAuth URL
            val authUrl = "${CsqttConstants.Dion.AUTH_URL}?" +
                "client_id=${CsqttConstants.Dion.CLIENT_ID}&" +
                "redirect_uri=${Uri.encode(CsqttConstants.Dion.REDIRECT_URI)}&" +
                "scope=${CsqttConstants.Dion.SCOPE}&" +
                "response_type=code&" +
                "state=csqtt_dion"

            view.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val url = request.url.toString()
                    // Check if this is our redirect URI
                    if (url.startsWith(REDIRECT_SCHEME + "://" + REDIRECT_HOST)) {
                        handleRedirect(url, onToken, onError)
                        return true
                    }
                    return false
                }

                override fun onReceivedError(
                    view: WebView,
                    request: WebResourceRequest,
                    error: android.webkit.WebResourceError
                ) {
                    super.onReceivedError(view, request, error)
                    if (error.errorCode == android.webkit.WebViewClient.ERROR_HOST_LOOKUP ||
                        error.errorCode == android.webkit.WebViewClient.ERROR_CONNECT) {
                        onError("Ошибка сети: ${error.description}")
                    }
                }
            }

            // Clear cookies for fresh login
            CookieManager.getInstance().removeAllCookies(null)

            view.loadUrl(authUrl)
        }
    }

    private fun handleRedirect(
        url: String,
        onToken: (DionAuthPayload) -> Unit,
        onError: (String) -> Unit,
    ) {
        val uri = Uri.parse(url)
        val code = uri.getQueryParameter("code")
        val error = uri.getQueryParameter("error")
        val errorDescription = uri.getQueryParameter("error_description")

        if (error != null) {
            onError("Ошибка авторизации Dion: $error - ${errorDescription ?: ""}")
            return
        }

        if (code == null || code.isEmpty()) {
            onError("Не получен код авторизации от Dion")
            return
        }

        // Exchange code for token on background thread
        launch(Dispatchers.IO) {
            try {
                val tokenUrl = CsqttConstants.Dion.TOKEN_URL
                val params = "grant_type=authorization_code" +
                    "&code=${URLDecoder.decode(code, "UTF-8")}" +
                    "&client_id=${CsqttConstants.Dion.CLIENT_ID}&" +
                    "redirect_uri=${Uri.encode(CsqttConstants.Dion.REDIRECT_URI)}"

                val connection = java.net.URL(tokenUrl).openConnection() as java.net.HttpURLConnection
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.connectTimeout = 10000
                connection.readTimeout = 10000
                connection.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                connection.setRequestProperty("Accept", "application/json")

                connection.outputStream.use { output ->
                    output.write(params.toByteArray())
                }

                val responseCode = connection.responseCode
                val inputStream = if (responseCode in 200..299) connection.inputStream else connection.errorStream
                val response = inputStream?.bufferedReader()?.use { it.readText() } ?: ""

                if (responseCode in 200..299) {
                    val json = JSONObject(response)
                    val payload = DionAuthPayload(
                        authorizationId = json.optString("authorization_id", ""),
                        token = json.optString("access_token", ""),
                        expiresIn = json.optLong("expires_in", 3600),
                        userId = json.optString("user_id", "")
                    )
                    if (payload.authorizationId.isNotEmpty() && payload.token.isNotEmpty()) {
                        mainHandler.post { onToken(payload) }
                    } else {
                        mainHandler.post { onError("Неверный ответ от Dion API: $response") }
                    }
                } else {
                    val errorJson = runCatching { JSONObject(response) }.getOrDefault(JSONObject())
                    val errorMsg = errorJson.optString("error_description", errorJson.optString("error", "Unknown error"))
                    mainHandler.post { onError("Ошибка получения токена: $errorMsg") }
                }
            } catch (e: Exception) {
                mainHandler.post { onError("Ошибка обмена кода: ${e.message}") }
            }
        }
    }
}
