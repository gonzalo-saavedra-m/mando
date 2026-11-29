package local.mando

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan2

/**
 * Convierte hacia dónde apunta el borde superior del teléfono en movimiento del cursor.
 * Usa el vector de rotación sin magnetómetro: no lo desvían imanes ni parlantes cerca,
 * y como solo importan las diferencias, su deriva lenta no se nota.
 * Entrega (dx, dy) en radianes ya filtrados: dx positivo a la derecha, dy positivo hacia abajo.
 */
class AirPointer(context: Context, private val onMove: (Float, Float) -> Unit) : SensorEventListener {
    private val sensors = context.getSystemService(SensorManager::class.java)
    private val rotation = FloatArray(9)
    // calibración: valores iniciales para un teléfono en la mano, ajustar probando.
    private val yawFilter = OneEuro(minCutoff = 0.5f, beta = 10f)
    private val pitchFilter = OneEuro(minCutoff = 0.5f, beta = 10f)
    private var rawYaw = Float.NaN // sin saltos de ±π, para que el filtro no vea un giro falso
    private var lastYaw = 0f
    private var lastPitch = 0f
    private var lastTime = 0L

    /** Con un dedo en la pantalla el cursor se queda quieto, para que el toque no lo corra. */
    @Volatile var frozen = false

    fun start() {
        sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)?.let {
            sensors.registerListener(this, it, 8_333) // ~120 Hz
        }
    }

    fun stop() {
        sensors.unregisterListener(this)
        rawYaw = Float.NaN
        yawFilter.reset()
        pitchFilter.reset()
    }

    override fun onSensorChanged(event: SensorEvent) {
        SensorManager.getRotationMatrixFromVector(rotation, event.values)
        // Eje Y del teléfono expresado en el mundo: columna 1 de la matriz.
        val yaw = atan2(rotation[1], rotation[4])
        val pitch = asin(rotation[7].coerceIn(-1f, 1f))
        if (rawYaw.isNaN()) {
            rawYaw = yaw
            lastYaw = yawFilter.filter(yaw, 0f)
            lastPitch = pitchFilter.filter(pitch, 0f)
            lastTime = event.timestamp
            return
        }
        var step = yaw - wrap(rawYaw)
        if (step > PI) step -= (2 * PI).toFloat() else if (step < -PI) step += (2 * PI).toFloat()
        rawYaw += step
        val dt = (event.timestamp - lastTime) / 1e9f
        lastTime = event.timestamp
        val smoothYaw = yawFilter.filter(rawYaw, dt)
        val smoothPitch = pitchFilter.filter(pitch, dt)
        if (!frozen) onMove(smoothYaw - lastYaw, lastPitch - smoothPitch)
        lastYaw = smoothYaw
        lastPitch = smoothPitch
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit

    private fun wrap(angle: Float): Float {
        val turn = (2 * PI).toFloat()
        return angle - turn * Math.floor((angle + PI) / turn).toFloat()
    }
}

/**
 * Filtro 1€ (Casiez, Roussel y Vogel, CHI 2012). Suaviza fuerte cuando la señal va lenta
 * (temblor de la mano) y casi nada cuando va rápida, así no agrega retraso al mover.
 * `minCutoff` en Hz; `beta` sube el corte según la velocidad (unidades de la señal por segundo).
 */
class OneEuro(private val minCutoff: Float, private val beta: Float, private val dCutoff: Float = 1f) {
    private var x = Float.NaN
    private var dx = 0f

    fun filter(value: Float, dt: Float): Float {
        if (x.isNaN() || dt <= 0f) {
            if (x.isNaN()) x = value
            return x
        }
        dx += alpha(dCutoff, dt) * ((value - x) / dt - dx)
        x += alpha(minCutoff + beta * abs(dx), dt) * (value - x)
        return x
    }

    fun reset() {
        x = Float.NaN
        dx = 0f
    }

    private fun alpha(cutoff: Float, dt: Float) = 1f / (1f + 1f / (2f * PI.toFloat() * cutoff * dt))
}
