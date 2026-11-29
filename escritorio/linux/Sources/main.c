#include "actions.h"
#include "packet.h"
#include "pairing.h"
#include "phones.h"
#include <stdio.h>
#include <stdlib.h>

static char *uinput_error;
/* Con --background no muestra la ventana al arrancar, salvo que no haya ningún teléfono vinculado. */
static gboolean background;
/* Suelta el botón si el teléfono deja de hablar en medio de un arrastre (se cortó el wifi,
 * se cerró la app): sin esto quedaría el clic pegado. */
static guint stuck_button;

static gboolean any_named(void) {
    g_autoptr(GPtrArray) named = phones_named();
    return named->len > 0;
}

/* Abre /dev/uinput si todavía no está; si falla, guarda el motivo para mostrarlo en la ventana. */
static void open_uinput(void) {
    if (actions_ready()) return;
    g_autoptr(GError) error = NULL;
    g_clear_pointer(&uinput_error, g_free);
    if (actions_init(&error)) return;
    uinput_error = g_strdup_printf("%s. El teléfono conecta pero no puede mover nada: corre "
                                   "escritorio/linux/instalar.sh y vuelve a abrir Mando.", error->message);
    g_printerr("%s\n", uinput_error);
}

static void show_pairing(GtkApplication *app) {
    open_uinput(); /* reintenta por si el usuario corrió el instalador con la app abierta */
    pairing_show(app, phones_pending_code(), uinput_error);
}

static gboolean release_button(gpointer data) {
    stuck_button = 0;
    actions_button(FALSE);
    return G_SOURCE_REMOVE;
}

static void handle(const Packet *p) {
    if (p->type != MANDO_MOVE) {
        printf("paquete %u ", p->type);
        for (gsize i = 0; i < MIN(p->len, 32); i++) printf("%02x", p->payload[i]);
        printf("\n");
    }
    guint8 arg = p->len ? p->payload[0] : 0;
    switch (p->type) {
    case MANDO_MOVE: actions_move(packet_f32(p, 0), packet_f32(p, 4)); break;
    case MANDO_CLICK: actions_click(arg == 1); break;
    case MANDO_SCROLL: actions_scroll(packet_f32(p, 0), packet_f32(p, 4)); break;
    case MANDO_KEY: if (p->len) actions_key(arg); break;
    case MANDO_TEXT: actions_type(p->payload, p->len); break;
    case MANDO_POWER: if (p->len) actions_power(arg); break;
    case MANDO_BUTTON: actions_button(arg == 1); break;
    case MANDO_GESTURE: if (p->len) actions_gesture(arg); break;
    }
    g_clear_handle_id(&stuck_button, g_source_remove);
    if (actions_left_held()) stuck_button = g_timeout_add_seconds(5, release_button, NULL);
}

static gboolean receive(GSocket *socket, GIOCondition condition, gpointer app) {
    guint8 buf[2048];
    g_autoptr(GSocketAddress) from = NULL;
    g_autoptr(GError) error = NULL;
    gssize n = g_socket_receive_from(socket, &from, (char *)buf, sizeof buf, NULL, &error);
    if (n < 0) {
        g_printerr("socket: %s\n", error->message);
        return G_SOURCE_CONTINUE;
    }
    Packet p;
    gboolean first_hello;
    Phone *phone = phones_open(buf, n, g_get_real_time(), &p, &first_hello);
    if (!phone) return G_SOURCE_CONTINUE;
    if (p.type == MANDO_HELLO) {
        guint8 reply[sizeof buf + MANDO_HEADER_LEN + MANDO_TAG_LEN];
        gsize len = sealer_seal(&phone->sealer, p.seq, MANDO_HELLO, p.payload, p.len, reply);
        if (g_socket_send_to(socket, from, (char *)reply, len, NULL, &error) < 0)
            g_printerr("no se pudo responder hola: %s\n", error->message);
        printf("hola de %s\n", phone->name);
        pairing_refresh(); /* un teléfono que ya estaba puede saludar con otro nombre */
        /* El que escaneó el QR ya está listo, como en el Mac. */
        if (first_hello) pairing_close();
    }
    handle(&p);
    return G_SOURCE_CONTINUE;
}

