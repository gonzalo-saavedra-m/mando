// Mando para Windows: ícono en la bandeja, escucha al teléfono por UDP y lo anuncia por DNS-SD.
#include "mando.h"

#include <bcrypt.h>
#include <shellapi.h>
#include <stdio.h>
#include <windns.h>

#include "packet.h"

enum { WM_SOCKET = WM_APP + 1, WM_TRAY, TIMER_STUCK = 1 };
// MENU_UNLINK + i desvincula phones[i].
enum { MENU_PAIR = 1, MENU_STARTUP, MENU_QUIT, MENU_UNLINK };

#define SETTINGS_KEY L"Software\\Mando"
#define PHONES_KEY L"Software\\Mando\\Phones"
#define RUN_KEY L"Software\\Microsoft\\Windows\\CurrentVersion\\Run"

static SOCKET sock = INVALID_SOCKET;
// shortcut: tope fijo de teléfonos vinculados; si alguien necesita más, pasar a un arreglo dinámico.
#define MAX_PHONES 16
static Phone phones[MAX_PHONES];
static size_t phone_count;
static wchar_t name[MAX_COMPUTERNAME_LENGTH + 64];
static UINT taskbar_created;

// --- estado en HKCU\Software\Mando

// Un valor REG_SZ por teléfono en HKCU\Software\Mando\Phones: nombre = código, dato = nombre del teléfono.
// Solo los que ya dijeron su nombre: el pendiente vive en memoria.
static void save_phone(const char *code, const wchar_t *phone_name) {
    wchar_t code16[33];
    MultiByteToWideChar(CP_UTF8, 0, code, -1, code16, 33);
    RegSetKeyValueW(HKEY_CURRENT_USER, PHONES_KEY, code16, REG_SZ, phone_name,
                    (DWORD)((wcslen(phone_name) + 1) * sizeof(wchar_t)));
}

static bool valid_code(const char *code) { return strlen(code) == 32 && strspn(code, "0123456789abcdef") == 32; }

static bool add_phone(const char *code, const wchar_t *phone_name) {
    if (phone_count == MAX_PHONES) return false;
    Phone *p = &phones[phone_count];
    strcpy(p->code, code);
    wcsncpy(p->name, phone_name, PHONE_NAME_MAX - 1);
    p->name[PHONE_NAME_MAX - 1] = 0;
    if (!sealer_init(&p->sealer, code)) return false;
    phone_count++;
    return true;
}

static void load_phones(void) {
    // Antes había un solo código para todos; si ya estaba emparejado, ese teléfono sigue vinculado.
    // Si no, nadie lo escaneó y se descarta como cualquier pendiente.
    char old[33];
    DWORD size = sizeof old, was_paired = 0, paired_size = sizeof was_paired;
    if (RegGetValueA(HKEY_CURRENT_USER, "Software\\Mando", "code", RRF_RT_REG_SZ, NULL, old, &size) == ERROR_SUCCESS) {
        RegGetValueW(HKEY_CURRENT_USER, SETTINGS_KEY, L"paired", RRF_RT_REG_DWORD, NULL, &was_paired, &paired_size);
        if (valid_code(old) && was_paired) save_phone(old, L"Teléfono");
    }
    RegDeleteKeyValueW(HKEY_CURRENT_USER, SETTINGS_KEY, L"code");
    RegDeleteKeyValueW(HKEY_CURRENT_USER, SETTINGS_KEY, L"paired");
    HKEY key;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, PHONES_KEY, 0, KEY_READ, &key) != ERROR_SUCCESS) return;
    // shortcut: borra un solo pendiente guardado, que es lo que dejaba la versión anterior (reusaba el suyo).
    wchar_t stale[64] = L"";
    for (DWORD i = 0;; i++) {
        wchar_t code16[64], phone_name[PHONE_NAME_MAX];
        DWORD code_len = 64, type, name_size = sizeof phone_name - sizeof(wchar_t);
        LSTATUS status = RegEnumValueW(key, i, code16, &code_len, NULL, &type, (BYTE *)phone_name, &name_size);
        if (status == ERROR_NO_MORE_ITEMS) break;
        if (status != ERROR_SUCCESS || type != REG_SZ || code_len != 32) continue;
        phone_name[name_size / sizeof(wchar_t)] = 0; // RegEnumValueW no garantiza el cero final
        if (!phone_name[0]) {
            wcscpy(stale, code16); // no se borra aquí: cambiar la llave mientras se enumera la desordena
            continue;
        }
        char code[33];
        WideCharToMultiByte(CP_UTF8, 0, code16, -1, code, sizeof code, NULL, NULL);
        if (valid_code(code)) add_phone(code, phone_name);
    }
    RegCloseKey(key);
    if (stale[0]) RegDeleteKeyValueW(HKEY_CURRENT_USER, PHONES_KEY, stale);
}

