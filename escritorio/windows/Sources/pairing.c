// Ventana con el QR que escanea el teléfono. El QR lleva todo lo necesario para conectarse:
// `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>&o=windows` (formato en PROTOCOLO.md).
#include "mando.h"

#include <iphlpapi.h>
#include <shellscalingapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "qrcodegen.h"

static HWND window;
static uint8_t qr[qrcodegen_BUFFER_LEN_MAX];

// Medidas en píxeles físicos para el DPI de la ventana. Margen de 4 módulos: lo pide el estándar QR.
static void layout(UINT dpi, int *module, int *width, int *height) {
    int size = qrcodegen_getSize(qr);
    *module = max(1, MulDiv(220, dpi, 96) / size);
    *width = (size + 8) * *module;
    *height = *width + MulDiv(40, dpi, 96);
}

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        UINT dpi = GetDpiForWindow(hwnd);
        int module, width, height, size = qrcodegen_getSize(qr);
        layout(dpi, &module, &width, &height);
        RECT client;
        GetClientRect(hwnd, &client);
        FillRect(dc, &client, GetStockObject(WHITE_BRUSH));
        for (int y = 0; y < size; y++)
            for (int x = 0; x < size; x++)
                if (qrcodegen_getModule(qr, x, y)) {
                    RECT r = {(x + 4) * module, (y + 4) * module, (x + 5) * module, (y + 5) * module};
                    FillRect(dc, &r, GetStockObject(BLACK_BRUSH));
                }
        HFONT font = CreateFontW(-MulDiv(10, dpi, 72), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                                 CLEARTYPE_QUALITY, 0, L"Segoe UI");
        HGDIOBJ old = SelectObject(dc, font);
        RECT text = {0, width - 2 * module, width, height};
        DrawTextW(dc, L"Escanéalo con la app Mando del teléfono", -1, &text, DT_CENTER | DT_TOP | DT_SINGLELINE);
        DeleteObject(SelectObject(dc, old));
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_DPICHANGED: {
        // Al pasar a un monitor con otra escala, rehace el tamaño en la posición que sugiere Windows.
        const RECT *suggested = (const RECT *)lp;
        int module, width, height;
        layout(HIWORD(wp), &module, &width, &height);
        RECT r = {0, 0, width, height};
        AdjustWindowRectExForDpi(&r, GetWindowLongW(hwnd, GWL_STYLE), FALSE, GetWindowLongW(hwnd, GWL_EXSTYLE), HIWORD(wp));
        SetWindowPos(hwnd, NULL, suggested->left, suggested->top, r.right - r.left, r.bottom - r.top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
        return 0;
    }
    case WM_DESTROY:
        window = NULL;
        phones_discard_pending();
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void url_encode(const char *in, char *out, size_t size) {
    size_t o = 0;
    for (const unsigned char *c = (const unsigned char *)in; *c && o + 4 < size; c++) {
        if ((*c >= 'A' && *c <= 'Z') || (*c >= 'a' && *c <= 'z') || (*c >= '0' && *c <= '9') || strchr("-._~", *c))
            out[o++] = (char)*c;
        else
            o += (size_t)sprintf(out + o, "%%%02X", *c);
    }
    out[o] = 0;
}

void pairing_show(const wchar_t *name, const char *code) {
    char name8[256], name_url[768], hosts[512], url[1536];
    WideCharToMultiByte(CP_UTF8, 0, name, -1, name8, sizeof name8, NULL, NULL);
    url_encode(name8, name_url, sizeof name_url);
    pairing_addresses(hosts, sizeof hosts);
    snprintf(url, sizeof url, "mando://pair?n=%s&h=%s&c=%s&o=windows", name_url, hosts, code);
    uint8_t temp[qrcodegen_BUFFER_LEN_MAX];
    if (!qrcodegen_encodeText(url, temp, qr, qrcodegen_Ecc_MEDIUM, qrcodegen_VERSION_MIN, qrcodegen_VERSION_MAX,
                              qrcodegen_Mask_AUTO, true))
        return;

    pairing_close();
    static bool registered;
    if (!registered) {
        WNDCLASSW wc = {.lpfnWndProc = proc, .hInstance = GetModuleHandleW(NULL), .lpszClassName = L"MandoQR",
                        .hCursor = LoadCursorW(NULL, IDC_ARROW), .hIcon = LoadIconW(GetModuleHandleW(NULL), MAKEINTRESOURCEW(IDI_MANDO))};
        registered = RegisterClassW(&wc) != 0;
    }
    // Siempre encima, como la del Mac: al arrancar con Windows no siempre logra quedar al frente.
    DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, ex = WS_EX_TOPMOST;
    window = CreateWindowExW(ex, L"MandoQR", L"Conectar teléfono", style, CW_USEDEFAULT, CW_USEDEFAULT, 0, 0,
                             NULL, NULL, GetModuleHandleW(NULL), NULL);
    if (!window) return;
    // Centrada en el monitor del cursor, con el tamaño según su DPI.
    POINT cursor;
    GetCursorPos(&cursor);
    MONITORINFO info = {.cbSize = sizeof info};
    HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    GetMonitorInfoW(monitor, &info);
    UINT dpi = 96, dpi_y;
    GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpi, &dpi_y);
    int module, width, height;
    layout(dpi, &module, &width, &height);
    RECT r = {0, 0, width, height};
    AdjustWindowRectExForDpi(&r, style, FALSE, ex, dpi);
    int w = r.right - r.left, h = r.bottom - r.top;
    SetWindowPos(window, NULL, (info.rcWork.left + info.rcWork.right - w) / 2,
                 (info.rcWork.top + info.rcWork.bottom - h) / 2, w, h, SWP_NOZORDER);
    ShowWindow(window, SW_SHOW);
    SetForegroundWindow(window);
}

