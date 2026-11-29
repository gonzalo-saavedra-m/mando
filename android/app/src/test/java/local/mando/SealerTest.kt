package local.mando

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SealerTest {
    // Bytes generados por Sealer.seal del lado Mac con el mismo código y seq.
    @Test fun matchesMac() {
        val hex = Sealer("ABCDEFGH").seal(1, 7, ByteArray(0)).joinToString("") { "%02x".format(it) }
        assertEquals("0000000000000001079219ef46229888d9", hex)
    }

    // Texto tal como lo arma URLComponents en el Mac.
    @Test fun parsesMacQr() {
        val p = Pairing.parse("mando://pair?n=Mac%20de%20prueba&h=192.0.2.10,10.0.0.2&c=ab12")!!
        assertEquals("Mac de prueba", p.name)
        assertEquals(listOf("192.0.2.10", "10.0.0.2"), p.hosts)
        assertEquals("ab12", p.code)
    }

    @Test fun rejectsOtherQrs() {
        assertNull(Pairing.parse("https://example.com/?c=ab12"))
        assertNull(Pairing.parse("mando://pair?n=Mac&h=1.2.3.4"))
    }
}
