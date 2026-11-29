package local.mando

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Backspace
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.PowerSettingsNew
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.automirrored.filled.VolumeDown
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.InetAddress
import kotlin.math.hypot

const val PORT = 47123

class MainActivity : ComponentActivity() {
    private var link by mutableStateOf<Link?>(null)
    private val prefs by lazy { getSharedPreferences("mando", MODE_PRIVATE) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContent {
            MandoTheme {
                val current = link
                if (current == null) {
                    ConnectScreen(
                        saved = prefs.getString("pairing", null)?.let(Pairing::parse),
                        onConnected = { pairing, connected ->
                            prefs.edit().putString("pairing", pairing.raw).apply()
                            link = connected
                        },
                    )
                } else {
                    RemoteScreen(current, onForget = {
                        prefs.edit().remove("pairing").apply()
                        current.close()
                        link = null
                    })
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        link?.close()
    }

    // Los botones de volumen del teléfono manejan el volumen del Mac mientras hay conexión.
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val key = when (keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> Key.VOLUME_UP
            KeyEvent.KEYCODE_VOLUME_DOWN -> Key.VOLUME_DOWN
            else -> null
        }
        val current = link ?: return super.onKeyDown(keyCode, event)
        if (key == null) return super.onKeyDown(keyCode, event)
        current.key(key)
        return true
    }
}

@Composable
fun MandoTheme(content: @Composable () -> Unit) {
    val scheme = if (Build.VERSION.SDK_INT >= 31) dynamicDarkColorScheme(LocalContext.current) else darkColorScheme()
    MaterialTheme(colorScheme = scheme) { Surface(Modifier.fillMaxSize(), content = content) }
}

/** `null` si no hay respuesta: host inalcanzable o código incorrecto (el Mac no responde a firmas inválidas). */
suspend fun connect(host: String, code: String): Link? = withContext(Dispatchers.IO) {
    val link = runCatching { Link(InetAddress.getByName(host), PORT, code) }.getOrNull() ?: return@withContext null
    if (link.hello()) link else null.also { link.close() }
}

data class Computer(val name: String, val host: String)

/**
 * Sin vínculo: pide escanear el QR del Mac. Con vínculo: se conecta solo, probando primero
 * la IP que anuncia Bonjour con ese nombre (por si cambió) y después las del QR.
 * Si Bonjour encuentra el Mac más tarde, vuelve a intentar.
 */
@Composable
fun ConnectScreen(saved: Pairing?, onConnected: (Pairing, Link) -> Unit) {
    val context = LocalContext.current
    var pairing by remember { mutableStateOf(saved) }
    var failed by remember { mutableStateOf(false) }
    var notMando by remember { mutableStateOf(false) }
    val computers = rememberComputers()

    LaunchedEffect(pairing, computers.toList()) {
        val p = pairing ?: return@LaunchedEffect
        failed = false
        val hosts = (computers.filter { it.name == p.name }.map { it.host } + p.hosts).distinct()
        for (host in hosts) {
            connect(host, p.code)?.let { onConnected(p, it); return@LaunchedEffect }
        }
        failed = true
    }

    fun scan() {
        notMando = false
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(context, options).startScan().addOnSuccessListener { code ->
            val scanned = code.rawValue?.let(Pairing::parse)
            if (scanned == null) notMando = true else pairing = scanned
        }
    }

    Column(
        Modifier.safeDrawingPadding().padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("Mando", style = MaterialTheme.typography.headlineLarge)
        val p = pairing
        when {
            notMando -> Text("Ese QR no es de Mando.", color = MaterialTheme.colorScheme.error)
            p == null -> Text("Abre Mando en el Mac y escanea el QR que aparece.")
            failed -> Text(
                "No se pudo conectar con ${p.name}. Revisa que esté encendido y en la misma red, o escanea su QR de nuevo.",
                color = MaterialTheme.colorScheme.error,
            )
            else -> Text("Conectando con ${p.name}…", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (p == null || failed || notMando) {
            Button(onClick = ::scan, modifier = Modifier.fillMaxWidth()) { Text("Escanear QR") }
        }
    }
}

/** Macs que anuncian `_mando._udp` en la red local, por Bonjour. */
@Composable
fun rememberComputers(): List<Computer> {
    val context = LocalContext.current
    val found = remember { mutableStateListOf<Computer>() }
    DisposableEffect(Unit) {
        val nsd = context.getSystemService(NsdManager::class.java)
        val main = Handler(Looper.getMainLooper())
        val listener = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(info: NsdServiceInfo) {
                // shortcut: NsdManager resuelve de a uno; con varios Macs al mismo tiempo alguno puede no aparecer hasta reabrir.
                @Suppress("DEPRECATION")
                nsd.resolveService(info, object : NsdManager.ResolveListener {
                    override fun onServiceResolved(resolved: NsdServiceInfo) {
                        @Suppress("DEPRECATION")
                        val address = resolved.host?.hostAddress ?: return
                        main.post {
                            found.removeAll { it.name == resolved.serviceName }
                            found += Computer(resolved.serviceName, address)
                        }
                    }
                    override fun onResolveFailed(info: NsdServiceInfo, error: Int) = Unit
                })
            }
            override fun onServiceLost(info: NsdServiceInfo) {
                main.post { found.removeAll { it.name == info.serviceName } }
            }
            override fun onDiscoveryStarted(type: String) = Unit
            override fun onDiscoveryStopped(type: String) = Unit
            override fun onStartDiscoveryFailed(type: String, error: Int) = Unit
            override fun onStopDiscoveryFailed(type: String, error: Int) = Unit
        }
        nsd.discoverServices("_mando._udp", NsdManager.PROTOCOL_DNS_SD, listener)
        onDispose { runCatching { nsd.stopServiceDiscovery(listener) } }
    }
    return found
}

@Composable
fun RemoteScreen(link: Link, onForget: () -> Unit) {
    var typing by remember { mutableStateOf(false) }
    var askPower by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val prefs = context.getSharedPreferences("mando", Context.MODE_PRIVATE)
    var pointerMode by remember { mutableStateOf(prefs.getBoolean("pointerMode", false)) }
    // Cada modo guarda su velocidad: no se sienten igual.
    val speedKey = if (pointerMode) "pointerSpeed" else "speed"
    var speed by remember(pointerMode) { mutableFloatStateOf(prefs.getFloat(speedKey, 1.5f)) }
    val currentSpeed by rememberUpdatedState(speed)
    val pointer = remember(pointerMode) {
        // calibración: con 1,5 cruzar una pantalla de ~1500 pt pide unos 23° de muñeca.
        if (pointerMode) {
            AirPointer(context) { dx, dy ->
                val gain = currentSpeed * 2500f
                // Quieto, el filtro igual entrega restos mínimos; mandarlos tendría al Mac
                // creyendo que el teléfono sigue moviendo el cursor.
                if (hypot(dx * gain, dy * gain) > 0.1f) link.move(dx * gain, dy * gain)
            }
        } else null
    }
    // Solo con la app al frente: en el bolsillo no debe mover nada.
    if (pointer != null) LifecycleResumeEffect(pointer) {
        pointer.start()
        onPauseOrDispose { pointer.stop() }
    }

    Column(
        Modifier.safeDrawingPadding().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Mando", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
            IconButton(onClick = { typing = !typing }) { Icon(Icons.Filled.Keyboard, "Teclado") }
            IconButton(onClick = { askPower = true }) { Icon(Icons.Filled.PowerSettingsNew, "Apagar o suspender") }
            IconButton(onClick = onForget) { Icon(Icons.Filled.LinkOff, "Desvincular este Mac") }
        }
        if (typing) TypingField(link)
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            listOf("Touchpad" to false, "Puntero" to true).forEachIndexed { i, (label, mode) ->
                SegmentedButton(
                    selected = pointerMode == mode,
                    onClick = {
                        pointerMode = mode
                        prefs.edit().putBoolean("pointerMode", mode).apply()
                    },
                    shape = SegmentedButtonDefaults.itemShape(i, 2),
                ) { Text(label) }
            }
        }
        Pad(link, speed, pointer, Modifier.weight(1f))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Velocidad")
            Slider(
                value = speed, valueRange = 0.5f..5f,
                onValueChange = { speed = it },
                onValueChangeFinished = { prefs.edit().putFloat(speedKey, speed).apply() },
            )
        }
        ButtonRow(
            Icons.Filled.SkipPrevious to { link.key(Key.PREVIOUS) },
            Icons.Filled.PlayArrow to { link.key(Key.PLAY_PAUSE) },
            Icons.Filled.SkipNext to { link.key(Key.NEXT) },
            descriptions = listOf("Anterior", "Reproducir o pausar", "Siguiente"),
        )
        ButtonRow(
            Icons.AutoMirrored.Filled.VolumeOff to { link.key(Key.MUTE) },
            Icons.AutoMirrored.Filled.VolumeDown to { link.key(Key.VOLUME_DOWN) },
            Icons.AutoMirrored.Filled.VolumeUp to { link.key(Key.VOLUME_UP) },
            descriptions = listOf("Silenciar", "Bajar volumen", "Subir volumen"),
        )
    }

