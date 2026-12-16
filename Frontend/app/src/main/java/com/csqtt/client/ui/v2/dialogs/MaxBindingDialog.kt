package com.csqtt.client.ui.v2.dialogs

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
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
import com.csqtt.client.MaxTurnBridge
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

@Composable
fun MaxBindingDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var groupUrl by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var binding by remember { mutableStateOf<MaxTurnBridge?>(null) }
    var webViewContainer by remember { mutableStateOf<ViewGroup?>(null) }

    // Load existing binding on first show
    LaunchedEffect(Unit) {
        loadBinding()
    }

    fun loadBinding() {
        scope.launch {
            val bindingFile = File(context.filesDir, "csqtt/max-binding.json")
            if (bindingFile.exists()) {
                try {
                    val json = JSONObject(bindingFile.readText())
                    val url = json.optString("group_url", "")
                    if (url.isNotBlank()) {
                        groupUrl = url
                    }
                } catch (_: Exception) {}
            }
        }
    }

    fun startBinding() {
        loading = true
        error = null
        scope.launch {
            try {
                val result = withContext(Dispatchers.IO) {
                    // Use tots-client --max_connect to open Chromium and pick a group
                    val binaryPath = context.applicationInfo.nativeLibraryDir + "/libclient.so"
                    val bindingFile = File(context.filesDir, "csqtt/max-binding.json")
                    bindingFile.parentFile?.mkdirs()
                    val pb = ProcessBuilder(binaryPath, "--max_connect", "--max-binding", bindingFile.absolutePath)
                    pb.directory(context.filesDir)
                    pb.redirectErrorStream(true)
                    pb.environment()["LD_LIBRARY_PATH"] = context.applicationInfo.nativeLibraryDir
                    val process = pb.start()
                    val output = process.inputStream.bufferedReader().use { it.readText() }
                    process.waitFor()
                    output.trim()
                }
                if (result.isBlank()) {
                    error = "Группа не выбрана"
                } else {
                    // Show confirmation dialog
                    // We'll store the picked URL and show confirmation in UI
                    groupUrl = result
                    // Note: In a real implementation, we'd show a confirmation dialog here
                    // For now, auto-save
                    saveBinding(result)
                }
            } catch (e: Exception) {
                error = "Не удалось привязать MAX: ${e.message}"
            } finally {
                loading = false
            }
        }
    }

    fun saveBinding(url: String) {
        scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val bindingFile = File(context.filesDir, "csqtt/max-binding.json")
                    bindingFile.parentFile?.mkdirs()
                    bindingFile.writeText(JSONObject().put("group_url", url).put("group_id", url.removePrefix("https://web.max.ru/")).toString())
                }
                loadBinding()
                context.showRaisedToast("MAX привязан успешно", android.widget.Toast.LENGTH_SHORT)
            } catch (e: Exception) {
                error = "Не удалось сохранить: ${e.message}"
            }
        }
    }

    fun unbind() {
        scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val bindingFile = File(context.filesDir, "csqtt/max-binding.json")
                    if (bindingFile.exists()) bindingFile.delete()
                    val turnFile = File(context.filesDir, "csqtt/max-turn.json")
                    if (turnFile.exists()) turnFile.delete()
                }
                groupUrl = null
                context.showRaisedToast("Привязка удалена", android.widget.Toast.LENGTH_SHORT)
            } catch (e: Exception) {
                error = "Не удалось удалить: ${e.message}"
            }
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Привязка MAX") },
        text = {
            Column(
                modifier = Modifier.padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Text(
                    text = groupUrl ?: "Группа не выбрана",
                    style = MaterialTheme.typography.bodyMedium,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                if (error != null) {
                    Text(
                        text = error!!,
                        style = MaterialTheme.typography.bodySmall.copy(color = MaterialTheme.colorScheme.error),
                    )
                }
                if (loading) {
                    androidx.compose.material3.LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                }
            }
        },
        confirmButton = {
            if (groupUrl != null) {
                TextButton(onClick = unbind) {
                    Text("Отвязать")
                }
            }
        },
        dismissButton = {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.End,
            ) {
                if (groupUrl == null) {
                    FilledButton(
                        onClick = startBinding,
                        enabled = !loading,
                    ) {
                        Text(if (loading) "Привязка…" else "Привязать")
                    }
                } else {
                    TextButton(onClick = { groupUrl = null }) {
                        Text("Изменить")
                    }
                    FilledButton(onClick = onDismiss) {
                        Text("Готово")
                    }
                }
            }
        },
    )
}