// SPDX-License-Identifier: Apache-2.0
//
// Dion login dialog for the CSQTTR Android app.
//
// Signs the user in to Dion inside a WebView, then asks Dion for a TURN
// allocation with that account and stores it in `dion-turn.json` so the
// native core can use it when the tunnel starts.

package com.csqtt.client.ui.v2.dialogs

import android.graphics.Outline
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.key
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.csqtt.client.DionAuthWebViewManager
import com.csqtt.client.showRaisedToast

@Composable
fun DionAuthDialog(
    peer: String,
    useSrtp: Boolean = false,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    var attempt by remember { mutableStateOf(0) }
    val webView = remember(attempt) { DionAuthWebViewManager.acquire(context) }
    var loading by remember { mutableStateOf(true) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var finished by remember { mutableStateOf(false) }

    val active = remember(webView) { java.util.concurrent.atomic.AtomicBoolean(true) }
    DisposableEffect(webView) {
        onDispose {
            active.set(false)
            DionAuthWebViewManager.release(webView)
        }
    }

    if (!finished) {
        LaunchedEffect(attempt) {
            loading = true
            busy = false
            error = null
            DionAuthWebViewManager.startAuth(
                context = context,
                view = webView,
                peer = peer,
                useSrtp = useSrtp,
                onPageReady = { if (active.get()) loading = false },
                onAuthorizing = {
                    if (active.get()) {
                        loading = false
                        busy = true
                    }
                },
                onTurnReady = done@{
                    if (!active.get()) return@done
                    busy = false
                    finished = true
                    context.showRaisedToast("Dion: TURN получен", android.widget.Toast.LENGTH_SHORT)
                    onDismiss()
                },
                onError = failed@{ message ->
                    if (!active.get()) return@failed
                    loading = false
                    busy = false
                    error = message
                },
            )
        }
    }

    Surface(
        modifier = Modifier.fillMaxSize(),
        color = MaterialTheme.colorScheme.scrim,
    ) {
        Box(modifier = Modifier.fillMaxSize().safeDrawingPadding().imePadding(), contentAlignment = Alignment.Center) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .fillMaxHeight(0.92f)
                    .padding(16.dp)
                    .clip(RoundedCornerShape(22.dp))
                    .background(MaterialTheme.colorScheme.surface),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 18.dp, vertical = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "Вход в Dion",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                        )
                        Text(
                            text = "Аккаунт используется только для получения TURN",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    TextButton(onClick = { onDismiss() }) { Text("Закрыть") }
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .padding(horizontal = 18.dp)
                        .clip(RoundedCornerShape(16.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    key(webView) {
                        AndroidView(
                            factory = { ctx ->
                                FrameLayout(ctx).apply {
                                    val radius = 16f * ctx.resources.displayMetrics.density
                                    outlineProvider = object : ViewOutlineProvider() {
                                        override fun getOutline(view: View, outline: Outline) {
                                            outline.setRoundRect(0, 0, view.width, view.height, radius)
                                        }
                                    }
                                    clipToOutline = true
                                    addView(
                                        webView,
                                        FrameLayout.LayoutParams(
                                            FrameLayout.LayoutParams.MATCH_PARENT,
                                            FrameLayout.LayoutParams.MATCH_PARENT,
                                        ),
                                    )
                                }
                            },
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                    if (loading) {
                        LinearProgressIndicator(modifier = Modifier.fillMaxWidth().align(Alignment.TopCenter))
                    }

                    if (busy) {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            modifier = Modifier
                                .clip(RoundedCornerShape(14.dp))
                                .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.92f))
                                .padding(18.dp),
                        ) {
                            CircularProgressIndicator()
                            Spacer(Modifier.height(10.dp))
                            Text("Получаем TURN у Dion...", color = MaterialTheme.colorScheme.onSurface, fontSize = 13.sp)
                        }
                    }

                    error?.let { message ->
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            modifier = Modifier
                                .clip(RoundedCornerShape(14.dp))
                                .background(MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.96f))
                                .padding(18.dp),
                        ) {
                            Text(
                                text = message,
                                color = MaterialTheme.colorScheme.onErrorContainer,
                                textAlign = TextAlign.Center,
                                fontSize = 13.sp,
                            )
                            Spacer(Modifier.height(8.dp))
                            TextButton(onClick = { attempt += 1 }) { Text("Повторить") }
                        }
                    }
                }

                Spacer(Modifier.height(14.dp))
            }
        }
    }
}