static bool any_named(void) {
    for (size_t i = 0; i < phone_count; i++)
        if (phones[i].name[0]) return true;
    return false;
}

// Código para el QR: el pendiente, o uno nuevo. NULL si no caben más o falla BCrypt.
static const char *pending_code(void) {
    for (size_t i = 0; i < phone_count; i++)
        if (!phones[i].name[0]) return phones[i].code;
    // 128 bits al azar en hexadecimal. Viaja en el QR, así que nadie lo escribe a mano.
    uint8_t random[16];
    char code[33];
    if (!BCRYPT_SUCCESS(BCryptGenRandom(NULL, random, sizeof random, BCRYPT_USE_SYSTEM_PREFERRED_RNG))) return NULL;
    for (int i = 0; i < 16; i++) sprintf(code + 2 * i, "%02x", random[i]);
    if (!add_phone(code, L"")) return NULL;
    return phones[phone_count - 1].code;
}

static void show_pairing(void) {
    pairing_close(); // antes de pedir el código: cerrar la ventana descarta el pendiente
    const char *code = pending_code();
    if (code) pairing_show(name, code);
    else MessageBoxW(NULL, phone_count == MAX_PHONES ? L"No caben más teléfonos: desvincula uno desde el menú de Mando."
                                                     : L"No se pudo generar el código de emparejamiento (BCrypt).",
                     L"Mando", MB_ICONERROR);
}

// Ese teléfono deja de funcionar hasta que escanee un QR nuevo; los demás siguen igual.
static void unlink_phone(size_t i) {
    wchar_t code16[33];
    MultiByteToWideChar(CP_UTF8, 0, phones[i].code, -1, code16, 33);
    RegDeleteKeyValueW(HKEY_CURRENT_USER, PHONES_KEY, code16);
    memmove(&phones[i], &phones[i + 1], (phone_count - i - 1) * sizeof phones[0]);
    phone_count--;
}

// El pendiente no está en el registro, así que unlink_phone solo lo saca de la lista.
void phones_discard_pending(void) {
    for (size_t i = 0; i < phone_count; i++)
        if (!phones[i].name[0]) unlink_phone(i--);
}

static bool starts_with_windows(void) {
    return RegGetValueW(HKEY_CURRENT_USER, RUN_KEY, L"Mando", RRF_RT_REG_SZ, NULL, NULL, NULL) == ERROR_SUCCESS;
}

static void toggle_startup(void) {
    if (starts_with_windows()) {
        RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN_KEY, L"Mando");
        return;
    }
    wchar_t path[MAX_PATH], quoted[MAX_PATH + 2];
    GetModuleFileNameW(NULL, path, MAX_PATH);
    swprintf(quoted, MAX_PATH + 2, L"\"%ls\"", path);
    RegSetKeyValueW(HKEY_CURRENT_USER, RUN_KEY, L"Mando", REG_SZ, quoted, (DWORD)((wcslen(quoted) + 1) * sizeof(wchar_t)));
}

// --- red

