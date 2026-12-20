package com.csqtt.theme

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.io.StringReader
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.zip.ZipInputStream
import javax.xml.parsers.DocumentBuilderFactory
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import org.xml.sax.helpers.DefaultHandler

/** Asset keys are the complete, case-sensitive paths inside the archive. */
data class ThemePack(
    val id: String,
    val name: String,
    val author: String,
    val version: String,
    val xml: ByteArray,
    val assets: Map<String, ByteArray>,
)

/** Portable ZIP reader. Never extracts entries or loads executable code. */
object ThemeArchive {
    const val MAX_ARCHIVE_BYTES = 8 * 1024 * 1024
    private const val MAX_EXPANDED_BYTES = 16 * 1024 * 1024
    private const val MAX_XML_BYTES = 256 * 1024
    private const val MAX_ASSET_BYTES = 4 * 1024 * 1024
    private const val MAX_ENTRIES = 128
    private const val MAX_NODES = 2400
    private const val MAX_DEPTH = 32
    private const val MAX_DIMENSION = 4096
    private const val MAX_ASSET_PIXELS = 4_194_304L
    private const val MAX_TOTAL_PIXELS = 25_165_824L
    private val idPattern = Regex("[a-z0-9][a-z0-9._-]{0,63}")
    private val segment = Regex("[A-Za-z0-9_-][A-Za-z0-9_.-]{0,80}")
    private val forbiddenMarkup = Regex("<!\\s*(DOCTYPE|ENTITY)\\b", RegexOption.IGNORE_CASE)
    private val forbiddenElements = setOf("script", "iframe", "object", "embed", "webview")
    private val jpegFrames = setOf(0xc0, 0xc1, 0xc2, 0xc3, 0xc5, 0xc6, 0xc7, 0xc9, 0xca, 0xcb, 0xcd, 0xce, 0xcf)

