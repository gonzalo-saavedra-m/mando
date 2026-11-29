#pragma once
#include <gtk/gtk.h>

/* Ventana con el QR que escanea el teléfono y, debajo, los teléfonos vinculados.
 * `warning` (o NULL) explica por qué no va a funcionar. */
void pairing_show(GtkApplication *app, const char *code, const char *warning);
/* Vuelve a armar la lista de teléfonos si la ventana existe. */
void pairing_refresh(void);
void pairing_close(void);
