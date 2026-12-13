package com.csqtt.client

import androidx.compose.runtime.Immutable

@Immutable
data class LogEntry(
    val key: String,
    val message: String,
    val count: Int = 1,
    val priority: Int = 99,
    val isError: Boolean = false,
    val level: LogLevel? = null,
    val id: Long = 0,
) {
    // The first line of a stream diagnostic carries only the worker, timestamp and attempt ID.
    private val groupMessage = if (key.startsWith(StreamDiagnosticParser.KEY_PREFIX)) {
        message.substringAfter('\n', message)
    } else {
        message
    }
    internal val group = LogGroup(groupMessage, isError, level)
}

internal data class LogGroup(val message: String, val isError: Boolean, val level: LogLevel?)
