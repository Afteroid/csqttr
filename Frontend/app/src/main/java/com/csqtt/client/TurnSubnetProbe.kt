package com.csqtt.client

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

internal fun measureSubnetRtt(ips: List<String>): Double? {
    if (ips.isEmpty()) return null
    val first3 = ips.take(3)
    val last3 = ips.takeLast(3)
    val firstRtts = first3.mapNotNull { probeStunRtt(it) }
    val lastRtts = last3.mapNotNull { probeStunRtt(it) }
    val avg1 = if (firstRtts.isNotEmpty()) firstRtts.average() else null
    val avg2 = if (lastRtts.isNotEmpty()) lastRtts.average() else null
    return when {
        avg1 != null && avg2 != null -> (avg1 + avg2) / 2.0
        avg1 != null -> avg1
        avg2 != null -> avg2
        else -> null
    }
}

private fun probeStunRtt(ip: String): Double? {
    return try {
        DatagramSocket().use { socket ->
            socket.soTimeout = 300
            val req = byteArrayOf(0, 1, 0, 0, 0x21, 0x12, 0xa4.toByte(), 0x42) + ByteArray(12) { (0..255).random().toByte() }
            val addr = InetAddress.getByName(ip)
            val t0 = System.nanoTime()
            socket.send(DatagramPacket(req, req.size, addr, 19302))
            val resp = ByteArray(64)
            socket.receive(DatagramPacket(resp, resp.size))
            val t1 = System.nanoTime()
            (t1 - t0) / 1_000_000.0
        }
    } catch (_: Exception) {
        null
    }
}
