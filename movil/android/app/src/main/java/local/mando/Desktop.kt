package local.mando

/** Un gesto del pad y lo que hace en el computador, para la hoja de gestos. */
data class Gesture(val fingers: Int, val motion: String, val result: String)

/**
 * Sistema del computador, según el QR. El pad imita su touchpad: el clic derecho es igual en
 * todos (dos dedos o la esquina inferior derecha) y los tres dedos hacen lo mismo que ahí.
 */
enum class Desktop(val label: String, threeFingers: List<Gesture>) {
    MAC("macOS", listOf(
        Gesture(3, "Desliza hacia arriba", "Mission Control"),
        Gesture(3, "Desliza a los lados", "Cambiar de escritorio"),
    )),
    WINDOWS("Windows", listOf(
        Gesture(3, "Desliza hacia arriba", "Vista de tareas"),
        Gesture(3, "Desliza hacia abajo", "Mostrar el escritorio"),
        Gesture(3, "Desliza a los lados", "Cambiar de app"),
    )),
    LINUX("Ubuntu", listOf(
        Gesture(3, "Desliza hacia arriba", "Actividades"),
        Gesture(3, "Desliza a los lados", "Cambiar de espacio de trabajo"),
    ));

    val gestures = listOf(
        Gesture(1, "Toca", "Clic"),
        Gesture(2, "Toca", "Clic derecho"),
        Gesture(1, "Toca la esquina inferior derecha", "Clic derecho"),
        Gesture(2, "Desliza", "Desplazar"),
        Gesture(1, "Toca dos veces y arrastra", "Arrastrar"),
    ) + threeFingers

    companion object {
        /** Valor de `o` en el QR. Sin `o` es un QR de antes de este campo, que solo hacía el Mac. */
        fun fromQr(o: String?): Desktop? = when (o) {
            null, "mac" -> MAC
            "windows" -> WINDOWS
            "linux" -> LINUX
            else -> null
        }
    }
}

/** Deslizar con tres dedos. El ordinal es la carga del paquete `gesto`. */
enum class Swipe { UP, DOWN, LEFT, RIGHT }
