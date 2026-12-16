package com.csqtt.client.ui.v2.screens.settings

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import android.widget.Toast
import com.csqtt.client.CsqttConstants
import com.csqtt.client.R
import com.csqtt.client.ui.v2.components.V2Card
import com.csqtt.client.ui.v2.components.V2HeroCard
import com.csqtt.client.ui.v2.components.V2TopBar
import com.csqtt.client.ui.v2.design.V2AccentFamily
import com.csqtt.client.ui.v2.design.V2Shapes
import com.csqtt.client.ui.v2.design.V2Sizes
import com.csqtt.client.ui.v2.design.V2Spacing
import com.csqtt.client.ui.v2.design.V2Theme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.CoroutineScope
import android.net.Uri
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap

private data class V2TeamMember(
    val name: String,
    val description: String,
    val githubUrl: String,
    val username: String,
)

private val teamMembers = listOf(
    V2TeamMember(
        name = "amurcanov",
        description = "Создатель и разработчик оригинального проекта csqtt.",
        githubUrl = "https://github.com/amurcanov",
        username = "amurcanov",
    ),
    V2TeamMember(
        name = "Sanity Protocol",
        description = "Участник сообщества и один из разработчиков csqttr.",
        githubUrl = "https://github.com/SanityProtocol",
        username = "SanityProtocol",
    ),
    V2TeamMember(
        name = "Fikisq",
        description = "Участник сообщества. Рисовал дизайн для этого приложения (csqttr).",
        githubUrl = "https://github.com/Fikisq",
        username = "Fikisq",
    ),
    V2TeamMember(
        name = "luminescq",
        description = "Участник сообщества. Рисовал дизайн для этого приложения (csqttr).",
        githubUrl = "https://github.com/luminescq",
        username = "luminescq",
    ),
    V2TeamMember(
        name = "Endlad7373",
        description = "Участник сообщества и один из разработчиков csqttr.",
        githubUrl = "https://github.com/Endlad2/",
        username = "Endlad2",
    ),
    V2TeamMember(
        name = "w3struk",
        description = "Участник сообщества и один из разработчиков csqttr.",
        githubUrl = "https://github.com/w3struk",
        username = "w3struk",
    ),
    V2TeamMember(
        name = "Afteroid (S)",
        description = "Участник сообщества. Создатель команды csqttr.",
        githubUrl = "https://github.com/Afteroid",
        username = "Afteroid",
    ),
    V2TeamMember(
        name = "ttrroyy",
        description = "Участник сообщества и один из разработчиков csqttr.",
        githubUrl = "https://github.com/ttrroyy",
        username = "ttrroyy",
    ),
)

private val avatarCache = ConcurrentHashMap<String, ImageBitmap>()

@Composable
fun V2AboutScreen(
    version: String,
    onBack: () -> Unit,
    onCheckUpdates: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val colors = V2Theme.colors

    fun openUrl(url: String) {
        runCatching {
            context.startActivity(
                Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = V2Sizes.ScreenPadding),
    ) {
        V2TopBar(
            onBack = onBack,
            title = "О проекте",
        )
        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(bottom = V2Spacing.Xxl),
            verticalArrangement = Arrangement.spacedBy(V2Spacing.Sm),
        ) {
            V2HeroCard(
                title = "CSQTTR",
                version = version,
                showGithub = true,
                onBadgeClick = onCheckUpdates,
                onGithubClick = { openUrl(CsqttConstants.Links.REPOSITORY) },
            )

            V2Card(
                contentPadding = androidx.compose.foundation.layout.PaddingValues(V2Spacing.Lg),
            ) {
                Text(
                    text = "Над проектом работали",
                    style = MaterialTheme.typography.titleMedium,
                    color = colors.textPrimary,
                )
                Spacer(modifier = Modifier.height(V2Spacing.Md))
                teamMembers.forEach { member ->
                    V2TeamMemberRow(
                        member = member,
                        onClick = { openUrl(member.githubUrl) },
                        modifier = Modifier.padding(bottom = V2Spacing.Sm),
                    )
                }
            }

            LuminescqEasterEgg(colors = colors.textMuted)
        }
    }
}

@Composable
private fun V2TeamMemberRow(
    member: V2TeamMember,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = V2Theme.colors
    V2Card(
        modifier = modifier,
        shape = V2Shapes.Row,
        contentPadding = androidx.compose.foundation.layout.PaddingValues(V2Spacing.Md),
        onClick = onClick,
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(V2Spacing.Md),
        ) {
            V2AsyncAvatar(
                username = member.username,
                fallbackText = member.name.take(1).uppercase(),
            )
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = member.name,
                    style = MaterialTheme.typography.titleMedium,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = member.description,
                    style = MaterialTheme.typography.bodyMedium,
                    color = colors.textSecondary,
                )
            }
            Icon(
                painter = painterResource(id = R.drawable.ic_v2_github),
                contentDescription = "GitHub",
                tint = colors.textPrimary,
                modifier = Modifier.size(V2Sizes.IconLarge),
            )
        }
    }
}