// Lee todo lo que haya en el socket. Corre en el hilo de la ventana, así que las acciones también.
static void receive(HWND hwnd) {
    uint8_t buf[2048], reply[2048 + PACKET_OVERHEAD];
    struct sockaddr_in from;
    for (;;) {
        int from_len = sizeof from;
        int n = recvfrom(sock, (char *)buf, sizeof buf, 0, (struct sockaddr *)&from, &from_len);
        if (n == SOCKET_ERROR) {
            int e = WSAGetLastError();
            // ECONNRESET: un `hola` anterior rebotó (ICMP). MSGSIZE: paquete demasiado grande, se descarta.
            if (e == WSAECONNRESET || e == WSAEMSGSIZE) continue;
            return; // WSAEWOULDBLOCK: no queda nada
        }
        Packet p;
        Phone *phone = phones_open(phones, phone_count, buf, (size_t)n, now_micros(), &p);
        if (!phone) continue;
        switch (p.type) {
        case PACKET_HELLO: {
            size_t len = sealer_seal(&phone->sealer, p.seq, PACKET_HELLO_REPLY, p.payload, p.len, reply);
            if (len) sendto(sock, (const char *)reply, (int)len, 0, (struct sockaddr *)&from, from_len);
            bool first = !phone->name[0];
            // Un nombre que no cabe (o no es UTF-8 válido) da 0 y queda como "Teléfono".
            int chars = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)p.payload, (int)p.len,
                                            phone->name, PHONE_NAME_MAX - 1);
            phone->name[chars] = 0;
            if (!chars) wcscpy(phone->name, L"Teléfono");
            save_phone(phone->code, phone->name);
            if (first) pairing_close();
            break;
        }
        case PACKET_MOVE:
            // Viene en puntos: el teléfono ya aplicó velocidad y aceleración.
            if (p.len >= 8) actions_move(packet_f32(&p, 0), packet_f32(&p, 4));
            break;
        case PACKET_CLICK:
            if (p.len) actions_click(p.payload[0] == 1);
            break;
        case PACKET_SCROLL:
            if (p.len >= 8) actions_scroll(packet_f32(&p, 0), packet_f32(&p, 4));
            break;
        case PACKET_KEY:
            if (p.len) actions_key(p.payload[0]);
            break;
        case PACKET_TEXT:
            actions_type(p.payload, p.len);
            break;
        case PACKET_POWER:
            if (p.len) actions_power(p.payload[0]);
            break;
        case PACKET_BUTTON:
            if (p.len) actions_button(p.payload[0] == 1);
            break;
        case PACKET_GESTURE:
            if (p.len) actions_swipe(p.payload[0]);
            break;
        }
        // Suelta el botón si el teléfono deja de hablar en medio de un arrastre (se cortó el wifi,
        // se cerró la app): sin esto Windows quedaría con el clic pegado.
        KillTimer(hwnd, TIMER_STUCK);
        if (actions_left_held()) SetTimer(hwnd, TIMER_STUCK, 5000, NULL);
    }
}

static bool listen_udp(HWND hwnd) {
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return false;
    sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    struct sockaddr_in addr = {.sin_family = AF_INET, .sin_port = htons(MANDO_PORT), .sin_addr.s_addr = INADDR_ANY};
    // El primer bind abre el aviso del Firewall de Windows Defender.
    return sock != INVALID_SOCKET && bind(sock, (struct sockaddr *)&addr, sizeof addr) == 0 &&
           WSAAsyncSelect(sock, hwnd, WM_SOCKET, FD_READ) == 0;
}

// --- DNS-SD

static DNS_SERVICE_REGISTER_REQUEST dns_request; // Windows lo usa hasta desregistrar
static HANDLE dns_done;

static VOID WINAPI dns_callback(DWORD status, PVOID context, PDNS_SERVICE_INSTANCE instance) {
    (void)context;
    if (status != ERROR_SUCCESS) {
        wchar_t msg[96];
        swprintf(msg, 96, L"Mando: DNS-SD falló (%lu); el teléfono igual usa las IP del QR\n", status);
        OutputDebugStringW(msg);
    }
    if (instance) DnsServiceFreeInstance(instance);
    SetEvent(dns_done);
}

// shortcut: anuncia la IP del arranque; si cambia con Mando abierto, Bonjour sigue con la vieja hasta reiniciarlo.
// Si molesta, volver a registrar con NotifyIpInterfaceChange.
static void announce(void) {
    char hosts[512];
    IP4_ADDRESS ip = pairing_addresses(hosts, sizeof hosts);
    wchar_t instance[256], host[128];
    swprintf(instance, 256, L"%ls.%ls.local", name, MANDO_SERVICE);
    swprintf(host, 128, L"%ls.local", name);
    dns_done = CreateEventW(NULL, FALSE, FALSE, NULL);
    dns_request = (DNS_SERVICE_REGISTER_REQUEST){
        .Version = DNS_QUERY_REQUEST_VERSION1,
        .pServiceInstance = DnsServiceConstructInstance(instance, host, ip ? &ip : NULL, NULL, MANDO_PORT, 0, 0, 0, NULL, NULL),
        .pRegisterCompletionCallback = dns_callback,
    };
    DWORD status = dns_request.pServiceInstance ? DnsServiceRegister(&dns_request, NULL) : ERROR_OUTOFMEMORY;
    if (status != DNS_REQUEST_PENDING) {
        wchar_t msg[96];
        swprintf(msg, 96, L"Mando: DnsServiceRegister devolvió %lu\n", status);
        OutputDebugStringW(msg);
    }
}

// Sin esto el teléfono seguiría viendo el PC por Bonjour hasta que venza el registro.
static void unannounce(void) {
    if (!dns_request.pServiceInstance) return;
    ResetEvent(dns_done);
    if (DnsServiceDeRegister(&dns_request, NULL) == DNS_REQUEST_PENDING) WaitForSingleObject(dns_done, 1000);
}

// --- bandeja