    internal fun boundedBytes(input: InputStream, limit: Int): ByteArray {
        val out = ByteArrayOutputStream(minOf(limit, 16 * 1024))
        val buffer = ByteArray(16 * 1024)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            if (count == 0) continue
            require(count <= limit - out.size()) { "Превышен допустимый размер темы" }
            out.write(buffer, 0, count)
        }
        return out.toByteArray()
    }

    private fun validPath(path: String): Boolean =
        path.length <= 192 && path.split('/').size <= 8 && path.split('/').all { segment.matches(it) }

    fun read(input: InputStream): ThemePack {
        val bytes = boundedBytes(input, MAX_ARCHIVE_BYTES)
        val assets = linkedMapOf<String, ByteArray>()
        val seen = hashSetOf<String>()
        var count = 0
        var expanded = 0
        var pixels = 0L
        var manifest: ByteArray? = null
        ZipInputStream(ByteArrayInputStream(bytes)).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                require(++count <= MAX_ENTRIES) { "Слишком много файлов темы" }
                val path = if (entry.isDirectory) entry.name.dropLast(1) else entry.name
                require(validPath(path) && seen.add(path.lowercase(java.util.Locale.ROOT))) {
                    "Недопустимое или повторяющееся имя файла темы"
                }
                if (entry.isDirectory) {
                    require(path == "assets" || path.startsWith("assets/")) { "Неизвестный каталог темы" }
                    require(zip.read() == -1) { "Каталог содержит данные" }
                } else {
                    val isManifest = path == "theme.xml"
                    require(isManifest || path.startsWith("assets/")) { "Неизвестный файл темы" }
                    val limit = minOf(MAX_EXPANDED_BYTES - expanded, if (isManifest) MAX_XML_BYTES else MAX_ASSET_BYTES)
                    require(entry.size < 0 || entry.size <= limit) { "Файл темы слишком большой" }
                    val content = boundedBytes(zip, limit)
                    expanded += content.size
                    if (isManifest) manifest = content else {
                        pixels += validateAsset(path, content)
                        require(pixels <= MAX_TOTAL_PIXELS) { "Слишком много пикселей в изображениях темы" }
                        assets[path] = content
                    }
                }
                zip.closeEntry()
            }
        }
        val xml = requireNotNull(manifest) { "В архиве отсутствует theme.xml" }
        val root = parse(xml).documentElement
        val id = root.getAttribute("id")
        require(idPattern.matches(id)) { "Недопустимый ID темы" }
        fun field(name: String): String = root.getAttribute(name).trim().also {
            require(it.length in 1..96 && it.none(Char::isISOControl)) { "Некорректное поле темы: $name" }
        }
        return ThemePack(id, field("name"), field("author"), field("version"), xml, assets.toMap())
    }

    /** Parse through a character stream; the declared encoding cannot override strict UTF-8. */
    fun parse(xml: ByteArray): Document {
        require(xml.size in 1..MAX_XML_BYTES) { "Некорректный размер theme.xml" }
        val text = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(xml)).toString().removePrefix("\uFEFF")
        require('\u0000' !in text && !forbiddenMarkup.containsMatchIn(text)) { "DTD и XML-сущности запрещены" }
        val factory = DocumentBuilderFactory.newInstance().apply {
            isExpandEntityReferences = false
            isNamespaceAware = true
            // Some Android JAXP implementations don't expose these optional features.
            // The lexical ban, character input and refusing resolver are independent safeguards.
            listOf(
                "http://apache.org/xml/features/disallow-doctype-decl" to true,
                "http://xml.org/sax/features/external-general-entities" to false,
                "http://xml.org/sax/features/external-parameter-entities" to false,
                "http://apache.org/xml/features/nonvalidating/load-external-dtd" to false,
            ).forEach { (feature, enabled) -> runCatching { setFeature(feature, enabled) } }
        }
        val builder = factory.newDocumentBuilder()
        builder.setEntityResolver { _, _ -> throw SAXException("External entities are forbidden") }
        builder.setErrorHandler(object : DefaultHandler() {
            override fun error(e: SAXParseException) { throw e }
            override fun fatalError(e: SAXParseException) { throw e }
        })
        val doc = builder.parse(InputSource(StringReader(text)))
        require(doc.doctype == null && doc.documentElement?.nodeName == "theme") { "Ожидается корневой элемент theme" }
        data class Work(val node:Node,val depth:Int,val repeated:Boolean)
        val pending = ArrayDeque<Work>()
        pending.add(Work(doc,0,false))
        var nodes = 0
        while (pending.isNotEmpty()) {
            val (node, depth, repeated) = pending.removeLast()
            val isRepeat = node is Element && node.tagName == "repeat"
            require(!isRepeat || !repeated) { "Вложенные списки повторов не поддерживаются" }
            require(++nodes <= MAX_NODES && depth <= MAX_DEPTH) { "Слишком сложная тема" }
            require(node.nodeType != Node.PROCESSING_INSTRUCTION_NODE && node.nodeType != Node.ENTITY_REFERENCE_NODE) {
                "Активная XML-разметка запрещена"
            }
            if (node is Element) {
                require(node.namespaceURI == null && node.tagName.lowercase(java.util.Locale.ROOT) !in forbiddenElements) {
                    "Активные элементы темы запрещены"
                }
                require(node.attributes.length <= 64) { "Слишком много атрибутов" }
            }
            for (i in node.childNodes.length - 1 downTo 0) pending.add(Work(node.childNodes.item(i),depth+1,repeated || isRepeat))
        }
        return doc
    }

    private fun ByteArray.u(i: Int) = this[i].toInt() and 255
    private fun ByteArray.big16(i: Int) = (u(i) shl 8) or u(i + 1)
    private fun ByteArray.little16(i: Int) = u(i) or (u(i + 1) shl 8)
    private fun ByteArray.big32(i: Int) = (big16(i) shl 16) or big16(i + 2)
    private fun ByteArray.little24(i: Int) = little16(i) or (u(i + 2) shl 16)
    private fun ByteArray.fourCC(i: Int, expected: String): Boolean =
        size >= i + expected.length && expected.indices.all { u(i + it) == expected[it].code }

    private fun validateAsset(path: String, data: ByteArray): Long {
        val dimensions = when (path.substringAfterLast('.', "").lowercase(java.util.Locale.ROOT)) {
            "png" -> {
                require(data.size >= 33 && data.u(0) == 137 && data.fourCC(1, "PNG\r\n\u001a\n") &&
                    data.big32(8) == 13 && data.fourCC(12, "IHDR")) { "Некорректный PNG" }
                data.big32(16) to data.big32(20)
            }
            "jpg", "jpeg" -> jpegSize(data)
            "webp" -> webpSize(data)
            "ttf", "otf" -> {
                require(data.size >= 12 && (data.big32(0) == 0x00010000 ||
                    data.fourCC(0, "OTTO") || data.fourCC(0, "true"))) { "Некорректный шрифт" }
                val tables = data.big16(4)
                require(tables in 1..128 && data.size >= 12 + tables * 16) { "Некорректная таблица шрифта" }
                for (i in 0 until tables) {
                    val p = 12 + i * 16
                    val offset = data.big32(p + 8)
                    val length = data.big32(p + 12)
                    require(offset in 0..data.size && length in 0..(data.size - offset)) { "Некорректная таблица шрифта" }
                }
                return 0
            }
            else -> throw IllegalArgumentException("Тип файла темы не поддерживается")
        }
        val (w, h) = dimensions
        val pixels = w.toLong() * h
        require(w in 1..MAX_DIMENSION && h in 1..MAX_DIMENSION && pixels <= MAX_ASSET_PIXELS) {
            "Слишком большое изображение темы"
        }
        return pixels
    }

    private fun jpegSize(data: ByteArray): Pair<Int, Int> {
        require(data.size >= 4 && data.u(0) == 255 && data.u(1) == 216) { "Некорректный JPEG" }
        var p = 2
        while (p + 3 < data.size) {
            require(data.u(p++) == 255) { "Некорректный JPEG" }
            while (p < data.size && data.u(p) == 255) p++
            if (p + 2 >= data.size) break
            val marker = data.u(p++)
            if (marker == 0xda || marker == 0xd9) break
            val length = data.big16(p)
            require(length in 2..data.size - p) { "Некорректный JPEG" }
            if (marker in jpegFrames) {
                require(length >= 8) { "Некорректный JPEG" }
                return data.big16(p + 5) to data.big16(p + 3)
            }
            p += length
        }
        throw IllegalArgumentException("В JPEG нет размеров")
    }

    private fun webpSize(data: ByteArray): Pair<Int, Int> {
        require(data.size >= 25 && data.fourCC(0, "RIFF") && data.fourCC(8, "WEBP")) { "Некорректный WebP" }
        return when {
            data.fourCC(12, "VP8X") && data.size >= 30 && data.u(20) and 2 == 0 ->
                (data.little24(24) + 1) to (data.little24(27) + 1)
            data.fourCC(12, "VP8L") && data.u(20) == 0x2f ->
                ((data.little16(21) and 0x3fff) + 1) to (((data.little24(22) shr 6) and 0x3fff) + 1)
            data.fourCC(12, "VP8 ") && data.size >= 30 &&
                data.u(23) == 0x9d && data.u(24) == 1 && data.u(25) == 0x2a ->
                (data.little16(26) and 0x3fff) to (data.little16(28) and 0x3fff)
            else -> throw IllegalArgumentException("Некорректный или анимированный WebP")
        }
    }
}

