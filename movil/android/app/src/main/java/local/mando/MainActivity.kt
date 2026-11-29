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
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.VolumeDown
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.InetAddress
import kotlin.math.hypot
import androidx.compose.ui.input.key.Key as ComposeKey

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

enum class Tab(val label: String, val icon: ImageVector) {
    TOUCHPAD("Touchpad", Icons.Filled.TouchApp),
    MEDIA("Multimedia", Icons.Filled.PlayCircle),
    SETTINGS("Ajustes", Icons.Filled.Settings),
}

@Composable
fun RemoteScreen(link: Link, onForget: () -> Unit) {
    var tab by remember { mutableStateOf(Tab.TOUCHPAD) }
    val prefs = LocalContext.current.getSharedPreferences("mando", Context.MODE_PRIVATE)
    var speed by remember { mutableFloatStateOf(prefs.getFloat("speed", 1.5f)) }

    Scaffold(
        bottomBar = {
            NavigationBar {
                Tab.entries.forEach {
                    NavigationBarItem(
                        selected = tab == it, onClick = { tab = it },
                        icon = { Icon(it.icon, null) }, label = { Text(it.label) },
                    )
                }
            }
        },
    ) { padding ->
        Column(
            Modifier.padding(padding).consumeWindowInsets(padding).imePadding().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            when (tab) {
                Tab.TOUCHPAD -> {
                    Pad(link, speed, Modifier.weight(1f))
                    TypingField(link)
                }
                Tab.MEDIA -> MediaControls(link, Modifier.weight(1f))
                Tab.SETTINGS -> Settings(
                    link, speed,
                    onSpeed = { speed = it },
                    onSpeedDone = { prefs.edit().putFloat("speed", speed).apply() },
                    onForget = onForget,
                )
            }
        }
    }
}

@Composable
fun MediaControls(link: Link, modifier: Modifier) {
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterVertically)) {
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
}

@Composable
fun Settings(link: Link, speed: Float, onSpeed: (Float) -> Unit, onSpeedDone: () -> Unit, onForget: () -> Unit) {
    var askPower by remember { mutableStateOf(false) }
    Text("Velocidad del cursor", style = MaterialTheme.typography.titleMedium)
    Slider(value = speed, valueRange = 0.5f..5f, onValueChange = onSpeed, onValueChangeFinished = onSpeedDone)
    OutlinedButton(onClick = { askPower = true }, modifier = Modifier.fillMaxWidth()) { Text("Apagar o suspender el Mac") }
    OutlinedButton(onClick = onForget, modifier = Modifier.fillMaxWidth()) { Text("Desvincular este Mac") }
    if (askPower) {
        AlertDialog(
            onDismissRequest = { askPower = false },
            title = { Text("¿Apagar el Mac?") },
            confirmButton = { TextButton(onClick = { link.power(shutdown = true); askPower = false }) { Text("Apagar") } },
            dismissButton = { TextButton(onClick = { link.power(shutdown = false); askPower = false }) { Text("Suspender") } },
        )
    }
}

// Tiempos de tocar dos veces y arrastrar. 500 ms de gracia, igual que libinput: alcanza para
// reacomodar el dedo en una pantalla chica sin que la selección se corte.
private const val DOUBLE_TAP_MS = 300L
private const val DRAG_GRACE_MS = 500L

/**
 * Touchpad. Un dedo mueve el cursor, dos dedos desplazan. Tocar la mitad izquierda es clic y
 * la derecha clic derecho, como las zonas de un trackpad. Tocar y al tiro tocar de nuevo y
 * arrastrar mantiene el botón presionado (seleccionar texto, mover ventanas); al levantar el dedo
 * queda presionado DRAG_GRACE_MS por si vuelve, y un toque lo suelta al tiro.
 * Envía al Mac el movimiento final en puntos de pantalla.
 */
