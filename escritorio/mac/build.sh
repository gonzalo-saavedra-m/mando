#!/bin/sh
# Compila Mando.app sin Xcode.
set -e
cd "$(dirname "$0")"
app=build/Mando.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -O -swift-version 5 -o "$app/MacOS/Mando" Sources/*.swift
cp Info.plist "$app/Info.plist"
cp AppIcon.icns "$app/Resources/"
# Con el certificado local "Mando Dev" el permiso de Accesibilidad sobrevive a cada build
# (macOS lo ata al certificado). Sin él, firma ad hoc y hay que dar el permiso de nuevo cada vez.
# publicar.sh pasa MANDO_FIRMA=- : el release va ad hoc, el certificado local no le sirve a nadie más.
identity=${MANDO_FIRMA:-$(security find-identity -p codesigning | awk '/"Mando Dev"/ {print $2; exit}')}
codesign --force --sign "${identity:--}" build/Mando.app
echo "listo: $(pwd)/build/Mando.app"
