# Protocolo Mando

UDP en la red local. El Mac se anuncia por Bonjour como `_mando._udp` y escucha en el puerto 47123.

Cada paquete, en orden de red (big endian):

| Bytes | Campo |
|---|---|
| 8 | `seq`: microsegundos desde 1970 en el teléfono, estrictamente creciente |
| 1 | `tipo` |
| n | carga según el tipo |
| 8 | primeros 8 bytes de HMAC-SHA256(clave, todo lo anterior) |

La clave es SHA-256 de `"mando:" + código`. El código son 32 caracteres hexadecimales al azar que el Mac genera y entrega por QR.

## Emparejamiento

El Mac muestra un QR con `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>`: su nombre de Bonjour, sus IPv4 de wifi y ethernet, y el código. El teléfono lo guarda y en cada conexión prueba primero la IP que anuncia Bonjour con ese nombre y después las del QR. "Desvincular teléfonos" en el Mac genera un código nuevo e invalida los teléfonos anteriores.

## Paquetes

El Mac descarta paquetes con HMAC inválido, con `seq` menor o igual al último aceptado o con `seq` a más de 30 s de su reloj (evita repeticiones).

| Tipo | Nombre | Carga |
|---|---|---|
| 1 | mover | `f32 dx, f32 dy` en puntos de pantalla; el teléfono ya aplicó velocidad y aceleración |
| 2 | clic | `u8` 0 izquierdo, 1 derecho |
| 3 | scroll | `f32 dx, f32 dy` en dp del teléfono |
| 4 | tecla | `u8` 0 play/pausa, 1 siguiente, 2 anterior, 3 subir volumen, 4 bajar volumen, 5 silencio, 6 borrar, 7 enter |
| 5 | texto | UTF-8 |
| 6 | energía | `u8` 0 suspender, 1 apagar |
| 7 | hola | vacío; el Mac responde con un paquete `hola` firmado con el mismo `seq` |
| 8 | botón | `u8` 1 presiona el botón izquierdo, 0 lo suelta (arrastrar); el Mac lo suelta solo tras 5 s sin paquetes |

Los paquetes discretos (clic, tecla, texto, energía, botón) se mandan 3 veces seguidas con el mismo `seq`; el Mac acepta el primero y descarta los duplicados.
