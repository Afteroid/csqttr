package csqttr.quic.amurcanov

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.schmizz.sshj.SSHClient
import net.schmizz.sshj.connection.channel.direct.Session
import net.schmizz.sshj.userauth.UserAuthException
import net.schmizz.sshj.userauth.method.AuthKeyboardInteractive
import net.schmizz.sshj.userauth.method.PasswordResponseProvider
import net.schmizz.sshj.userauth.password.PasswordUtils
import net.schmizz.sshj.xfer.FileSystemFile
import org.bouncycastle.jce.provider.BouncyCastleProvider
import org.json.JSONObject
import java.io.Closeable
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.Security
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

internal object DeployEngine {
    private const val CMD_TIMEOUT_MS = 900_000L
    private const val SERVER_CHECK_TIMEOUT_MS = 90_000L
    private const val INSPECT_TIMEOUT_MS = 20_000L
    private const val SECRET_PATH_TIMEOUT_MS = 180_000L
    private const val UNINSTALL_TIMEOUT_MS = 120_000L
    private const val SFTP_UPLOAD_ATTEMPTS = 2
    private const val UPLOAD_RECONNECT_ATTEMPTS = 1

    private val mainHandler = Handler(Looper.getMainLooper())
    private val bcInitialized = AtomicBoolean(false)

    @Volatile
    var eventSink: ((Map<String, Any?>) -> Unit)? = null

    private val exceptionHandler = CoroutineExceptionHandler { _, throwable ->
        val message = throwable.message?.take(160) ?: throwable.javaClass.simpleName
        writeError("Uncaught deploy error: $message\n${throwable.stackTraceToString().take(1200)}")
        emitLog("error", "Необработанная ошибка установки: $message")
        finishDeploy("Ошибка установки: $message", "")
    }

