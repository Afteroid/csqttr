package com.csqtt.theme

import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Base64
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.Assert.*

class ThemeArchiveTest {
    @get:Rule val folder = TemporaryFolder()

    private val manifest = """<theme id="winter" name="Зима" author="Ada" version="1.2"><column/></theme>"""
    private val pixel = Base64.getDecoder().decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0uUAAAAASUVORK5CYII=",
    )

    private fun archive(vararg entries: Pair<String, ByteArray>): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { zip ->
            entries.forEach { (name, data) ->
                zip.putNextEntry(ZipEntry(name))
                zip.write(data)
                zip.closeEntry()
            }
        }
        return out.toByteArray()
    }

    private fun theme(xml: String = manifest, vararg entries: Pair<String, ByteArray>) =
        archive("theme.xml" to xml.toByteArray(), *entries)

    private fun tryRead(zip: ByteArray) = ThemeArchive.read(zip.inputStream())
    private fun reject(zip: ByteArray) = assertThrows(Exception::class.java) { tryRead(zip) }

    @Test fun readsUnicodeMetadataAndRelativeAssets() {
        val pack = tryRead(theme(manifest, "assets/icons/one.png" to pixel))
        assertEquals("winter", pack.id)
        assertEquals("Зима", pack.name)
        assertEquals("Ada", pack.author)
        assertEquals("1.2", pack.version)
        assertArrayEquals(pixel, pack.assets["assets/icons/one.png"])
        assertEquals("theme", ThemeArchive.parse(pack.xml).documentElement.tagName)
    }

    @Test fun rejectsPathTraversalDuplicatesAndExecutablePayloads() {
        reject(theme(manifest, "assets/../payload.png" to pixel))
        reject(theme(manifest, "/assets/payload.png" to pixel))
        reject(theme(manifest, "assets\\payload.png" to pixel))
        reject(theme(manifest, "assets/c.png" to pixel, "assets/C.png" to pixel))
        reject(theme(manifest, "assets/a.dex" to byteArrayOf(1)))
        reject(theme(manifest, "assets/a.png" to byteArrayOf(1)))
        reject(theme(manifest.replace("<column/>", "<script>println(3)</script>")))
    }

    @Test fun rejectsDtdNamespacesAndMalformedMetadata() {
        reject(theme("""<!DOCTYPE theme [<!ENTITY x SYSTEM "file:///proc/self/status">]>
            <theme id="winter" name="&x;" author="Ada" version="1.2"/>"""))
        reject(theme(manifest.replace("<column/>", "<x:column xmlns:x='urn:unknown'/>")))
        reject(theme(manifest.replace("<column/>", "<?test marker?>")))
        reject(theme(manifest.replace("id=\"winter\"", "id=\"../winter\"")))
        reject(archive("theme.xml" to byteArrayOf(0xc0.toByte(), 0xaf.toByte())))
    }

    @Test fun rejectsExcessiveDepthAndDecompressedData() {
        val deep = "<column>".repeat(40) + "</column>".repeat(40)
        reject(theme(manifest.replace("<column/>", deep)))
        reject(theme(manifest.replace("<column/>", "<column><!-- ${" ".repeat(270 * 1024)} --></column>")))
        reject(theme(manifest, "assets/huge.png" to ByteArray(4 * 1024 * 1024 + 1)))
        val badPng = pixel.copyOf().apply { this[16] = 0x7f }
        reject(theme(manifest, "assets/oversized.png" to badPng))
    }

    @Test fun installsAndLoadsWithoutOverwritingBuiltInOrExistingId() {
        val directory = File(folder.root, "themes")
        val store = ThemeStore(directory)
        val zip = theme(manifest, "assets/one.png" to pixel)
        assertTrue(store.installed().isEmpty())
        assertEquals("winter", store.install(zip.inputStream()).id)
        assertEquals("Зима", store.installed().single().name)
        assertArrayEquals(pixel, store.load("winter")?.assets?.get("assets/one.png"))
        assertNull(store.load("../winter"))
        assertEquals("winter", store.install(zip.inputStream()).id)
        assertThrows(IllegalArgumentException::class.java) {
            store.install(theme(manifest.replace("1.2", "1.3")).inputStream())
        }
        assertThrows(IllegalArgumentException::class.java) {
            store.install(theme(manifest.replace("winter", "main")).inputStream())
        }
        assertEquals(listOf("winter.zip"), directory.list()?.toList())
    }
}
