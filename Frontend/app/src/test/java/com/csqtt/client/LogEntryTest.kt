package com.csqtt.client

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class LogEntryTest {
    @Test
    fun identicalMessagesFromDifferentSourcesShareAGroup() {
        val first = LogEntry("worker_1", "Поток готов", level = LogLevel.OK)
        val second = first.copy(key = "worker_2")

        assertEquals(first.group, second.group)
        assertNotEquals(first.group, second.copy(message = "Поток остановлен").group)
        assertNotEquals(first.group, second.copy(isError = true).group)
    }

    @Test
    fun streamMetadataDoesNotHideRepeatedStagesOrMergeDifferentEndpoints() {
        val first = LogEntry(
            "stream_diag_1",
            "[ПОТОК #1] time · ID подключения: 1\nTURN=192.0.2.1:3478 · UDP\nallocate: start · 0 мс",
            level = LogLevel.DBG,
        )
        val second = first.copy(
            key = "stream_diag_2",
            message = "[ПОТОК #2] later · ID подключения: 2\n" + first.message.substringAfter('\n'),
        )

        assertEquals(first.group, second.group)
        assertNotEquals(first.group, second.copy(message = second.message.replace("192.0.2.1", "192.0.2.2")).group)
        assertNotEquals(first.group, second.copy(message = second.message.replace("0 мс", "1 мс")).group)
    }

    @Test
    fun exportStartsWithStatisticsAndIncludesRepeatCounts() {
        val entries = listOf(LogEntry("ready", "Готово", count = 30), LogEntry("next", "Дальше"))

        assertEquals("Активных: 10\n\nГотово (X30)\nДальше", entries.toLogExport("Активных: 10"))
    }
}
