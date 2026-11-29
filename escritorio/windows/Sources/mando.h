// Lo que main.c usa de actions.c y pairing.c.
#pragma once
#include <winsock2.h> // antes que windows.h, que si no trae el winsock viejo
#include <windows.h>
#include <stdbool.h>
#include <stdint.h>

#define IDI_MANDO 1 // id del ícono en Mando.rc

void actions_move(float dx, float dy);
void actions_click(bool right);
void actions_button(bool down);
bool actions_left_held(void);
void actions_scroll(float dx, float dy);
void actions_key(uint8_t code);
void actions_type(const uint8_t *utf8, size_t len);
void actions_power(uint8_t code);
void actions_swipe(uint8_t direction);

void pairing_show(const wchar_t *name, const char *code);
void pairing_close(void);
// La implementa main.c: la ventana del QR se cerró, así que su código deja de valer.
void phones_discard_pending(void);
// IPv4 de wifi y ethernet separadas por coma; el teléfono las prueba en orden.
// Devuelve la primera en orden de red (0 si no hay) para anunciarla por DNS-SD.
DWORD pairing_addresses(char *out, size_t size);
