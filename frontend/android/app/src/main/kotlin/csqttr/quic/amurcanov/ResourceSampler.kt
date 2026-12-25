package csqttr.quic.amurcanov

import android.net.TrafficStats
import android.os.Debug
import android.os.Process
import android.os.SystemClock
import java.io.RandomAccessFile

internal object ResourceSampler {
    private var lastWallMs = -1L
    private var lastAppCpuMs = -1L
    private var lastTrafficMs = -1L
    private var lastRxBytes = -1L
    private var lastTxBytes = -1L

    fun sample(detailedMemory: Boolean = false): Map<String, Any> {
        val nowMs = SystemClock.elapsedRealtime()
        val appCpuMs = readAppCpuTimeMs()
        var cpuPercent = 0.0
        if (lastWallMs > 0 && lastAppCpuMs >= 0 && nowMs > lastWallMs && appCpuMs >= lastAppCpuMs) {
            val wallDelta = (nowMs - lastWallMs).toDouble()
            val cpuDelta = (appCpuMs - lastAppCpuMs).toDouble()
            val cores = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
            cpuPercent = ((cpuDelta / wallDelta) * 100.0 / cores).coerceIn(0.0, 100.0)
        }
        lastWallMs = nowMs
        lastAppCpuMs = appCpuMs

        val uid = Process.myUid()
        val rx = TrafficStats.getUidRxBytes(uid).coerceAtLeast(0L)
        val tx = TrafficStats.getUidTxBytes(uid).coerceAtLeast(0L)
        var rxKbps = 0.0
        var txKbps = 0.0
        if (lastTrafficMs > 0 && nowMs > lastTrafficMs && lastRxBytes >= 0 && lastTxBytes >= 0) {
            val sec = (nowMs - lastTrafficMs) / 1000.0
            if (sec > 0) {
                rxKbps = ((rx - lastRxBytes).coerceAtLeast(0L) / 1024.0) / sec
                txKbps = ((tx - lastTxBytes).coerceAtLeast(0L) / 1024.0) / sec
            }
        }
        lastTrafficMs = nowMs
        lastRxBytes = rx
        lastTxBytes = tx

        val mi = Debug.MemoryInfo()
        Debug.getMemoryInfo(mi)
        val totalPssMb = mi.totalPss / 1024.0

        val result = mutableMapOf<String, Any>(
            "cpuPercent" to cpuPercent,
            "ramMb" to totalPssMb,
            "rxSpeedKbps" to rxKbps,
            "txSpeedKbps" to txKbps,
            "totalRxMb" to (rx / (1024.0 * 1024.0)),
            "totalTxMb" to (tx / (1024.0 * 1024.0)),
        )
        if (detailedMemory) {
            result["javaHeapMb"] = mi.dalvikPrivateDirty / 1024.0
            result["nativeHeapMb"] = mi.nativePrivateDirty / 1024.0
            result["codeMb"] = (mi.getMemoryStat("summary.code")?.toDoubleOrNull() ?: 0.0) / 1024.0
            result["stackMb"] = (mi.getMemoryStat("summary.stack")?.toDoubleOrNull() ?: 0.0) / 1024.0
            result["graphicsMb"] = (mi.getMemoryStat("summary.graphics")?.toDoubleOrNull() ?: 0.0) / 1024.0
            result["privateOtherMb"] = (mi.getMemoryStat("summary.private-other")?.toDoubleOrNull() ?: 0.0) / 1024.0
            result["systemMb"] = (mi.getMemoryStat("summary.system")?.toDoubleOrNull() ?: 0.0) / 1024.0
        }
        return result
    }

    private fun readAppCpuTimeMs(): Long {
        return runCatching {
            RandomAccessFile("/proc/self/stat", "r").use { raf ->
                val line = raf.readLine() ?: return 0L
                val afterComm = line.substringAfterLast(") ")
                val parts = afterComm.split(' ')
                if (parts.size < 15) return 0L
                val utime = parts[11].toLongOrNull() ?: 0L
                val stime = parts[12].toLongOrNull() ?: 0L
                (utime + stime) * 10L
            }
        }.getOrDefault(0L)
    }
}
