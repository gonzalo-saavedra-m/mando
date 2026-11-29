// Abre cada paquete de protocolo/vectores.txt entre varios teléfonos y revisa que lo acepte el del código
// de los vectores, con el tipo y la carga esperados.
// Uso: test.exe ruta/a/vectores.txt
#include "../Sources/packet.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static size_t bytes(const char *hex, uint8_t *out) {
    if (strcmp(hex, "-") == 0) return 0;
    size_t n = strlen(hex) / 2;
    for (size_t i = 0; i < n; i++) out[i] = (uint8_t)strtoul((char[]){hex[2 * i], hex[2 * i + 1], 0}, NULL, 16);
    return n;
}

int main(int argc, char **argv) {
    FILE *f = fopen(argc > 1 ? argv[1] : "../../protocolo/vectores.txt", "r");
    if (!f) { perror("vectores.txt"); return 1; }
    char line[2048], code[64] = "";
    // El de los vectores va último: los otros dos tienen que rechazar cada paquete sin gastarle el `seq`.
    Phone phones[3] = {{.code = "00000000000000000000000000000000", .name = L"A"},
                       {.code = "ffffffffffffffffffffffffffffffff", .name = L"B"}, {.name = L"Vectores"}};
    Sealer *sealer = &phones[2].sealer;
    uint8_t last[1024];
    size_t last_len = 0;
    uint64_t last_seq = 0;
    int failures = 0, count = 0;
    while (fgets(line, sizeof line, f)) {
        line[strcspn(line, "#\r\n")] = 0;
        char seq_s[32], payload_s[1024], packet_s[1024];
        unsigned type;
        if (!code[0]) {
            if (sscanf(line, "%63s", code) == 1 && !(sealer_init(sealer, code) && sealer_init(&phones[0].sealer, phones[0].code) &&
                                                      sealer_init(&phones[1].sealer, phones[1].code))) {
                puts("falla: BCrypt");
                return 1;
            }
            continue;
        }
        if (sscanf(line, "%31s %u %1023s %1023s", seq_s, &type, payload_s, packet_s) != 4) continue;
        count++;
        uint64_t seq = strtoull(seq_s, NULL, 10);
        uint8_t payload[512], packet[512], sealed[512];
        size_t payload_len = bytes(payload_s, payload), packet_len = bytes(packet_s, packet);

        Packet p;
        // Solo los dos primeros: un código desconocido no abre nada.
        bool ok = !phones_open(phones, 2, packet, packet_len, seq, &p) &&
                  phones_open(phones, 3, packet, packet_len, seq, &p) == &phones[2] && p.seq == seq && p.type == type &&
                  p.len == payload_len && memcmp(p.payload, payload, payload_len) == 0;
        Sealer fresh;
        sealer_init(&fresh, code);
        packet[9] ^= 1;
        ok = ok && !sealer_open(&fresh, packet, packet_len, seq, &p);
        packet[9] ^= 1;
        if (type == PACKET_HELLO || type == PACKET_HELLO_REPLY)
            ok = ok && sealer_seal(sealer, seq, (uint8_t)type, payload, payload_len, sealed) == packet_len &&
                 memcmp(sealed, packet, packet_len) == 0;
        if (!ok) { failures++; printf("falla: %s\n", line); }
        memcpy(last, packet, packet_len);
        last_len = packet_len;
        last_seq = seq;
    }
    fclose(f);
    // Repetir el último paquete debe rechazarse.
    Packet p;
    if (phones_open(phones, 3, last, last_len, last_seq, &p)) { failures++; puts("falla: aceptó una repetición"); }
    // Cada teléfono lleva su `seq`: otro acepta uno menor que el último de los vectores.
    uint8_t left = 0, other[PACKET_OVERHEAD + 1];
    if (!sealer_seal(&phones[0].sealer, 1, 2, &left, 1, other) ||
        phones_open(phones, 3, other, sizeof other, 1, &p) != &phones[0]) {
        failures++;
        puts("falla: el seq de un teléfono bloqueó a otro");
    }
    // Mientras está pendiente (sin nombre) solo vale el `hola`.
    Phone pending = {.code = "11111111111111111111111111111111"};
    uint8_t hello[PACKET_OVERHEAD + 1];
    if (!sealer_init(&pending.sealer, pending.code) || !sealer_seal(&pending.sealer, 1, PACKET_CLICK, &left, 1, other) ||
        !sealer_seal(&pending.sealer, 2, PACKET_HELLO, (const uint8_t *)"P", 1, hello) ||
        phones_open(&pending, 1, other, sizeof other, 1, &p) || phones_open(&pending, 1, hello, sizeof hello, 2, &p) != &pending) {
        failures++;
        puts("falla: el pendiente aceptó algo que no es hola");
    }
    if (!count) { failures++; puts("falla: no hay vectores"); }
    if (failures) printf("%d fallas\n", failures);
    else printf("ok: %d vectores\n", count);
    return failures != 0;
}
