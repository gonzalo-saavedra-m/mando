#include "packet.h"

#include <windows.h>
#include <bcrypt.h>
#include <math.h>
#include <string.h>

// Los pseudo-handles de BCrypt (Windows 10+) evitan abrir y guardar un proveedor: llegan ~120 paquetes por segundo.
static bool tag(const Sealer *s, const uint8_t *body, size_t len, uint8_t out[8]) {
    uint8_t mac[32];
    if (!BCRYPT_SUCCESS(BCryptHash(BCRYPT_HMAC_SHA256_ALG_HANDLE, (PUCHAR)s->key, sizeof s->key,
                                   (PUCHAR)body, (ULONG)len, mac, sizeof mac)))
        return false;
    memcpy(out, mac, 8);
    return true;
}

bool sealer_init(Sealer *s, const char *code) {
    char text[64] = "mando:";
    strncat(text, code, sizeof text - strlen(text) - 1);
    s->last_seq = 0;
    return BCRYPT_SUCCESS(BCryptHash(BCRYPT_SHA256_ALG_HANDLE, NULL, 0, (PUCHAR)text, (ULONG)strlen(text),
                                     s->key, sizeof s->key));
}

bool sealer_open(Sealer *s, const uint8_t *data, size_t len, uint64_t now, Packet *out) {
    if (len < PACKET_OVERHEAD) return false;
    size_t body = len - 8;
    uint8_t expected[8], diff = 0;
    if (!tag(s, data, body, expected)) return false;
    for (int i = 0; i < 8; i++) diff |= expected[i] ^ data[body + i]; // tiempo constante
    if (diff) return false;
    uint64_t seq = 0;
    for (int i = 0; i < 8; i++) seq = seq << 8 | data[i];
    if (seq <= s->last_seq || (seq > now ? seq - now : now - seq) >= 30000000) return false;
    s->last_seq = seq;
    *out = (Packet){seq, data[8], data + 9, body - 9};
    return true;
}

size_t sealer_seal(const Sealer *s, uint64_t seq, uint8_t type, const uint8_t *payload, size_t len, uint8_t *out) {
    for (int i = 0; i < 8; i++) out[i] = (uint8_t)(seq >> (56 - 8 * i));
    out[8] = type;
    memcpy(out + 9, payload, len);
    return tag(s, out, len + 9, out + len + 9) ? len + PACKET_OVERHEAD : 0;
}

// Cada teléfono lleva su propio último `seq`: sus relojes no tienen por qué coincidir.
// Avanzar el `seq` del pendiente no traba su `hola`: el teléfono numera todo en orden.
Phone *phones_open(Phone *phones, size_t count, const uint8_t *data, size_t len, uint64_t now, Packet *out) {
    for (size_t i = 0; i < count; i++)
        if (sealer_open(&phones[i].sealer, data, len, now, out))
            return phones[i].name[0] || out->type == PACKET_HELLO ? &phones[i] : NULL;
    return NULL;
}

// Llamar solo con i + 4 <= p->len.
float packet_f32(const Packet *p, size_t i) {
    uint32_t bits = (uint32_t)p->payload[i] << 24 | (uint32_t)p->payload[i + 1] << 16 |
                    (uint32_t)p->payload[i + 2] << 8 | p->payload[i + 3];
    float f;
    memcpy(&f, &bits, sizeof f);
    // Pasar NaN o un float enorme a int es comportamiento indefinido: todos los floats entran por aquí.
    if (!isfinite(f)) return 0;
    return f > PACKET_MAX_F32 ? PACKET_MAX_F32 : f < -PACKET_MAX_F32 ? -PACKET_MAX_F32 : f;
}

uint64_t now_micros(void) {
    FILETIME ft;
    GetSystemTimePreciseAsFileTime(&ft);
    // FILETIME cuenta de a 100 ns desde 1601.
    return ((uint64_t)ft.dwHighDateTime << 32 | ft.dwLowDateTime) / 10 - 11644473600000000ULL;
}
