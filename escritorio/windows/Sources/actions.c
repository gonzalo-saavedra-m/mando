// Traduce comandos del teléfono a eventos de Windows con SendInput. Windows descarta en silencio
// lo que va a ventanas de un proceso con más privilegios (UIPI), como las que corren como administrador.
#include "mando.h"

#include <math.h>
#include <powrprof.h>
#include <shellscalingapi.h>

#include "packet.h"

// Unidades de rueda por dp de scroll del teléfono. WHEEL_DELTA (120) es una muesca, que por defecto
// son 3 líneas, unos 50 px lógicos. El Mac hace 2 px por dp, así que 2 * 120 / 50.
#define WHEEL_PER_DP 4.8f

static bool left_held;

static void send_mouse(DWORD flags, LONG x, LONG y, DWORD data) {
    INPUT in = {.type = INPUT_MOUSE, .mi = {.dx = x, .dy = y, .mouseData = data, .dwFlags = flags}};
    SendInput(1, &in, sizeof in);
}

// Con los botones intercambiados (zurdos), SendInput igual habla del botón físico.
static DWORD button_flag(bool right, bool down) {
    if (GetSystemMetrics(SM_SWAPBUTTON)) right = !right;
    return right ? (down ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_RIGHTUP) : (down ? MOUSEEVENTF_LEFTDOWN : MOUSEEVENTF_LEFTUP);
}

// Mueve el cursor `dx, dy` puntos lógicos, sin salirse de las pantallas. Movimiento absoluto:
// el relativo pasaría por "Mejorar precisión del puntero" y el teléfono ya aplicó su aceleración.
void actions_move(float dx, float dy) {
    static float rest_x, rest_y; // fracciones de píxel que quedan para el próximo paquete
    POINT from;
    if (!GetCursorPos(&from)) return;
    HMONITOR monitor = MonitorFromPoint(from, MONITOR_DEFAULTTONEAREST);
    UINT dpi_x = 96, dpi_y = 96;
    GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y);
    float fx = dx * dpi_x / 96 + rest_x, fy = dy * dpi_y / 96 + rest_y;
    POINT to = {from.x + (LONG)truncf(fx), from.y + (LONG)truncf(fy)};
    rest_x = fx - truncf(fx);
    rest_y = fy - truncf(fy);
    if (!MonitorFromPoint(to, MONITOR_DEFAULTTONULL)) {
        MONITORINFO info = {.cbSize = sizeof info};
        GetMonitorInfoW(monitor, &info);
        to.x = min(max(to.x, info.rcMonitor.left), info.rcMonitor.right - 1);
        to.y = min(max(to.y, info.rcMonitor.top), info.rcMonitor.bottom - 1);
    }
    // 0..65535 sobre el escritorio virtual; redondea hacia arriba para caer justo en el píxel `to`.
    LONG vx = GetSystemMetrics(SM_XVIRTUALSCREEN), vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    LONG vw = GetSystemMetrics(SM_CXVIRTUALSCREEN), vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    LONG nx = (LONG)(((LONGLONG)(to.x - vx) * 65536 + vw - 1) / vw);
    LONG ny = (LONG)(((LONGLONG)(to.y - vy) * 65536 + vh - 1) / vh);
    send_mouse(MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK, nx, ny, 0);
}

// Windows arma el doble clic solo, con su propio intervalo.
void actions_click(bool right) {
    send_mouse(button_flag(right, true), 0, 0, 0);
    send_mouse(button_flag(right, false), 0, 0, 0);
}

// Botón izquierdo presionado desde el teléfono (tocar dos veces y arrastrar).
void actions_button(bool down) {
    if (down == left_held) return;
    left_held = down;
    send_mouse(button_flag(false, down), 0, 0, 0);
}

bool actions_left_held(void) { return left_held; }

