package com.csqtt.client

import android.content.Context
import java.math.BigInteger
import java.net.InetAddress
import java.net.Socket
import java.net.ServerSocket
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.time.Instant
import java.util.Base64
import java.util.Date
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x509.Extension
import org.bouncycastle.asn1.x509.GeneralName
import org.bouncycastle.asn1.x509.GeneralNames
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`

class NativePanelRelayTest {
    @Test fun panelIsOnePublicLiteralV4Only() {
        assertEquals("93.184.216.34", NativePanelRelayRoute.requirePublicPanelIp("93.184.216.34").hostAddress)
        for (blocked in listOf(
            "127.0.0.1", "localhost", "::1", "0.0.0.0", "10.0.0.1", "172.16.0.1", "192.168.0.1",
            "169.254.169.254", "100.64.0.2", "203.0.113.1", "192.0.2.1", "224.0.0.1",
            "01.2.3.4", "1.2.3.999", "255.255.255.255", "93.184.216.34:443",
        )) assertThrows(blocked, IllegalArgumentException::class.java) {
            NativePanelRelayRoute.requirePublicPanelIp(blocked)
        }
    }

    @Test fun invalidInvitationsDoNotRevealRawInput() {
        val token = "this-must-not-leak"
        val invalid = sequenceOf(
            """{"role":"invalid","grant":"$token"}""".toByteArray(),
            """{"role":"peer","grant":"$token"} trailing""".toByteArray(),
            ByteArray(20 * 1024 + 1) { 0x58 },
            byteArrayOf(0xC0.toByte(),0xAF.toByte()),
        )
        invalid.forEach { raw ->
            val issue = assertThrows(IllegalArgumentException::class.java) {
                NativePanelRelayRoute.read(raw.inputStream())
            }
            assertFalse(issue.message.orEmpty().contains(token))
            assertNull(issue.cause)
        }
    }

    @get:Rule val temp = TemporaryFolder()

    @Test fun sharingPreferenceDefaultsToOnAndPersistsOptOut() {
        val context = mock(Context::class.java)
        `when`(context.filesDir).thenReturn(temp.root)
        assertTrue(PanelPeerSettings(context).enabled)
        PanelPeerSettings(context).setEnabled(false)
        assertFalse(PanelPeerSettings(context).enabled)
        PanelPeerSettings(context).setEnabled(true)
        assertTrue(PanelPeerSettings(context).enabled)
    }

    @Test fun ownerUsesLegacyRendezvousHandshakeAndPreservesBufferedPayload() {
        val loopback = InetAddress.getByName("127.0.0.1")
        val keyPair = KeyPairGenerator.getInstance("EC").apply { initialize(256) }.generateKeyPair()
        val name = X500Name("CN=127.0.0.1")
        val now = Instant.now()
        val certificate = JcaX509CertificateConverter().getCertificate(
            JcaX509v3CertificateBuilder(name, BigInteger.ONE, Date.from(now.minusSeconds(60)),
                Date.from(now.plusSeconds(600)), name, keyPair.public)
                .addExtension(Extension.subjectAlternativeName, false,
                    GeneralNames(GeneralName(GeneralName.iPAddress, "127.0.0.1")))
                .build(JcaContentSignerBuilder("SHA256withECDSA").build(keyPair.private))
        )
        val password = "test".toCharArray()
        val keys = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null, null)
            setKeyEntry("broker", keyPair.private, password, arrayOf(certificate))
        }
        val managers = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply {
            init(keys, password)
        }
        val server = SSLContext.getInstance("TLS").apply { init(managers.keyManagers, null, null) }
        val grant = "T".repeat(43)
        val executor = Executors.newSingleThreadExecutor()

        try {
            server.serverSocketFactory.createServerSocket(0, 1, loopback).use { broker ->
                broker.soTimeout = 5_000
                val exchange = executor.submit {
                    broker.accept().use { socket ->
                        socket.soTimeout = 5_000
                        val input = socket.getInputStream()
                        val greeting = "owner test-panel $grant\n"
                        assertArrayEquals(greeting.toByteArray(), input.readNBytes(greeting.length))
                        socket.getOutputStream().write("OK\nstream".toByteArray())
                        socket.getOutputStream().flush()
                        assertArrayEquals("reply".toByteArray(), input.readNBytes(5))
                    }
                }
                val certificatePem = "-----BEGIN CERTIFICATE-----\n" +
                    Base64.getMimeEncoder(64, byteArrayOf(10)).encodeToString(certificate.encoded) +
                    "\n-----END CERTIFICATE-----"
                fun ownerRoute(port: Int) = NativePanelRelayRoute.read(JSONObject()
                    .put("role", "owner").put("panel_ip", "93.184.216.34")
                    .put("broker_host", "127.0.0.1").put("broker_port", port)
                    .put("broker_certificate", certificatePem).put("alias", "test-panel")
                    .put("grant", grant).put("panel_fingerprint", "0".repeat(64))
                    .toString().byteInputStream())

                val route = ownerRoute(broker.localPort)
                NativePanelSession {}.use { session ->
                    val matching = session.action("panel.open", mapOf("url" to "https://93.184.216.34/"), listOf(route))
                    assertEquals(true, matching["relayPreferred"])
                    val different = session.action("panel.open", mapOf("url" to "https://example.test/"), listOf(route))
                    assertEquals(false, different["relayPreferred"])
                }
                ServerSocket(0, 1, loopback).use { first ->
                    ServerSocket(0, 1, loopback).use { second ->
                        NativePanelRelayOwner(listOf(
                            ownerRoute(first.localPort), ownerRoute(second.localPort), route,
                        )).use { proxy ->
                            Socket(loopback, proxy.port).use { client ->
                                client.soTimeout = 5_000
                                client.getOutputStream().write((
                                    "CONNECT ${route.authority} HTTP/1.1\r\n" +
                                    "Proxy-Authorization: ${proxy.proxyAuthorization}\r\n\r\n"
                                    ).toByteArray())
                                val response = "HTTP/1.1 200 Connection Established\r\n\r\nstream"
                                assertArrayEquals(response.toByteArray(), client.getInputStream().readNBytes(response.length))
                                client.getOutputStream().write("reply".toByteArray())
                                exchange.get(5, TimeUnit.SECONDS)
                            }
                        }
                    }
                }
            }
        } finally {
            executor.shutdownNow()
        }
    }
}
