#include "pairing.h"
#include "phones.h"
#include <dlfcn.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <arpa/inet.h>

/* libqrencode por dlopen: viene instalada en Ubuntu con GNOME pero sin headers, y así no hay que
 * vendorizar un generador de QR. Firma de qrencode.h (QRcode_encodeString y QRcode_free). */
typedef struct {
    int version;
    int width;
    unsigned char *data; /* un byte por módulo; el bit 0 es negro */
} QRcode;
#define QR_ECLEVEL_M 1
#define QR_MODE_8 2

#define QR_SIZE 220
#define QR_PADDING 18

static GtkWindow *window;
static GtkWidget *qr_area, *warning_label, *phone_list;
static QRcode *qr;

/* IPv4 de wifi y ethernet; deja fuera docker0, br-*, veth* y similares. El teléfono las prueba en orden. */
static char *lan_addresses(void) {
    GString *out = g_string_new(NULL);
    struct ifaddrs *first;
    if (getifaddrs(&first) != 0) return g_string_free(out, FALSE);
    for (struct ifaddrs *i = first; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET || !(i->ifa_flags & IFF_UP)) continue;
        if (!g_str_has_prefix(i->ifa_name, "en") && !g_str_has_prefix(i->ifa_name, "wl") &&
            !g_str_has_prefix(i->ifa_name, "eth"))
            continue;
        char host[INET_ADDRSTRLEN];
        inet_ntop(AF_INET, &((struct sockaddr_in *)i->ifa_addr)->sin_addr, host, sizeof host);
        g_string_append_printf(out, "%s%s", out->len ? "," : "", host);
    }
    freeifaddrs(first);
    return g_string_free(out, FALSE);
}

/* Devuelve NULL si pudo generar el QR, o el motivo. */
static const char *encode(const char *code) {
    static QRcode *(*encode_string)(const char *, int, int, int, int);
    static void (*qr_free)(QRcode *);
    if (!encode_string) {
        void *lib = dlopen("libqrencode.so.4", RTLD_NOW);
        if (!lib) return "Falta libqrencode para dibujar el QR: sudo apt install libqrencode4";
        encode_string = dlsym(lib, "QRcode_encodeString");
        qr_free = dlsym(lib, "QRcode_free");
        if (!encode_string || !qr_free) return "libqrencode.so.4 no trae QRcode_encodeString";
    }
    g_autofree char *name = g_uri_escape_string(g_get_host_name(), NULL, FALSE);
    g_autofree char *hosts = lan_addresses();
    g_autofree char *url = g_strdup_printf("mando://pair?n=%s&h=%s&c=%s&o=linux", name, hosts, code);
    if (qr) qr_free(qr);
    qr = encode_string(url, 0, QR_ECLEVEL_M, QR_MODE_8, 1);
    return qr ? NULL : "No se pudo generar el QR";
}

static void draw_qr(GtkDrawingArea *area, cairo_t *cr, int w, int h, gpointer data) {
    /* Margen blanco: los escáneres necesitan el borde claro también en modo oscuro. */
    double r = 20;
    cairo_new_sub_path(cr);
    cairo_arc(cr, w - r, r, r, -G_PI / 2, 0);
    cairo_arc(cr, w - r, h - r, r, 0, G_PI / 2);
    cairo_arc(cr, r, h - r, r, G_PI / 2, G_PI);
    cairo_arc(cr, r, r, r, G_PI, 3 * G_PI / 2);
    cairo_set_source_rgb(cr, 1, 1, 1);
    cairo_fill(cr);
    if (!qr) return;
    double m = (double)QR_SIZE / qr->width;
    cairo_set_source_rgb(cr, 0, 0, 0);
    for (int y = 0; y < qr->width; y++)
        for (int x = 0; x < qr->width; x++)
            if (qr->data[y * qr->width + x] & 1) cairo_rectangle(cr, QR_PADDING + x * m, QR_PADDING + y * m, m, m);
    cairo_fill(cr);
}

/* Ese teléfono deja de funcionar hasta que escanee un QR nuevo; los demás siguen igual. */
static void unlink_clicked(GtkButton *button, gpointer data) {
    phones_unlink(g_object_get_data(G_OBJECT(button), "code"));
    pairing_refresh();
}

