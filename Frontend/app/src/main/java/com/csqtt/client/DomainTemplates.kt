package com.csqtt.client

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

internal object DomainTemplates {
    private const val FILE_NAME = "domains.txt"
    private const val MAX_BYTES = 512 * 1024
    private const val PROBE = "https://github.com/"
    private const val SOURCE =
        "https://raw.githubusercontent.com/Afteroid/csqttr/main/app/src/main/assets/domains.txt"
    private val lock = Any()

    fun file(context: Context): File? = synchronized(lock) {
        val target = File(context.filesDir, FILE_NAME)
        if (!target.isFile || target.length() == 0L) {
            val seed = runCatching { context.assets.open(FILE_NAME).use { it.readBytes() } }.getOrNull()
                ?: return@synchronized null
            runCatching { replace(target, seed) }.getOrElse { return@synchronized null }
        }
        target
    }

    fun read(context: Context): String =
        synchronized(lock) {
            file(context)?.let { runCatching { AtomicFile(it).openRead().bufferedReader().use { reader -> reader.readText() } }.getOrNull() }
        } ?: context.assets.open(FILE_NAME).bufferedReader().use { it.readText() }

    // Runs on the application IO dispatcher. A failed probe or fetch leaves the last list intact.
    fun refresh(context: Context): Boolean {
        val target = file(context) ?: return false
        return runCatching {
            if (!request(PROBE, "HEAD") { it.responseCode in 200..399 }) return false
            val data = request(SOURCE, "GET") { connection ->
                if (connection.responseCode != HttpURLConnection.HTTP_OK) throw IOException("Domain list unavailable")
                val output = java.io.ByteArrayOutputStream()
                connection.inputStream.use { input ->
                    val buffer = ByteArray(8192)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (output.size() + count > MAX_BYTES) throw IOException("Domain list exceeds limit")
                        output.write(buffer, 0, count)
                    }
                }
                output.toByteArray()
            }
            if (!validList(data.toString(Charsets.UTF_8))) return false
            synchronized(lock) {
                val current = runCatching { AtomicFile(target).readFully() }.getOrNull()
                if (current != null && current.contentEquals(data)) return false
                replace(target, data)
            }
            true
        }.getOrDefault(false)
    }

    internal fun validList(input: String): Boolean {
        val entries = input.lineSequence().map(String::trim).filter { it.isNotEmpty() && !it.startsWith('#') }
        var count = 0
        for (domain in entries) {
            val ascii = runCatching { java.net.IDN.toASCII(domain, java.net.IDN.USE_STD3_ASCII_RULES) }.getOrNull()
                ?: return false
            if (ascii.length !in 3..253 || '.' !in ascii || ascii.startsWith('.') || ascii.endsWith('.')) return false
            count++
        }
        return count > 0
    }

    private fun replace(target: File, data: ByteArray) {
        val file = AtomicFile(target)
        val output = file.startWrite()
        try {
            output.write(data)
            file.finishWrite(output)
        } catch (error: IOException) {
            file.failWrite(output)
            throw error
        }
    }

    private fun <T> request(url: String, method: String, handle: (HttpURLConnection) -> T): T {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.requestMethod = method
        connection.instanceFollowRedirects = false
        connection.connectTimeout = 4000
        connection.readTimeout = 5000
        return try { handle(connection) } finally { connection.disconnect() }
    }
}
