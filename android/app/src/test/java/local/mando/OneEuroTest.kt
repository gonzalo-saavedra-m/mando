package local.mando

import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.random.Random

class OneEuroTest {
    private val dt = 1f / 120

    // Mano quieta con temblor de ±0,002 rad: la salida tiene que temblar mucho menos.
    @Test fun calmsTremor() {
        val f = OneEuro(minCutoff = 0.5f, beta = 10f)
        val rng = Random(1)
        var prev = f.filter(0f, dt)
        var jitter = 0f
        repeat(240) {
            val out = f.filter((rng.nextFloat() - 0.5f) * 0.004f, dt)
            jitter += abs(out - prev)
            prev = out
        }
        assertTrue("temblor de salida $jitter", jitter < 0.02f) // la entrada suma ~0,3
    }

    // Giro rápido a 2 rad/s durante medio segundo: casi sin retraso al final.
    @Test fun followsFastMoves() {
        val f = OneEuro(minCutoff = 0.5f, beta = 10f)
        var out = 0f
        for (i in 0..60) out = f.filter(i * dt * 2f, dt)
        assertTrue("retraso ${1f - out}", 1f - out < 0.05f)
    }
}
