#pragma once
#include <glib.h>

/* Traduce comandos del teléfono a eventos del sistema con un dispositivo virtual de /dev/uinput.
 * Sin permiso sobre /dev/uinput (instalar.sh lo da) devuelve FALSE con el motivo. */
gboolean actions_init(GError **error);
gboolean actions_ready(void);
gboolean actions_left_held(void);
void actions_move(float dx, float dy);
void actions_click(gboolean right);
void actions_button(gboolean down);
void actions_scroll(float dx, float dy);
void actions_key(guint8 code);
void actions_type(const guint8 *utf8, gsize len);
void actions_power(guint8 code);
void actions_gesture(guint8 direction);
