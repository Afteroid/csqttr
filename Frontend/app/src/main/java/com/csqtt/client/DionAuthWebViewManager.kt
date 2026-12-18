// SPDX-License-Identifier: Apache-2.0
//
// Dion OAuth + TURN allocation helper for the CSQTTR Android app.
//
// The flow mirrors the MAX bridge: the user signs in to Dion inside a
// WebView, the app then asks Dion for a TURN allocation with that account
// and writes the result to `dion-turn.json`. The native core reads that
// file when the tunnel starts, so the credentials are always obtained
// *before* the VPN is up.

package com.csqtt.client

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceError
import android.webkit.WebResourceResponse
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.net.URLEncoder

internal data class DionAuthPayload(
    val authorizationId: String,
    val token: String,
    val expiresIn: Long,
    val userId: String,
)

internal data class DionTurnPayload(
    val urls: List<String>,
    val username: String,
    val password: String,
    val expiresAt: Long,
)

internal object DionAuthWebViewManager {
    private const val TAG = "DionAuth"
    private val mainHandler = Handler(Looper.getMainLooper())
    private const val REDIRECT_SCHEME = "csqtt"
    private const val REDIRECT_HOST = "dion-callback"
    private const val TURN_ALLOCATE_URL = "https://api.dion.ru/v1/turn/allocate"

    fun acquire(context: Context): WebView = createWebView(context)

    /** File the native core reads for the Dion TURN allocation. */
    fun turnFile(context: Context): File =
        File(context.filesDir, "csqtt/dion-turn.json").also { it.parentFile?.mkdirs() }

    /** Session file with the OAuth token issued to this app. */
    fun sessionFile(context: Context): File =
        File(context.filesDir, "csqtt/dion-session.json").also { it.parentFile?.mkdirs() }

