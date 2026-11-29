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

El Mac muestra un QR con `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>&o=<sistema>`: su nombre de Bonjour, sus IPv4 de wifi y ethernet, el código y su sistema (`mac`, `windows` o `linux`; sin `o` es `mac`). El teléfono usa el sistema para imitar su touchpad. El teléfono lo guarda y en cada conexión prueba primero la IP que anuncia Bonjour con ese nombre y después las del QR. Cada teléfono tiene su propio código: el QR trae uno que ningún otro teléfono usa, y desvincular un teléfono desde el menú del Mac borra solo su código.

El código del QR queda pendiente hasta que un teléfono manda `hola` con él. Mientras está pendiente, el computador solo acepta `hola` con ese código y descarta los demás paquetes. El código pendiente no se guarda en disco y se descarta al cerrar la ventana del QR, así que cada vez que se abre la ventana hay un código nuevo.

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
| 7 | hola | UTF-8: nombre del teléfono, que el Mac muestra en su menú. El Mac responde con un paquete tipo 0x87 |
| 8 | botón | `u8` 1 presiona el botón izquierdo, 0 lo suelta (arrastrar); el Mac lo suelta solo tras 5 s sin paquetes |
| 9 | gesto | `u8` deslizar con tres dedos: 0 arriba, 1 abajo, 2 izquierda, 3 derecha. Cada computador lo traduce a su gesto (en el Mac: arriba Mission Control, a los lados cambia de escritorio) |
| 0x87 | respuesta a hola | la misma carga del `hola`. Va del computador al teléfono, con el mismo `seq` del `hola` y firmado con la misma clave. El teléfono lo compara byte a byte con el paquete que espera. Usa otro tipo para que nadie pueda hacerse pasar por el computador devolviendo el `hola` tal cual |

Los paquetes discretos (clic, tecla, texto, energía, botón, gesto) se mandan 3 veces seguidas con el mismo `seq`; el Mac acepta el primero y descarta los duplicados.
