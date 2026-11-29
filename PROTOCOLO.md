# Protocolo Mando

UDP en la red local. El Mac se anuncia por Bonjour como `_mando._udp` y escucha en el puerto 47123.

Cada paquete, en orden de red (big endian):

| Bytes | Campo |
|---|---|
| 8 | `seq`: microsegundos desde 1970 en el teléfono, estrictamente creciente |
| 1 | `tipo` |
| n | carga según el tipo |
| 8 | primeros 8 bytes de HMAC-SHA256(clave, todo lo anterior) |

La clave es SHA-256 de `"mando:" + código`, donde el código son los 8 caracteres que muestra el Mac en la barra de menú.

El Mac descarta paquetes con HMAC inválido, con `seq` menor o igual al último aceptado o con `seq` a más de 30 s de su reloj (evita repeticiones).

| Tipo | Nombre | Carga |
|---|---|---|
| 1 | mover | `f32 dx, f32 dy` en radianes de giro del teléfono |
| 2 | clic | `u8` 0 izquierdo, 1 derecho |
| 3 | scroll | `f32 dx, f32 dy` en dp del teléfono |
| 4 | tecla | `u8` 0 play/pausa, 1 siguiente, 2 anterior, 3 subir volumen, 4 bajar volumen, 5 silencio, 6 borrar, 7 enter |
| 5 | texto | UTF-8 |
| 6 | energía | `u8` 0 suspender, 1 apagar |
| 7 | hola | vacío; el Mac responde con un paquete `hola` firmado con el mismo `seq` |

Los paquetes discretos (clic, tecla, texto, energía) se mandan 3 veces seguidas con el mismo `seq`; el Mac acepta el primero y descarta los duplicados.
