package local.mando

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Bedtime
import androidx.compose.material.icons.outlined.Keyboard
import androidx.compose.material.icons.outlined.PowerSettingsNew
import androidx.compose.material.icons.outlined.TouchApp
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Typography
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.dropWhile
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.InetAddress
import kotlin.math.abs
import kotlin.math.hypot
import androidx.compose.ui.input.key.Key as ComposeKey

const val PORT = 47123

/** Un Mac vinculado con su canal abierto. */
class Session(val pairing: Pairing, val link: Link)

class MainActivity : ComponentActivity() {
    private var session by mutableStateOf<Session?>(null)
    private val prefs by lazy { getSharedPreferences("mando", MODE_PRIVATE) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // El tema es siempre oscuro, así que los íconos del sistema van claros aunque el teléfono esté en modo claro.
        val bars = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = bars, navigationBarStyle = bars)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContent {
            MandoTheme {
                val current = session
                if (current == null) {
                    ConnectScreen(
                        saved = prefs.getString("pairing", null)?.let(Pairing::parse),
                        onConnected = { pairing, link ->
                            prefs.edit().putString("pairing", pairing.raw).apply()
                            session = Session(pairing, link)
                        },
                    )
                } else {
                    RemoteScreen(current, onForget = {
                        prefs.edit().remove("pairing").apply()
                        current.link.close()
                        session = null
                    })
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        session?.link?.close()
    }

    // Los botones de volumen del teléfono manejan el volumen del Mac mientras hay conexión.
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val key = when (keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> Key.VOLUME_UP
            KeyEvent.KEYCODE_VOLUME_DOWN -> Key.VOLUME_DOWN
            else -> null
        }
        val current = session ?: return super.onKeyDown(keyCode, event)
        if (key == null) return super.onKeyDown(keyCode, event)
        current.link.key(key)
        return true
    }
}

// Paleta zinc, como shadcn: un tema oscuro fijo en vez de los colores dinámicos del sistema.
private val Zinc950 = Color(0xFF09090B)
private val Zinc925 = Color(0xFF0F0F11)
private val Zinc900 = Color(0xFF18181B)
private val Zinc800 = Color(0xFF27272A)
private val Zinc700 = Color(0xFF3F3F46)
private val Zinc400 = Color(0xFFA1A1AA)
private val Zinc50 = Color(0xFFFAFAFA)
private val Lime = Color(0xFFA3E635)
private val Red = Color(0xFFF87171)

private fun geist(weight: Int) =
    Font(R.font.geist, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)))

private val Geist = FontFamily(geist(400), geist(500), geist(600))
private val GeistMono = FontFamily(
    Font(R.font.geist_mono, FontWeight.Normal, variationSettings = FontVariation.Settings(FontVariation.weight(400))),
)

private fun Typography.withFamily(f: FontFamily) = Typography(
    displayLarge.copy(fontFamily = f), displayMedium.copy(fontFamily = f), displaySmall.copy(fontFamily = f),
    headlineLarge.copy(fontFamily = f), headlineMedium.copy(fontFamily = f), headlineSmall.copy(fontFamily = f),
    titleLarge.copy(fontFamily = f), titleMedium.copy(fontFamily = f), titleSmall.copy(fontFamily = f),
    bodyLarge.copy(fontFamily = f), bodyMedium.copy(fontFamily = f), bodySmall.copy(fontFamily = f),
    labelLarge.copy(fontFamily = f), labelMedium.copy(fontFamily = f), labelSmall.copy(fontFamily = f),
)

@Composable
fun MandoTheme(content: @Composable () -> Unit) {
    val scheme = darkColorScheme(
        primary = Zinc50, onPrimary = Zinc950,
        secondaryContainer = Zinc800, onSecondaryContainer = Zinc50,
        background = Zinc950, onBackground = Zinc50,
        surface = Zinc950, onSurface = Zinc50, onSurfaceVariant = Zinc400,
        surfaceContainerLow = Zinc950, surfaceContainer = Zinc900, surfaceContainerHigh = Zinc900,
        surfaceContainerHighest = Zinc800,
        outline = Zinc700, outlineVariant = Zinc800,
        error = Red,
    )
    MaterialTheme(colorScheme = scheme, typography = Typography().withFamily(Geist)) {
        Surface(Modifier.fillMaxSize(), content = content)
    }
}

