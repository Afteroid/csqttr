package com.csqtt.client

import org.junit.Assert.*
import org.junit.Test

class NativePanelApiTest {
    @Test fun directOriginRequiresHttpsAndAnUnambiguousPath() {
        val valid = NativePanelApi.validateBase("https://127.0.0.1:9443/panel/")
        assertEquals(9443, valid.port)
        assertEquals("/panel/", valid.encodedPath)
        for (invalid in listOf(
            "http://example.test", "https://x@y.test", "https://example.test/a?b=c",
            "https://example.test/a#", "https://example.test/a/../b", "https://example.test/a/%2e%2e/b",
            "https://example.test/a%2fb", "https://example.test/a%5cb",
        )) assertThrows(invalid, NativePanelException::class.java) {
            NativePanelApi.validateBase(invalid)
        }
    }

    @Test fun compatibleCredentialEncodingAndFingerprint() {
        assertEquals("c1:cA==", NativePanelApi.encodeCredential("A"))
        assertArrayEquals(ByteArray(32) { 0xAB.toByte() }, NativePanelApi.parseFingerprint("AB:".repeat(31) + "AB"))
        assertThrows(NativePanelException::class.java) { NativePanelApi.parseFingerprint("bad") }
    }

    @Test fun unauthenticatedReadAndMutationRequireLoginBeforeAnyNetworkCall() {
        NativePanelApi("https://127.0.0.1:9443/panel").use { api ->
            assertFalse(api.isAuthenticated)
            assertEquals(401, assertThrows(NativePanelException::class.java) { api.clients() }.statusCode)
            assertEquals(401, assertThrows(NativePanelException::class.java) { api.createGroup("test") }.statusCode)
        }
    }

    @Test fun sessionBrowsesOnlyValidatedPanelUrls() {
        val opened = mutableListOf<String>()
        NativePanelSession { opened.add(it) }.use { session ->
            val snapshot = session.action("panel.open", mapOf("url" to "https://example.test:9443/a", "name" to "Lab"))
            assertEquals("Lab", snapshot["name"])
            assertEquals(false, snapshot["authorized"])
            assertThrows(NativePanelException::class.java) {
                session.action("panel.browser", mapOf("url" to "http://example.test"))
            }
            session.action("panel.browser", emptyMap())
            assertEquals(listOf("https://example.test:9443/a"), opened)
        }
    }
}
