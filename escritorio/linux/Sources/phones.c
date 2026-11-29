#include "phones.h"
#include <string.h>
#include <sys/random.h>

static GPtrArray *phones; /* Phone* */
static GKeyFile *file;
static char *file_path;

static void phone_free(gpointer data) {
    Phone *p = data;
    g_free(p->code);
    g_free(p->name);
    g_free(p);
}

static void add(const char *code, const char *name) {
    Phone *p = g_new0(Phone, 1);
    p->code = g_strdup(code);
    p->name = g_strdup(name);
    sealer_init(&p->sealer, code);
    g_ptr_array_add(phones, p);
}

static void save(void) {
    g_key_file_remove_group(file, "phones", NULL);
    for (guint i = 0; i < phones->len; i++) {
        Phone *p = phones->pdata[i];
        if (*p->name) g_key_file_set_string(file, "phones", p->code, p->name);
    }
    gsize len;
    g_autofree char *data = g_key_file_to_data(file, &len, NULL);
    g_autoptr(GError) error = NULL;
    g_autofree char *dir = g_path_get_dirname(file_path);
    g_mkdir_with_parents(dir, 0700);
    /* Atómico (temporal y rename) y 0600: los códigos son las claves de los teléfonos. */
    if (!g_file_set_contents_full(file_path, data, len, G_FILE_SET_CONTENTS_CONSISTENT, 0600, &error))
        g_printerr("no se pudo guardar %s: %s\n", file_path, error->message);
}

void phones_load(const char *path) {
    file_path = g_strdup(path);
    file = g_key_file_new();
    phones = g_ptr_array_new_with_free_func(phone_free);
    g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, NULL);
    g_auto(GStrv) codes = g_key_file_get_keys(file, "phones", NULL, NULL);
    gboolean dirty = FALSE;
    for (char **c = codes; c && *c; c++) {
        g_autofree char *name = g_key_file_get_string(file, "phones", *c, NULL);
        /* Pendiente guardado por una versión anterior: el QR que lo mostraba ya no existe. */
        if (name && *name) add(*c, name);
        else dirty = TRUE;
    }
    /* Antes había un solo código para todos; si ya se había emparejado, ese teléfono sigue vinculado.
     * Si no, nadie lo escaneó y se descarta como cualquier pendiente. */
    g_autofree char *old = g_key_file_get_string(file, "mando", "code", NULL);
    if (old) {
        if (g_key_file_get_boolean(file, "mando", "paired", NULL)) add(old, "Teléfono");
        g_key_file_remove_group(file, "mando", NULL); /* solo tenía code y paired */
        dirty = TRUE;
    }
    if (dirty) save();
}

GPtrArray *phones_named(void) {
    GPtrArray *named = g_ptr_array_new();
    for (guint i = 0; i < phones->len; i++)
        if (*((Phone *)phones->pdata[i])->name) g_ptr_array_add(named, phones->pdata[i]);
    return named;
}

const char *phones_pending_code(void) {
    for (guint i = 0; i < phones->len; i++) {
        Phone *p = phones->pdata[i];
        if (!*p->name) return p->code;
    }
    /* 128 bits al azar en hexadecimal. Viaja en el QR, así que nadie lo escribe a mano. */
    guint8 random[16];
    if (getrandom(random, sizeof random, 0) != sizeof random) g_error("getrandom falló");
    char code[2 * sizeof random + 1];
    for (gsize i = 0; i < sizeof random; i++) g_snprintf(code + 2 * i, 3, "%02x", random[i]);
    add(code, "");
    return ((Phone *)phones->pdata[phones->len - 1])->code;
}

void phones_discard_pending(void) {
    for (guint i = 0; i < phones->len; i++)
        if (!*((Phone *)phones->pdata[i])->name) g_ptr_array_remove_index(phones, i--);
}

Phone *phones_open(const guint8 *data, gsize len, guint64 now, Packet *out, gboolean *first_hello) {
    *first_hello = FALSE;
    for (guint i = 0; i < phones->len; i++) {
        Phone *p = phones->pdata[i];
        if (!sealer_open(&p->sealer, data, len, now, out)) continue;
        /* Avanzar el seq del pendiente no traba su `hola`: el teléfono numera todo en orden. */
        if (!*p->name && out->type != MANDO_HELLO) return NULL;
        if (out->type == MANDO_HELLO) {
            /* El nombre viene del teléfono: se valida porque va al ini y a la ventana. */
            g_autofree char *name = out->len ? g_utf8_make_valid((const char *)out->payload, out->len) : g_strdup("Teléfono");
            *first_hello = !*p->name;
            /* El teléfono saluda en cada conexión: solo escribe el disco si cambió el nombre. */
            if (strcmp(name, p->name)) {
                g_free(p->name);
                p->name = g_steal_pointer(&name);
                save();
            }
        }
        return p;
    }
    return NULL;
}

void phones_unlink(const char *code) {
    for (guint i = 0; i < phones->len; i++)
        if (!strcmp(((Phone *)phones->pdata[i])->code, code)) {
            g_ptr_array_remove_index(phones, i);
            save();
            return;
        }
}