/** `null` si no hay respuesta: host inalcanzable o código incorrecto (el Mac no responde a firmas inválidas). */
suspend fun connect(host: String, code: String, phone: String): Link? = withContext(Dispatchers.IO) {
    val link = runCatching { Link(InetAddress.getByName(host), PORT, code) }.getOrNull() ?: return@withContext null
    if (link.hello(phone)) link else null.also { link.close() }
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
    // El nombre que el usuario le puso al teléfono en Ajustes; si no hay, el modelo.
    val phone = remember { Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL }

    LaunchedEffect(pairing, computers.toList()) {
        val p = pairing ?: return@LaunchedEffect
        failed = false
        val hosts = (computers.filter { it.name == p.name }.map { it.host } + p.hosts).distinct()
        for (host in hosts) {
            connect(host, p.code, phone)?.let { onConnected(p, it); return@LaunchedEffect }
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
            p == null -> Text("Abre Mando en el computador y escanea el QR que aparece.")
            failed -> Text(
                "No se pudo conectar con ${p.name}. Revisa que esté encendido y en la misma red, o escanea su QR de nuevo.",
                color = MaterialTheme.colorScheme.error,
            )
            else -> Text("Conectando con ${p.name}…", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (p == null || failed || notMando) {
            Button(onClick = ::scan, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp)) {
                Text("Escanear QR")
            }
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

/** El pad ocupa casi todo; abajo flota el dock, o el campo de texto mientras el teclado está abierto. */
@Composable
fun RemoteScreen(session: Session, onForget: () -> Unit) {
    val link = session.link
    val prefs = LocalContext.current.getSharedPreferences("mando", Context.MODE_PRIVATE)
    var speed by remember { mutableFloatStateOf(prefs.getFloat("speed", 1.5f)) }
    var typing by remember { mutableStateOf(false) }
    var settings by remember { mutableStateOf(false) }
    var gestures by remember { mutableStateOf(false) }
    // Alto del dock (o del campo de texto) con su margen: la esquina de clic derecho va justo encima.
    var dockHeight by remember { mutableIntStateOf(0) }
    val desktop = session.pairing.desktop

    Column(
        Modifier.safeDrawingPadding().padding(horizontal = 16.dp).padding(bottom = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(Modifier.height(56.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(8.dp).background(Lime, CircleShape))
            Spacer(Modifier.width(10.dp))
            Text(session.pairing.name, style = MaterialTheme.typography.titleMedium)
        }
        Box(Modifier.weight(1f)) {
            Pad(link, speed, with(LocalDensity.current) { dockHeight.toDp() }, Modifier.fillMaxSize())
            GesturesPill(desktop, onClick = { gestures = true }, Modifier.align(Alignment.TopCenter).padding(12.dp))
            val bottom = Modifier.align(Alignment.BottomCenter).onSizeChanged { dockHeight = it.height }.padding(12.dp)
            if (typing) {
                TypingField(link, onClose = { typing = false }, bottom)
            } else {
                Dock(link, onKeyboard = { typing = true }, onSettings = { settings = true }, bottom)
            }
        }
    }
    if (gestures) GesturesSheet(desktop, onDismiss = { gestures = false })
    if (settings) {
        SettingsSheet(
            link, speed,
            onSpeed = { speed = it },
            onSpeedDone = { prefs.edit().putFloat("speed", speed).apply() },
            onForget = onForget,
            onDismiss = { settings = false },
        )
    }
}

@Composable
fun Dock(link: Link, onKeyboard: () -> Unit, onSettings: () -> Unit, modifier: Modifier) {
    Surface(
        modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        color = Zinc900.copy(alpha = 0.92f),
        border = BorderStroke(1.dp, Zinc700),
        shadowElevation = 12.dp,
    ) {
        Row(Modifier.padding(6.dp), verticalAlignment = Alignment.CenterVertically) {
            DockButton(Icons.Outlined.Keyboard, "Teclado", onKeyboard)
            DockDivider()
            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                DockButton(Icons.Rounded.SkipPrevious, "Anterior") { link.key(Key.PREVIOUS) }
                FilledIconButton(
                    onClick = { link.key(Key.PLAY_PAUSE) },
                    modifier = Modifier.width(64.dp).height(52.dp),
                    shape = RoundedCornerShape(12.dp),
                ) { Icon(Icons.Rounded.PlayArrow, "Reproducir o pausar") }
                DockButton(Icons.Rounded.SkipNext, "Siguiente") { link.key(Key.NEXT) }
            }
            DockDivider()
            DockButton(Icons.Outlined.Tune, "Ajustes", onSettings)
        }
    }
}

@Composable
private fun DockButton(icon: ImageVector, description: String, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.size(52.dp), shape = RoundedCornerShape(12.dp)) {
        Icon(icon, description)
    }
}

@Composable
private fun DockDivider() = VerticalDivider(Modifier.height(28.dp), color = Zinc700)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsSheet(
    link: Link,
    speed: Float,
    onSpeed: (Float) -> Unit,
    onSpeedDone: () -> Unit,
    onForget: () -> Unit,
    onDismiss: () -> Unit,
) {
    var askShutdown by remember { mutableStateOf(false) }
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Zinc950, shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)) {
        Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
            Column {
                Row {
                    Text("Velocidad del cursor", Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
                    Text(
                        "%.1f×".format(speed),
                        style = TextStyle(fontFamily = GeistMono),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Slider(value = speed, valueRange = 0.5f..5f, onValueChange = onSpeed, onValueChangeFinished = onSpeedDone)
            }
            Column(Modifier.clip(RoundedCornerShape(12.dp)).border(1.dp, Zinc800, RoundedCornerShape(12.dp))) {
                SheetRow(Icons.Outlined.Bedtime, "Suspender", Zinc50) { link.power(shutdown = false); onDismiss() }
                HorizontalDivider(color = Zinc800)
                SheetRow(Icons.Outlined.PowerSettingsNew, "Apagar", Red) { askShutdown = true }
            }
            TextButton(onClick = onForget, modifier = Modifier.fillMaxWidth()) {
                Text("Desvincular este computador", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
    if (askShutdown) {
        AlertDialog(
            onDismissRequest = { askShutdown = false },
            title = { Text("¿Apagar el computador?") },
            confirmButton = { TextButton(onClick = { link.power(shutdown = true); askShutdown = false; onDismiss() }) { Text("Apagar") } },
            dismissButton = { TextButton(onClick = { askShutdown = false }) { Text("Cancelar") } },
        )
    }
}

@Composable
private fun SheetRow(icon: ImageVector, label: String, color: Color, onClick: () -> Unit) {
    TextButton(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth().height(52.dp),
        shape = RoundedCornerShape(0.dp),
    ) {
        Icon(icon, null, tint = color)
        Spacer(Modifier.width(12.dp))
        Text(label, Modifier.weight(1f), color = color, style = MaterialTheme.typography.bodyLarge)
    }
}

// Tiempos de tocar dos veces y arrastrar. 500 ms de gracia, igual que libinput: alcanza para
// reacomodar el dedo en una pantalla chica sin que la selección se corte.
private const val DOUBLE_TAP_MS = 300L
private const val DRAG_GRACE_MS = 500L
// Esquina de clic derecho: mitad derecha del pad, este alto, justo encima del dock (como la de Windows).
private val CORNER_HEIGHT = 88.dp
// Recorrido con tres dedos para que cuente como gesto: largo, para no confundirlo con un toque.
private val SWIPE_DISTANCE = 48.dp
// Inercia del scroll: la velocidad se multiplica por FLING_DECAY cada 16 ms (unos 200 ms de
// constante de tiempo) y para bajo FLING_STOP dp/s. calibración: a ojo, ajustar probando.
private const val FLING_DECAY = 0.92f
private const val FLING_STOP = 50f

/**
 * Touchpad. Un dedo mueve el cursor y dos desplazan; al soltar, el scroll sigue y se frena de a poco
 * como en el touchpad del sistema, y un toque lo detiene. Tocar es clic; tocar con dos dedos o en la
 * esquina inferior derecha es clic derecho. Deslizar con tres dedos manda un gesto, uno por
 * deslizada, y el computador lo traduce al suyo. Tocar y al tiro tocar de nuevo y arrastrar
 * mantiene el botón presionado (seleccionar texto, mover ventanas); al levantar el dedo queda
 * presionado DRAG_GRACE_MS por si vuelve, y un toque lo suelta al tiro.
 * Envía el movimiento final en puntos de pantalla. `bottomInset`: lo que tapa el dock abajo.
 */
@Composable
fun Pad(link: Link, speed: Float, bottomInset: Dp, modifier: Modifier) {
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val currentSpeed by rememberUpdatedState(speed)
    val currentInset by rememberUpdatedState(bottomInset)
    val shape = RoundedCornerShape(20.dp)
    Box(
        modifier.clip(shape).background(Zinc925).border(1.dp, Zinc800, shape)
            .drawBehind {
                // Grilla de puntos: marca la superficie táctil sin texto encima.
                val step = 20.dp.toPx()
                val radius = 1.dp.toPx()
                var y = step / 2
                while (y < size.height) {
                    var x = step / 2
                    while (x < size.width) {
                        drawCircle(Zinc800, radius, Offset(x, y))
                        x += step
                    }
                    y += step
                }
            }
            .pointerInput(Unit) {
                val slop = viewConfiguration.touchSlop
                var lastLeftTap = 0L
                var dragging = false
                var release: Job? = null
                var fling: Job? = null
                awaitEachGesture {
                    val down = awaitFirstDown()
                    release?.cancel()
                    fling?.cancel()
                    val armed = !dragging && down.uptimeMillis - lastLeftTap < DOUBLE_TAP_MS
                    var travel = 0f
                    var fingers = 1
                    var lastUp = down.uptimeMillis
                    var swipe = Offset.Zero
                    var swiped = false
                    val scrollVelocity = VelocityTracker()
                    var scrolled = Offset.Zero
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
                                when {
                                    fingers >= 3 -> if (!swiped) {
                                        swipe += delta
                                        if (swipe.getDistance() >= SWIPE_DISTANCE.toPx()) {
                                            link.swipe(
                                                if (abs(swipe.x) > abs(swipe.y)) {
                                                    if (swipe.x < 0) Swipe.LEFT else Swipe.RIGHT
                                                } else {
                                                    if (swipe.y < 0) Swipe.UP else Swipe.DOWN
                                                },
                                            )
                                            haptic.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                                            swiped = true
                                        }
                                    }
                                    fingers == 2 -> {
                                        scrolled += delta
                                        scrollVelocity.addPosition(lastUp, scrolled)
                                        link.scroll(dx, dy)
                                    }
                                    else -> {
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
                        }
                        event.changes.forEach { it.consume() }
                    } while (event.changes.any { it.pressed })
                    lastLeftTap = 0L
                    val cornerBottom = size.height - currentInset.toPx()
                    val inCorner = down.position.x > size.width / 2 &&
                        down.position.y in (cornerBottom - CORNER_HEIGHT.toPx())..cornerBottom
                    when {
                        travel < slop && dragging -> {
                            link.button(down = false)
                            dragging = false
                        }
                        // Tocar con tres dedos no hace nada, igual que en el trackpad.
                        travel < slop && fingers >= 3 -> Unit
                        travel < slop -> {
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            val right = fingers == 2 || inCorner
                            link.click(right)
                            if (!right) lastLeftTap = lastUp
                        }
                        fingers == 2 -> {
                            val v = scrollVelocity.calculateVelocity()
                            var velocity = Offset(v.x.toDp().value, v.y.toDp().value)
                            fling = scope.launch {
                                while (velocity.getDistance() > FLING_STOP) {
                                    delay(16)
                                    link.scroll(velocity.x * 0.016f, velocity.y * 0.016f)
                                    velocity *= FLING_DECAY
                                }
                            }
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
        val cornerShape = RoundedCornerShape(topStart = 14.dp)
        Box(
            Modifier.align(Alignment.BottomEnd).padding(bottom = bottomInset)
                .fillMaxWidth(0.5f).height(CORNER_HEIGHT)
                .background(Zinc800.copy(alpha = 0.35f), cornerShape).border(1.dp, Zinc700, cornerShape),
            contentAlignment = Alignment.Center,
        ) {
            Text("Clic derecho", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.labelLarge)
        }
    }
}

/** Dice qué sistema imita el pad y abre la lista de gestos. */
@Composable
fun GesturesPill(desktop: Desktop, onClick: () -> Unit, modifier: Modifier) {
    Surface(onClick = onClick, modifier = modifier, shape = CircleShape, color = Zinc950, border = BorderStroke(1.dp, Zinc800)) {
        Row(Modifier.height(36.dp).padding(start = 10.dp, end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.TouchApp, null, Modifier.size(16.dp), tint = Zinc400)
            Spacer(Modifier.width(8.dp))
            Text("Gestos de ${desktop.label}", color = Zinc400, style = MaterialTheme.typography.labelLarge)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GesturesSheet(desktop: Desktop, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Zinc950, shape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)) {
        Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Gestos de ${desktop.label}", style = MaterialTheme.typography.titleMedium)
            Column(Modifier.border(1.dp, Zinc800, RoundedCornerShape(12.dp))) {
                desktop.gestures.forEachIndexed { i, gesture ->
                    if (i > 0) HorizontalDivider(color = Zinc800)
                    Row(Modifier.heightIn(min = 56.dp).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Row(Modifier.width(44.dp), horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally)) {
                            repeat(gesture.fingers) { Box(Modifier.size(8.dp).background(Zinc50, CircleShape)) }
                        }
                        Spacer(Modifier.width(14.dp))
                        Text(gesture.motion, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                        Text(gesture.result, color = Zinc400, style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
        }
    }
}

/**
 * Lo que escribes llega al Mac al tiro: se envía la diferencia entre lo escrito y lo ya enviado,
 * así funcionan las sugerencias. Enter del teclado es Enter en el Mac. Abre el teclado al
 * aparecer y se cierra cuando el teclado se cierra, porque lo que ya se envió vive en el Mac.
 */
@Composable
fun TypingField(link: Link, onClose: () -> Unit, modifier: Modifier) {
    var sent by remember { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    val keyboardOpen by rememberUpdatedState(WindowInsets.isImeVisible)
    LaunchedEffect(Unit) {
        focus.requestFocus()
        snapshotFlow { keyboardOpen }.dropWhile { !it }.first { !it }
        onClose()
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
        shape = RoundedCornerShape(12.dp),
        colors = OutlinedTextFieldDefaults.colors(focusedContainerColor = Zinc900, unfocusedContainerColor = Zinc900),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
        keyboardActions = KeyboardActions(onSend = { link.key(Key.ENTER); sent = "" }),
        modifier = modifier.fillMaxWidth().focusRequester(focus).onPreviewKeyEvent {
            // Con el campo vacío el teclado no cambia el texto, solo manda la tecla de borrar.
            val erase = it.key == ComposeKey.Backspace && it.type == KeyEventType.KeyDown && sent.isEmpty()
            if (erase) link.key(Key.BACKSPACE)
            erase
        },
    )
}
