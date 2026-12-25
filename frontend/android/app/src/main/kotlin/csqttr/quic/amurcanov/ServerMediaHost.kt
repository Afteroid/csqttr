package csqttr.quic.amurcanov

import android.content.Context
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.view.Surface
import android.webkit.MimeTypeMap
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executor
import java.util.concurrent.Executors

internal object ServerMediaHost {
    private class SharedVideo(
        val path: String,
        val entry: TextureRegistry.SurfaceTextureEntry,
        val surface: Surface,
        val player: MediaPlayer,
        var width: Int = 0,
        var height: Int = 0,
        var ready: Boolean = false,
        var firstFrameRendered: Boolean = false,
        var disposed: Boolean = false,
        var refCount: Int = 0,
        var playCount: Int = 0,
        val pendingCallbacks: MutableList<(Map<String, Any>?) -> Unit> = mutableListOf(),
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val metadataCache = ConcurrentHashMap<String, Triple<Int, Int, Int>>()
    private val activeByPath = HashMap<String, SharedVideo>()
    private val byId = HashMap<Long, SharedVideo>()
    private var hostStopped: Boolean = false
    @Volatile
    private var bgExecutorRef: Executor? = null
    private val fallbackExecutor: Executor by lazy { Executors.newSingleThreadExecutor() }

    private fun mediaDir(context: Context): File =
        File(File(context.filesDir, "csqttr"), "server_media").apply { mkdirs() }

    fun copyPickedMedia(context: Context, uri: Uri, serverId: String): Map<String, String>? {
        val resolver = context.contentResolver
        val mime = resolver.getType(uri)?.lowercase().orEmpty()
        val isVideo = mime.startsWith("video/")
        val isImage = mime.startsWith("image/")
        val extFromMime = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime).orEmpty()
        var displayName = ""
        runCatching {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) displayName = c.getString(idx).orEmpty()
                }
            }
        }
        val extFromName = displayName
            .substringAfterLast('.', "")
            .lowercase()
            .takeIf { it.length in 2..5 && it.all(Char::isLetterOrDigit) }
            .orEmpty()
        val extFromPath = uri.lastPathSegment
            ?.substringAfterLast('.', "")
            ?.lowercase()
            ?.takeIf { it.length in 2..5 && it.all(Char::isLetterOrDigit) }
            .orEmpty()
        val fallbackExt = if (isVideo) "mp4" else "jpg"
        val ext = extFromMime.ifBlank { extFromName }.ifBlank { extFromPath }.ifBlank { fallbackExt }
        val resolvedType = when {
            isVideo || ext in setOf("mp4", "mov", "webm", "mkv", "m4v", "3gp") -> "video"
            isImage || ext in setOf("jpg", "jpeg", "png", "webp", "gif", "bmp", "heic") -> "image"
            else -> return null
        }

        val dir = mediaDir(context)
        val safeId = serverId.replace(Regex("[^a-zA-Z0-9_-]"), "_").ifBlank { "server" }
        dir.listFiles()?.forEach { f ->
            if (f.name.startsWith("${safeId}_")) {
                runCatching { f.delete() }
            }
        }

        val outFile = File(dir, "${safeId}_${System.currentTimeMillis()}.$ext")
        val input = resolver.openInputStream(uri) ?: return null
        input.use { src ->
            FileOutputStream(outFile).use { dst ->
                src.copyTo(dst)
            }
        }
        if (!outFile.exists() || outFile.length() <= 0L) {
            runCatching { outFile.delete() }
            return null
        }
        return mapOf("path" to outFile.absolutePath, "type" to resolvedType)
    }

    fun deleteMedia(context: Context, path: String) {
        if (path.isBlank()) return
        metadataCache.remove(path)
        runOnMain {
            activeByPath[path]?.let(::releaseSharedVideo)
        }
        runCatching {
            val file = File(path).canonicalFile
            val dir = mediaDir(context).canonicalFile
            if (file.path.startsWith(dir.path) && file.exists()) {
                file.delete()
            }
        }
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post(block)
        }
    }

    private fun applyBufferSize(entry: TextureRegistry.SurfaceTextureEntry, w: Int, h: Int) {
        if (w <= 0 || h <= 0) return
        val maxSide = 320
        val scale = if (w > maxSide || h > maxSide) {
            maxSide.toFloat() / maxOf(w, h).toFloat()
        } else {
            1f
        }
        val bufW = (w * scale).toInt().coerceAtLeast(1)
        val bufH = (h * scale).toInt().coerceAtLeast(1)
        entry.surfaceTexture().setDefaultBufferSize(bufW, bufH)
    }

    private fun syncPlayback(shared: SharedVideo) {
        if (!shared.ready || shared.disposed) return
        if (!hostStopped && shared.playCount > 0) {
            runCatching {
                if (!shared.player.isPlaying) shared.player.start()
            }
        } else if (shared.firstFrameRendered) {
            runCatching {
                if (shared.player.isPlaying) shared.player.pause()
            }
        }
    }

    private fun attachToExisting(
        existing: SharedVideo,
        playing: Boolean,
        callback: (Map<String, Any>?) -> Unit,
    ) {
        existing.refCount += 1
        if (playing) existing.playCount += 1
        syncPlayback(existing)
        if (existing.ready) {
            callback(
                mapOf(
                    "textureId" to existing.entry.id(),
                    "width" to existing.width.coerceAtLeast(1),
                    "height" to existing.height.coerceAtLeast(1),
                ),
            )
        } else {
            existing.pendingCallbacks.add(callback)
        }
    }

    private fun startPreparingOnMain(
        registry: TextureRegistry,
        path: String,
        meta: Triple<Int, Int, Int>,
        playing: Boolean,
        callback: (Map<String, Any>?) -> Unit,
    ) {
        val existing = activeByPath[path]
        if (existing != null && !existing.disposed) {
            attachToExisting(existing, playing, callback)
            return
        }

        var metaW = meta.first
        var metaH = meta.second
        val rotation = meta.third
        if (rotation == 90 || rotation == 270) {
            val tmp = metaW
            metaW = metaH
            metaH = tmp
        }

        val entry = registry.createSurfaceTexture()
        applyBufferSize(entry, metaW, metaH)
        val surface = Surface(entry.surfaceTexture())
        val player = MediaPlayer()
        val id = entry.id()
        val shared = SharedVideo(
            path = path,
            entry = entry,
            surface = surface,
            player = player,
            refCount = 1,
            playCount = if (playing) 1 else 0,
        )
        shared.pendingCallbacks.add(callback)
        activeByPath[path] = shared
        byId[id] = shared

        try {
            player.setDataSource(path)
            player.setSurface(surface)
            player.isLooping = true
            player.setVolume(0f, 0f)
            player.setOnInfoListener { mp, what, _ ->
                if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) {
                    runOnMain {
                        if (shared.disposed) return@runOnMain
                        shared.firstFrameRendered = true
                        if (shared.ready && (hostStopped || shared.playCount <= 0)) {
                            runCatching {
                                if (mp.isPlaying) mp.pause()
                            }
                        }
                    }
                }
                false
            }
            player.setOnPreparedListener { mp ->
                runOnMain {
                    if (shared.disposed) return@runOnMain
                    val w = if (metaW > 0) metaW else mp.videoWidth
                    val h = if (metaH > 0) metaH else mp.videoHeight
                    applyBufferSize(entry, w, h)
                    shared.width = w.coerceAtLeast(1)
                    shared.height = h.coerceAtLeast(1)
                    shared.ready = true
                    val shouldKeepPlaying = !hostStopped && shared.playCount > 0
                    if (shouldKeepPlaying) {
                        runCatching { mp.start() }
                    } else if (!shared.firstFrameRendered) {
                        // Запускаем воспроизведение до первого отрисованного кадра и сразу ставим на паузу,
                        // чтобы SurfaceTexture гарантированно содержал первый кадр до открытия вкладки серверов.
                        runCatching { mp.start() }
                        mainHandler.postDelayed({
                            if (!shared.disposed) {
                                shared.firstFrameRendered = true
                                if (hostStopped || shared.playCount <= 0) {
                                    runCatching {
                                        if (mp.isPlaying) mp.pause()
                                    }
                                }
                            }
                        }, 250L)
                    }
                    val payload = mapOf<String, Any>(
                        "textureId" to id,
                        "width" to shared.width,
                        "height" to shared.height,
                    )
                    val callbacks = shared.pendingCallbacks.toList()
                    shared.pendingCallbacks.clear()
                    callbacks.forEach { cb -> runCatching { cb(payload) } }
                }
            }
            player.setOnErrorListener { _, _, _ ->
                runOnMain {
                    releaseSharedVideo(shared)
                }
                true
            }
            player.prepareAsync()
        } catch (_: Throwable) {
            metadataCache.remove(path)
            releaseSharedVideo(shared)
        }
    }

    private fun releaseSharedVideo(shared: SharedVideo) {
        if (shared.disposed) return
        shared.disposed = true
        shared.refCount = 0
        shared.playCount = 0
        activeByPath.remove(shared.path, shared)
        byId.remove(shared.entry.id(), shared)
        val callbacks = shared.pendingCallbacks.toList()
        shared.pendingCallbacks.clear()
        callbacks.forEach { cb -> runCatching { cb(null) } }
        runCatching { shared.player.setSurface(null) }
        runCatching { shared.surface.release() }
        runCatching { shared.entry.release() }
        val executor = bgExecutorRef ?: fallbackExecutor
        executor.execute {
            runCatching { shared.player.stop() }
            runCatching { shared.player.release() }
        }
    }

    fun createVideoTexture(
        registry: TextureRegistry,
        bgExecutor: Executor,
        path: String,
        playing: Boolean = true,
        callback: (Map<String, Any>?) -> Unit,
    ) {
        bgExecutorRef = bgExecutor
        runOnMain {
            val existing = activeByPath[path]
            if (existing != null && !existing.disposed) {
                attachToExisting(existing, playing, callback)
                return@runOnMain
            }

            val cachedMeta = metadataCache[path]
            if (cachedMeta != null) {
                startPreparingOnMain(registry, path, cachedMeta, playing, callback)
                return@runOnMain
            }

            bgExecutor.execute {
                val resolvedMeta = metadataCache[path] ?: run {
                    val file = File(path)
                    if (!file.exists()) {
                        mainHandler.post { callback(null) }
                        return@execute
                    }
                    var metaW = 0
                    var metaH = 0
                    var rotation = 0
                    val retriever = MediaMetadataRetriever()
                    try {
                        retriever.setDataSource(path)
                        metaW = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                        metaH = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                        rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                    } catch (_: Throwable) {
                    } finally {
                        runCatching { retriever.release() }
                    }
                    val probed = Triple(metaW, metaH, rotation)
                    metadataCache.putIfAbsent(path, probed) ?: probed
                }
                mainHandler.post {
                    startPreparingOnMain(registry, path, resolvedMeta, playing, callback)
                }
            }
        }
    }

    fun setVideoPlaying(textureId: Long, delta: Int) {
        if (delta == 0) return
        runOnMain {
            val shared = byId[textureId] ?: return@runOnMain
            if (shared.disposed) return@runOnMain
            shared.playCount = (shared.playCount + delta).coerceAtLeast(0)
            syncPlayback(shared)
        }
    }

    fun disposeVideoTexture(textureId: Long, wasPlaying: Boolean = true) {
        runOnMain {
            val shared = byId[textureId] ?: return@runOnMain
            if (shared.disposed) return@runOnMain
            shared.refCount -= 1
            if (wasPlaying) {
                shared.playCount = (shared.playCount - 1).coerceAtLeast(0)
            }
            shared.playCount = shared.playCount.coerceAtMost(shared.refCount.coerceAtLeast(0))
            if (shared.refCount <= 0) {
                releaseSharedVideo(shared)
            } else {
                syncPlayback(shared)
            }
        }
    }

    fun setHostStopped(stopped: Boolean) {
        runOnMain {
            if (hostStopped == stopped) return@runOnMain
            hostStopped = stopped
            byId.values.distinct().forEach(::syncPlayback)
        }
    }

    fun releaseAll() {
        runOnMain {
            val entries = byId.values.distinct().toList()
            activeByPath.clear()
            byId.clear()
            entries.forEach(::releaseSharedVideo)
        }
    }
}