static void listen_udp(GApplication *app) {
    g_autoptr(GError) error = NULL;
    /* IPv6 con doble pila: también recibe IPv4 (GSocket apaga IPV6_V6ONLY). */
    GSocket *socket = g_socket_new(G_SOCKET_FAMILY_IPV6, G_SOCKET_TYPE_DATAGRAM, G_SOCKET_PROTOCOL_UDP, &error);
    g_autoptr(GInetAddress) any = g_inet_address_new_any(G_SOCKET_FAMILY_IPV6);
    g_autoptr(GSocketAddress) address = g_inet_socket_address_new(any, MANDO_PORT);
    if (!socket || !g_socket_bind(socket, address, FALSE, &error)) {
        g_printerr("no se pudo escuchar en UDP %d: %s\n", MANDO_PORT, error->message);
        exit(1);
    }
    GSource *source = g_socket_create_source(socket, G_IO_IN, NULL);
    g_source_set_callback(source, G_SOURCE_FUNC(receive), app, NULL);
    g_source_attach(source, NULL);
    printf("escuchando en UDP %d\n", MANDO_PORT);
}

static GVariant *avahi(GDBusConnection *bus, const char *path, const char *interface, const char *method,
                       GVariant *params, GError **error) {
    return g_dbus_connection_call_sync(bus, "org.freedesktop.Avahi", path, interface, method, params, NULL,
                                       G_DBUS_CALL_FLAGS_NONE, -1, NULL, error);
}

/* Anuncia _mando._udp por Avahi con el nombre del host, el mismo `n=` del QR: el teléfono busca por
 * nombre exacto. Sin Avahi el teléfono igual llega por las IP del QR. */
static void advertise(void) {
    g_autoptr(GError) error = NULL;
    /* La conexión queda abierta para siempre: Avahi borra el servicio cuando el cliente se desconecta. */
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    g_autoptr(GVariant) group = bus ? avahi(bus, "/", "org.freedesktop.Avahi.Server", "EntryGroupNew", NULL, &error) : NULL;
    if (!group) {
        g_printerr("Avahi: %s\n", error->message);
        return;
    }
    const char *path;
    g_variant_get(group, "(&o)", &path);
    /* interface y protocol -1: todas las interfaces, IPv4 e IPv6. */
    GVariant *service = g_variant_new("(iiussssq@aay)", -1, -1, 0u, g_get_host_name(), MANDO_SERVICE, "", "",
                                      (guint16)MANDO_PORT, g_variant_new_array(G_VARIANT_TYPE("ay"), NULL, 0));
    g_autoptr(GVariant) added = avahi(bus, path, "org.freedesktop.Avahi.EntryGroup", "AddService", service, &error);
    g_autoptr(GVariant) committed = added ? avahi(bus, path, "org.freedesktop.Avahi.EntryGroup", "Commit", NULL, &error) : NULL;
    if (committed) printf("anunciado %s como %s\n", MANDO_SERVICE, g_get_host_name());
    else g_printerr("Avahi: %s\n", error->message);
}

static void startup(GApplication *app) {
    /* Sin ventana sigue corriendo: es un servicio que se abre desde el lanzador solo para emparejar. */
    g_application_hold(app);
    g_autofree char *path = g_build_filename(g_get_user_config_dir(), "mando", "mando.ini", NULL);
    phones_load(path);
    open_uinput();
    listen_udp(app);
    advertise();
}

static void activate(GApplication *app) {
    gboolean quiet = background && any_named();
    background = FALSE;
    if (!quiet) show_pairing(GTK_APPLICATION(app));
}

static int local_options(GApplication *app, GVariantDict *options, gpointer data) {
    if (!g_variant_dict_contains(options, "background")) return -1;
    background = TRUE;
    g_autoptr(GError) error = NULL;
    if (!g_application_register(app, NULL, &error)) {
        g_printerr("%s\n", error->message);
        return 1;
    }
    /* Ya hay una instancia corriendo: el arranque automático no tiene nada que hacer. */
    return g_application_get_is_remote(app) ? 0 : -1;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    /* Para una ventana con un QR el renderer de cairo basta: el de GL/Vulkan carga Mesa y LLVM
     * (~90 MB) en un proceso que pasa el día corriendo sin ventana. */
    g_setenv("GSK_RENDERER", "cairo", FALSE);
    g_autoptr(GtkApplication) app = gtk_application_new("local.mando.Mando", G_APPLICATION_DEFAULT_FLAGS);
    g_application_add_main_option(G_APPLICATION(app), "background", 0, 0, G_OPTION_ARG_NONE,
                                  "Arranca sin ventana si ya hay un teléfono vinculado", NULL);
    g_signal_connect(app, "handle-local-options", G_CALLBACK(local_options), NULL);
    g_signal_connect(app, "startup", G_CALLBACK(startup), NULL);
    g_signal_connect(app, "activate", G_CALLBACK(activate), NULL);
    return g_application_run(G_APPLICATION(app), argc, argv);
}
