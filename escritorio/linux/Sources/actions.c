#include "actions.h"
#include "packet.h"
#include <errno.h>
#include <fcntl.h>
#include <gtk/gtk.h>
#include <linux/uinput.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

/* Unidades de REL_WHEEL_HI_RES (1/120 de muesca) por dp del teléfono. El Mac mueve 2 px por dp
 * y en GNOME una muesca avanza unos 48 px: 2 * 120 / 48 = 5. */
#define SCROLL_HIRES_PER_DP 5.0f
#define HIRES_PER_DETENT 120

static int fd = -1;
static gboolean left_held;
/* Restos fraccionarios: el teléfono manda movimientos de menos de un píxel a 120 Hz. */
static float rest_x, rest_y, rest_wheel, rest_hwheel;
static int detent_wheel, detent_hwheel;

static const int media_keys[] = {KEY_PLAYPAUSE, KEY_NEXTSONG, KEY_PREVIOUSSONG, KEY_VOLUMEUP,
                                 KEY_VOLUMEDOWN, KEY_MUTE, KEY_BACKSPACE, KEY_ENTER};

gboolean actions_init(GError **error) {
    int f = open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (f < 0) {
        int e = errno;
        g_set_error(error, G_IO_ERROR, g_io_error_from_errno(e), "No se puede abrir /dev/uinput: %s", g_strerror(e));
        return FALSE;
    }
    ioctl(f, UI_SET_EVBIT, EV_KEY);
    ioctl(f, UI_SET_EVBIT, EV_REL);
    ioctl(f, UI_SET_EVBIT, EV_SYN);
    ioctl(f, UI_SET_KEYBIT, BTN_LEFT);
    ioctl(f, UI_SET_KEYBIT, BTN_RIGHT);
    /* Todo el teclado: el texto puede caer en cualquier tecla según el layout. Incluye Super y
     * Re Pág/Av Pág de los gestos. */
    for (int k = KEY_ESC; k <= KEY_MICMUTE; k++) ioctl(f, UI_SET_KEYBIT, k);
    ioctl(f, UI_SET_RELBIT, REL_X);
    ioctl(f, UI_SET_RELBIT, REL_Y);
    ioctl(f, UI_SET_RELBIT, REL_WHEEL);
    ioctl(f, UI_SET_RELBIT, REL_HWHEEL);
    ioctl(f, UI_SET_RELBIT, REL_WHEEL_HI_RES);
    ioctl(f, UI_SET_RELBIT, REL_HWHEEL_HI_RES);
    struct uinput_setup setup = {.id = {.bustype = BUS_VIRTUAL, .vendor = 0x6d61, .product = 0x6e64}};
    strcpy(setup.name, "Mando");
    if (ioctl(f, UI_DEV_SETUP, &setup) < 0 || ioctl(f, UI_DEV_CREATE) < 0) {
        int e = errno;
        close(f);
        g_set_error(error, G_IO_ERROR, g_io_error_from_errno(e), "No se pudo crear el dispositivo uinput: %s", g_strerror(e));
        return FALSE;
    }
    fd = f;
    return TRUE;
}

gboolean actions_ready(void) { return fd >= 0; }
gboolean actions_left_held(void) { return left_held; }

static void emit(int type, int code, int value) {
    if (fd < 0) return;
    struct input_event ev = {.type = type, .code = code, .value = value};
    if (write(fd, &ev, sizeof ev) != sizeof ev) g_warning("uinput: %s", g_strerror(errno));
}

static void sync_(void) { emit(EV_SYN, SYN_REPORT, 0); }

static void press(int code, int down) {
    emit(EV_KEY, code, down);
    sync_();
}

static void tap(int code) {
    press(code, 1);
    press(code, 0);
}

/* Saca la parte entera de `*rest + d` y guarda el resto. */
static int take(float *rest, float d) {
    *rest += d;
    int whole = (int)*rest;
    *rest -= whole;
    return whole;
}

void actions_move(float dx, float dy) {
    /* shortcut: libinput le aplica su aceleración también a este dispositivo, encima de la del teléfono;
     * si se siente doble, fijar el perfil plano del mouse en GNOME o enviar con EV_ABS. */
    int x = take(&rest_x, dx), y = take(&rest_y, dy);
    if (!x && !y) return;
    if (x) emit(EV_REL, REL_X, x);
    if (y) emit(EV_REL, REL_Y, y);
    sync_();
}

void actions_click(gboolean right) {
    /* El compositor arma el doble clic con los tiempos, no hace falta contarlos. */
    tap(right ? BTN_RIGHT : BTN_LEFT);
}

void actions_button(gboolean down) {
    if (down == left_held) return;
    left_held = down;
    press(BTN_LEFT, down);
}

/* Junta unidades de alta resolución y emite la rueda clásica cada 120, para apps que solo leen esa. */
static void wheel(float *rest, int *detent, int hires_code, int code, float d) {
    int hires = take(rest, d * SCROLL_HIRES_PER_DP);
    if (!hires) return;
    emit(EV_REL, hires_code, hires);
    *detent += hires;
    int clicks = *detent / HIRES_PER_DETENT;
    *detent -= clicks * HIRES_PER_DETENT;
    if (clicks) emit(EV_REL, code, clicks);
}

