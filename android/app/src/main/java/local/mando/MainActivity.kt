package local.mando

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
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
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
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.InetAddress

const val PORT = 47123

class MainActivity : ComponentActivity() {
    private var link by mutableStateOf<Link?>(null)
    private lateinit var pointer: AirPointer
    private val prefs by lazy { getSharedPreferences("mando", MODE_PRIVATE) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        pointer = AirPointer(this) { dx, dy -> link?.move(dx, dy) }
        setContent {
            MandoTheme {
                val current = link
                if (current == null) {
                    ConnectScreen(
                        savedHost = prefs.getString("host", "")!!,
                        savedCode = prefs.getString("code", "")!!,
                        onConnected = { host, code, connected ->
                            prefs.edit().putString("host", host).putString("code", code).apply()
                            link = connected
                            pointer.start()
                        },
                    )
                } else {
                    RemoteScreen(current, pointer, onDisconnect = {
                        pointer.stop()
                        current.close()
                        link = null
                    })
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (link != null) pointer.start()
    }

    override fun onPause() {
        super.onPause()
        pointer.stop()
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

@Composable
fun ConnectScreen(savedHost: String, savedCode: String, onConnected: (String, String, Link) -> Unit) {
    var host by remember { mutableStateOf(savedHost) }
    var code by remember { mutableStateOf(savedCode) }
    var busy by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val computers = rememberComputers()

    fun attempt() {
        busy = true
        failed = false
        scope.launch {
            val normalized = normalizeCode(code)
            val link = connect(host.trim(), normalized)
            busy = false
            if (link != null) onConnected(host.trim(), normalized, link) else failed = true
        }
    }

    LaunchedEffect(Unit) { if (savedHost.isNotEmpty() && savedCode.isNotEmpty()) attempt() }

    Column(
        Modifier.safeDrawingPadding().padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("Mando", style = MaterialTheme.typography.headlineLarge)
        if (computers.isEmpty()) {
            Text("Buscando Macs con Mando en esta red…", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        computers.forEach { computer ->
            Text(
                computer.name,
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                    .background(
                        if (computer.host == host) MaterialTheme.colorScheme.secondaryContainer
                        else MaterialTheme.colorScheme.surfaceContainerHigh,
                    )
                    .clickable { host = computer.host }
                    .padding(16.dp),
            )
        }
        OutlinedTextField(
            value = host, onValueChange = { host = it }, label = { Text("Dirección del Mac") },
            singleLine = true, modifier = Modifier.fillMaxWidth(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
        )
        OutlinedTextField(
            value = code, onValueChange = { code = it }, label = { Text("Código") },
            singleLine = true, modifier = Modifier.fillMaxWidth(),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, imeAction = ImeAction.Go),
            keyboardActions = KeyboardActions(onGo = { attempt() }),
        )
        if (failed) {
            Text(
                "El Mac no respondió. Revisa el código del menú de Mando y que ambos estén en la misma red.",
                color = MaterialTheme.colorScheme.error,
            )
        }
        Button(onClick = ::attempt, enabled = !busy && host.isNotBlank() && code.isNotBlank(), modifier = Modifier.fillMaxWidth()) {
            Text(if (busy) "Conectando…" else "Conectar")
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
fun RemoteScreen(link: Link, pointer: AirPointer, onDisconnect: () -> Unit) {
    var typing by remember { mutableStateOf(false) }
    var askPower by remember { mutableStateOf(false) }

    Column(
        Modifier.safeDrawingPadding().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Mando", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
            IconButton(onClick = { typing = !typing }) { Icon(Icons.Filled.Keyboard, "Teclado") }
            IconButton(onClick = { askPower = true }) { Icon(Icons.Filled.PowerSettingsNew, "Apagar o suspender") }
            IconButton(onClick = onDisconnect) { Icon(Icons.Filled.LinkOff, "Desconectar") }
        }
        if (typing) TypingField(link)
        Pad(link, pointer, Modifier.weight(1f))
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

/** Toca: clic. Mantén: clic derecho. Arrastra: desplaza. Mientras hay un dedo encima, el cursor no se mueve. */
@Composable
fun Pad(link: Link, pointer: AirPointer, modifier: Modifier) {
    val haptic = LocalHapticFeedback.current
    Box(
        modifier.fillMaxWidth().clip(RoundedCornerShape(28.dp))
            .background(MaterialTheme.colorScheme.surfaceContainerHigh)
            .pointerInput(Unit) {
                detectDragGestures { change, drag ->
                    change.consume()
                    link.scroll(drag.x.toDp().value, drag.y.toDp().value)
                }
            }
            .pointerInput(Unit) {
                detectTapGestures(
                    onPress = {
                        pointer.frozen = true
                        tryAwaitRelease()
                        pointer.frozen = false
                    },
                    onTap = {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        link.click(right = false)
                    },
                    onLongPress = {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        link.click(right = true)
                    },
                )
            },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            "Apunta con el teléfono\nToca para clic, mantén para clic derecho\nArrastra para desplazar",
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