void pairing_close(void) {
    if (window) DestroyWindow(window);
}

// Descarta adaptadores virtuales (Hyper-V/WSL "vEthernet", VirtualBox, VMware, TAP de VPN): el teléfono no llega a ellos.
static bool virtual_adapter(const IP_ADAPTER_ADDRESSES *a) {
    static const wchar_t *marks[] = {L"Virtual", L"Hyper-V", L"VPN", L"TAP-", L"vEthernet"};
    for (size_t i = 0; i < sizeof marks / sizeof marks[0]; i++)
        if (wcsstr(a->Description, marks[i]) || wcsstr(a->FriendlyName, marks[i])) return true;
    return false;
}

DWORD pairing_addresses(char *out, size_t size) {
    out[0] = 0;
    DWORD first = 0;
    ULONG len = 16 * 1024, result, flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER;
    IP_ADAPTER_ADDRESSES *list = NULL;
    do { // si no alcanza, `len` vuelve con el tamaño necesario
        free(list);
        list = malloc(len);
        result = list ? GetAdaptersAddresses(AF_INET, flags, NULL, list, &len) : ERROR_NOT_ENOUGH_MEMORY;
    } while (result == ERROR_BUFFER_OVERFLOW);
    if (result == NO_ERROR) {
        for (IP_ADAPTER_ADDRESSES *a = list; a; a = a->Next) {
            if (a->OperStatus != IfOperStatusUp || (a->IfType != IF_TYPE_ETHERNET_CSMACD && a->IfType != IF_TYPE_IEEE80211) ||
                virtual_adapter(a))
                continue;
            for (IP_ADAPTER_UNICAST_ADDRESS *u = a->FirstUnicastAddress; u; u = u->Next) {
                const struct sockaddr_in *sin = (const struct sockaddr_in *)u->Address.lpSockaddr;
                const unsigned char *b = (const unsigned char *)&sin->sin_addr;
                if (b[0] == 169 && b[1] == 254) continue; // sin DHCP: inalcanzable desde el teléfono
                size_t used = strlen(out);
                snprintf(out + used, size - used, "%s%u.%u.%u.%u", used ? "," : "", b[0], b[1], b[2], b[3]);
                if (!first) first = sin->sin_addr.s_addr;
            }
        }
    }
    free(list);
    return first;
}
