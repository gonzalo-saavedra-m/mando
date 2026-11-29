package local.mando

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File

class SealerTest {
    // Gradle corre los tests desde movil/android/app.
    @Test fun matchesProtocolVectors() {
        val lines = File("../../../protocolo/vectores.txt").readLines()
            .map { it.substringBefore('#').trim() }.filter { it.isNotEmpty() }
        val sealer = Sealer(lines.first())
        for (line in lines.drop(1)) {
            val (seq, type, payload, packet) = line.split(' ')
            val bytes = if (payload == "-") ByteArray(0) else payload.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
            assertEquals(line, packet, sealer.seal(seq.toLong(), type.toInt(), bytes).joinToString("") { "%02x".format(it) })
        }
    }

    // Texto tal como lo arma URLComponents en el Mac.
    @Test fun parsesMacQr() {
        val p = Pairing.parse("mando://pair?n=Mac%20de%20prueba&h=192.0.2.10,10.0.0.2&c=ab12")!!
        assertEquals("Mac de prueba", p.name)
        assertEquals(listOf("192.0.2.10", "10.0.0.2"), p.hosts)
        assertEquals("ab12", p.code)
        assertEquals(Desktop.MAC, p.desktop)
        assertEquals(Desktop.WINDOWS, Pairing.parse("mando://pair?n=PC&h=10.0.0.3&c=cd34&o=windows")!!.desktop)
    }

    @Test fun rejectsOtherQrs() {
        assertNull(Pairing.parse("https://example.com/?c=ab12"))
        assertNull(Pairing.parse("mando://pair?n=Mac&h=1.2.3.4"))
        assertNull(Pairing.parse("mando://pair?n=Mac&h=1.2.3.4&c=ab12&o=beos"))
    }
}
