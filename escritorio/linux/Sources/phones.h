#pragma once
#include "packet.h"

/* Teléfonos vinculados. Cada uno tiene su propio código, el del QR que escaneó, así que desvincular
 * uno no toca a los demás. En mando.ini: grupo [phones] con código=nombre. El nombre queda vacío
 * hasta el primer `hola` del teléfono; ese es el código pendiente del QR, que solo vive en memoria. */
typedef struct {
    char *code;
    char *name;
    Sealer sealer;
} Phone;

/* Lee `path` y migra el formato de un solo código ([mando] code y paired). */
void phones_load(const char *path);
/* Los que ya dijeron su nombre, en el orden en que se vincularon. Liberar con g_ptr_array_unref. */
GPtrArray *phones_named(void);
/* Código para el QR: el pendiente, o uno nuevo. */
const char *phones_pending_code(void);
/* Olvida el código pendiente: se cerró la ventana del QR. */
void phones_discard_pending(void);
/* Abre el paquete con la clave del teléfono que lo firmó; NULL si ninguno lo firmó, es repetición
 * o viene del pendiente y no es `hola`.
 * Si es un `hola` guarda el nombre y deja `*first_hello` en TRUE cuando el teléfono recién se vincula. */
Phone *phones_open(const guint8 *data, gsize len, guint64 now, Packet *out, gboolean *first_hello);
void phones_unlink(const char *code);
