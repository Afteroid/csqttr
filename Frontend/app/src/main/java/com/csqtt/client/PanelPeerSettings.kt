package com.csqtt.client

import android.content.Context
import android.util.AtomicFile
import java.io.File

internal class PanelPeerSettings(private val context: Context) {
    private val directory = File(context.filesDir, "csqtt")
    private val marker = File(directory, "p2p-disabled")

    val enabled: Boolean get() = !marker.exists()

    fun setEnabled(enabled: Boolean) {
        directory.mkdirs()
        if (enabled) {
            check(!marker.exists() || marker.delete())
        } else {
            check(marker.createNewFile() || marker.isFile)
        }
    }

    fun readDirectory(): String? = runCatching {
        context.assets.open("panel_rendezvous.json").bufferedReader().use { it.readText() }
    }.getOrNull()

    fun prepareDirectory(): File? {
        val document = readDirectory() ?: return null
        directory.mkdirs()
        val path = File(directory, "panel_rendezvous.json")
        val file = AtomicFile(path)
        val output = file.startWrite()
        try {
            output.write(document.toByteArray())
            file.finishWrite(output)
        } catch (error: Exception) {
            file.failWrite(output)
            throw error
        }
        return path
    }
}
