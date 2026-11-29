#!/bin/sh
# Compila Mando.app sin Xcode. Firma ad hoc: cada build nueva le pide de nuevo el permiso de Accesibilidad.
set -e
cd "$(dirname "$0")"
app=build/Mando.app/Contents
mkdir -p "$app/MacOS"
swiftc -O -swift-version 5 -o "$app/MacOS/Mando" Sources/*.swift
cp Info.plist "$app/Info.plist"
codesign --force --sign - build/Mando.app
echo "listo: $(pwd)/build/Mando.app"
