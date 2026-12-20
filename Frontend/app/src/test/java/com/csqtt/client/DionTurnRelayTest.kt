package com.csqtt.client

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Test
import java.net.Inet4Address
import java.net.InetAddress

class DionTurnRelayTest {
    @Test
    fun keepsUdpAndTcpOnTheSameResolvedDionRelay() {
        val servers = JSONArray("""
            [
              {"urls":"stun:ignored.dion.vc"},
              {"username":"guest","credential":"turn-secret","urls":[
                "turn:relay-a.dion.vc:3478",
                "turn:relay-b.dion.vc:3478",
                "turn:relay-a.dion.vc:443?transport=tcp"]},
              {"username":"other","credential":"other-secret","urls":"turn:relay-c.dion.vc:3478"}
            ]
        """.trimIndent())
        val hosts = mutableListOf<String>()
        val assignment = DionTurnRelay.assignment(servers, 1200) { host ->
            hosts += host
            InetAddress.getByAddress(byteArrayOf(192.toByte(), 0, 2, 1)) as Inet4Address
        }
        assertEquals(listOf("relay-a.dion.vc"), hosts)
        assertEquals(1, assignment.length())
        val selected = assignment.getJSONObject(0)
        assertEquals("guest", selected.getString("username"))
        assertEquals("turn-secret", selected.getString("password"))
        assertEquals(1200L, selected.getLong("expires_at"))
        assertEquals("turn:192.0.2.1:3478", selected.getJSONArray("urls").getString(0))
        assertEquals("turn:192.0.2.1:443?transport=tcp", selected.getJSONArray("urls").getString(1))
        assertEquals(2, selected.getJSONArray("urls").length())
    }
}
