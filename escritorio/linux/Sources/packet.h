#pragma once
#include <glib.h>

/* Constantes del protocolo (PROTOCOLO.md). */
#define MANDO_PORT 47123
#define MANDO_SERVICE "_mando._udp"
#define MANDO_TAG_LEN 8
#define MANDO_HEADER_LEN 9 /* seq (8) + tipo (1) */
/* Distancia máxima entre `seq` y el reloj local, en microsegundos. */
#define MANDO_MAX_SKEW_US G_GINT64_CONSTANT(30000000)
/* Tope de dx y dy: de sobra para un paquete y lejos de desbordar un int al convertirlo. */
#define MANDO_MAX_F32 10000.0f

enum {
    MANDO_MOVE = 1,
    MANDO_CLICK = 2,
    MANDO_SCROLL = 3,
    MANDO_KEY = 4,
    MANDO_TEXT = 5,
    MANDO_POWER = 6,
    MANDO_HELLO = 7,
    MANDO_BUTTON = 8,
    MANDO_GESTURE = 9,
    MANDO_HELLO_REPLY = 0x87, /* del computador al teléfono */
};

/* Carga de MANDO_GESTURE: deslizar con tres dedos. */
enum {
    MANDO_GESTURE_UP = 0,
    MANDO_GESTURE_DOWN = 1,
    MANDO_GESTURE_LEFT = 2,
    MANDO_GESTURE_RIGHT = 3,
};

/* Paquete ya autenticado. `payload` apunta dentro del buffer recibido. */
typedef struct {
    guint64 seq;
    guint8 type;
    const guint8 *payload;
    gsize len;
} Packet;

/* Firma y verifica paquetes con la clave derivada del código de emparejamiento. */
typedef struct {
    guint8 key[32];
    guint64 last_seq;
} Sealer;

void sealer_init(Sealer *s, const char *code);
/* Rechaza HMAC inválido y repeticiones: `seq` debe crecer y estar a menos de 30 s de `now`
 * (microsegundos desde 1970; los tests lo fijan para abrir paquetes con `seq` antiguo). */
gboolean sealer_open(Sealer *s, const guint8 *data, gsize len, guint64 now, Packet *out);
/* Escribe en `out` (len + 17 bytes) y devuelve el largo. */
gsize sealer_seal(const Sealer *s, guint64 seq, guint8 type, const guint8 *payload, gsize len, guint8 *out);
/* f32 big endian en `at`, acotado a ±MANDO_MAX_F32; 0 si la carga es más corta o no es finito. */
float packet_f32(const Packet *p, gsize at);