void pairing_refresh(void) {
    if (!window) return;
    for (GtkWidget *row; (row = gtk_widget_get_first_child(phone_list));) gtk_box_remove(GTK_BOX(phone_list), row);
    g_autoptr(GPtrArray) named = phones_named();
    for (guint i = 0; i < named->len; i++) {
        Phone *p = named->pdata[i];
        GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
        GtkWidget *name = gtk_label_new(p->name);
        gtk_label_set_xalign(GTK_LABEL(name), 0);
        gtk_label_set_ellipsize(GTK_LABEL(name), PANGO_ELLIPSIZE_END);
        gtk_widget_set_hexpand(name, TRUE);
        gtk_box_append(GTK_BOX(row), name);
        GtkWidget *unlink = gtk_button_new_with_label("Desvincular");
        /* Copia: el Phone se libera al desvincular, dentro de este mismo clic. */
        g_object_set_data_full(G_OBJECT(unlink), "code", g_strdup(p->code), g_free);
        g_signal_connect(unlink, "clicked", G_CALLBACK(unlink_clicked), NULL);
        gtk_box_append(GTK_BOX(row), unlink);
        gtk_box_append(GTK_BOX(phone_list), row);
    }
    gtk_widget_set_visible(phone_list, named->len > 0);
}

/* Cerrar la ventana (o que se cierre sola) descarta el código: al volver a mostrarla hay uno nuevo. */
static void hidden(GtkWidget *widget, gpointer data) {
    phones_discard_pending();
}

static void build(GtkApplication *app) {
    window = GTK_WINDOW(gtk_application_window_new(app));
    gtk_window_set_title(window, "Mando");
    gtk_window_set_resizable(window, FALSE);
    /* Cerrar la oculta: la app sigue escuchando al teléfono. */
    gtk_window_set_hide_on_close(window, TRUE);
    g_signal_connect(window, "hide", G_CALLBACK(hidden), NULL);

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 20);
    gtk_widget_set_margin_start(box, 40);
    gtk_widget_set_margin_end(box, 40);
    gtk_widget_set_margin_top(box, 36);
    gtk_widget_set_margin_bottom(box, 36);

    qr_area = gtk_drawing_area_new();
    gtk_drawing_area_set_content_width(GTK_DRAWING_AREA(qr_area), QR_SIZE + 2 * QR_PADDING);
    gtk_drawing_area_set_content_height(GTK_DRAWING_AREA(qr_area), QR_SIZE + 2 * QR_PADDING);
    gtk_widget_set_halign(qr_area, GTK_ALIGN_CENTER);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(qr_area), draw_qr, NULL, NULL);
    gtk_box_append(GTK_BOX(box), qr_area);

    gtk_box_append(GTK_BOX(box), gtk_label_new("Escanéalo con la app Mando del teléfono"));

    warning_label = gtk_label_new(NULL);
    gtk_label_set_wrap(GTK_LABEL(warning_label), TRUE);
    gtk_label_set_max_width_chars(GTK_LABEL(warning_label), 40);
    gtk_label_set_selectable(GTK_LABEL(warning_label), TRUE);
    gtk_widget_add_css_class(warning_label, "error");
    gtk_box_append(GTK_BOX(box), warning_label);

    phone_list = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);
    gtk_box_append(GTK_BOX(box), phone_list);

    gtk_window_set_child(window, box);
}

void pairing_show(GtkApplication *app, const char *code, const char *warning) {
    if (!window) build(app);
    pairing_refresh();
    /* Se regenera cada vez: la IP puede haber cambiado desde que arrancó la app. */
    const char *qr_error = encode(code);
    g_autofree char *text = g_strjoin("\n\n", warning ? warning : "", qr_error ? qr_error : "", NULL);
    g_strstrip(text);
    gtk_label_set_text(GTK_LABEL(warning_label), text);
    gtk_widget_set_visible(warning_label, *text != 0);
    gtk_widget_queue_draw(qr_area);
    gtk_window_present(window);
}

void pairing_close(void) {
    if (window) gtk_widget_set_visible(GTK_WIDGET(window), FALSE);
}
