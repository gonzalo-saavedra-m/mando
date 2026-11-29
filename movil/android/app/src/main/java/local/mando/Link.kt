package local.mando

import java.io.Closeable
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.concurrent.Executors
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

enum class Key { PLAY_PAUSE, NEXT, PREVIOUS, VOLUME_UP, VOLUME_DOWN, MUTE, BACKSPACE, ENTER }

/**
 * Canal UDP firmado hacia el Mac (formato en PROTOCOLO.md). Todo el envío pasa por un
 * solo hilo, así que `seq` y el HMAC nunca se usan en paralelo y nada bloquea la UI.
 */
class Link(host: InetAddress, port: Int, code: String) : Closeable {
    private val sealer = Sealer(code)
    private val socket = DatagramSocket().apply { connect(host, port); soTimeout = 1500 }
    private val sender = Executors.newSingleThreadExecutor()
    private var lastSeq = 0L

    fun move(dx: Float, dy: Float) = send(1, floats(dx, dy))
    fun click(right: Boolean) = send(2, byteArrayOf(if (right) 1 else 0), copies = 3)
    /** Botón izquierdo presionado o suelto, para arrastrar. */
    fun button(down: Boolean) = send(8, byteArrayOf(if (down) 1 else 0), copies = 3)
    fun scroll(dx: Float, dy: Float) = send(3, floats(dx, dy))
    fun key(key: Key) = send(4, byteArrayOf(key.ordinal.toByte()), copies = 3)
    fun text(text: String) = send(5, text.toByteArray(), copies = 3)
    fun power(shutdown: Boolean) = send(6, byteArrayOf(if (shutdown) 1 else 0), copies = 3)
    fun swipe(swipe: Swipe) = send(9, byteArrayOf(swipe.ordinal.toByte()), copies = 3)

    /** Bloquea hasta 1,5 s. `true` si el Mac respondió, o sea, si el código es correcto. `name` aparece en el menú del Mac. */
    fun hello(name: String): Boolean = sender.submit<Boolean> {
        val seq = nextSeq()
        val payload = name.toByteArray()
        val packet = sealer.seal(seq, 7, payload)
        // Sin red, send lanza; .get() lo convertiría en ExecutionException.
        if (runCatching { socket.send(DatagramPacket(packet, packet.size)) }.isFailure) return@submit false
        // El Mac responde con tipo 0x87: devolver el hola tal cual no basta para hacerse pasar por él.
        val expected = sealer.seal(seq, 0x87, payload)
        val reply = DatagramPacket(ByteArray(2048), 2048)
        runCatching { socket.receive(reply) }.isSuccess &&
            reply.data.copyOf(reply.length).contentEquals(expected)
    }.get()

    override fun close() {
        sender.shutdown()
        socket.close()
    }

    private fun send(type: Int, payload: ByteArray, copies: Int = 1) = sender.execute {
        val packet = sealer.seal(nextSeq(), type, payload)
        // Si falla un envío (wifi caída un instante) se pierde ese paquete; el próximo movimiento lo reemplaza.
        repeat(copies) { runCatching { socket.send(DatagramPacket(packet, packet.size)) } }
    }

    // Crece aunque dos paquetes caigan en el mismo microsegundo o el reloj retroceda.
    private fun nextSeq(): Long {
        lastSeq = maxOf(lastSeq + 1, System.currentTimeMillis() * 1000)
        return lastSeq
    }

    private fun floats(a: Float, b: Float) = ByteBuffer.allocate(8).putFloat(a).putFloat(b).array()
}

class Sealer(code: String) {
    private val mac = Mac.getInstance("HmacSHA256").apply {
        init(SecretKeySpec(MessageDigest.getInstance("SHA-256").digest("mando:$code".toByteArray()), "HmacSHA256"))
    }

    fun seal(seq: Long, type: Int, payload: ByteArray): ByteArray {
        val body = ByteBuffer.allocate(9 + payload.size).putLong(seq).put(type.toByte()).put(payload).array()
        return body + mac.doFinal(body).copyOf(8)
    }
}
