# Mando

Control del computador desde el teléfono: puntero apuntando con el teléfono, clic, scroll, teclado, multimedia, volumen y apagado. El protocolo está en [PROTOCOLO.md](PROTOCOLO.md).

Hay un programa nativo por sistema, sin código compartido: `escritorio/` (Mac, Linux y Windows) y `movil/` (Android e iOS). Lo único común es el protocolo. Cada implementación tiene un test que compara sus paquetes con [protocolo/vectores.txt](protocolo/vectores.txt). Si cambias el protocolo, regenera los vectores con `python3 protocolo/generar.py > protocolo/vectores.txt` y los tests de todas fallan hasta que se pongan al día.

## Ícono

`python3 icono/generar.py` dibuja el ícono con Pillow y escribe el de cada plataforma (`.icns`, `.ico`, PNG de Linux, capas de Android y catálogo de iOS). Los archivos generados se versionan, así que los build no piden Python. Para cambiar el dibujo se edita solo ese script.

## Mac

```sh
escritorio/mac/build.sh && open escritorio/mac/build/Mando.app
escritorio/mac/test.sh   # Packet.swift contra protocolo/vectores.txt
```

Aparece un ícono en la barra de menú con el código de emparejamiento, el tamaño del puntero y la sensibilidad. Hay que darle permiso en Ajustes > Privacidad y seguridad > Accesibilidad. Con la firma ad hoc, cada build nueva pide el permiso otra vez.

## Linux

Ubuntu 24.04 con GNOME (Wayland o X11).

```sh
sudo apt install libgtk-4-dev libqrencode4
escritorio/linux/build.sh && escritorio/linux/build/mando
escritorio/linux/test.sh      # packet.c contra protocolo/vectores.txt y phones.c
escritorio/linux/instalar.sh  # una vez: permiso de /dev/uinput (pide sudo), lanzador y arranque al iniciar sesión
```

No hay ícono en la barra: al abrir Mando desde el lanzador aparece la ventana con el QR y, debajo, los teléfonos vinculados, cada uno con su botón para desvincularlo. Cada QR trae un código nuevo, así que desvincular un teléfono no toca a los demás. Cerrar la ventana la oculta y la app sigue corriendo; también se cierra sola cuando se conecta un teléfono nuevo. Al iniciar sesión arranca con `--background`, sin ventana si ya hay un teléfono vinculado. Deslizar con tres dedos hacia arriba abre Actividades y hacia los lados cambia de espacio de trabajo. Mueve el puntero y escribe con un dispositivo virtual de `/dev/uinput`; sin el instalador no tiene permiso y la ventana lo avisa. El estado queda en `~/.config/mando/mando.ini`.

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