// Positivo = hacia arriba en `dy` (igual que la rueda de Windows); en `dx` el Mac usa positivo = izquierda
// y la rueda horizontal de Windows positivo = derecha. Acumula hasta tener unidades enteras.
void actions_scroll(float dx, float dy) {
    static float rest_x, rest_y;
    rest_y += dy * WHEEL_PER_DP;
    rest_x -= dx * WHEEL_PER_DP;
    int wy = (int)truncf(rest_y), wx = (int)truncf(rest_x);
    rest_y -= wy;
    rest_x -= wx;
    if (wy) send_mouse(MOUSEEVENTF_WHEEL, 0, 0, (DWORD)wy);
    if (wx) send_mouse(MOUSEEVENTF_HWHEEL, 0, 0, (DWORD)wx);
}

static void send_key(WORD vk, WORD scan, DWORD flags) {
    INPUT in[2] = {
        {.type = INPUT_KEYBOARD, .ki = {.wVk = vk, .wScan = scan, .dwFlags = flags}},
        {.type = INPUT_KEYBOARD, .ki = {.wVk = vk, .wScan = scan, .dwFlags = flags | KEYEVENTF_KEYUP}},
    };
    SendInput(2, in, sizeof in[0]);
}

void actions_key(uint8_t code) {
    static const WORD keys[] = {VK_MEDIA_PLAY_PAUSE, VK_MEDIA_NEXT_TRACK, VK_MEDIA_PREV_TRACK, VK_VOLUME_UP,
                                VK_VOLUME_DOWN, VK_VOLUME_MUTE, VK_BACK, VK_RETURN};
    if (code < sizeof keys / sizeof keys[0]) send_key(keys[code], 0, 0);
}

// Cada unidad UTF-16 como tecla Unicode; los pares sustitutos van seguidos y Windows los junta.
void actions_type(const uint8_t *utf8, size_t len) {
    wchar_t text[2048];
    int n = MultiByteToWideChar(CP_UTF8, 0, (const char *)utf8, (int)len, text, sizeof text / sizeof text[0]);
    for (int i = 0; i < n; i++) send_key(0, text[i], KEYEVENTF_UNICODE);
}

// Deslizar con tres dedos, como el touchpad de Windows: arriba Vista de tareas, abajo Mostrar el escritorio,
// a los lados cambia de app. Izquierda lleva a la "siguiente" igual que en el Mac; falta compararlo con
// el touchpad de precisión de Windows 11 por si allá es al revés.
void actions_swipe(uint8_t direction) {
    static const WORD combos[][3] = {
        [GESTURE_UP] = {VK_LWIN, VK_TAB},
        [GESTURE_DOWN] = {VK_LWIN, 'D'},
        [GESTURE_LEFT] = {VK_MENU, VK_TAB},
        [GESTURE_RIGHT] = {VK_MENU, VK_SHIFT, VK_TAB},
    };
    if (direction >= sizeof combos / sizeof combos[0]) return;
    const WORD *keys = combos[direction];
    int n = keys[2] ? 3 : 2;
    // Todo en un solo SendInput: las teclas bajan en orden y suben al revés, así nunca queda un
    // modificador pegado ni un Win suelto (que solo abriría el menú Inicio).
    INPUT in[6] = {0};
    for (int i = 0; i < n; i++) {
        in[i] = (INPUT){.type = INPUT_KEYBOARD, .ki = {.wVk = keys[i]}};
        in[2 * n - 1 - i] = (INPUT){.type = INPUT_KEYBOARD, .ki = {.wVk = keys[i], .dwFlags = KEYEVENTF_KEYUP}};
    }
    SendInput((UINT)(2 * n), in, sizeof in[0]);
}

void actions_power(uint8_t code) {
    if (code == 0) {
        SetSuspendState(FALSE, FALSE, FALSE);
    } else if (code == 1) {
        // Apagar exige el privilegio de apagado habilitado en el token del proceso.
        HANDLE token;
        TOKEN_PRIVILEGES tp = {.PrivilegeCount = 1, .Privileges[0].Attributes = SE_PRIVILEGE_ENABLED};
        if (OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &token)) {
            LookupPrivilegeValueW(NULL, SE_SHUTDOWN_NAME, &tp.Privileges[0].Luid);
            AdjustTokenPrivileges(token, FALSE, &tp, 0, NULL, NULL);
            CloseHandle(token);
        }
        ExitWindowsEx(EWX_POWEROFF, SHTDN_REASON_MAJOR_OTHER | SHTDN_REASON_FLAG_PLANNED);
    }
}