void actions_scroll(float dx, float dy) {
    /* Igual que el Mac: dy positivo es hacia arriba, como REL_WHEEL. En el Mac dx positivo es a la
     * izquierda y REL_HWHEEL positivo es a la derecha, por eso va negado. */
    wheel(&rest_wheel, &detent_wheel, REL_WHEEL_HI_RES, REL_WHEEL, dy);
    wheel(&rest_hwheel, &detent_hwheel, REL_HWHEEL_HI_RES, REL_HWHEEL, -dx);
    sync_();
}

void actions_key(guint8 code) {
    if (code < G_N_ELEMENTS(media_keys)) tap(media_keys[code]);
}

/* Tecla evdev y modificadores que producen `keyval` en el layout actual, o FALSE si no está. */
static gboolean find_key(guint keyval, int *code, int *level) {
    GdkKeymapKey *keys;
    int n;
    if (!gdk_display_map_keyval(gdk_display_get_default(), keyval, &keys, &n)) return FALSE;
    /* shortcut: solo el grupo 0 (el primer layout). La app no sabe cuál está activo: en Wayland el
     * compositor solo se lo cuenta a la ventana con foco. Con varios layouts (us+intl y latam) el texto
     * sale bien mientras el activo sea el primero; si molesta, mandar todo por Ctrl+Shift+U. */
    int best = -1;
    for (int i = 0; i < n; i++)
        /* Solo teclas que el dispositivo declara: € también aparece en KEY_EURO (435), que no está. */
        if (keys[i].group == 0 && keys[i].level <= 3 && keys[i].keycode - 8 <= KEY_MICMUTE &&
            (best < 0 || keys[i].level < keys[best].level))
            best = i;
    gboolean found = best >= 0;
    if (found) {
        *code = keys[best].keycode - 8; /* en Wayland el keycode de GDK es el de evdev + 8 (XKB) */
        *level = keys[best].level;
    }
    g_free(keys);
    return found;
}

/* Nivel 1 es Shift, 2 AltGr y 3 AltGr+Shift. `ctrl_shift` es para Ctrl+Shift+U. */
static gboolean type_keyval(guint keyval, gboolean ctrl_shift) {
    int code, level;
    if (!find_key(keyval, &code, &level)) return FALSE;
    gboolean shift = ctrl_shift || level & 1, altgr = level & 2;
    if (ctrl_shift) press(KEY_LEFTCTRL, 1);
    if (shift) press(KEY_LEFTSHIFT, 1);
    if (altgr) press(KEY_RIGHTALT, 1);
    tap(code);
    if (altgr) press(KEY_RIGHTALT, 0);
    if (shift) press(KEY_LEFTSHIFT, 0);
    if (ctrl_shift) press(KEY_LEFTCTRL, 0);
    return TRUE;
}

void actions_type(const guint8 *utf8, gsize len) {
    if (fd < 0) return;
    g_autofree char *text = g_utf8_make_valid((const char *)utf8, len);
    for (const char *p = text; *p; p = g_utf8_next_char(p)) {
        gunichar c = g_utf8_get_char(p);
        guint keyval = c == '\n' ? GDK_KEY_Return : c == '\t' ? GDK_KEY_Tab : gdk_unicode_to_keyval(c);
        if (type_keyval(keyval, FALSE)) continue;
        /* No está en el layout: lo escribe por código con Ctrl+Shift+U, el hex y espacio (IBus de GNOME). */
        char hex[16];
        g_snprintf(hex, sizeof hex, "%x", c);
        type_keyval(GDK_KEY_u, TRUE);
        for (char *h = hex; *h; h++) type_keyval(gdk_unicode_to_keyval(*h), FALSE);
        type_keyval(GDK_KEY_space, FALSE);
    }
}

static void power_done(GObject *bus, GAsyncResult *res, gpointer method) {
    g_autoptr(GError) error = NULL;
    g_autoptr(GVariant) reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), res, &error);
    if (!reply) g_printerr("logind %s: %s\n", (const char *)method, error->message);
}

void actions_power(guint8 code) {
    if (code > 1) return;
    const char *method = code == 0 ? "Suspend" : "PowerOff";
    g_autoptr(GError) error = NULL;
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) {
        g_printerr("bus de sistema: %s\n", error->message);
        return;
    }
    /* interactive=false: sin diálogo de polkit; logind lo permite a la sesión activa. */
    g_dbus_connection_call(bus, "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                           method, g_variant_new("(b)", FALSE), NULL, G_DBUS_CALL_FLAGS_NONE, -1, NULL, power_done,
                           (gpointer)method);
}

/* Atajos de GNOME. A la izquierda va al espacio siguiente porque los dedos arrastran el de la derecha,
 * igual que en el Mac. Abajo no tiene equivalente. Cada tap suelta su tecla antes de soltar Super:
 * un modificador pegado haría que todos los clics siguientes salgan con Super. */
void actions_gesture(guint8 direction) {
    int key = direction == MANDO_GESTURE_LEFT ? KEY_PAGEDOWN : direction == MANDO_GESTURE_RIGHT ? KEY_PAGEUP : 0;
    if (direction == MANDO_GESTURE_UP) tap(KEY_LEFTMETA); /* Super solo abre Actividades */
    if (!key) return;
    press(KEY_LEFTMETA, 1);
    tap(key);
    press(KEY_LEFTMETA, 0);
}