    fun clearDionSessionCookies(onComplete: (Boolean) -> Unit = {}) {
        mainHandler.post {
            try {
                val origins = listOf("https://dion.ru", "https://api.dion.ru")
                origins.forEach { android.webkit.WebStorage.getInstance().deleteOrigin(it.trimEnd('/')) }
                val manager = CookieManager.getInstance()
                origins.forEach { origin -> manager.setCookie(origin, "", { _ -> }) }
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
            // Lay out using the available AndroidView width, not a desktop viewport.
            useWideViewPort = false
            loadWithOverviewMode = false
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
        }
        runCatching {
            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
        }
        return view
    }

    /**
     * Starts the Dion OAuth flow in [view].
     *
     * On success the app receives a token, allocates TURN credentials with it
     * and writes `dion-turn.json` next to the app data. [onTurnReady] then
     * reports the allocated relay addresses.
     */
    fun startAuth(
        context: Context,
        view: WebView,
        peer: String,
        useSrtp: Boolean,
        onPageReady: () -> Unit,
        onAuthorizing: () -> Unit,
        onTurnReady: (DionTurnPayload) -> Unit,
        onError: (String) -> Unit,
    ) {
        mainHandler.post {
            val authUrl = "${CsqttConstants.Dion.AUTH_URL}?" +
                "client_id=${CsqttConstants.Dion.CLIENT_ID}&" +
                "redirect_uri=${Uri.encode(CsqttConstants.Dion.REDIRECT_URI)}&" +
                "scope=${CsqttConstants.Dion.SCOPE}&" +
                "response_type=code&" +
                "state=csqtt_dion"

            var terminal = false
            var authorizing = false
            fun fail(message: String) {
                if (terminal || authorizing) return
                terminal = true
                onError(message)
            }

            val pageTimeout = Runnable {
                fail("Страница входа Dion не загрузилась. Попробуйте ещё раз.")
            }
            view.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    if (uri.scheme != REDIRECT_SCHEME || uri.host != REDIRECT_HOST) return false
                    if (!request.isForMainFrame || terminal || authorizing) return true
                    authorizing = true
                    view.removeCallbacks(pageTimeout)
                    onAuthorizing()
                    handleRedirect(context, uri.toString(), peer, useSrtp, onTurnReady, onError)
                    return true
                }

                override fun onPageFinished(view: WebView, url: String) {
                    if (terminal || authorizing || url == "about:blank") return
                    view.removeCallbacks(pageTimeout)
                    val page = Uri.parse(url)
                    val auth = Uri.parse(CsqttConstants.Dion.AUTH_URL)
                    if (page.host == auth.host && page.path.orEmpty().trimEnd('/') == "") {
                        fail("Dion открыл главную страницу вместо формы входа. Для входа нужен рабочий адрес авторизации.")
                    } else {
                        onPageReady()
                    }
                }

                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    if (!request.isForMainFrame) return
                    view.removeCallbacks(pageTimeout)
                    fail("Не удалось загрузить страницу входа Dion.")
                }

                override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                    if (!request.isForMainFrame) return
                    view.removeCallbacks(pageTimeout)
                    fail("Страница входа Dion недоступна (HTTP ${response.statusCode}).")
                }
            }

            view.postDelayed(pageTimeout, 30_000L)
            view.loadUrl(authUrl)
        }
    }

    private fun handleRedirect(
        context: Context,
        url: String,
        peer: String,
        useSrtp: Boolean,
        onTurnReady: (DionTurnPayload) -> Unit,
        onError: (String) -> Unit,
    ) {
        val uri = Uri.parse(url)
        val code = uri.getQueryParameter("code")
        val error = uri.getQueryParameter("error")

        if (error != null) {
            onError("Dion отклонил запрос на вход")
            return
        }
        if (code.isNullOrEmpty()) {
            onError("Не получен код авторизации от Dion")
            return
        }

        Thread {
            try {
                val payload = exchangeCodeForToken(code)
                saveSession(context, payload)
                val turn = allocateTurn(context, payload, peer, useSrtp)
                writeTurnFile(context, turn)
                mainHandler.post { onTurnReady(turn) }
            } catch (e: Exception) {
                Log.e(TAG, "Dion auth failed: ${e.javaClass.simpleName}")
                mainHandler.post { onError("Не удалось завершить вход в Dion") }
            }
        }.apply { isDaemon = true }.start()
    }

    private fun exchangeCodeForToken(code: String): DionAuthPayload {
        val params = "grant_type=authorization_code" +
            "&code=" + URLDecoder.decode(code, "UTF-8") +
            "&client_id=${CsqttConstants.Dion.CLIENT_ID}" +
            "&redirect_uri=" + URLEncoder.encode(CsqttConstants.Dion.REDIRECT_URI, "UTF-8")
        val body = postForm(CsqttConstants.Dion.TOKEN_URL, params, null)
        val json = JSONObject(body)
        val authorizationId = json.optString("authorization_id", "")
        val token = json.optString("access_token", "")
        if (authorizationId.isEmpty() || token.isEmpty()) {
            throw IllegalStateException("Dion не вернул токен авторизации")
        }
        return DionAuthPayload(
            authorizationId = authorizationId,
            token = token,
            expiresIn = json.optLong("expires_in", 3600),
            userId = json.optString("user_id", ""),
        )
    }

    private fun allocateTurn(
        context: Context,
        payload: DionAuthPayload,
        peer: String,
        useSrtp: Boolean,
    ): DionTurnPayload {
        val request = JSONObject()
            .put("authorization_id", payload.authorizationId)
            .put("peer", peer)
            .put("use_srtp", useSrtp)
        val body = postJson(TURN_ALLOCATE_URL, request.toString(), payload.token)
        val json = JSONObject(body)
        val servers = json.optJSONArray("turn_servers")
        if (servers == null || servers.length() == 0) {
            throw IllegalStateException("Dion не выдал TURN-реле")
        }
        val server = servers.optJSONObject(0) ?: throw IllegalStateException("Dion: пустой TURN-ответ")
        val username = server.optString("username", "")
        val password = server.optString("password", "")
        if (username.isEmpty() || password.isEmpty()) {
            throw IllegalStateException("Dion: нет логина или пароля TURN")
        }
        val urls = linkedSetOf<String>()
        val addresses = server.optJSONArray("addresses")
        if (addresses != null) {
            for (index in 0 until addresses.length()) {
                val address = addresses.optString(index, "").trim()
                if (address.isNotEmpty()) urls.add("turn:$address")
            }
        }
        val address = server.optString("address", "").trim()
        if (address.isNotEmpty()) urls.add("turn:$address")
        if (urls.isEmpty()) throw IllegalStateException("Dion: TURN-ответ без адресов")
        val refreshAfter = json.optLong("refresh_after", 0)
        val expiresAt = if (refreshAfter > 0) refreshAfter else System.currentTimeMillis() / 1000 + 600
        return DionTurnPayload(
            urls = urls.toList(),
            username = username,
            password = password,
            expiresAt = expiresAt,
        )
    }

    private fun saveSession(context: Context, payload: DionAuthPayload) {
        val file = sessionFile(context)
        val json = JSONObject()
            .put("authorization_id", payload.authorizationId)
            .put("token", payload.token)
            .put("expires_at", System.currentTimeMillis() / 1000 + payload.expiresIn)
            .put("user_id", payload.userId)
        file.writeText(json.toString())
    }

    private fun writeTurnFile(context: Context, turn: DionTurnPayload) {
        val assignment = JSONObject()
            .put("username", turn.username)
            .put("password", turn.password)
            .put("urls", JSONArray(turn.urls))
            .put("expires_at", turn.expiresAt)
        val document = JSONObject()
            .put("username", turn.username)
            .put("password", turn.password)
            .put("urls", JSONArray(turn.urls))
            .put("expires_at", turn.expiresAt)
            .put("assignments", JSONArray().put(assignment))
        val file = turnFile(context)
        val staging = File(file.parentFile, ".dion-turn.${System.nanoTime()}.json")
        staging.writeText(document.toString())
        if (!staging.renameTo(file)) {
            file.writeText(document.toString())
            staging.delete()
        }
    }

    private fun postForm(endpoint: String, body: String, token: String?): String {
        val connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 15_000
            readTimeout = 30_000
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
            setRequestProperty("Accept", "application/json")
        }
        if (!token.isNullOrEmpty()) connection.setRequestProperty("Authorization", "Bearer $token")
        connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
        return readResponse(connection)
    }

    private fun postJson(endpoint: String, body: String, token: String): String {
        val connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = 15_000
            readTimeout = 30_000
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("Accept", "application/json")
            setRequestProperty("Authorization", "Bearer $token")
        }
        connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
        return readResponse(connection)
    }

    private fun readResponse(connection: HttpURLConnection): String {
        val code = connection.responseCode
        val stream = if (code in 200..299) connection.inputStream else connection.errorStream
        val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
        if (code !in 200..299) {
            val message = runCatching { JSONObject(text).optString("error_description") }.getOrNull()
                ?: runCatching { JSONObject(text).optString("error") }.getOrNull()
                ?: "HTTP $code"
            throw IllegalStateException("Dion API: $message")
        }
        return text
    }
}
