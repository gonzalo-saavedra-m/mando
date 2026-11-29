# Mando

Control del computador desde el teléfono: puntero apuntando con el teléfono, clic, scroll, teclado, multimedia, volumen y apagado. El protocolo está en [PROTOCOLO.md](PROTOCOLO.md).

Hay un programa nativo por sistema, sin código compartido: `escritorio/` (Mac; Windows y Linux después) y `movil/` (Android; iOS después). Lo único común es el protocolo. Cada implementación tiene un test que compara sus paquetes con [protocolo/vectores.txt](protocolo/vectores.txt). Si cambias el protocolo, regenera los vectores con `python3 protocolo/generar.py > protocolo/vectores.txt` y los tests de todas fallan hasta que se pongan al día.

## Mac

```sh
escritorio/mac/build.sh && open escritorio/mac/build/Mando.app
escritorio/mac/test.sh   # Packet.swift contra protocolo/vectores.txt
```

Aparece un ícono en la barra de menú con el código de emparejamiento, el tamaño del puntero y la sensibilidad. Hay que darle permiso en Ajustes > Privacidad y seguridad > Accesibilidad. Con la firma ad hoc, cada build nueva pide el permiso otra vez.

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

No hay proyecto de Xcode: `build.sh` compila con `swiftc` y arma el `.app` a mano, igual que en el Mac. El simulador no tiene cámara, así que se vincula abriendo el enlace del QR: `xcrun simctl openurl booted 'mando://pair?…'`. En un iPhone sirve tanto el botón "Escanear QR" como la cámara del sistema, que abre el enlace en Mando. Desde el simulador el Mac está en `127.0.0.1`.

A diferencia de Android, los botones de volumen del iPhone no controlan el volumen del computador: iOS no deja que una app los use.
