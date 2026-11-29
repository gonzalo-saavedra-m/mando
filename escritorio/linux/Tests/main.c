/* Abre cada paquete de protocolo/vectores.txt y revisa que lo acepte con el tipo y la carga esperados.
 * Después prueba phones.c: migración del formato viejo, un código por teléfono y el código pendiente. */
#include "../Sources/packet.h"
#include "../Sources/phones.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <glib/gstdio.h>

static GBytes *bytes(const char *hex) {
    if (!strcmp(hex, "-")) return g_bytes_new(NULL, 0);
    gsize n = strlen(hex) / 2;
    guint8 *b = g_malloc(n);
    for (gsize i = 0; i < n; i++) b[i] = g_ascii_xdigit_value(hex[2 * i]) << 4 | g_ascii_xdigit_value(hex[2 * i + 1]);
    return g_bytes_new_take(b, n);
}

static Phone *open_as(const char *code, guint64 seq, guint8 type, const char *payload, gboolean *first) {
    Sealer s;
    sealer_init(&s, code);
    guint8 data[64];
    gsize len = sealer_seal(&s, seq, type, (const guint8 *)payload, strlen(payload), data);
    Packet p;
    return phones_open(data, len, seq, &p, first);
}

static int test_phones(void) {
    g_autofree char *dir = g_dir_make_tmp("mando-XXXXXX", NULL);
    g_autofree char *path = g_build_filename(dir, "mando.ini", NULL);
    /* cccc es un pendiente que guardó una versión anterior: se descarta al cargar. */
    g_file_set_contents(path, "[mando]\ncode=aaaa\npaired=true\n[phones]\ncccc=\n", -1, NULL);
    phones_load(path);
    g_autofree char *b = g_strdup(phones_pending_code());
    guint64 now = g_get_real_time();
    gboolean first, old_first;
    /* Mientras está pendiente solo vale el `hola`. */
    Phone *early = open_as(b, now - 1, MANDO_CLICK, "", &first);
    Phone *pb = open_as(b, now, MANDO_HELLO, "Pixel B", &first);
    Phone *pa = open_as("aaaa", now, MANDO_CLICK, "", &old_first);
    g_autofree char *c = g_strdup(phones_pending_code());
    gboolean ok = !early && pb && first && !strcmp(pb->name, "Pixel B") && strcmp(b, "cccc") && strcmp(c, b) &&
                  pa && !old_first && !strcmp(pa->name, "Teléfono");
    phones_discard_pending();
    ok = ok && !open_as(c, now, MANDO_HELLO, "Pixel C", &first) && strcmp(phones_pending_code(), c);
    phones_unlink("aaaa");
    ok = ok && !open_as("aaaa", now + 1, MANDO_CLICK, "", &first) && !open_as("bbbb", now + 1, MANDO_CLICK, "", &first);
    g_autofree char *ini = NULL;
    g_file_get_contents(path, &ini, NULL, NULL);
    ok = ok && ini && strstr(ini, "[phones]") && strstr(ini, "Pixel B") && !strstr(ini, "aaaa") && !strstr(ini, "[mando]") &&
         !strstr(ini, "cccc") && !strstr(ini, c) && !strstr(ini, phones_pending_code());
    g_remove(path);
    g_rmdir(dir);
    if (!ok) printf("falla: teléfonos\n%s", ini ? ini : "");
    return !ok;
}

int main(int argc, char **argv) {
    g_autofree char *text = NULL;
    g_autoptr(GError) error = NULL;
    if (argc < 2 || !g_file_get_contents(argv[1], &text, NULL, &error)) {
        fprintf(stderr, "uso: test protocolo/vectores.txt (%s)\n", error ? error->message : "falta la ruta");
        return 1;
    }
    g_auto(GStrv) lines = g_strsplit(text, "\n", -1);
    const char *code = NULL;
    Sealer sealer;
    int failures = 0, count = 0;
    g_autoptr(GBytes) last = NULL;
    guint64 last_seq = 0;
    for (char **l = lines; *l; l++) {
        char *hash = strchr(*l, '#');
        if (hash) *hash = 0;
        g_strstrip(*l);
        if (!**l) continue;
        if (!code) {
            code = *l;
            sealer_init(&sealer, code);
            continue;
        }
        g_auto(GStrv) f = g_strsplit(*l, " ", -1);
        guint64 seq = g_ascii_strtoull(f[0], NULL, 10);
        guint8 type = atoi(f[1]);
        g_autoptr(GBytes) payload = bytes(f[2]), packet = bytes(f[3]);
        gsize plen, len;
        const guint8 *p = g_bytes_get_data(payload, &plen), *data = g_bytes_get_data(packet, &len);

        Packet opened;
        gboolean ok = sealer_open(&sealer, data, len, seq, &opened) && opened.seq == seq && opened.type == type &&
                      opened.len == plen && (plen == 0 || !memcmp(opened.payload, p, plen));
        guint8 tampered[512];
        memcpy(tampered, data, len);
        tampered[9] ^= 1;
        Sealer fresh;
        sealer_init(&fresh, code);
        ok = ok && !sealer_open(&fresh, tampered, len, seq, &opened);
        if (type == MANDO_HELLO || type == MANDO_HELLO_REPLY) {
            guint8 sealed[512];
            ok = ok && sealer_seal(&sealer, seq, type, p, plen, sealed) == len && !memcmp(sealed, data, len);
        }
        if (!ok) failures++, printf("falla: %s\n", *l);
        count++;
        g_clear_pointer(&last, g_bytes_unref);
        last = g_bytes_ref(packet);
        last_seq = seq;
    }
    /* Repetir el último paquete debe rechazarse. */
    Packet opened;
    gsize len;
    const guint8 *data = g_bytes_get_data(last, &len);
    if (sealer_open(&sealer, data, len, last_seq, &opened)) failures++, printf("falla: aceptó una repetición\n");
    if (failures) printf("%d fallas\n", failures);
    else printf("ok: %d vectores\n", count);
    if (!test_phones()) printf("ok: teléfonos\n");
    else failures++;
    return failures != 0;
}