@Composable
fun Pad(link: Link, speed: Float, modifier: Modifier) {
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val currentSpeed by rememberUpdatedState(speed)
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(28.dp))
            .background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .pointerInput(Unit) {
                val slop = viewConfiguration.touchSlop
                var lastLeftTap = 0L
                var dragging = false
                var release: Job? = null
                awaitEachGesture {
                    val down = awaitFirstDown()
                    release?.cancel()
                    val armed = !dragging && down.uptimeMillis - lastLeftTap < DOUBLE_TAP_MS
                    var travel = 0f
                    var fingers = 1
                    var lastUp = down.uptimeMillis
                    do {
                        val event = awaitPointerEvent()
                        lastUp = event.changes.first().uptimeMillis
                        val pressed = event.changes.filter { it.pressed }
                        fingers = maxOf(fingers, pressed.size)
                        if (pressed.isNotEmpty()) {
                            val delta = pressed.fold(Offset.Zero) { sum, c -> sum + c.positionChange() } / pressed.size.toFloat()
                            travel += delta.getDistance()
                            if (travel >= slop) {
                                val dx = delta.x.toDp().value
                                val dy = delta.y.toDp().value
                                if (fingers >= 2) {
                                    link.scroll(dx, dy)
                                } else {
                                    if (armed && !dragging) {
                                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                        link.button(down = true)
                                        dragging = true
                                    }
                                    // Aceleración: llegan ~120 eventos/s, así que el largo de cada uno es la
                                    // velocidad del dedo. Lento queda casi 1:1 para apuntar fino; rápido cruza
                                    // la pantalla de una pasada. calibración: 0.25 a ojo, ajustar probando.
                                    val gain = currentSpeed * (1 + hypot(dx, dy) * 0.25f)
                                    link.move(dx * gain, dy * gain)
                                }
                            }
                        }
                        event.changes.forEach { it.consume() }
                    } while (event.changes.any { it.pressed })
                    lastLeftTap = 0L
                    when {
                        travel < slop && dragging -> {
                            link.button(down = false)
                            dragging = false
                        }
                        travel < slop -> {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            val right = down.position.x > size.width / 2
                            link.click(right)
                            if (!right) lastLeftTap = lastUp
                        }
                        dragging -> release = scope.launch {
                            delay(DRAG_GRACE_MS)
                            link.button(down = false)
                            dragging = false
                        }
                    }
                }
            },
    ) {
        listOf("Clic", "Clic derecho").forEachIndexed { i, label ->
            if (i == 1) VerticalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Box(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.BottomCenter) {
                Text(label, Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/**
 * Lo que escribes llega al Mac al tiro: se envía la diferencia entre lo escrito y lo ya enviado,
 * así funcionan las sugerencias. Enter del teclado es Enter en el Mac. Al cerrar el teclado el
 * campo se limpia, porque lo que ya se envió vive en el Mac.
 */
@Composable
fun TypingField(link: Link) {
    var sent by remember { mutableStateOf("") }
    val focus = LocalFocusManager.current
    val keyboardOpen = WindowInsets.isImeVisible
    LaunchedEffect(keyboardOpen) {
        if (!keyboardOpen) {
            sent = ""
            focus.clearFocus()
        }
    }
    OutlinedTextField(
        value = sent,
        onValueChange = { new ->
            val common = sent.commonPrefixWith(new).length
            repeat(sent.length - common) { link.key(Key.BACKSPACE) }
            if (new.length > common) link.text(new.substring(common))
            sent = new
        },
        placeholder = { Text("Escribe en el Mac") },
        singleLine = true,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
        keyboardActions = KeyboardActions(onSend = { link.key(Key.ENTER); sent = "" }),
        modifier = Modifier.fillMaxWidth().onPreviewKeyEvent {
            // Con el campo vacío el teclado no cambia el texto, solo manda la tecla de borrar.
            val erase = it.key == ComposeKey.Backspace && it.type == KeyEventType.KeyDown && sent.isEmpty()
            if (erase) link.key(Key.BACKSPACE)
            erase
        },
    )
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
