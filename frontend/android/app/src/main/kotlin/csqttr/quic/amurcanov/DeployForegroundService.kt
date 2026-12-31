package csqttr.quic.amurcanov

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.content.ContextCompat
import kotlin.math.roundToInt

class DeployForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "csqttr_deploy_channel"
        private const val NOTIFICATION_ID = 1002
        private const val ACTION_START = "csqttr.deploy.START"
        private const val ACTION_UPDATE = "csqttr.deploy.UPDATE"
        private const val ACTION_STOP = "csqttr.deploy.STOP"
        private const val EXTRA_STEP = "step"
        private const val EXTRA_PROGRESS = "progress"

        @Volatile
        private var active: Boolean = false

        fun start(context: Context, step: String) {
            val app = context.applicationContext
            active = true
            val intent = Intent(app, DeployForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_STEP, step)
                putExtra(EXTRA_PROGRESS, 0.0)
            }
            runCatching { ContextCompat.startForegroundService(app, intent) }
        }

        fun update(context: Context, progress: Double, step: String) {
            if (!active) return
            val app = context.applicationContext
            val intent = Intent(app, DeployForegroundService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_STEP, step)
                putExtra(EXTRA_PROGRESS, progress.coerceIn(0.0, 1.0))
            }
            runCatching { app.startService(intent) }
        }

        fun stop(context: Context) {
            active = false
            val app = context.applicationContext
            runCatching {
                app.stopService(Intent(app, DeployForegroundService::class.java))
            }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                releaseLocks()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                if (!active) {
                    releaseLocks()
                    stopSelf()
                    return START_NOT_STICKY
                }
                val step = intent.getStringExtra(EXTRA_STEP).orEmpty()
                val progress = intent.getDoubleExtra(EXTRA_PROGRESS, 0.0)
                val nm = getSystemService(NotificationManager::class.java)
                nm?.notify(NOTIFICATION_ID, buildNotification(step, progress))
            }
            else -> {
                val step = intent?.getStringExtra(EXTRA_STEP).orEmpty()
                val progress = intent?.getDoubleExtra(EXTRA_PROGRESS, 0.0) ?: 0.0
                acquireLocks()
                val notification = buildNotification(step, progress)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                if (!active) {
                    releaseLocks()
                    stopSelf()
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseLocks()
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "csqttr SSH операции",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Прогресс установки и обслуживания сервера на VPS"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(step: String, progress: Double): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            1,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val pct = (progress.coerceIn(0.0, 1.0) * 100.0).roundToInt()
        val text = if (step.isNotBlank()) step else "Выполнение операции на VPS..."
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("csqttr · Операция на сервере")
            .setContentText(text)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, pct, pct == 0)
            .build()
    }

    @Suppress("DEPRECATION")
    @Synchronized
    private fun acquireLocks() {
        if (wakeLock?.isHeld != true) {
            val pm = getSystemService(PowerManager::class.java)
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "csqttr:deploy")?.apply {
                setReferenceCounted(false)
                acquire(30 * 60 * 1000L)
            }
        }
        if (wifiLock?.isHeld != true) {
            val wm = applicationContext.getSystemService(WifiManager::class.java)
            wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "csqttr:deploy_wifi")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    @Synchronized
    private fun releaseLocks() {
        runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
        wakeLock = null
        runCatching { if (wifiLock?.isHeld == true) wifiLock?.release() }
        wifiLock = null
    }
}