/** [directory] must be app-private, not a removable or shared downloads folder. */
class ThemeStore(private val directory: File, private val builtInId: String = "main") {
    private val lock = Any()

    // Decode lazily when the user requests one; the UI may limit how many payloads it keeps.
    fun load(id: String): ThemePack? = synchronized(lock) {
        if (!Regex("[a-z0-9][a-z0-9._-]{0,63}").matches(id) || id == builtInId) return@synchronized null
        val file = File(directory, "$id.zip")
        if (!file.isFile) return@synchronized null
        runCatching { file.inputStream().use(ThemeArchive::read).takeIf { it.id == id } }.getOrNull()
    }

    data class Metadata(val id: String, val name: String, val author: String, val version: String)

    fun installed(): List<Metadata> = synchronized(lock) {
        directory.listFiles().orEmpty().filter { it.isFile && it.extension == "zip" }
            .sortedBy { it.name }.take(MAX_INSTALLED).mapNotNull { file ->
                load(file.nameWithoutExtension)?.let { Metadata(it.id, it.name, it.author, it.version) }
            }
    }

    fun install(input: InputStream): ThemePack = synchronized(lock) {
        val bytes = ThemeArchive.boundedBytes(input, ThemeArchive.MAX_ARCHIVE_BYTES)
        val pack = ThemeArchive.read(bytes.inputStream())
        require(pack.id != builtInId) { "Нельзя заменить встроенную тему" }
        check(directory.isDirectory || directory.mkdirs()) { "Не удалось создать каталог тем" }
        val destination = File(directory, "${pack.id}.zip")
        if (destination.isFile) {
            require(destination.length() == bytes.size.toLong() && destination.readBytes().contentEquals(bytes)) {
                "Тема с таким ID уже установлена"
            }
            return@synchronized pack
        }
        require(directory.listFiles().orEmpty().count { it.isFile && it.extension == "zip" } < MAX_INSTALLED) {
            "Достигнут лимит установленных тем"
        }
        val temporary = File.createTempFile("theme-", ".tmp", directory)
        try {
            temporary.outputStream().use { output -> output.write(bytes); output.fd.sync() }
            Files.move(temporary.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE)
        } finally {
            temporary.delete()
        }
        pack
    }

    private companion object { const val MAX_INSTALLED = 24 }
}
