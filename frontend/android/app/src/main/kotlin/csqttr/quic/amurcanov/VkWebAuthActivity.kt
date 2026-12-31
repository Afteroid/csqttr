package csqttr.quic.amurcanov

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.view.WindowCompat

class VkWebAuthActivity : Activity() {
    companion object {
        const val EXTRA_MODE = "mode"
        const val EXTRA_URL = "url"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TIMEOUT_SEC = "timeout_sec"
        const val MODE_VK_AUTH = "vk_auth"
        const val MODE_CAPTCHA = "captcha"

        fun clearAllCookies() {
            runCatching {
                val cm = CookieManager.getInstance()
                cm.removeAllCookies { cm.flush() }
            }
        }
    }

    private var webView: WebView? = null
    private var finished = false
    private val handler = Handler(Looper.getMainLooper())
    private var timeoutRunnable: Runnable? = null

    private val captchaHookJs = """
        (function(){
          if (window.__csqttrHooked) return;
          window.__csqttrHooked = true;
          var origFetch = window.fetch;
          if (origFetch) {
            window.fetch = function() {
              return origFetch.apply(this, arguments).then(function(resp) {
                try {
                  resp.clone().text().then(function(t) {
                    if (window.CsqttrWebBridge) window.CsqttrWebBridge.onCapture(t);
                  });
                } catch (e) {}
                return resp;
              });
            };
          }
          var origOpen = XMLHttpRequest.prototype.open;
          XMLHttpRequest.prototype.open = function() {
            this.addEventListener('load', function() {
              try {
                if (window.CsqttrWebBridge) window.CsqttrWebBridge.onCapture(this.responseText);
              } catch (e) {}
            });
            return origOpen.apply(this, arguments);
          };
        })();
    """.trimIndent()

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val mode = intent.getStringExtra(EXTRA_MODE) ?: MODE_VK_AUTH
        val startUrl = intent.getStringExtra(EXTRA_URL).orEmpty()
        val titleText = intent.getStringExtra(EXTRA_TITLE).orEmpty().ifBlank {
            if (mode == MODE_CAPTCHA) "Проверка VK" else "Вход ВКонтакте"
        }
        val timeoutSec = intent.getIntExtra(EXTRA_TIMEOUT_SEC, 300)
        val initialStatus = if (mode == MODE_CAPTCHA) {
            "Загружается проверка безопасности…"
        } else {
            "Загружается вход в ВКонтакте…"
        }
        val readyStatus = if (mode == MODE_CAPTCHA) {
            "Пройдите проверку, чтобы продолжить."
        } else {
            "Войдите в свой аккаунт ВКонтакте."
        }

        val wv = WebView(this)
        val chrome = V2WebModal.build(
            context = this,
            title = titleText,
            initialStatus = initialStatus,
            webView = wv,
            onClose = {
                finishWithResult(
                    if (mode == MODE_CAPTCHA) "error:closed" else null,
                    RESULT_CANCELED,
                )
            },
        )

        window.setBackgroundDrawable(ColorDrawable(chrome.palette.bg))
        window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = !chrome.palette.dark
            isAppearanceLightNavigationBars = !chrome.palette.dark
        }

        wv.apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.javaScriptCanOpenWindowsAutomatically = true
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
            isFocusableInTouchMode = true

            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)

            if (mode == MODE_CAPTCHA) {
                addJavascriptInterface(
                    object {
                        private val tokenRegex = Regex("""success_token\\?"\s*:\s*\\?"([0-9a-zA-Z_\-]+)""")

                        @JavascriptInterface
                        fun onCapture(payload: String?) {
                            if (payload.isNullOrEmpty()) return
                            val match = tokenRegex.find(payload) ?: return
                            val token = match.groupValues[1]
                            handler.post { finishWithResult(token, RESULT_OK) }
                        }
                    },
                    "CsqttrWebBridge",
                )
            }

            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView?, newProgress: Int) {
                    V2WebModal.updateProgress(chrome.progressBar, newProgress)
                }
            }
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    val url = request?.url?.toString().orEmpty()
                    if (mode == MODE_VK_AUTH && isAuthResultUrl(url)) {
                        finishWithResult(url, RESULT_OK)
                        return true
                    }
                    return false
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    chrome.statusView.text = readyStatus
                    if (mode == MODE_CAPTCHA) {
                        view?.evaluateJavascript(captchaHookJs, null)
                    } else if (url != null && isAuthResultUrl(url)) {
                        finishWithResult(url, RESULT_OK)
                    }
                }
            }
        }
        webView = wv
        setContentView(chrome.root)

        timeoutRunnable = Runnable {
            finishWithResult(
                if (mode == MODE_CAPTCHA) "error:timeout" else null,
                RESULT_CANCELED,
            )
        }.also { handler.postDelayed(it, timeoutSec * 1000L) }

        if (startUrl.isNotBlank()) {
            wv.loadUrl(startUrl)
        } else {
            finishWithResult(if (mode == MODE_CAPTCHA) "error:webview" else null, RESULT_CANCELED)
        }
    }

    private fun isAuthResultUrl(url: String): Boolean {
        if (!url.startsWith("https://oauth.vk.ru/blank.html") &&
            !url.startsWith("https://oauth.vk.com/blank.html")
        ) {
            return false
        }
        return url.contains("access_token=") ||
            url.contains("error=") ||
            url.contains("code=") ||
            url.contains("silent_token=")
    }

    private fun finishWithResult(value: String?, resultCode: Int) {
        if (finished) return
        finished = true
        timeoutRunnable?.let { handler.removeCallbacks(it) }
        runCatching { CookieManager.getInstance().flush() }
        val data = Intent().apply {
            if (value != null) putExtra("result", value)
        }
        setResult(resultCode, data)
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        val wv = webView
        if (wv != null && wv.canGoBack()) {
            wv.goBack()
            return
        }
        val mode = intent.getStringExtra(EXTRA_MODE) ?: MODE_VK_AUTH
        finishWithResult(if (mode == MODE_CAPTCHA) "error:closed" else null, RESULT_CANCELED)
    }

    override fun onDestroy() {
        timeoutRunnable?.let { handler.removeCallbacks(it) }
        webView?.let { wv ->
            runCatching {
                wv.stopLoading()
                wv.destroy()
            }
        }
        webView = null
        super.onDestroy()
    }
}
