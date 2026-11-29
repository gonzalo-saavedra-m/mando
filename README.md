# Mando

Control del computador desde el teléfono: puntero apuntando con el teléfono, clic, scroll, teclado, multimedia, volumen y apagado. El protocolo está en [PROTOCOLO.md](PROTOCOLO.md).

## Mac

```sh
mac/build.sh && open mac/build/Mando.app
```

Aparece un ícono en la barra de menú con el código de emparejamiento, el tamaño del puntero y la sensibilidad. Hay que darle permiso en Ajustes > Privacidad y seguridad > Accesibilidad. Con la firma ad hoc, cada build nueva pide el permiso otra vez.

## Android

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
cd android
./gradlew testDebugUnitTest installDebug   # teléfono por USB o emulador abierto
```

Emulador: `~/Library/Android/sdk/emulator/emulator -avd pixel`. Desde el emulador el Mac está en `10.0.2.2`.