    val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO + exceptionHandler)

    @Volatile
    var isDeploying: Boolean = false
        private set

    @Volatile
    var deployProgress: Double = 0.0
        private set

    @Volatile
    var currentStep: String = ""
        private set

    @Volatile
    var lastResult: String = ""
        private set

    @Volatile
    var lastFailureHint: String = ""
        private set

    @Volatile
    private var activeSession: Closeable? = null

    @Volatile
    private var activeJob: Job? = null

    private var deployStartTime = 0L
    private var errorsFile: File? = null
    @Volatile
    private var appContext: Context? = null

    fun init(context: Context) {
        val app = context.applicationContext
        if (appContext == null) appContext = app
        if (errorsFile == null) {
            val dir = app.getExternalFilesDir(null) ?: app.filesDir
            errorsFile = File(dir, "deploy_errors.log")
        }
    }

    @Synchronized
    fun writeError(msg: String) {
        val file = errorsFile ?: return
        runCatching {
            val ts = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.getDefault()).format(Date())
            file.appendText("[$ts] $msg\n")
            if (file.length() > 500_000) {
                val text = file.readText()
                file.writeText(text.takeLast(200_000))
            }
        }
    }

    private fun emit(event: Map<String, Any?>) {
        mainHandler.post { eventSink?.invoke(event) }
    }

    private fun emitLog(level: String, message: String) {
        emit(mapOf("type" to "log", "level" to level, "message" to message))
    }

    private fun emitState() {
        emit(
            mapOf(
                "type" to "state",
                "isDeploying" to isDeploying,
                "progress" to deployProgress,
                "currentStep" to currentStep,
                "lastResult" to lastResult,
                "lastFailureHint" to lastFailureHint,
            ),
        )
    }

    fun snapshotState(): Map<String, Any?> = mapOf(
        "isDeploying" to isDeploying,
        "progress" to deployProgress,
        "currentStep" to currentStep,
        "lastResult" to lastResult,
        "lastFailureHint" to lastFailureHint,
    )

    fun clearResult() {
        lastResult = ""
        lastFailureHint = ""
        emitState()
    }

    fun cancelDeploy() {
        activeJob?.cancel()
        val s = activeSession
        activeSession = null
        runCatching { s?.close() }
        if (isDeploying) {
            finishDeploy("Установка отменена", "")
        }
    }

    private fun beginDeploy(step: String = "Инициализация...") {
        if (isDeploying && deployStartTime > 0 && System.currentTimeMillis() - deployStartTime > 30 * 60 * 1000) {
            forceReset()
        }
        isDeploying = true
        deployStartTime = System.currentTimeMillis()
        deployProgress = 0.0
        currentStep = step
        lastResult = ""
        lastFailureHint = ""
        appContext?.let { DeployForegroundService.start(it, step) }
        emitState()
    }

    private fun updateProgress(progress: Double, step: String) {
        deployProgress = progress.coerceIn(0.0, 1.0)
        currentStep = step
        appContext?.let { DeployForegroundService.update(it, deployProgress, currentStep) }
        emit(mapOf("type" to "progress", "progress" to deployProgress, "step" to currentStep))
    }

    private fun finishDeploy(result: String, hint: String) {
        isDeploying = false
        deployStartTime = 0L
        lastResult = result
        lastFailureHint = hint
        val s = activeSession
        activeSession = null
        runCatching { s?.close() }
        appContext?.let { DeployForegroundService.stop(it) }
        emitState()
    }

    private fun forceReset() {
        val s = activeSession
        activeSession = null
        runCatching { s?.close() }
        isDeploying = false
        deployStartTime = 0L
        deployProgress = 0.0
        currentStep = ""
        lastFailureHint = ""
        appContext?.let { DeployForegroundService.stop(it) }
        emitState()
    }

    fun bundledServerVersion(context: Context): String = runCatching {
        context.assets.open("csqtt.server-provenance.json").bufferedReader().use { it.readText() }
            .let { JSONObject(it).optString("version").trim() }
    }.getOrDefault("")

    private fun ensureBouncyCastle() {
        if (bcInitialized.compareAndSet(false, true)) {
            Security.removeProvider("BC")
            Security.insertProviderAt(BouncyCastleProvider(), 1)
        }
    }

    private fun shellQuote(value: String): String = "'" + value.replace("'", "'\"'\"'") + "'"

    private fun rootCommand(command: String, password: String? = null): String {
        val quoted = shellQuote(command)
        val sudoCmd = if (!password.isNullOrEmpty()) {
            val passQuoted = shellQuote(password)
            "printf '%s\\n' $passQuoted | sudo -S -p '' bash -c $quoted"
        } else {
            "sudo -S -p '' bash -c $quoted"
        }
        return "if [ \"\$(id -u)\" = \"0\" ]; then bash -c $quoted; " +
            "elif command -v sudo >/dev/null 2>&1; then $sudoCmd; " +
            "else echo 'error: root privileges required and sudo not found'; exit 1; fi"
    }

    private fun deployEnvironmentValue(value: String, installInDocker: Boolean): String {
        if (installInDocker) {
            return value.replace('\n', ' ').replace('\r', ' ')
        }
        return buildString {
            append('"')
            value.forEach { ch ->
                when (ch) {
                    '\\' -> append("\\\\")
                    '"' -> append("\\\"")
                    '\n', '\r' -> append(' ')
                    else -> append(ch)
                }
            }
            append('"')
        }
    }

    private fun createSshClient(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        privateKey: String = "",
        keyPassphrase: String = "",
        certificate: String = "",
    ): SSHClient {
        require(host.isNotBlank()) { "SSH host is empty" }
        require(user.isNotBlank()) { "SSH login is empty" }
        val keysMode = privateKey.isNotBlank()
        require(keysMode || pass.isNotEmpty()) { "SSH password is empty" }
        require(port in 1..65535) { "Invalid SSH port: $port" }

        ensureBouncyCastle()
        val ssh = SSHClient()
        ssh.connectTimeout = 30_000
        ssh.timeout = 300_000
        ssh.addHostKeyVerifier(SshHostKeyStore.TofuVerifier(context))
        ssh.connect(host, port)
        runCatching { ssh.connection.keepAlive.keepAliveInterval = 10 }

        if (keysMode) {
            try {
                val cert = certificate.takeIf { it.isNotBlank() }
                val pwFinder = if (keyPassphrase.isNotBlank()) {
                    PasswordUtils.createOneOff(keyPassphrase.toCharArray())
                } else {
                    null
                }
                val keys = ssh.loadKeys(privateKey, cert, pwFinder)
                ssh.authPublickey(user, keys)
            } catch (e: UserAuthException) {
                throw IOException("Auth fail (public key): ${e.message}", e)
            } catch (e: IOException) {
                throw IOException("Auth fail (key parse): ${e.message}", e)
            }
        } else {
            try {
                ssh.authPassword(user, pass)
            } catch (_: UserAuthException) {
                try {
                    ssh.auth(
                        user,
                        listOf(
                            AuthKeyboardInteractive(
                                PasswordResponseProvider(
                                    PasswordUtils.createOneOff(pass.toCharArray()),
                                ),
                            ),
                        ),
                    )
                } catch (kbErr: UserAuthException) {
                    throw IOException("Auth fail (password): ${kbErr.message}", kbErr)
                }
            }
        }
        return ssh
    }

    fun friendlyError(message: String?): String {
        val text = message.orEmpty()
        return when {
            text.contains("Auth fail (public key)", ignoreCase = true) ||
                text.contains("Auth fail (key parse)", ignoreCase = true) ->
                "SSH: Auth fail — ключ не принят сервером. Проверьте приватный ключ, authorized_keys на VPS и логин"
            text.contains("Auth fail", ignoreCase = true) ||
                text.contains("authentication", ignoreCase = true) ->
                "SSH-аутентификация отклонена: проверьте логин, пароль и разрешение PasswordAuthentication на VPS"
            text.contains("SFTP/SCP upload failed", ignoreCase = true) ->
                "Загрузка на VPS оборвалась; проверьте стабильность сети"
            text.contains("HostKey", ignoreCase = true) ||
                text.contains("host key", ignoreCase = true) ->
                "SSH-ключ сервера изменился или не принят"
            text.contains("timeout", ignoreCase = true) ->
                "Истекло время ожидания SSH/SFTP"
            text.contains("UnknownHost", ignoreCase = true) ||
                text.contains("No route to host", ignoreCase = true) ->
                "VPS недоступен по указанному адресу"
            text.contains("session is down", ignoreCase = true) ||
                text.contains("connection is closed", ignoreCase = true) ->
                "SSH-соединение было разорвано"
            text.contains("Connection refused", ignoreCase = true) ->
                "SSH: соединение отклонено — проверьте порт и доступность VPS"
            text.isBlank() -> "Неизвестная ошибка SSH"
            else -> text.take(240)
        }
    }

    private val ANSI_ESCAPE = Regex("\u001B\\[[;\\d]*m")
    private val DEPLOY_SYMBOLS = Regex("[\\p{So}\\p{Sk}\\uFE0F\\u200D]")
    private val DEPLOY_STATUS_PREFIX = Regex("^\\[(?:OK|ERR|LOG|WARN|✓|!|✗|►)]\\s*", RegexOption.IGNORE_CASE)
    private val BENIGN_STDERR = Regex(
        "debconf|dpkg-preconfigure|TERM is not set|falling back to frontend|" +
            "unable to re-open stdin|controlling tty|unable to initialize frontend|" +
            "^Warning:|frontend:\\s*(Readline|Teletype|Dialog)|\\[sudo\\] password for",
        RegexOption.IGNORE_CASE,
    )

    private fun parseOutputLine(rawLine: String): Pair<String, String>? {
        val raw = rawLine.replace(ANSI_ESCAPE, "").trim()
        if (raw.isEmpty() ||
            raw.startsWith("CSQTT_PROGRESS|") ||
            raw.startsWith("CSQTT_DEPLOY_ERROR|") ||
            raw.startsWith("CSQTT_DEPLOY_HINT|") ||
            raw.startsWith("CSQTT_INV|") ||
            raw == "CSQTT_DEPLOY_OK" ||
            raw == "CSQTT_UNINSTALL_OK" ||
            raw == "CSQTT_DEPLOY_ROLLED_BACK" ||
            raw == "CSQTT_DEPLOY_ROLLBACK_FAILED"
        ) return null

        val warning = raw.startsWith("[WARN]", ignoreCase = true) || raw.startsWith("[!]") || raw.startsWith("⚠")
        val explicitError = raw.startsWith("[ERR]", ignoreCase = true) || raw.startsWith("[✗]") || raw.startsWith("✗")
        val success = raw.startsWith("[OK]", ignoreCase = true) || raw.startsWith("[✓]") || raw.startsWith("✓")
        val lower = raw.lowercase()
        val looksLikeError = explicitError || (!warning && (
            lower.contains("error:") || lower.contains("failed") || lower.contains("fatal") ||
                lower.contains("не запуст") || lower.contains("ошибка")
            ))

        var clean = raw.replace(DEPLOY_STATUS_PREFIX, "").replace(DEPLOY_SYMBOLS, "")
            .trim { it.isWhitespace() || it in "═║╔╗╚╝─━" }
            .replace(Regex("\\s+"), " ")
            .trim()
        if (clean.isEmpty() || clean.all { it == '=' || it == '-' || it == '_' }) return null
        if (warning && !clean.startsWith("Предупреждение:", ignoreCase = true)) {
            clean = "Предупреждение: $clean"
        }
        val level = when {
            looksLikeError -> "error"
            success -> "success"
            else -> "info"
        }
        return level to clean.take(500)
    }

    private data class ExecResult(val output: String, val exitStatus: Int)

    private class SshHelper(
        private var ssh: SSHClient,
        private val sudoPass: String,
        private val reconnect: ((String) -> SSHClient)? = null,
    ) {
        private fun reconnectFor(stage: String): Boolean {
            val factory = reconnect ?: return false
            return try {
                runCatching { ssh.disconnect() }
                emitLog("info", "Восстановление SSH-соединения: $stage")
                ssh = factory(stage)
                activeSession = ssh
                emitLog("success", "SSH-соединение восстановлено")
                true
            } catch (e: Exception) {
                writeError("SSH reconnect failed ($stage): ${e.message}")
                false
            }
        }

        private fun ensureConnected(stage: String): Boolean = ssh.isConnected || reconnectFor(stage)

        fun execResult(command: String, timeoutMs: Long = CMD_TIMEOUT_MS, streamProgress: Boolean = false): ExecResult {
            if (!ensureConnected("команда")) {
                return ExecResult("error: session is down", -1)
            }
            val result = StringBuilder()
            val progressRegex = Regex("^CSQTT_PROGRESS\\|(\\d+\\.?\\d*)\\|(.+)$")
            val cmdAdjusted = if (command.contains("sudo") && !command.contains("sudo -S")) {
                command.replace("sudo ", "sudo -S ")
            } else {
                command
            }
            val session = ssh.startSession()
            return try {
                val cmd = session.exec(cmdAdjusted)
                if (cmdAdjusted.contains("sudo -S")) {
                    runCatching {
                        cmd.outputStream.write("$sudoPass\n".toByteArray())
                        cmd.outputStream.flush()
                    }
                }
                val stdoutDone = CountDownLatch(1)
                val stderrDone = CountDownLatch(1)
                Thread({
                    runCatching {
                        cmd.inputStream.bufferedReader().forEachLine { line ->
                            val clean = line.replace(ANSI_ESCAPE, "")
                            val m = if (streamProgress) progressRegex.find(clean.trim()) else null
                            if (m != null) {
                                val p = (m.groupValues[1].toDoubleOrNull() ?: 0.0) / 100.0
                                val step = m.groupValues[2].trim()
                                updateProgress(p, step)
                                emitLog("info", "Этап: $step")
                            } else if (!clean.contains("CSQTT_PROGRESS")) {
                                synchronized(result) { result.appendLine(clean) }
                                if (streamProgress) {
                                    parseOutputLine(clean)?.let { (lvl, msg) -> emitLog(lvl, msg) }
                                }
                            }
                        }
                    }
                    stdoutDone.countDown()
                }, "deploy-stdout").apply { isDaemon = true }.start()

                Thread({
                    runCatching {
                        cmd.errorStream.bufferedReader().forEachLine { line ->
                            if (!line.contains("password for")) {
                                val clean = line.replace(ANSI_ESCAPE, "")
                                if (clean.isNotBlank() && !BENIGN_STDERR.containsMatchIn(clean)) {
                                    synchronized(result) { result.appendLine(clean) }
                                    writeError("STDERR: $clean")
                                    if (streamProgress) {
                                        val msg = parseOutputLine(clean)?.second ?: clean.trim().take(500)
                                        emitLog("error", "Сервер: $msg")
                                    }
                                }
                            }
                        }
                    }
                    stderrDone.countDown()
                }, "deploy-stderr").apply { isDaemon = true }.start()

                val finished = stdoutDone.await(timeoutMs, TimeUnit.MILLISECONDS)
                stderrDone.await(2, TimeUnit.SECONDS)
                if (!finished) {
                    return ExecResult("error: timeout", -1)
                }
                cmd.join(3, TimeUnit.SECONDS)
                ExecResult(result.toString(), cmd.exitStatus ?: -1)
            } catch (e: Exception) {
                writeError("SSH exec error: ${e.message}")
                ExecResult("error: ${e.message}", -1)
            } finally {
                runCatching { session.close() }
            }
        }

        fun upload(localFile: File, remotePath: String, emitProgress: Boolean = false) {
            uploadInternal(localFile, remotePath, UPLOAD_RECONNECT_ATTEMPTS, emitProgress)
        }

        private fun uploadInternal(localFile: File, remotePath: String, reconnectsLeft: Int, emitProgress: Boolean) {
            if (!localFile.isFile || !localFile.canRead()) {
                throw IOException("Local deploy file is unavailable: ${localFile.name}")
            }
            if (!ensureConnected("загрузка ${localFile.name}")) {
                throw IOException("SSH client disconnected before upload: ${localFile.name}")
            }
            emitLog("info", "Загрузка: ${localFile.name}")
            var lastError = "SFTP failed"
            repeat(SFTP_UPLOAD_ATTEMPTS) { attempt ->
                try {
                    ssh.newSFTPClient().use { sftp ->
                        sftp.put(FileSystemFile(localFile), remotePath)
                        if (sftp.lstat(remotePath).size == localFile.length()) {
                            emitLog("success", "Загружено: ${localFile.name}")
                            return
                        }
                    }
                } catch (e: Exception) {
                    lastError = "SFTP: ${e.message ?: e.javaClass.simpleName}"
                    if (attempt + 1 < SFTP_UPLOAD_ATTEMPTS && ssh.isConnected) Thread.sleep(500)
                }
            }
            if (ssh.isConnected) {
                try {
                    ssh.newSCPFileTransfer().upload(FileSystemFile(localFile), remotePath)
                    emitLog("success", "Загружено (SCP): ${localFile.name}")
                    return
                } catch (e: Exception) {
                    lastError = "SCP: ${e.message ?: e.javaClass.simpleName}"
                }
            }
            if (ssh.isConnected) {
                try {
                    val tempRemote = "$remotePath.tmp"
                    execResult(rootCommand("rm -f '$tempRemote'", sudoPass), 30_000L)
                    localFile.inputStream().buffered(64 * 1024).use { input ->
                        val buffer = ByteArray(64 * 1024)
                        var read: Int
                        var uploaded = 0L
                        val total = localFile.length().coerceAtLeast(1L)
                        while (input.read(buffer).also { read = it } != -1) {
                            val chunk = if (read == buffer.size) buffer else buffer.copyOf(read)
                            val b64 = Base64.encodeToString(chunk, Base64.NO_WRAP)
                            val res = execResult(rootCommand("printf '%s' '$b64' | base64 -d >> '$tempRemote'", sudoPass), 60_000L)
                            if (res.exitStatus != 0) throw IOException("Chunk upload failed")
                            uploaded += read
                            if (emitProgress) {
                                val pct = (uploaded.toDouble() / total.toDouble()).coerceIn(0.0, 1.0)
                                updateProgress(0.10 + pct * 0.10, "Загрузка: ${localFile.name} (${(pct * 100).toInt()}%)")
                            }
                        }
                    }
                    val mv = execResult(rootCommand("mv -f '$tempRemote' '$remotePath' && chmod 0755 '$remotePath'", sudoPass), 30_000L)
                    if (mv.exitStatus == 0) {
                        emitLog("success", "Загружено (Stream): ${localFile.name}")
                        return
                    }
                } catch (e: Exception) {
                    lastError = "stream: ${e.message ?: e.javaClass.simpleName}"
                }
            }
            if (reconnectsLeft > 0 && reconnectFor("повторная загрузка ${localFile.name}")) {
                uploadInternal(localFile, remotePath, reconnectsLeft - 1, emitProgress)
                return
            }
            throw IOException("SFTP/SCP upload failed for ${localFile.name}: $lastError")
        }
    }

    private fun normalizeUnixScript(file: File) {
        if (!file.isFile || file.length() == 0L) return
        val text = file.readText()
        if (text.contains('\r')) file.writeText(text.replace("\r\n", "\n"))
    }

    private fun deployFailureDetail(output: String): String? =
        output.lineSequence().map(String::trim).lastOrNull { it.startsWith("CSQTT_DEPLOY_ERROR|") }
            ?.split("|", limit = 3)?.getOrNull(2)?.trim()?.takeIf(String::isNotEmpty)?.take(360)

    private fun deployFailureHint(output: String): String =
        output.lineSequence().map(String::trim).firstOrNull { it.startsWith("CSQTT_DEPLOY_HINT|") }
            ?.substringAfter("CSQTT_DEPLOY_HINT|")?.trim().orEmpty()

    private fun deployFailureMessage(exitStatus: Int, output: String): String {
        val detail = deployFailureDetail(output)
        fun withDetail(msg: String) = if (detail == null) msg else "$msg Причина: $detail"
        return when {
            output.lineSequence().any { it.trim() == "CSQTT_DEPLOY_ROLLED_BACK" } || exitStatus == 30 ->
                withDetail("Новый релиз не прошёл проверку; предыдущая установка восстановлена")
            output.lineSequence().any { it.trim() == "CSQTT_DEPLOY_ROLLBACK_FAILED" } || exitStatus == 31 ->
                withDetail("Новый релиз не запустился, а автоматический rollback завершился с ошибкой")
            exitStatus == 20 ->
                withDetail("Кандидат не прошёл предзапусковую проверку; работающий сервер не останавливался")
            exitStatus == 2 ->
                withDetail("Установщик отклонил параметры развёртывания")
            else -> detail ?: "Установщик завершился с кодом $exitStatus"
        }
    }

    private fun assetNameForMachine(output: String): Pair<String, String> {
        val machine = output.lineSequence().map(String::trim).firstOrNull { it.isNotEmpty() }
            ?.lowercase(Locale.ROOT)
            ?: throw IOException("VPS не вернул архитектуру через uname -m")
        return when (machine) {
            "x86_64", "amd64" -> "csqtt-linux-amd64" to "amd64"
            "aarch64", "arm64" -> "csqtt-linux-arm64" to "ARM64"
            "armv7l", "armv7", "armhf" -> "csqtt-linux-armv7" to "ARM32"
            else -> throw IOException("Архитектура VPS $machine не поддерживается")
        }
    }

    suspend fun inspectServer(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        webPort: Int,
        panelSecretPath: String,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Map<String, Any?> = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        fun failure(message: String): Map<String, Any?> {
            emitLog("error", "Проверка VPS: $message")
            return mapOf(
                "checkedAtMs" to System.currentTimeMillis(),
                "isSuccess" to false,
                "arch" to "",
                "serviceStatus" to "",
                "installedVersion" to "",
                "message" to message,
                "panelAvailable" to false,
            )
        }
        try {
            val t0 = System.currentTimeMillis()
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val rttMs = (System.currentTimeMillis() - t0).coerceAtLeast(1L)
            val probe = panelSecretPath.trim().trimStart('/').replace("'", "'\"'\"'")
            val script = """
                arch=$(uname -m 2>/dev/null || echo "unknown")
                svc="inactive"
                unit="csqtt"
                ctr="csqtt"
                if command -v systemctl >/dev/null 2>&1 && systemctl is-active csqtt >/dev/null 2>&1; then
                    svc="systemd_active"; unit="csqtt"
                elif command -v systemctl >/dev/null 2>&1 && systemctl is-active csqtt25 >/dev/null 2>&1; then
                    svc="systemd_active"; unit="csqtt25"
                elif command -v docker >/dev/null 2>&1 && [ "$(docker inspect --format '{{.State.Running}}' csqtt 2>/dev/null)" = "true" ]; then
                    svc="docker_active"; ctr="csqtt"
                elif command -v docker >/dev/null 2>&1 && [ "$(docker inspect --format '{{.State.Running}}' csqtt25 2>/dev/null)" = "true" ]; then
                    svc="docker_active"; ctr="csqtt25"
                elif pgrep -x csqtt >/dev/null 2>&1 || pgrep -x csqtt25 >/dev/null 2>&1; then
                    svc="process_running"
                fi
                ver=""
                if [ "${'$'}unit" = "csqtt25" ] && [ -x /usr/local/lib/csqtt25/csqtt25 ]; then
                    ver=$(/usr/local/lib/csqtt25/csqtt25 --version 2>/dev/null || /usr/local/lib/csqtt25/csqtt25 -v 2>/dev/null || strings /usr/local/lib/csqtt25/csqtt25 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+' | head -n1)
                elif [ -x /usr/local/bin/csqtt ]; then
                    ver=$(/usr/local/bin/csqtt --version 2>/dev/null || /usr/local/bin/csqtt -v 2>/dev/null || strings /usr/local/bin/csqtt 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+' | head -n1)
                elif [ -x /usr/local/lib/csqtt25/csqtt25 ]; then
                    ver=$(/usr/local/lib/csqtt25/csqtt25 --version 2>/dev/null || /usr/local/lib/csqtt25/csqtt25 -v 2>/dev/null || strings /usr/local/lib/csqtt25/csqtt25 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+' | head -n1)
                elif [ "${'$'}svc" = "docker_active" ]; then
                    ver=$(docker exec "${'$'}ctr" /usr/local/bin/csqtt --version 2>/dev/null || docker exec "${'$'}ctr" /opt/csqtt25/csqtt25 --version 2>/dev/null || true)
                fi
                if [ -z "${'$'}ver" ] && command -v docker >/dev/null 2>&1; then
                    for dname in csqtt csqtt25; do
                        img=$(docker inspect --format '{{.Config.Image}}' "${'$'}dname" 2>/dev/null || true)
                        case "${'$'}{img##*:}" in [0-9]*) ver="${'$'}{img##*:}"; ctr="${'$'}dname"; break ;; esac
                    done
                fi
                panel="no"
                panel_enabled="1"
                conf_dir="/etc/csqtt"
                if [ "${'$'}unit" = "csqtt25" ] || [ "${'$'}ctr" = "csqtt25" ]; then
                    conf_dir="/etc/csqtt25"
                fi
                env_dump=""
                if [ -f "${'$'}conf_dir/csqtt.env" ]; then
                    env_dump=$(cat "${'$'}conf_dir/csqtt.env" 2>/dev/null || true)
                elif command -v docker >/dev/null 2>&1 && docker inspect "${'$'}ctr" >/dev/null 2>&1; then
                    env_dump=$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "${'$'}ctr" 2>/dev/null || true)
                fi
                read_env_val() {
                    printf '%s\n' "${'$'}env_dump" | grep -m1 "^${'$'}1=" | cut -d= -f2- | tr -d '\r'
                }
                remote_no_web=$(read_env_val CSQTT_NO_WEB)
                remote_secret=$(read_env_val CSQTT_WEB_SECRET_PATH)
                remote_web_user=$(read_env_val CSQTT_WEB_USER)
                remote_web_pass=$(read_env_val CSQTT_WEB_PASS)
                if [ "${'$'}remote_no_web" = "1" ]; then
                    panel_enabled="0"
                fi
                remote_cmd=""
                is_docker="0"
                if [ "${'$'}svc" = "systemd_active" ] && command -v systemctl >/dev/null 2>&1; then
                    remote_cmd=$(systemctl show "${'$'}unit" -p ExecStart --value 2>/dev/null || true)
                elif command -v docker >/dev/null 2>&1 && docker inspect "${'$'}ctr" >/dev/null 2>&1; then
                    is_docker="1"
                    remote_cmd=$(docker inspect --format '{{range .Config.Cmd}}{{printf "%s " .}}{{end}}' "${'$'}ctr" 2>/dev/null || true)
                elif command -v systemctl >/dev/null 2>&1; then
                    remote_cmd=$(systemctl show "${'$'}unit" -p ExecStart --value 2>/dev/null || true)
                fi
                if printf '%s\n' "${'$'}remote_cmd" | grep -Eq '(^|[[:space:]])--no-web([[:space:]]|$)'; then
                    panel_enabled="0"
                fi
                remote_peer=$(printf '%s\n' "${'$'}remote_cmd" | grep -oE -- '--listen[= ][^ ;]+' | tail -n1 | sed -E 's/.*://' || true)
                remote_web_port=$(printf '%s\n' "${'$'}remote_cmd" | grep -oE -- '--web-port[= ][0-9]+' | tail -n1 | grep -oE '[0-9]+$' || true)
                remote_main_pass=""
                if [ -f "${'$'}conf_dir/deploy-overrides.json" ]; then
                    remote_main_pass=$(sed -nE 's/.*"main_password"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "${'$'}conf_dir/deploy-overrides.json" | head -n1 || true)
                fi
                eff_probe="${'$'}remote_secret"
                if [ -z "${'$'}eff_probe" ]; then
                    eff_probe='$probe'
                fi
                eff_web_port="$webPort"
                if [ -n "${'$'}remote_web_port" ] && [ "${'$'}remote_web_port" -gt 0 ] 2>/dev/null; then
                    eff_web_port="${'$'}remote_web_port"
                fi
                if [ "${'$'}svc" != "inactive" ] && [ "${'$'}panel_enabled" = "1" ] && [ "${'$'}eff_web_port" -gt 0 ]; then
                    for scheme in https http; do
                        code=$(curl -k -sS --noproxy '*' -o /dev/null -w '%{http_code}' \
                            --connect-timeout 1 --max-time 2 \
                            "${'$'}scheme://127.0.0.1:${'$'}eff_web_port/${'$'}eff_probe" 2>/dev/null || true)
                        case "${'$'}code" in
                            2??|3??|401|403) panel="yes"; break ;;
                        esac
                    done
                fi
                b64() { printf '%s' "${'$'}1" | base64 | tr -d '\n'; }
                load1=$(awk '{print $1}' /proc/loadavg 2>/dev/null || echo "")
                cores=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo "1")
                mem_tot=$(awk '/^MemTotal:/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo "0")
                mem_avail=$(awk '/^MemAvailable:/ {printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo "0")
                mem_used=$((mem_tot - mem_avail))
                if [ "${'$'}mem_used" -lt 0 ]; then mem_used=0; fi
                disk_line=$(df -Pm / 2>/dev/null | awk 'NR==2 {print $2 "|" $3 "|" $4}')
                up_sec=$(awk '{printf "%d", $1}' /proc/uptime 2>/dev/null || echo "0")
                net_line=$(awk 'NR>2 && $1 !~ /^lo:/ {rx+=$2; tx+=$10} END {printf "%.0f|%.0f", rx, tx}' /proc/net/dev 2>/dev/null || echo "0|0")
                tls_exp=""
                for cert in /etc/letsencrypt/live/*/fullchain.pem "${'$'}conf_dir"/*.crt "${'$'}conf_dir"/*.pem /etc/csqtt/*.crt /etc/csqtt/*.pem; do
                    if [ -f "${'$'}cert" ] && command -v openssl >/dev/null 2>&1; then
                        dt=$(openssl x509 -enddate -noout -in "${'$'}cert" 2>/dev/null | sed 's/^notAfter=//' || true)
                        if [ -n "${'$'}dt" ]; then tls_exp="${'$'}dt"; break; fi
                    fi
                done
                echo "RESULT|${'$'}arch|${'$'}svc|${'$'}ver|${'$'}panel|${'$'}load1|${'$'}cores|${'$'}mem_used|${'$'}mem_tot|${'$'}disk_line|${'$'}up_sec|${'$'}net_line|${'$'}tls_exp|${'$'}panel_enabled|$(b64 "${'$'}remote_secret")|$(b64 "${'$'}remote_web_user")|$(b64 "${'$'}remote_web_pass")|$(b64 "${'$'}remote_main_pass")|${'$'}remote_peer|${'$'}remote_web_port|${'$'}is_docker"
            """.trimIndent()
            val helper = SshHelper(ssh, pass)
            val res = helper.execResult("bash -c " + shellQuote(script), INSPECT_TIMEOUT_MS)
            if (res.exitStatus != 0) {
                val detail = res.output.trim().lineSequence().lastOrNull { it.isNotBlank() }?.take(200)
                return@withContext failure(
                    if (detail.isNullOrBlank()) "VPS не ответил за ${INSPECT_TIMEOUT_MS / 1000} с"
                    else "Не удалось проверить VPS (код ${res.exitStatus}: $detail)",
                )
            }
            val match = res.output.lineSequence().map(String::trim).firstOrNull { it.startsWith("RESULT|") }
                ?: return@withContext failure("VPS вернул неожиданный ответ")
            val parts = match.split("|")
            val arch = parts.getOrNull(1).orEmpty().ifBlank { "unknown" }
            val svc = parts.getOrNull(2).orEmpty().ifBlank { "unknown" }
            val ver = parts.getOrNull(3).orEmpty().ifBlank { "не определена" }
            val panel = parts.getOrNull(4) == "yes"
            val load1 = parts.getOrNull(5).orEmpty()
            val cores = parts.getOrNull(6)?.toIntOrNull() ?: 0
            val memUsedMb = parts.getOrNull(7)?.toIntOrNull() ?: 0
            val memTotalMb = parts.getOrNull(8)?.toIntOrNull() ?: 0
            val diskTotalMb = parts.getOrNull(9)?.toIntOrNull() ?: 0
            val diskUsedMb = parts.getOrNull(10)?.toIntOrNull() ?: 0
            val diskFreeMb = parts.getOrNull(11)?.toIntOrNull() ?: 0
            val uptimeSec = parts.getOrNull(12)?.toLongOrNull() ?: 0L
            val netRxBytes = parts.getOrNull(13)?.toDoubleOrNull()?.toLong() ?: 0L
            val netTxBytes = parts.getOrNull(14)?.toDoubleOrNull()?.toLong() ?: 0L
            val tlsExpiry = parts.getOrNull(15).orEmpty()
            val panelEnabled = parts.getOrNull(16) != "0"
            fun decodeB64(raw: String?): String = raw?.takeIf { it.isNotBlank() }?.let {
                runCatching { String(Base64.decode(it, Base64.DEFAULT), Charsets.UTF_8) }.getOrNull()
            }.orEmpty()
            val remoteSecretPath = decodeB64(parts.getOrNull(17)).trim()
            val remoteWebUser = decodeB64(parts.getOrNull(18)).trim()
            val remoteWebPass = decodeB64(parts.getOrNull(19)).trim()
            val remoteMainPass = decodeB64(parts.getOrNull(20)).trim()
            val remotePeerPort = parts.getOrNull(21)?.toIntOrNull() ?: 0
            val remoteWebPort = parts.getOrNull(22)?.toIntOrNull() ?: 0
            val remoteDocker = parts.getOrNull(23) == "1"
            val statusText = when (svc) {
                "systemd_active" -> "Служба systemd активна"
                "docker_active" -> "Docker-контейнер активен"
                "process_running" -> "Процесс csqttr запущен"
                else -> "Служба не запущена"
            }
            emitLog("success", "VPS: $statusText (арх: $arch, вер: $ver)")
            mapOf(
                "checkedAtMs" to System.currentTimeMillis(),
                "isSuccess" to true,
                "arch" to arch,
                "serviceStatus" to svc,
                "installedVersion" to ver,
                "message" to statusText,
                "panelAvailable" to panel,
                "panelEnabled" to panelEnabled,
                "remoteSecretPath" to remoteSecretPath,
                "remoteWebUser" to remoteWebUser,
                "remoteWebPass" to remoteWebPass,
                "remoteMainPass" to remoteMainPass,
                "remotePeerPort" to remotePeerPort,
                "remoteWebPort" to remoteWebPort,
                "remoteDocker" to remoteDocker,
                "rttMs" to rttMs,
                "cpuLoad" to load1,
                "cpuCores" to cores,
                "memUsedMb" to memUsedMb,
                "memTotalMb" to memTotalMb,
                "diskUsedMb" to diskUsedMb,
                "diskFreeMb" to diskFreeMb,
                "diskTotalMb" to diskTotalMb,
                "uptimeSec" to uptimeSec,
                "netRxBytes" to netRxBytes,
                "netTxBytes" to netTxBytes,
                "tlsExpiry" to tlsExpiry,
            )
        } catch (e: Exception) {
            failure(friendlyError(e.message))
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun checkServerInventory(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Map<String, Any?> = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        var script: File? = null
        try {
            emitLog("info", "Проверка сервера $host:$port")
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            script = File(context.cacheDir, "csqtt-check-${System.nanoTime()}.sh")
            context.assets.open("deploy.sh").use { input -> FileOutputStream(script).use { output -> input.copyTo(output) } }
            normalizeUnixScript(script)
            helper.upload(script, "/tmp/deploy.sh")
            val res = helper.execResult(rootCommand("bash /tmp/deploy.sh inventory", pass), SERVER_CHECK_TIMEOUT_MS)
            val parsed = parseInventoryMap(res.output)
            if (res.exitStatus != 0 || parsed == null) {
                val detail = deployFailureDetail(res.output)
                throw IOException(detail ?: "Проверка сервера не удалась (код ${res.exitStatus})")
            }
            emitLog("success", "Проверка сервера завершена")
            parsed
        } catch (e: Exception) {
            throw IOException(friendlyError(e.message), e)
        } finally {
            runCatching { ssh?.disconnect() }
            script?.delete()
        }
    }

    private fun parseInventoryMap(output: String): Map<String, Any?>? {
        val servers = mutableListOf<Map<String, Any?>>()
        val busy = mutableListOf<Map<String, Any?>>()
        var finished = false
        for (raw in output.lineSequence()) {
            val line = raw.trim()
            if (!line.startsWith("CSQTT_INV|")) continue
            val parts = line.split('|')
            val fields = parts.drop(2).mapNotNull { part ->
                part.indexOf('=').takeIf { it > 0 }?.let { part.substring(0, it) to part.substring(it + 1) }
            }.toMap()
            when (parts.getOrNull(1)) {
                "end" -> finished = true
                "server" -> {
                    val place = fields["place"].orEmpty()
                    if (place !in setOf("standard", "side", "panel", "other", "leftover")) continue
                    servers += mapOf(
                        "place" to place,
                        "runtime" to fields["runtime"].orEmpty(),
                        "state" to fields["state"].orEmpty(),
                        "version" to fields["version"]?.takeIf { it.isNotBlank() && it != "?" },
                        "peerPort" to fields["peer"]?.toIntOrNull(),
                        "webPort" to fields["web"]?.toIntOrNull(),
                        "name" to fields["name"].orEmpty(),
                    )
                }
                "busy" -> {
                    val port = fields["port"]?.toIntOrNull() ?: continue
                    busy += mapOf(
                        "proto" to fields["proto"].orEmpty(),
                        "port" to port,
                        "holder" to fields["by"].orEmpty(),
                    )
                }
            }
        }
        return if (finished) mapOf("servers" to servers, "busy" to busy) else null
    }

    fun startDeploy(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        mainPass: String,
        webLogin: String,
        webPass: String,
        peerPort: Int,
        webPort: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
        installInDocker: Boolean,
        secretPath: String,
        mode: String, // "install" | "update" | "reinstall"
        instance: String, // "main" | "side"
        seedWebEnv: Boolean,
        seedDeployOverrides: Boolean,
        enableWebPanel: Boolean,
        onComplete: (Boolean, String, String) -> Unit,
    ) {
        init(context)
        if (isDeploying) {
            onComplete(false, "Уже выполняется установка", "")
            return
        }
        beginDeploy("Подключение...")
        activeJob = scope.launch {
            var ssh: SSHClient? = null
            var tempDir: File? = null
            try {
                emitLog("info", "Подключение к VPS $host:$port по SSH")
                val initial = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
                ssh = initial
                activeSession = initial
                val helper = SshHelper(initial, pass) { stage ->
                    emitLog("info", "Повторное SSH-подключение: $stage")
                    createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate).also { ssh = it }
                }
                emitLog("success", "SSH-соединение установлено")

                val archRes = helper.execResult("uname -m", 10_000L)
                if (archRes.exitStatus != 0) {
                    throw IOException("Не удалось определить архитектуру VPS")
                }
                val (assetName, archLabel) = assetNameForMachine(archRes.output)
                emitLog("info", "Архитектура VPS: $archLabel")
                updateProgress(0.05, "Подготовка файлов...")

                val workDir = File(context.cacheDir, "deploy-${System.nanoTime()}").apply { mkdirs() }
                tempDir = workDir
                fun extract(name: String): File {
                    val out = File(workDir, name)
                    context.assets.open(name).use { input -> FileOutputStream(out).use { output -> input.copyTo(output) } }
                    if (!out.isFile || out.length() == 0L) throw IOException("Отсутствует asset $name")
                    return out
                }
                val scriptFile = extract("deploy.sh")
                normalizeUnixScript(scriptFile)
                val serverFile = extract(assetName)

                val preserveWebEnv = mode == "update" && !seedWebEnv
                val preserveOverrides = mode == "update" && !seedDeployOverrides
                val envFile = if (preserveWebEnv) null else File(workDir, "csqtt.env").apply {
                    writeText(
                        buildString {
                            if (enableWebPanel) {
                                appendLine("CSQTT_WEB_USER=${deployEnvironmentValue(webLogin, installInDocker)}")
                                appendLine("CSQTT_WEB_PASS=${deployEnvironmentValue(webPass, installInDocker)}")
                                appendLine("CSQTT_PUBLIC_IP=${deployEnvironmentValue(host.trim(), installInDocker)}")
                                if (secretPath.isNotBlank()) {
                                    appendLine("CSQTT_WEB_SECRET_PATH=${deployEnvironmentValue(secretPath.trim(), installInDocker)}")
                                }
                            } else {
                                appendLine("CSQTT_NO_WEB=1")
                                appendLine("CSQTT_PUBLIC_IP=${deployEnvironmentValue(host.trim(), installInDocker)}")
                            }
                        },
                    )
                }
                val overridesFile = if (preserveOverrides) null else File(workDir, "csqtt-deploy.json").apply {
                    writeText(JSONObject().put("main_password", mainPass).toString())
                }

                updateProgress(0.06, "Подготовка сервера...")
                helper.upload(scriptFile, "/tmp/deploy.sh")

                if (mode == "reinstall") {
                    updateProgress(0.07, "Очистка сервера...")
                    emitLog("info", "Очистка csqttr и конфигурации на VPS")
                    val purgeRes = helper.execResult(
                        rootCommand("env CSQTT_PEER_PORT=$peerPort CSQTT_SSH_PORT=$port CSQTT_WEB_PORT=$webPort bash /tmp/deploy.sh purge", pass),
                        CMD_TIMEOUT_MS,
                        streamProgress = true,
                    )
                    if (purgeRes.exitStatus != 0) {
                        throw IOException("Очистка сервера завершилась ошибкой (код ${purgeRes.exitStatus})")
                    }
                    emitLog("success", "Сервер очищен, начинается чистая установка")
                }

                updateProgress(0.10, "Загрузка нового сервера...")
                helper.upload(serverFile, "/tmp/.csqtt-upload-server", emitProgress = true)
                envFile?.let { helper.upload(it, "/tmp/.csqtt-upload-web.env") }
                overridesFile?.let { helper.upload(it, "/tmp/.csqtt-upload-overrides.json") }

                val scriptAction = if (mode == "update") "update" else "install"
                val secretEnv = if (enableWebPanel && secretPath.isNotBlank() && mode != "update") {
                    "CSQTT_WEB_SECRET_PATH=${deployEnvironmentValue(secretPath.trim(), false)} "
                } else {
                    ""
                }
                val noWebEnv = if (!enableWebPanel && mode != "update") "CSQTT_NO_WEB=1 " else ""
                val deployMode = if (installInDocker) "docker" else "systemd"
                val deployEnv = "env ${noWebEnv}${secretEnv}CSQTT_PEER_PORT=$peerPort CSQTT_SSH_PORT=$port CSQTT_WEB_PORT=$webPort " +
                    "CSQTT_PUBLIC_IP=${host.trim()} CSQTT_DEPLOY_MODE=$deployMode CSQTT_INSTANCE=$instance"

                updateProgress(0.20, if (mode == "update") "Установка обновления..." else "Установка нового сервера...")
                val deployRes = helper.execResult(
                    rootCommand("$deployEnv bash /tmp/deploy.sh $scriptAction", pass),
                    CMD_TIMEOUT_MS,
                    streamProgress = true,
                )
                if (deployRes.exitStatus == 0 && deployRes.output.lineSequence().any { it.trim() == "CSQTT_DEPLOY_OK" }) {
                    emitLog("success", "Операция завершена · сервер csqttr активен")
                    finishDeploy("success", "")
                    mainHandler.post { onComplete(true, "success", "") }
                } else {
                    val hint = deployFailureHint(deployRes.output)
                    val msg = deployFailureMessage(deployRes.exitStatus, deployRes.output)
                    emitLog("error", msg)
                    finishDeploy(msg, hint)
                    mainHandler.post { onComplete(false, msg, hint) }
                }
            } catch (_: CancellationException) {
                emitLog("error", "Установка отменена пользователем")
                finishDeploy("Установка отменена", "")
                mainHandler.post { onComplete(false, "Установка отменена", "") }
            } catch (e: Exception) {
                val friendly = friendlyError(e.message)
                writeError("Deploy error: ${e.message}")
                emitLog("error", friendly)
                finishDeploy(friendly, "")
                mainHandler.post { onComplete(false, friendly, "") }
            } finally {
                runCatching { ssh?.disconnect() }
                activeSession = null
                runCatching { tempDir?.deleteRecursively() }
            }
        }
    }

    fun startUninstall(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        peerPort: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
        instance: String,
        onComplete: (Boolean, String) -> Unit,
    ) {
        init(context)
        if (isDeploying) {
            onComplete(false, "Уже выполняется операция на сервере")
            return
        }
        beginDeploy("Подключение...")
        activeJob = scope.launch {
            var ssh: SSHClient? = null
            var script: File? = null
            try {
                emitLog("info", "Подключение к VPS $host:$port для удаления")
                ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
                activeSession = ssh
                val helper = SshHelper(ssh, pass)
                emitLog("success", "SSH-соединение установлено")
                updateProgress(0.15, "Подготовка штатного удаления...")
                script = File(context.cacheDir, "csqtt-uninstall-${System.nanoTime()}.sh")
                context.assets.open("deploy.sh").use { input -> FileOutputStream(script).use { output -> input.copyTo(output) } }
                normalizeUnixScript(script)
                helper.upload(script, "/tmp/deploy.sh")

                updateProgress(0.30, "Удаление через deploy.sh...")
                val res = helper.execResult(
                    rootCommand("env CSQTT_PEER_PORT=$peerPort CSQTT_SSH_PORT=$port CSQTT_INSTANCE=$instance bash /tmp/deploy.sh uninstall", pass),
                    UNINSTALL_TIMEOUT_MS,
                    streamProgress = true,
                )
                if (res.exitStatus == 0 && res.output.lineSequence().any { it.trim() == "CSQTT_UNINSTALL_OK" }) {
                    updateProgress(1.0, "Готово!")
                    emitLog("success", "Удаление csqttr завершено")
                    finishDeploy("success", "")
                    mainHandler.post { onComplete(true, "success") }
                } else {
                    val detail = deployFailureDetail(res.output)
                    val msg = detail?.let { "Удаление не завершено: $it" } ?: "Удаление не завершено"
                    emitLog("error", msg)
                    finishDeploy(msg, "")
                    mainHandler.post { onComplete(false, msg) }
                }
            } catch (_: CancellationException) {
                emitLog("error", "Удаление отменено пользователем")
                finishDeploy("Удаление отменено", "")
                mainHandler.post { onComplete(false, "Удаление отменено") }
            } catch (e: Exception) {
                val friendly = friendlyError(e.message)
                emitLog("error", friendly)
                finishDeploy(friendly, "")
                mainHandler.post { onComplete(false, friendly) }
            } finally {
                runCatching { ssh?.disconnect() }
                activeSession = null
                script?.delete()
            }
        }
    }

    suspend fun readPanelCredentials(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Map<String, String>? = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val script = """
                if [ -f /etc/csqtt/csqtt.env ]; then
                    cat /etc/csqtt/csqtt.env
                elif [ -f /etc/csqtt25/csqtt.env ]; then
                    cat /etc/csqtt25/csqtt.env
                elif command -v docker >/dev/null 2>&1; then
                    for ctr in csqtt csqtt25; do
                        if docker inspect "${'$'}ctr" >/dev/null 2>&1; then
                            docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "${'$'}ctr" 2>/dev/null || true
                            break
                        fi
                    done
                fi
            """.trimIndent()
            val helper = SshHelper(ssh, pass)
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), INSPECT_TIMEOUT_MS)
            if (res.exitStatus != 0) return@withContext null
            val lines = res.output.lineSequence().map(String::trim)
            val u = lines.firstOrNull { it.startsWith("CSQTT_WEB_USER=") }?.substringAfter("CSQTT_WEB_USER=")?.takeIf { it.isNotBlank() }
            val p = lines.firstOrNull { it.startsWith("CSQTT_WEB_PASS=") }?.substringAfter("CSQTT_WEB_PASS=")?.takeIf { it.isNotBlank() }
            if (u != null && p != null) mapOf("webUser" to u, "webPass" to p) else null
        } catch (_: Exception) {
            null
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun controlService(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        action: String, // "start" | "stop" | "restart"
        isDocker: Boolean,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        init(context)
        val safeAction = when (action) {
            "start", "stop", "restart" -> action
            else -> return@withContext false to "Неизвестная команда: $action"
        }
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            val script = """
                if ${if (isDocker) "true" else "false"} || (command -v docker >/dev/null 2>&1 && docker inspect csqtt >/dev/null 2>&1); then
                    docker $safeAction csqtt
                else
                    systemctl $safeAction csqtt
                fi
            """.trimIndent()
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), 25_000L)
            if (res.exitStatus == 0) {
                val msg = when (safeAction) {
                    "start" -> "Служба csqttr запущена на VPS"
                    "stop" -> "Служба csqttr остановлена на VPS"
                    else -> "Служба csqttr перезапущена на VPS"
                }
                emitLog("success", msg)
                true to msg
            } else {
                val msg = "Ошибка команды $safeAction (код ${res.exitStatus})"
                emitLog("error", msg)
                false to msg
            }
        } catch (e: Exception) {
            val friendly = friendlyError(e.message)
            emitLog("error", "Служба ($safeAction): $friendly")
            false to friendly
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun fetchServiceLogs(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        lines: Int,
        source: String, // "service" | "install"
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        init(context)
        val count = lines.coerceIn(20, 400)
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            val script = if (source == "install") {
                """
                    if [ -f /var/log/csqtt-install.log ]; then
                        tail -n $count /var/log/csqtt-install.log
                    else
                        echo "(лог установки отсутствует)"
                    fi
                """.trimIndent()
            } else {
                """
                    if command -v docker >/dev/null 2>&1 && docker inspect csqtt >/dev/null 2>&1; then
                        docker logs --tail $count csqtt 2>&1
                    elif command -v journalctl >/dev/null 2>&1; then
                        journalctl -u csqtt -n $count --no-pager -o short-iso 2>&1
                    else
                        echo "(journalctl / docker недоступны)"
                    fi
                """.trimIndent()
            }
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), 25_000L)
            if (res.exitStatus == 0) {
                true to res.output.trimEnd()
            } else {
                false to (res.output.trim().ifBlank { "Код ошибки: ${res.exitStatus}" })
            }
        } catch (e: Exception) {
            false to friendlyError(e.message)
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun checkPorts(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        peerPort: Int,
        webPort: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Map<String, Any?> = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            val script = """
                ss_out=$(ss -tulnp 2>/dev/null || netstat -tulnp 2>/dev/null || true)
                probe_port() {
                    local p="$1"
                    local hits=$(printf '%s\n' "${'$'}ss_out" | grep -E ":${'$'}{p}([[:space:]]|$)" | head -n 4 || true)
                    if [ -z "${'$'}hits" ]; then
                        echo "PORT|${'$'}p|free|"
                    else
                        local holder=$(printf '%s' "${'$'}hits" | sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | sort -u | paste -sd, -)
                        local protos=$(printf '%s\n' "${'$'}hits" | awk '{print $1}' | sort -u | paste -sd, -)
                        echo "PORT|${'$'}p|busy|${'$'}protos|${'$'}holder"
                    fi
                }
                probe_port $peerPort
                probe_port $webPort
                probe_port 80
                fw="none"
                if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "active"; then
                    fw="ufw active"
                elif command -v iptables >/dev/null 2>&1 && iptables -S INPUT 2>/dev/null | grep -qE "DROP|REJECT"; then
                    fw="iptables rules"
                fi
                echo "FW|${'$'}fw"
            """.trimIndent()
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), 20_000L)
            if (res.exitStatus != 0) {
                return@withContext mapOf("isSuccess" to false, "message" to "Ошибка проверки портов (${res.exitStatus})")
            }
            val entries = mutableListOf<Map<String, Any?>>()
            var fw = ""
            for (line in res.output.lineSequence().map(String::trim)) {
                if (line.startsWith("PORT|")) {
                    val p = line.split("|")
                    entries += mapOf(
                        "port" to (p.getOrNull(1)?.toIntOrNull() ?: 0),
                        "busy" to (p.getOrNull(2) == "busy"),
                        "protos" to p.getOrNull(3).orEmpty(),
                        "holder" to p.getOrNull(4).orEmpty(),
                    )
                } else if (line.startsWith("FW|")) {
                    fw = line.substringAfter("FW|")
                }
            }
            mapOf("isSuccess" to true, "ports" to entries, "firewall" to fw)
        } catch (e: Exception) {
            mapOf("isSuccess" to false, "message" to friendlyError(e.message))
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun renewTlsCert(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            val script = """
                if [ -x /usr/local/lib/csqtt-letsencrypt-renew.sh ]; then
                    /usr/local/lib/csqtt-letsencrypt-renew.sh 2>&1
                elif command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files csqtt-letsencrypt.service >/dev/null 2>&1; then
                    systemctl start csqtt-letsencrypt.service 2>&1
                elif command -v certbot >/dev/null 2>&1; then
                    certbot renew --non-interactive 2>&1
                else
                    echo "На VPS не найден Let's Encrypt / certbot"
                    exit 2
                fi
            """.trimIndent()
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), 90_000L)
            if (res.exitStatus == 0) {
                emitLog("success", "Проверка/обновление TLS-сертификата на VPS завершено")
                true to (res.output.trim().lineSequence().lastOrNull { it.isNotBlank() } ?: "TLS-сертификат обновлён")
            } else {
                val detail = res.output.trim().lineSequence().lastOrNull { it.isNotBlank() } ?: "Код ошибки: ${res.exitStatus}"
                emitLog("error", "TLS: $detail")
                false to detail
            }
        } catch (e: Exception) {
            false to friendlyError(e.message)
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun exportServerBackup(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, ByteArray?> = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            val script = """
                if [ -d /etc/csqtt ]; then
                    tar -czf - -C /etc csqtt 2>/dev/null | base64 -w 0
                elif [ -d /etc/csqtt25 ]; then
                    tar -czf - -C /etc csqtt25 2>/dev/null | base64 -w 0
                else
                    exit 2
                fi
            """.trimIndent()
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), 60_000L)
            if (res.exitStatus != 0) return@withContext false to null
            val b64 = res.output.replace(Regex("\\s+"), "")
            if (b64.isBlank()) return@withContext false to null
            val bytes = Base64.decode(b64, Base64.DEFAULT)
            true to bytes
        } catch (_: Exception) {
            false to null
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun restoreServerBackup(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        backupBytes: ByteArray,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        init(context)
        if (backupBytes.isEmpty() || backupBytes.size > 20 * 1024 * 1024) {
            return@withContext false to "Некорректный размер файла бэкапа"
        }
        var ssh: SSHClient? = null
        var tempFile: File? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            tempFile = File(context.cacheDir, "csqtt-restore-${System.nanoTime()}.tar.gz").apply {
                writeBytes(backupBytes)
            }
            helper.upload(tempFile, "/tmp/.csqtt-restore.tar.gz")
            val script = """
                set -eu
                list=$(tar -tzf /tmp/.csqtt-restore.tar.gz | head -n 5 || true)
                if ! printf '%s\n' "${'$'}list" | grep -qE '^csqtt(25)?/'; then
                    rm -f /tmp/.csqtt-restore.tar.gz
                    echo 'INVALID_ARCHIVE'
                    exit 2
                fi
                tar -xzf /tmp/.csqtt-restore.tar.gz -C /etc
                rm -f /tmp/.csqtt-restore.tar.gz
                if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files csqtt.service >/dev/null 2>&1; then
                    systemctl restart csqtt || true
                elif command -v docker >/dev/null 2>&1 && docker inspect csqtt >/dev/null 2>&1; then
                    docker restart csqtt || true
                fi
                echo 'RESTORE_OK'
            """.trimIndent()
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), 60_000L)
            if (res.output.contains("RESTORE_OK")) {
                emitLog("success", "Конфигурация сервера восстановлена из бэкапа")
                true to "Бэкап восстановлен, служба перезапущена"
            } else if (res.output.contains("INVALID_ARCHIVE")) {
                false to "Архив не является бэкапом csqttr (/etc/csqtt)"
            } else {
                false to "Ошибка восстановления (код ${res.exitStatus})"
            }
        } catch (e: Exception) {
            false to friendlyError(e.message)
        } finally {
            runCatching { ssh?.disconnect() }
            runCatching { tempFile?.delete() }
        }
    }

    suspend fun restartService(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        isDocker: Boolean,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        init(context)
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val helper = SshHelper(ssh, pass)
            val cmd = if (isDocker) "docker restart csqtt" else "systemctl restart csqtt"
            val res = helper.execResult(rootCommand(cmd, pass), 20_000L)
            if (res.exitStatus == 0) {
                emitLog("success", "Служба csqttr перезапущена на VPS")
                true to "Служба сервера успешно перезапущена"
            } else {
                val msg = "Код ошибки перезапуска: ${res.exitStatus}"
                emitLog("error", msg)
                false to msg
            }
        } catch (e: Exception) {
            val friendly = friendlyError(e.message)
            emitLog("error", "Перезапуск: $friendly")
            false to friendly
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }

    suspend fun changeWebSecretPath(
        context: Context,
        host: String,
        user: String,
        pass: String,
        port: Int,
        webPort: Int,
        newSecretPath: String,
        privateKey: String,
        keyPassphrase: String,
        certificate: String,
    ): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        init(context)
        val secretPath = newSecretPath.trim().trimStart('/')
        if (secretPath.isBlank()) return@withContext false to "Пустой секретный путь"
        if (webPort !in 1..65535) return@withContext false to "Некорректный web-порт: $webPort"
        var ssh: SSHClient? = null
        try {
            ssh = createSshClient(context, host, user, pass, port, privateKey, keyPassphrase, certificate)
            val escaped = secretPath.replace("'", "'\"'\"'")
            val script = """
                set -u
                NEW_PATH='$escaped'
                WEB_PORT=$webPort

                extract_web_port_systemd() {
                    local unit="${'$'}1" line
                    line=${'$'}(systemctl show "${'$'}unit" -p ExecStart --value 2>/dev/null || true)
                    printf '%s' "${'$'}line" | sed -n 's/.*--web-port[= ]\([0-9][0-9]*\).*/\1/p' | head -n1
                }

                extract_web_port_docker() {
                    local cname="${'$'}1" prev="" arg
                    while IFS= read -r arg; do
                        if [ "${'$'}prev" = "--web-port" ]; then
                            printf '%s' "${'$'}arg"
                            return 0
                        fi
                        case "${'$'}arg" in
                            --web-port=*) printf '%s' "${'$'}{arg#--web-port=}"; return 0 ;;
                        esac
                        prev="${'$'}arg"
                    done < <(docker inspect --format '{{range .Config.Cmd}}{{println .}}{{end}}' "${'$'}cname" 2>/dev/null || true)
                }

                instance=""
                runtime=""
                probe_port=""
                candidates="csqtt csqtt25"
                if [ "${'$'}WEB_PORT" = "46102" ]; then
                    candidates="csqtt25 csqtt"
                fi

                for cand in ${'$'}candidates; do
                    cand_rt=""
                    cand_port=""
                    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet "${'$'}cand" 2>/dev/null; then
                        cand_rt=systemd
                        cand_port=${'$'}(extract_web_port_systemd "${'$'}cand")
                    elif command -v docker >/dev/null 2>&1 && [ "${'$'}(docker inspect --format '{{.State.Running}}' "${'$'}cand" 2>/dev/null || true)" = "true" ]; then
                        cand_rt=docker
                        cand_port=${'$'}(extract_web_port_docker "${'$'}cand")
                    fi
                    if [ -n "${'$'}cand_rt" ]; then
                        if [ -n "${'$'}cand_port" ] && [ "${'$'}cand_port" = "${'$'}WEB_PORT" ]; then
                            instance="${'$'}cand"
                            runtime="${'$'}cand_rt"
                            probe_port="${'$'}cand_port"
                            break
                        fi
                        if [ -z "${'$'}instance" ]; then
                            instance="${'$'}cand"
                            runtime="${'$'}cand_rt"
                            probe_port="${'$'}cand_port"
                        fi
                    fi
                done

                if [ -z "${'$'}runtime" ] || [ -z "${'$'}instance" ]; then
                    echo 'CSQTT_SECRET_PATH_ERROR|service_not_running'
                    exit 3
                fi

                if [ "${'$'}instance" = "csqtt25" ]; then
                    CONF_DIR=/etc/csqtt25
                    IMG_CONF=/srv/csqtt25
                    RUNTIME_DIR=/run/csqtt25
                    IFACE=csqtt25
                else
                    CONF_DIR=/etc/csqtt
                    IMG_CONF=/etc/csqtt
                    RUNTIME_DIR=/run/csqtt
                    IFACE=csqtt1
                fi
                ENV_FILE="${'$'}CONF_DIR/csqtt.env"
                BACKUP="${'$'}CONF_DIR/.csqtt-env-secret-path.bak"
                case "${'$'}probe_port" in
                    ''|*[!0-9]*) probe_port="${'$'}WEB_PORT" ;;
                esac

                [ -f "${'$'}ENV_FILE" ] || { echo 'CSQTT_SECRET_PATH_ERROR|env_missing'; exit 2; }
                cp -a "${'$'}ENV_FILE" "${'$'}BACKUP" || { echo 'CSQTT_SECRET_PATH_ERROR|env_missing'; exit 2; }

                DOCKER_IMAGE=""
                DOCKER_ARGS=()
                if [ "${'$'}runtime" = "docker" ]; then
                    DOCKER_IMAGE=${'$'}(docker inspect --format '{{.Config.Image}}' "${'$'}instance" 2>/dev/null || true)
                    insp_conf=${'$'}(docker inspect --format "{{range .Mounts}}{{if eq .Source \"${'$'}CONF_DIR\"}}{{.Destination}}{{end}}{{end}}" "${'$'}instance" 2>/dev/null || true)
                    if [ -n "${'$'}insp_conf" ]; then
                        IMG_CONF="${'$'}insp_conf"
                    fi
                    mapfile -t DOCKER_ARGS < <(docker inspect --format '{{range .Config.Cmd}}{{println .}}{{end}}' "${'$'}instance" 2>/dev/null || true)
                    if [ -z "${'$'}DOCKER_IMAGE" ] || [ "${'$'}{#DOCKER_ARGS[@]}" -eq 0 ]; then
                        rm -f "${'$'}BACKUP"
                        echo 'CSQTT_SECRET_PATH_ERROR|restart_failed'
                        exit 1
                    fi
                fi

                recreate_docker() {
                    mkdir -p "${'$'}RUNTIME_DIR"
                    docker stop -t 5 "${'$'}instance" >/dev/null 2>&1 || true
                    docker rm -f "${'$'}instance" >/dev/null 2>&1 || true
                    local k=0
                    while [ "${'$'}k" -lt 15 ]; do
                        ip link show "${'$'}IFACE" >/dev/null 2>&1 || break
                        k=${'$'}((k + 1))
                        sleep 0.2
                    done
                    if ip link show "${'$'}IFACE" >/dev/null 2>&1; then
                        ip link del "${'$'}IFACE" >/dev/null 2>&1 || true
                        sleep 0.2
                    fi
                    local xt_args=()
                    if [ -e /run/xtables.lock ]; then
                        xt_args=(--mount "type=bind,src=/run/xtables.lock,dst=/run/xtables.lock")
                    fi
                    docker run -d \
                        --name "${'$'}instance" \
                        --label com.csqtt.managed=true \
                        --label com.csqtt.component=server \
                        --restart unless-stopped \
                        --network host \
                        --cap-drop ALL \
                        --cap-add NET_ADMIN \
                        --cap-add NET_RAW \
                        --device /dev/net/tun:/dev/net/tun \
                        --security-opt seccomp=unconfined \
                        --stop-timeout 5 \
                        --ulimit nofile=65535:65535 \
                        --env-file "${'$'}ENV_FILE" \
                        --env CSQTT_SERVICE_MANAGER=docker \
                        --volume "${'$'}CONF_DIR:${'$'}IMG_CONF" \
                        --mount "type=bind,src=${'$'}RUNTIME_DIR,dst=${'$'}RUNTIME_DIR" \
                        "${'$'}{xt_args[@]}" \
                        "${'$'}DOCKER_IMAGE" \
                        "${'$'}{DOCKER_ARGS[@]}" >/dev/null 2>&1
                }

                rollback_env() {
                    cp -a "${'$'}BACKUP" "${'$'}ENV_FILE" 2>/dev/null || true
                    rm -f "${'$'}BACKUP"
                    if [ "${'$'}runtime" = "systemd" ]; then
                        systemctl reset-failed "${'$'}instance" >/dev/null 2>&1 || true
                        systemctl restart "${'$'}instance" >/dev/null 2>&1 || true
                    else
                        recreate_docker || true
                    fi
                }

                tmp=${'$'}(mktemp) || { rm -f "${'$'}BACKUP"; echo 'CSQTT_SECRET_PATH_ERROR|restart_failed'; exit 1; }
                grep -v -E '^[[:space:]]*(export[[:space:]]+)?CSQTT_WEB_SECRET_PATH=' "${'$'}ENV_FILE" > "${'$'}tmp" || true
                printf 'CSQTT_WEB_SECRET_PATH=%s\n' "${'$'}NEW_PATH" >> "${'$'}tmp"
                chmod 600 "${'$'}tmp"
                if ! mv "${'$'}tmp" "${'$'}ENV_FILE"; then
                    rm -f "${'$'}tmp" "${'$'}BACKUP"
                    echo 'CSQTT_SECRET_PATH_ERROR|restart_failed'
                    exit 1
                fi

                restart_ok=1
                if [ "${'$'}runtime" = "systemd" ]; then
                    systemctl reset-failed "${'$'}instance" >/dev/null 2>&1 || true
                    if ! systemctl restart "${'$'}instance" >/dev/null 2>&1; then
                        restart_ok=0
                    fi
                else
                    if ! recreate_docker; then
                        restart_ok=0
                    fi
                fi

                if [ "${'$'}restart_ok" -ne 1 ]; then
                    rollback_env
                    echo 'CSQTT_SECRET_PATH_ERROR|restart_failed'
                    exit 1
                fi

                for i in ${'$'}(seq 1 40); do
                    for scheme in https http; do
                        code=${'$'}(curl -k -sS --noproxy '*' -o /dev/null -w '%{http_code}' --connect-timeout 1 --max-time 1 "${'$'}scheme://127.0.0.1:${'$'}probe_port/${'$'}NEW_PATH" 2>/dev/null || true)
                        case "${'$'}code" in 2??|3??|401|403) rm -f "${'$'}BACKUP"; echo "CSQTT_SECRET_PATH_OK|${'$'}runtime|${'$'}instance"; exit 0 ;; esac
                    done
                    sleep 0.5
                done
                rollback_env
                echo 'CSQTT_SECRET_PATH_ERROR|probe_failed'
                exit 1
            """.trimIndent()
            val helper = SshHelper(ssh, pass)
            val res = helper.execResult(rootCommand("bash -c " + shellQuote(script), pass), SECRET_PATH_TIMEOUT_MS)
            if (res.output.contains("CSQTT_SECRET_PATH_OK")) {
                emitLog("success", "Секретный путь web-панели обновлён")
                true to "Путь панели обновлён"
            } else {
                val msg = when {
                    res.output.contains("env_missing") -> "Файл настроек панели не найден на VPS"
                    res.output.contains("service_not_running") -> "Служба csqttr не запущена на VPS"
                    res.output.contains("restart_failed") -> "Не удалось перезапустить службу на VPS — прежний путь восстановлен"
                    res.output.contains("probe_failed") -> "Панель не ответила по новому пути — прежний путь восстановлен"
                    else -> "Не удалось применить новый путь на сервере"
                }
                emitLog("error", msg)
                false to msg
            }
        } catch (e: Exception) {
            val friendly = friendlyError(e.message)
            emitLog("error", friendly)
            false to friendly
        } finally {
            runCatching { ssh?.disconnect() }
        }
    }
}
