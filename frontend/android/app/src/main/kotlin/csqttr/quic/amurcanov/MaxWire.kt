package csqttr.quic.amurcanov

import net.jpountz.lz4.LZ4Factory
import org.json.JSONObject
import org.msgpack.core.MessagePack
import org.msgpack.core.MessagePacker
import java.nio.ByteBuffer

internal object MaxWire {
    private const val HEADER_SIZE = 10

    fun encode(sequence: Int, operation: Int, fields: JSONObject): ByteArray {
        val body = MessagePack.newDefaultBufferPacker().use {
            pack(it, fields)
            it.toByteArray()
        }
        return ByteBuffer.allocate(HEADER_SIZE + body.size)
            .put(10).put(0).putShort(sequence.toShort()).putShort(operation.toShort())
            .putInt(body.size).put(body).array()
    }

    fun response(frame: ByteArray, sequence: Int, operation: Int): JSONObject? {
        if (frame.size < HEADER_SIZE || frame[0] != 10.toByte()) return null
        val buffer = ByteBuffer.wrap(frame)
        val command = buffer.get(1).toInt()
        if (command == 0 || buffer.getShort(2).toInt() != sequence ||
            buffer.getShort(4).toInt() != operation
        ) return null
        check(command == 1) { "MAX отклонил сессию. Проверьте привязку аккаунта." }
        val header = buffer.getInt(6)
        val length = header and 0xffffff
        val flags = header ushr 24
        require(length <= frame.size - HEADER_SIZE)
        if (length == 0) return JSONObject()
        val compressed = frame.copyOfRange(HEADER_SIZE, HEADER_SIZE + length)
        val body = if (flags == 0) compressed else {
            require(flags != 255) { "MAX использовал неподдерживаемое сжатие." }
            LZ4Factory.safeInstance().safeDecompressor().decompress(
                compressed,
                (length.toLong() * flags).coerceIn(64, 8L * 1024 * 1024).toInt(),
            )
        }
        return MessagePack.newDefaultUnpacker(body).use { JSONObject(it.unpackValue().toJson()) }
    }

    private fun pack(out: MessagePacker, json: JSONObject) {
        out.packMapHeader(json.length())
        for (key in json.keys()) {
            out.packString(key)
            when (val value = json.get(key)) {
                is JSONObject -> pack(out, value)
                is String -> out.packString(value)
                is Boolean -> out.packBoolean(value)
                is Number -> out.packLong(value.toLong())
                else -> out.packNil()
            }
        }
    }
}