@Composable
private fun V2AsyncAvatar(
    username: String,
    fallbackText: String,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val colors = V2Theme.colors
    var bitmap by remember(username) { mutableStateOf<ImageBitmap?>(avatarCache[username]) }

    LaunchedEffect(username) {
        if (bitmap == null) {
            val loaded = loadAvatar(context, username)
            if (loaded != null) {
                bitmap = loaded
            }
        }
    }

    Box(
        modifier = modifier
            .size(V2Sizes.Avatar)
            .clip(V2Shapes.Avatar)
            .background(colors.surfaceElevated),
        contentAlignment = Alignment.Center,
    ) {
        val currentBitmap = bitmap
        if (currentBitmap != null) {
            Image(
                bitmap = currentBitmap,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Text(
                text = fallbackText,
                style = MaterialTheme.typography.titleMedium,
                color = colors.textSecondary,
            )
        }
    }
}

fun preloadAvatars(context: Context) {
    CoroutineScope(Dispatchers.IO).launch {
        teamMembers.map { member ->
            async { loadAvatar(context.applicationContext, member.username) }
        }.awaitAll()
    }
}

suspend fun loadAvatar(context: Context, username: String): ImageBitmap? = withContext(Dispatchers.IO) {
    avatarCache[username]?.let { return@withContext it }
    val cacheDir = File(context.cacheDir, "avatars").apply { if (!exists()) mkdirs() }
    val cacheFile = File(cacheDir, "$username.png")
    if (cacheFile.exists() && cacheFile.length() > 0L) {
        runCatching {
            BitmapFactory.decodeFile(cacheFile.absolutePath)?.asImageBitmap()?.also {
                avatarCache[username] = it
                return@withContext it
            }
        }
    }
    runCatching {
        var url = "https://github.com/$username.png"
        for (i in 0..3) {
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "csqttr-client")
            }
            val code = conn.responseCode
            if (code in 300..399) {
                url = conn.getHeaderField("Location") ?: break
                continue
            }
            if (code in 200..299) {
                val bytes = conn.inputStream.use { it.readBytes() }
                cacheFile.writeBytes(bytes)
                return@withContext BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()?.also {
                    avatarCache[username] = it
                }
            }
            break
        }
        null
    }.getOrNull()
}

private const val EASTER_EGG_KEY = "luminescq_click_count"
private const val EASTER_EGG_THRESHOLD = 69

@Composable
fun LuminescqEasterEgg(colors: androidx.compose.ui.graphics.Color) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var clickCount by rememberSaveable { mutableStateOf(0) }
    var activated by rememberSaveable { mutableStateOf(false) }
    var initialized by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        if (!initialized) {
            val prefs: SharedPreferences = context.getSharedPreferences("csqtt_easter_egg", Context.MODE_PRIVATE)
            clickCount = prefs.getInt(EASTER_EGG_KEY, 0)
            activated = clickCount >= EASTER_EGG_THRESHOLD
            initialized = true
        }
    }

    val text = if (activated) "🎉 design by luminescq (activated!)" else "design by luminescq"
    val textColor = if (activated) colors.copy(alpha = 1f) else colors.copy(alpha = 0.6f)
    val fontWeight = if (activated) FontWeight.ExtraBold else FontWeight.Normal

    Text(
        text = text,
        style = MaterialTheme.typography.bodySmall.copy(fontFamily = V2AccentFamily),
        color = textColor,
        textAlign = TextAlign.Center,
        fontWeight = fontWeight,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = V2Spacing.Xl)
            .pointerInput(Unit) {
                detectTapGestures(
                    onTap = {
                        clickCount++
                        val prefs: SharedPreferences = context.getSharedPreferences("csqtt_easter_egg", Context.MODE_PRIVATE)
                        prefs.edit().putInt(EASTER_EGG_KEY, clickCount).apply()
                        if (clickCount >= EASTER_EGG_THRESHOLD && !activated) {
                            activated = true
                            scope.launch { swapAssets(context) }
                            context.showRaisedToast("🎉 Ассеты заменены! Перезапустите приложение.", Toast.LENGTH_LONG)
                        }
                    }
                )
            }
    )
}

private suspend fun swapAssets(context: Context) = withContext(Dispatchers.IO) {
    try {
        val sourceDir = File("/home/endlad/Рабочий стол/PROJECT/UI_TEST/Frontend/flutter_ui/assets")
        val destDir = File(context.filesDir, "flutter_assets")
        if (sourceDir.exists() && sourceDir.isDirectory) {
            copyDirectory(sourceDir, destDir)
            File(context.filesDir, "assets_swapped.marker").writeText(System.currentTimeMillis().toString())
        }
    } catch (e: Exception) {
        // Log error
    }
}

private fun copyDirectory(source: File, dest: File) {
    if (!dest.exists()) dest.mkdirs()
    source.listFiles()?.forEach { file ->
        val destFile = File(dest, file.name)
        if (file.isDirectory) {
            copyDirectory(file, destFile)
        } else {
            file.copyTo(destFile, overwrite = true)
        }
    }
}