static void tray(HWND hwnd, DWORD action) {
    NOTIFYICONDATAW nid = {.cbSize = sizeof nid, .hWnd = hwnd, .uID = 1, .uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE,
                           .uCallbackMessage = WM_TRAY, .hIcon = LoadImageW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(IDI_MANDO), IMAGE_ICON,
                                                 GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_SHARED)};
    wcscpy(nid.szTip, L"Mando");
    Shell_NotifyIconW(action, &nid);
}

static void show_menu(HWND hwnd) {
    HMENU menu = CreatePopupMenu();
    for (size_t i = 0; i < phone_count; i++) {
        if (!phones[i].name[0]) continue;
        HMENU phone_menu = CreatePopupMenu(); // DestroyMenu lo libera junto con el menú principal
        AppendMenuW(phone_menu, MF_STRING, MENU_UNLINK + i, L"Desvincular");
        AppendMenuW(menu, MF_POPUP, (UINT_PTR)phone_menu, phones[i].name);
    }
    if (any_named()) AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    AppendMenuW(menu, MF_STRING, MENU_PAIR, L"Conectar teléfono…");
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    AppendMenuW(menu, MF_STRING | (starts_with_windows() ? MF_CHECKED : 0), MENU_STARTUP, L"Iniciar con Windows");
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    AppendMenuW(menu, MF_STRING, MENU_QUIT, L"Salir");
    POINT at;
    GetCursorPos(&at);
    // Sin ventana al frente el menú no se cierra al hacer clic afuera.
    SetForegroundWindow(hwnd);
    TrackPopupMenu(menu, TPM_RIGHTBUTTON, at.x, at.y, 0, hwnd, NULL);
    PostMessageW(hwnd, WM_NULL, 0, 0);
    DestroyMenu(menu);
}

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_SOCKET:
        receive(hwnd);
        return 0;
    case WM_TIMER:
        if (wp == TIMER_STUCK) {
            KillTimer(hwnd, TIMER_STUCK);
            actions_button(false);
        }
        return 0;
    case WM_TRAY:
        if (lp == WM_LBUTTONUP || lp == WM_RBUTTONUP) show_menu(hwnd);
        return 0;
    case WM_COMMAND:
        switch (LOWORD(wp)) {
        case MENU_PAIR: show_pairing(); break;
        case MENU_STARTUP: toggle_startup(); break;
        case MENU_QUIT: DestroyWindow(hwnd); break;
        default:
            // Mientras el menú está abierto solo cambia el final de la lista (el pendiente), así que el índice sigue valiendo.
            if (LOWORD(wp) >= MENU_UNLINK && LOWORD(wp) - MENU_UNLINK < (int)phone_count) unlink_phone(LOWORD(wp) - MENU_UNLINK);
        }
        return 0;
    case WM_DESTROY:
        tray(hwnd, NIM_DELETE);
        PostQuitMessage(0);
        return 0;
    }
    // Explorer se reinició: el ícono desapareció con él.
    if (msg == taskbar_created) tray(hwnd, NIM_ADD);
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE prev, LPSTR cmd, int show) {
    (void)prev, (void)cmd, (void)show;
    if (!CreateMutexW(NULL, FALSE, L"Local\\Mando") || GetLastError() == ERROR_ALREADY_EXISTS) return 0;
    // El teléfono manda puntos lógicos: con DPI por monitor se ven los píxeles reales y la escala de cada pantalla.
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);

    DWORD size = sizeof name / sizeof name[0];
    if (!GetComputerNameExW(ComputerNamePhysicalDnsHostname, name, &size)) wcscpy(name, L"Windows");
    load_phones();

    taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");
    WNDCLASSW wc = {.lpfnWndProc = proc, .hInstance = instance, .lpszClassName = L"Mando",
                    .hIcon = LoadIconW(instance, MAKEINTRESOURCEW(IDI_MANDO))};
    RegisterClassW(&wc);
    // Ventana oculta normal (no HWND_MESSAGE): las de solo mensajes no reciben TaskbarCreated.
    HWND hwnd = CreateWindowExW(0, L"Mando", L"Mando", WS_OVERLAPPED, 0, 0, 0, 0, NULL, NULL, instance, NULL);
    if (!hwnd || !listen_udp(hwnd)) {
        wchar_t msg[160];
        swprintf(msg, 160, L"No se pudo escuchar en el puerto UDP %d (error %d). ¿Otro programa lo está usando?",
                 MANDO_PORT, WSAGetLastError());
        MessageBoxW(NULL, msg, L"Mando", MB_ICONERROR);
        return 1;
    }
    announce();
    tray(hwnd, NIM_ADD);
    if (!any_named()) show_pairing();

    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    actions_button(false);
    unannounce();
    closesocket(sock);
    WSACleanup();
    return 0;
}
