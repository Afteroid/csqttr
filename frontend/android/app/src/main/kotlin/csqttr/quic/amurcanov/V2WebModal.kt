package csqttr.quic.amurcanov

import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import java.io.File
import kotlin.math.roundToInt

internal object V2WebModal {
    data class Palette(
        val dark: Boolean,
        val bg: Int,
        val surface: Int,
        val surfaceElevated: Int,
        val outline: Int,
        val textPrimary: Int,
        val textSecondary: Int,
    )

    data class Chrome(
        val root: FrameLayout,
        val titleView: TextView,
        val statusView: TextView,
        val browserFrame: FrameLayout,
        val progressBar: ProgressBar,
        val palette: Palette,
    )

    @Volatile
    private var cachedUnbounded: Typeface? = null

    fun isDarkTheme(context: Context): Boolean {
        val mode = runCatching {
            val file = File(File(context.filesDir, "csqttr"), "theme_mode")
            if (file.exists()) file.readText().trim().lowercase() else ""
        }.getOrDefault("")
        return when (mode) {
            "light" -> false
            "dark" -> true
            else -> (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
    }

    fun palette(context: Context): Palette {
        val dark = isDarkTheme(context)
        return Palette(
            dark = dark,
            bg = Color.parseColor(if (dark) "#0A0A0A" else "#F2F2F2"),
            surface = Color.parseColor(if (dark) "#1C1C1C" else "#FFFFFF"),
            surfaceElevated = Color.parseColor(if (dark) "#222222" else "#E6E6E6"),
            outline = Color.parseColor(if (dark) "#262626" else "#D9D9D9"),
            textPrimary = Color.parseColor(if (dark) "#F2F2F2" else "#0A0A0A"),
            textSecondary = Color.parseColor(if (dark) "#9A9DA3" else "#555555"),
        )
    }

    private fun titleTypeface(context: Context): Typeface {
        cachedUnbounded?.let { return it }
        val loaded = runCatching {
            Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/Unbounded.ttf")
        }.getOrNull() ?: Typeface.DEFAULT_BOLD
        cachedUnbounded = loaded
        return loaded
    }

    fun build(
        context: Context,
        title: String,
        initialStatus: String,
        webView: WebView,
        onClose: () -> Unit,
    ): Chrome {
        val pal = palette(context)
        val density = context.resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).roundToInt()
        fun dpF(v: Float): Float = v * density

        val backButton = object : View(context) {
            private val path = Path()
            private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = pal.textPrimary
                style = Paint.Style.STROKE
                strokeWidth = dpF(2.1f)
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }

            override fun onDraw(canvas: Canvas) {
                super.onDraw(canvas)
                val cx = width / 2f
                val cy = height / 2f
                val dx = width * 0.10f
                val dy = height * 0.17f
                path.reset()
                path.moveTo(cx + dx * 0.55f, cy - dy)
                path.lineTo(cx - dx, cy)
                path.lineTo(cx + dx * 0.55f, cy + dy)
                canvas.drawPath(path, paint)
            }
        }.apply {
            contentDescription = "Назад"
            isClickable = true
            isFocusable = true
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(pal.surfaceElevated)
            }
            setOnClickListener { onClose() }
        }

        val titleView = TextView(context).apply {
            text = title
            textSize = 17f
            typeface = titleTypeface(context)
            setTextColor(pal.textPrimary)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val statusView = TextView(context).apply {
            text = initialStatus
            textSize = 12f
            setTextColor(pal.textSecondary)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, dp(2), 0, 0)
        }
        val titleCol = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setPadding(dp(12), 0, 0, 0)
            addView(titleView)
            addView(statusView)
        }
        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(pal.bg)
            setPadding(dp(16), dp(10), dp(16), dp(10))
            addView(backButton, LinearLayout.LayoutParams(dp(40), dp(40)))
            addView(titleCol)
        }

        val strokePx = dp(1).coerceAtLeast(1)
        val dividerView = View(context).apply {
            setBackgroundColor(pal.outline)
        }
        val progressBar = ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
            progress = 15
            progressDrawable.setTint(pal.textPrimary)
            alpha = 0.75f
            visibility = View.VISIBLE
        }
        val progressBarHeight = dp(2).coerceAtLeast(2)
        val dividerRow = FrameLayout(context).apply {
            setBackgroundColor(pal.bg)
            addView(
                dividerView,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    strokePx,
                    Gravity.BOTTOM,
                ),
            )
            addView(
                progressBar,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    progressBarHeight,
                    Gravity.CENTER_VERTICAL,
                ),
            )
        }

        webView.setBackgroundColor(pal.bg)
        val browserFrame = FrameLayout(context).apply {
            setBackgroundColor(pal.bg)
            addView(
                webView,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
        }

        val screen = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(pal.bg)
            addView(
                header,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ),
            )
            addView(
                dividerRow,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    progressBarHeight,
                ),
            )
            addView(
                browserFrame,
                LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    0,
                    1f,
                ),
            )
        }

        val root = FrameLayout(context).apply {
            setBackgroundColor(pal.bg)
            addView(
                screen,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        return Chrome(
            root = root,
            titleView = titleView,
            statusView = statusView,
            browserFrame = browserFrame,
            progressBar = progressBar,
            palette = pal,
        )
    }

    fun updateProgress(progressBar: ProgressBar, newProgress: Int) {
        if (newProgress >= 100) {
            progressBar.visibility = View.GONE
        } else {
            progressBar.visibility = View.VISIBLE
            progressBar.progress = newProgress.coerceIn(5, 99)
        }
    }
}
