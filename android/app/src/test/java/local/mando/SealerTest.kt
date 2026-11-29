package local.mando

import org.junit.Assert.assertEquals
import org.junit.Test

class SealerTest {
    // Bytes generados por Sealer.seal del lado Mac con el mismo código y seq.
    @Test fun matchesMac() {
        val hex = Sealer("ABCDEFGH").seal(1, 7, ByteArray(0)).joinToString("") { "%02x".format(it) }
        assertEquals(MAC_HELLO, hex)
    }

    @Test fun normalizesCode() = assertEquals("ABCDEFGH", normalizeCode("abcd-efgh "))

    companion object { const val MAC_HELLO = "0000000000000001079219ef46229888d9" }
}
