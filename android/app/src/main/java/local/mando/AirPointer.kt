package local.mando

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.atan2

/**
 * Convierte hacia dónde apunta el borde superior del teléfono en movimiento del cursor.
 * Usa el vector de rotación sin magnetómetro: no lo desvían imanes ni parlantes cerca,
 * y como solo importan las diferencias, su deriva lenta no se nota.
 * Entrega (dx, dy) en radianes: dx positivo a la derecha, dy positivo hacia abajo.
 */
class AirPointer(context: Context, private val onMove: (Float, Float) -> Unit) : SensorEventListener {
    private val sensors = context.getSystemService(SensorManager::class.java)
    private val rotation = FloatArray(9)
    private var lastYaw = Float.NaN
    private var lastPitch = 0f

    /** Con un dedo en la pantalla el cursor se queda quieto, para que el toque no lo corra. */
    @Volatile var frozen = false

    fun start() {
        sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)?.let {
            sensors.registerListener(this, it, 8_333) // ~120 Hz
        }
    }

    fun stop() {
        sensors.unregisterListener(this)
        lastYaw = Float.NaN
    }

    override fun onSensorChanged(event: SensorEvent) {
        SensorManager.getRotationMatrixFromVector(rotation, event.values)
        // Eje Y del teléfono expresado en el mundo: columna 1 de la matriz.
        val yaw = atan2(rotation[1], rotation[4])
        val pitch = asin(rotation[7].coerceIn(-1f, 1f))
        if (!lastYaw.isNaN() && !frozen) {
            var dYaw = yaw - lastYaw
            if (dYaw > PI) dYaw -= (2 * PI).toFloat() else if (dYaw < -PI) dYaw += (2 * PI).toFloat()
            onMove(dYaw, lastPitch - pitch)
        }
        lastYaw = yaw
        lastPitch = pitch
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
}