    if (askPower) {
        AlertDialog(
            onDismissRequest = { askPower = false },
            title = { Text("¿Apagar el Mac?") },
            confirmButton = { TextButton(onClick = { link.power(shutdown = true); askPower = false }) { Text("Apagar") } },
            dismissButton = { TextButton(onClick = { link.power(shutdown = false); askPower = false }) { Text("Suspender") } },
        )
    }
}

/**
 * Touchpad. Un dedo mueve el cursor, dos dedos desplazan. Tocar es clic; mantener sin moverse
 * o tocar con dos dedos es clic derecho. Envía al Mac el movimiento final en puntos de pantalla.
 */
@Composable
fun Pad(link: Link, speed: Float, pointer: AirPointer?, modifier: Modifier) {
    val haptic = LocalHapticFeedback.current
    val currentSpeed by rememberUpdatedState(speed)
    val currentPointer by rememberUpdatedState(pointer)
    Box(
        modifier.fillMaxWidth().clip(RoundedCornerShape(28.dp))
            .background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .pointerInput(Unit) {
                val slop = viewConfiguration.touchSlop
                val longPress = viewConfiguration.longPressTimeoutMillis
                awaitEachGesture {
                    awaitFirstDown()
                    currentPointer?.frozen = true
                    var travel = 0f
                    var fingers = 1
                    var rightClicked = false
                    do {
                        val waitingLongPress = !rightClicked && fingers == 1 && travel < slop
                        val event = if (waitingLongPress) {
                            withTimeoutOrNull(longPress) { awaitPointerEvent() }
                        } else awaitPointerEvent()
                        if (event == null) {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            link.click(right = true)
                            rightClicked = true
                            continue
                        }
                        val pressed = event.changes.filter { it.pressed }
                        fingers = maxOf(fingers, pressed.size)
                        if (pressed.isNotEmpty()) {
                            val delta = pressed.fold(Offset.Zero) { sum, c -> sum + c.positionChange() } / pressed.size.toFloat()
                            travel += delta.getDistance()
                            if (travel >= slop && !rightClicked) {
                                val dx = delta.x.toDp().value
                                val dy = delta.y.toDp().value
                                if (fingers >= 2) {
                                    link.scroll(dx, dy)
                                } else {
                                    // Aceleración: llegan ~120 eventos/s, así que el largo de cada uno es la
                                    // velocidad del dedo. Lento queda casi 1:1 para apuntar fino; rápido cruza
                                    // la pantalla de una pasada. calibración: 0.25 a ojo, ajustar probando.
                                    val gain = currentSpeed * (1 + hypot(dx, dy) * 0.25f)
                                    link.move(dx * gain, dy * gain)
                                }
                            }
                        }
                        event.changes.forEach { it.consume() }
                    } while (event == null || event.changes.any { it.pressed })
                    currentPointer?.frozen = false
                    if (!rightClicked && travel < slop) {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        link.click(right = fingers >= 2)
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            "Toca para clic, mantén para clic derecho\nDos dedos para desplazar",
            textAlign = TextAlign.Center,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

/** Envía la diferencia entre lo escrito y lo ya enviado, así funcionan el autocorrector y las sugerencias. */
@Composable
fun TypingField(link: Link) {
    var sent by remember { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    OutlinedTextField(
        value = sent,
        onValueChange = { new ->
            val common = sent.commonPrefixWith(new).length
            repeat(sent.length - common) { link.key(Key.BACKSPACE) }
            if (new.length > common) link.text(new.substring(common))
            sent = new
        },
        placeholder = { Text("Escribe en el Mac") },
        trailingIcon = {
            IconButton(onClick = { link.key(Key.BACKSPACE) }) { Icon(Icons.AutoMirrored.Filled.Backspace, "Borrar") }
        },
        singleLine = true,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
        keyboardActions = KeyboardActions(onSend = { link.key(Key.ENTER); sent = "" }),
        modifier = Modifier.fillMaxWidth().focusRequester(focus),
    )
    LaunchedEffect(Unit) { focus.requestFocus() }
}

@Composable
fun ButtonRow(vararg buttons: Pair<ImageVector, () -> Unit>, descriptions: List<String>) {
    Row(Modifier.fillMaxWidth().height(72.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
        buttons.forEachIndexed { i, (icon, action) ->
            FilledTonalIconButton(onClick = action, modifier = Modifier.size(72.dp)) {
                Icon(icon, descriptions[i], Modifier.size(32.dp))
            }
        }
    }
}
