// Paquetes del protocolo (PROTOCOLO.md): constantes, firma y verificación.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define MANDO_PORT 47123
#define MANDO_SERVICE L"_mando._udp"
#define PACKET_OVERHEAD 17 // 8 de seq, 1 de tipo y 8 de HMAC
#define PACKET_MAX_F32 10000.0f // tope de dx y dy: de sobra para un paquete y lejos de desbordar un LONG

enum {
    PACKET_MOVE = 1,
    PACKET_CLICK = 2,
    PACKET_SCROLL = 3,
    PACKET_KEY = 4,
    PACKET_TEXT = 5,
    PACKET_POWER = 6,
    PACKET_HELLO = 7,
    PACKET_BUTTON = 8,
    PACKET_GESTURE = 9,
    PACKET_HELLO_REPLY = 0x87, // del computador al teléfono
};

// Carga del gesto: hacia dónde se deslizaron los tres dedos.
enum { GESTURE_UP = 0, GESTURE_DOWN = 1, GESTURE_LEFT = 2, GESTURE_RIGHT = 3 };

// Paquete ya autenticado; `payload` apunta dentro del búfer recibido.
typedef struct {
    uint64_t seq;
    uint8_t type;
    const uint8_t *payload;
    size_t len;
} Packet;

// Clave derivada del código de emparejamiento y último `seq` aceptado (rechaza repeticiones).
typedef struct {
    uint8_t key[32];
    uint64_t last_seq;
} Sealer;

#define PHONE_NAME_MAX 64

// Teléfono vinculado. Cada uno tiene su propio código, el del QR que escaneó, así que desvincular
// uno no toca a los demás. Nombre vacío: el código pendiente del QR, que solo vive en memoria.
typedef struct {
    char code[33];
    wchar_t name[PHONE_NAME_MAX];
    Sealer sealer;
} Phone;

bool sealer_init(Sealer *s, const char *code);
// `now`: microsegundos desde 1970; los tests lo fijan para abrir paquetes con `seq` antiguo.
bool sealer_open(Sealer *s, const uint8_t *data, size_t len, uint64_t now, Packet *out);
// `out` debe tener espacio para len + PACKET_OVERHEAD bytes. Devuelve el largo escrito, o 0 si falla BCrypt.
size_t sealer_seal(const Sealer *s, uint64_t seq, uint8_t type, const uint8_t *payload, size_t len, uint8_t *out);
// Abre el paquete con la clave del teléfono que lo firmó. NULL si ninguno lo firmó, si es una repetición
// o si viene del pendiente y no es `hola`.
Phone *phones_open(Phone *phones, size_t count, const uint8_t *data, size_t len, uint64_t now, Packet *out);
// Acotado a ±PACKET_MAX_F32; 0 si no es finito.
float packet_f32(const Packet *p, size_t i);
uint64_t now_micros(void);
