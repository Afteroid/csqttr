package csqttr.quic.amurcanov

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.SystemClock
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.view.WindowCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject
import kotlin.coroutines.resume

internal object WebTurnLogin {
    private val dionOrigins = setOf(
        "https://dion.vc",
        "https://api.dion.vc",
        "https://api-clients.dion.vc",
        "https://auth.dion.vc",
    )
    private val maxGroupId = Regex("-?[0-9]{1,63}")
    private val dionPaths = setOf(
        "/v2/users/login/web",
        "/platform/v1/auth/refresh/web",
        "/platform/v1/auth/login/qr-code/hash",
        "/platform/v2/auth/auth-providers/dion/login/password",
        "/platform/v1/auth/auth-providers/dion/login",
        "/platform/v1/auth/auth-providers/dion/login/hash",
        "/platform/v2/auth/auth-providers/dion/login",
        "/platform/v2/auth/auth-providers/dion/login/hash",
        "/platform/v2/auth/login/hash/mobile",
    )

    @SuppressLint("SetJavaScriptEnabled")
    suspend fun open(activity: Activity, provider: String): JSONObject? {
        val dion = provider == "dion"
        val title = if (dion) "Дион" else "MAX"
        val browser = WebView(activity).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.useWideViewPort = !dion
            settings.loadWithOverviewMode = !dion
            if (dion) {
                settings.setSupportZoom(true)
                settings.builtInZoomControls = true
                settings.displayZoomControls = false
                isFocusableInTouchMode = true
            }
            CookieManager.getInstance().setAcceptThirdPartyCookies(this, dion)
        }
        lateinit var dialog: Dialog
        val chrome = V2WebModal.build(
            context = activity,
            title = title,
            initialStatus = "Загружается вход в $title…",
            webView = browser,
            onClose = { dialog.dismiss() },
        )
        val status = chrome.statusView
        val browserFrame = chrome.browserFrame
        dialog = Dialog(activity, android.R.style.Theme_NoTitleBar).apply {
            requestWindowFeature(Window.FEATURE_NO_TITLE)
            setCancelable(true)
            setContentView(chrome.root)
            window?.apply {
                setBackgroundDrawable(ColorDrawable(chrome.palette.bg))
                clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
                addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
                @Suppress("DEPRECATION")
                statusBarColor = Color.TRANSPARENT
                @Suppress("DEPRECATION")
                navigationBarColor = Color.TRANSPARENT
                WindowCompat.setDecorFitsSystemWindows(this, false)
                WindowCompat.getInsetsController(this, decorView).apply {
                    isAppearanceLightStatusBars = !chrome.palette.dark
                    isAppearanceLightNavigationBars = !chrome.palette.dark
                }
            }
        }
        browser.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                V2WebModal.updateProgress(chrome.progressBar, newProgress)
            }
        }

        var error: String? = null
        var opened = false
        var pageFinished = false
        fun allowed(uri: Uri): Boolean {
            if (uri.scheme != "https" || uri.userInfo != null || uri.port !in listOf(-1, 443)) return false
            val host = uri.host ?: return false
            return if (dion) {
                "https://$host" in dionOrigins
            } else {
                host == "web.max.ru" || host == "vk.ru" || host.endsWith(".vk.ru") ||
                    host == "vk.com" || host.endsWith(".vk.com")
            }
        }
        browser.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame || allowed(request.url)) return false
                error = "$title перенаправил на неподдерживаемую страницу."
                return true
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (error == null && allowed(Uri.parse(url))) {
                    pageFinished = true
                    if (!opened) status.text = "Войдите в свой аккаунт $title."
                }
                if (dion && allowed(Uri.parse(url))) view.evaluateJavascript(dionCapture, null)
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, failure: WebResourceError) {
                if (request.isForMainFrame) error = "Не удалось открыть форму входа в $title."
            }

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame) error = "$title: HTTP ${response.statusCode}."
            }
        }
        val script = if (dion && WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(browser, dionCapture, dionOrigins)
        } else {
            null
        }
        val login = if (dion) "https://dion.vc/auth/?referrer=https%3A%2F%2Fdion.vc%2F" else WebTurnAccounts.MAX_WEB
        val loadDeadline = SystemClock.elapsedRealtime() + 30_000
        try {
            dialog.show()
            dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
            if (dion) {
                browser.requestFocus()
            }
            dialog.window?.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            browser.loadUrl(login)
            while (dialog.isShowing) {
                error?.let { throw IllegalArgumentException(it) }
                if (!pageFinished && SystemClock.elapsedRealtime() >= loadDeadline) {
                    throw IllegalArgumentException("Форма входа в $title не загрузилась.")
                }
                val loadedUrl = Uri.parse(browser.url.orEmpty())
                if (allowed(loadedUrl) && (dion || loadedUrl.host == "web.max.ru")) {
                    val raw = withTimeoutOrNull(3_000) {
                        suspendCancellableCoroutine { continuation ->
                            browser.evaluateJavascript(if (dion) readDion else readMax) {
                                if (continuation.isActive) continuation.resume(it)
                            }
                        }
                    }
                    val state = runCatching { JSONObject(raw.orEmpty()) }.getOrElse { JSONObject() }
                    if (dion) {
                        val access = sequenceOf(
                            { state.optString("access") },
                            { dionCookie("vc-authentication-token") },
                            { dionCookie("vc-access-token") },
                        ).map { it() }.firstOrNull(::isToken)
                        if (access != null) {
                            val refresh = state.optString("refresh").takeIf(::isToken)
                                ?: dionCookie("vc-refresh-token")
                            return JSONObject().put("access_token", access).put("refresh_token", refresh)
                        }
                    } else {
                        val token = state.optString("token")
                        if (isToken(token)) {
                            opened = true
                            status.text = "Вход выполнен. Откройте группу в MAX."
                            val device = state.optString("device")
                            val group = parseMaxGroup(Uri.parse(state.optString("url")))
                            if (group != null && device.length in 4..128 && device.none(Char::isWhitespace)) {
                                return JSONObject().put("token", token).put("device_id", device).put("group_id", group)
                            }
                        }
                    }
                }
                delay(700)
            }
            return null
        } finally {
            dialog.dismiss()
            script?.remove()
            browser.stopLoading()
            browserFrame.removeView(browser)
            browser.destroy()
        }
    }

    suspend fun clear(provider: String) = withContext(Dispatchers.Main.immediate) {
        val origins = if (provider == "dion") dionOrigins else setOf(WebTurnAccounts.MAX_WEB)
        val manager = CookieManager.getInstance()
        for (origin in origins) {
            WebStorage.getInstance().deleteOrigin(origin)
            val host = Uri.parse(origin).host
            val parent = if (provider == "dion") "dion.vc" else "max.ru"
            for (cookie in manager.getCookie(origin).orEmpty().split(';')) {
                val name = cookie.substringBefore('=').trim()
                if (name.isEmpty()) continue
                manager.setCookie(origin, "$name=; Max-Age=0; Path=/; Secure")
                for (domain in setOf(host, parent)) {
                    manager.setCookie(origin, "$name=; Max-Age=0; Domain=$domain; Path=/; Secure")
                }
            }
        }
        manager.flush()
    }

    private fun isToken(value: String) = value.length in 16..16384 && value.none(Char::isWhitespace)

    private fun dionCookie(name: String): String = dionOrigins.firstNotNullOfOrNull { origin ->
        CookieManager.getInstance().getCookie(origin)?.split(';')?.firstNotNullOfOrNull {
            it.trim().takeIf { cookie -> cookie.startsWith("$name=") }?.substringAfter('=')
        }
    }.orEmpty()

    private fun parseMaxGroup(uri: Uri): String? {
        if (uri.scheme != "https" || uri.host != "web.max.ru" || uri.userInfo != null ||
            uri.port !in listOf(-1, 443)
        ) return null
        val segments = uri.pathSegments
        val group = if (segments.firstOrNull() in setOf("chat", "chats", "c")) {
            segments.getOrNull(1)
        } else {
            segments.singleOrNull()
        }
        return (listOf(group) + listOf("chat_id", "chatId", "chat", "chat_id_str").map(uri::getQueryParameter))
            .filterNotNull().firstOrNull(maxGroupId::matches)
    }

    private val dionCapture = """
        (() => {
          if (window.__csqttDion) return;
          const state = window.__csqttDion = {};
          const origins = new Set(${JSONArray(dionOrigins)});
          const paths = new Set(${JSONArray(dionPaths)});
          function trusted(url) {
            try { const u = new URL(url, location.href); return origins.has(u.origin) && paths.has(u.pathname); }
            catch (_) { return false; }
          }
          function find(value, keys, depth = 0) {
            if (!value || typeof value !== 'object' || depth > 5) return '';
            for (const key of keys) if (typeof value[key] === 'string') return value[key];
            for (const child of Object.values(value)) {
              const token = find(child, keys, depth + 1);
              if (token) return token;
            }
            return '';
          }
          function read(body) {
            const access = find(body, ['access_token', 'accessToken']);
            if (access) {
              state.access = access;
              state.refresh = find(body, ['refresh_token', 'refreshToken']) || state.refresh;
            }
          }
          const fetchOriginal = window.fetch;
          window.fetch = (...args) => fetchOriginal.apply(window, args).then(response => {
            if (response.ok && trusted(response.url)) response.clone().json().then(read).catch(() => {});
            return response;
          });
          const send = XMLHttpRequest.prototype.send;
          XMLHttpRequest.prototype.send = function (...args) {
            this.addEventListener('load', () => {
              if (this.status < 200 || this.status >= 300 || !trusted(this.responseURL)) return;
              try { read(this.responseType === 'json' ? this.response : JSON.parse(this.responseText)); } catch (_) {}
            }, { once: true });
            return send.apply(this, args);
          };
        })()
    """.trimIndent()

    private val readDion = """
        (() => {
          if (!new Set(${JSONArray(dionOrigins)}).has(location.origin)) return null;
          const state = window.__csqttDion || {};
          return {
            access: state.access || localStorage.getItem('vc-authentication-token') || localStorage.getItem('vc-access-token'),
            refresh: state.refresh || localStorage.getItem('vc-refresh-token')
          };
        })()
    """.trimIndent()

    private val readMax = """
        (() => {
          if (location.origin !== 'https://web.max.ru') return null;
          function storage(key) {
            const value = localStorage.getItem(key);
            try { return JSON.parse(value); } catch (_) { return value; }
          }
          const auth = storage('__oneme_auth');
          if (typeof auth?.token !== 'string') return null;
          const candidates = [auth.deviceId, auth.device_id, auth.deviceID, auth.device?.id];
          for (const key of ['__oneme_device_id', '__oneme_deviceId', 'oneme_device_id', 'deviceId', 'device_id', 'deviceID']) {
            candidates.push(storage(key));
          }
          for (const key of Object.keys(localStorage)) {
            if (!key.startsWith('__oneme_')) continue;
            const value = storage(key);
            candidates.push(value?.deviceId, value?.device_id, value?.deviceID, value?.device?.id);
          }
          const device = candidates.find(value => typeof value === 'string' && !/\s/.test(value) && value.length >= 4);
          return {url: location.href, token: auth.token, device};
        })()
    """.trimIndent()
}
