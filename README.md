# Mando

Control del computador desde el teléfono: touchpad, clic, scroll, teclado, multimedia, volumen y apagado. El protocolo está en [PROTOCOLO.md](PROTOCOLO.md).

Hay un programa nativo por sistema, sin código compartido: `escritorio/` (Mac, Linux y Windows) y `movil/` (Android e iOS). Lo único común es el protocolo. Cada implementación tiene un test que compara sus paquetes con [protocolo/vectores.txt](protocolo/vectores.txt). Si cambias el protocolo, regenera los vectores con `python3 protocolo/generar.py > protocolo/vectores.txt` y los tests de todas fallan hasta que se pongan al día.

## Instalar

Descarga lo que necesitas desde [Releases](https://github.com/gonzalo-saavedra-m/mando/releases/latest): una app para el computador y otra para el teléfono. Los dos tienen que estar en la misma red wifi. Ninguna está firmada por Apple, Microsoft ni Google, así que cada sistema avisa la primera vez.

**1. En el computador**

- **Mac** (`Mando-mac.zip`, Mac con chip Apple): descomprime y mueve Mando a Aplicaciones. Al abrirla, macOS dice que no puede verificar al desarrollador: ve a Ajustes > Privacidad y seguridad y aprieta "Abrir igualmente". Después pide permiso de Accesibilidad (Ajustes > Privacidad y seguridad > Accesibilidad); sin él el teléfono conecta pero el puntero no se mueve. Mando queda como un ícono en la barra de menú.
- **Windows** (`Mando-windows.exe`, Windows 10 o 11): ábrelo. SmartScreen avisa: "Más información" > "Ejecutar de todas formas". Cuando el firewall pregunte, permite el acceso en redes privadas. Mando queda como un ícono en la bandeja, junto a la hora.
- **Linux** (`Mando-linux-x86_64.tar.gz`, Ubuntu 24.04 con GNOME): descomprime y corre `./instalar.sh` dentro de la carpeta. Pide la clave de sudo una vez para dar permiso de mover el puntero. Queda en el lanzador como Mando y arranca solo al iniciar sesión. Para sacarlo, corre `./desinstalar.sh` en la misma carpeta.

Al abrirla por primera vez aparece una ventana con un código QR.

**2. En el teléfono**

- **Android** (`Mando-android.apk`): descárgalo desde el teléfono y ábrelo. Android pide permitir instalar apps de esa fuente (el navegador o Archivos); acepta y vuelve a abrir el APK.
- **iPhone**: todavía no hay versión para descargar, porque instalarla en un iPhone pide una cuenta de desarrollador de Apple. Se puede compilar para el simulador (ver iOS más abajo).

**3. Vincular**

Abre Mando en el teléfono, toca "Escanear QR" y apunta a la ventana del computador. Se conecta solo y la ventana se cierra. Para vincular otro teléfono, abre "Conectar teléfono…" en el menú de Mando (en Linux, abre Mando desde el lanzador): cada teléfono escanea su propio QR.

**4. Usar**

- Un dedo mueve el puntero; tocar es clic y tocar con dos dedos es clic derecho.
- Dos dedos desplazan, y al soltarlos el desplazamiento sigue un poco, como en un touchpad.
- Tocar dos veces y arrastrar mantiene el clic apretado (para seleccionar o mover ventanas).
- Tres dedos hacia arriba o a los lados hacen lo mismo que en el touchpad de ese sistema; la app del teléfono lo explica en su hoja de gestos.
- El dock de abajo tiene el teclado, anterior, play/pausa y siguiente. Los botones de volumen del teléfono Android controlan el volumen del computador.

Si no conecta: revisa que los dos estén en la misma red wifi y que Mando esté abierto en el computador. En Windows, la red de la casa tiene que estar como privada.

## Seguridad

Cada paquete va firmado con HMAC-SHA256 con una clave que solo conocen el teléfono y el computador, porque viaja en el QR. El computador descarta los paquetes repetidos o viejos, así que tampoco sirve grabarlos y reenviarlos. Alguien en la misma red que no vio el QR no puede mover el puntero ni teclear.

El QR es la clave: quien lo vea mientras está en pantalla puede vincular su teléfono. Su código sirve solo para el primer `hola`, no se guarda en disco y se descarta al cerrar la ventana.

Los paquetes no van cifrados. Alguien en la misma red puede leer lo que escribes desde el teléfono, contraseñas incluidas, y ver los movimientos. Úsalo en redes de confianza, como la de la casa, y no en una wifi pública ni en la red compartida de una oficina.

En Linux, el instalador deja que los procesos de tu sesión usen `/dev/uinput` (una regla de udev con `uaccess`). Eso permite que cualquier programa de tu usuario simule teclado y mouse, no solo Mando. `desinstalar.sh` lo deshace.

## Compilar

Cada carpeta se compila por separado; `./publicar.sh v0.1.0` compila Mac, Windows, Linux y Android y los sube como release (Android se firma con la llave de `~/.config/mando-firma`).

## Ícono

`python3 icono/generar.py` dibuja el ícono con Pillow y escribe el de cada plataforma (`.icns`, `.ico`, PNG de Linux, capas de Android y catálogo de iOS). Los archivos generados se versionan, así que los build no piden Python. Para cambiar el dibujo se edita solo ese script.

## Mac

```sh
escritorio/mac/build.sh && open escritorio/mac/build/Mando.app
escritorio/mac/test.sh   # Packet.swift contra protocolo/vectores.txt
```

Aparece un ícono en la barra de menú con los teléfonos vinculados (cada uno con "Desvincular"), "Conectar teléfono…" y el tamaño del puntero. Hay que darle permiso en Ajustes > Privacidad y seguridad > Accesibilidad. Con la firma ad hoc, cada build nueva pide el permiso otra vez.

## Linux

Ubuntu 24.04 con GNOME (Wayland o X11).

```sh
sudo apt install libgtk-4-dev libqrencode4
escritorio/linux/build.sh && escritorio/linux/build/mando
escritorio/linux/test.sh      # packet.c contra protocolo/vectores.txt y phones.c
escritorio/linux/instalar.sh  # una vez: permiso de /dev/uinput (pide sudo), lanzador y arranque al iniciar sesión
escritorio/linux/desinstalar.sh  # deshace lo anterior y borra el binario instalado
```

No hay ícono en la barra: al abrir Mando desde el lanzador aparece la ventana con el QR y, debajo, los teléfonos vinculados, cada uno con su botón para desvincularlo. Cada teléfono queda con el código de su QR, así que desvincular uno no toca a los demás. El código del QR no se guarda hasta que un teléfono lo usa: cerrar la ventana lo descarta y al abrirla de nuevo hay otro. Cerrar la ventana la oculta y la app sigue corriendo; también se cierra sola cuando se conecta un teléfono nuevo. Al iniciar sesión arranca con `--background`, sin ventana si ya hay un teléfono vinculado. Deslizar con tres dedos hacia arriba abre Actividades y hacia los lados cambia de espacio de trabajo. Mueve el puntero y escribe con un dispositivo virtual de `/dev/uinput`; sin el instalador no tiene permiso y la ventana lo avisa. El estado queda en `~/.config/mando/mando.ini`. `desinstalar.sh` borra la regla de udev, el lanzador, el arranque al iniciar sesión y el binario; deja `~/.config/mando`, con los teléfonos vinculados, por si lo vuelves a instalar.

## Windows

```sh
escritorio/windows/build.sh   # build/Mando.exe, compilado desde el Mac con mingw-w64 (brew install mingw-w64) o en Windows con MSYS2
escritorio/windows/test.sh    # packet.c contra protocolo/vectores.txt; desde el Mac solo compila build/test.exe
```

En Windows el test se corre con `build\test.exe ..\..\protocolo\vectores.txt` desde `escritorio\windows`. Pide Windows 10 1809 o más nuevo (Windows 11 sirve).

Aparece un ícono en la bandeja. Arriba en su menú están los teléfonos vinculados, cada uno con "Desvincular", que borra solo ese teléfono; después vienen "Conectar teléfono…", "Iniciar con Windows" y "Salir". Si no hay teléfonos vinculados, el QR se abre solo al arrancar. La primera vez pasan tres cosas:

- SmartScreen avisa porque el exe no está firmado: "Más información" > "Ejecutar de todas formas".
- El Firewall de Windows Defender pregunta si deja que Mando reciba conexiones. Hay que permitirlo en redes privadas, y la red de la casa tiene que estar como privada: en una red pública Windows bloquea el puerto 47123 y también el anuncio por Bonjour (mDNS).
- No puede controlar ventanas de programas que corren como administrador (el Administrador de tareas, instaladores): Windows bloquea los eventos que vienen de un proceso con menos privilegios.

Todavía no se ha probado en Windows. Falta revisar:

- Que dos teléfonos se conecten a la vez, cada uno con su QR, y que el QR se cierre al conectar uno nuevo.
- Que "Desvincular" en un teléfono lo corte solo a él, y que al reiniciar Mando sigan los dos en el menú.
- Que un PC que ya tenía Mando vinculado siga funcionando con el mismo teléfono (aparece como "Teléfono" hasta que el teléfono vuelve a conectarse y manda su nombre).
- Deslizar con tres dedos: arriba abre la Vista de tareas, abajo muestra el escritorio y a los lados cambia de app, sin que quede pegada ninguna tecla (Win, Alt o Shift) ni se abra el menú Inicio. Hay que comparar los lados con el touchpad de Windows 11 por si allá van al revés.

## Android

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
cd movil/android
./gradlew testDebugUnitTest installDebug   # teléfono por USB o emulador abierto
```

Emulador: `~/Library/Android/sdk/emulator/emulator -avd pixel`. Desde el emulador el Mac está en `10.0.2.2`.

## iOS

```sh
movil/ios/test.sh          # Link.swift y Pairing.swift contra protocolo/vectores.txt; corre sin Xcode
movil/ios/build.sh --run   # compila para el simulador, lo enciende y abre Mando (pide Xcode)
```

Pide iOS 26: las barras, el menú y el vidrio son los del sistema. No hay proyecto de Xcode: `build.sh` compila con `swiftc` y arma el `.app` a mano, igual que en el Mac. El simulador no tiene cámara, así que se vincula abriendo el enlace del QR: `xcrun simctl openurl booted 'mando://pair?…'`. En un iPhone sirve tanto el botón "Escanear QR" como la cámara del sistema, que abre el enlace en Mando. Desde el simulador el Mac está en `127.0.0.1`.

A diferencia de Android, los botones de volumen del iPhone no controlan el volumen del computador: iOS no deja que una app los use.

## Licencia

El código es MIT. Ver [LICENSE](LICENSE).

Lo de terceros mantiene su licencia: las fuentes Geist y Geist Mono de la app de Android son de Vercel, con licencia OFL 1.1 ([LICENSES/OFL-Geist.txt](LICENSES/OFL-Geist.txt)), y qrcodegen de Project Nayuki es MIT (el texto va al inicio de [escritorio/windows/Sources/qrcodegen.c](escritorio/windows/Sources/qrcodegen.c)).
