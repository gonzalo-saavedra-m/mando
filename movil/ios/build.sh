#!/bin/sh
# Compila Mando.app para el simulador de iPhone sin proyecto de Xcode (pide Xcode instalado por el SDK).
# Con --run además la instala y la abre en el simulador que esté encendido, o enciende el primer iPhone.
set -e
cd "$(dirname "$0")"
app=build/Mando.app
mkdir -p "$app"
xcrun -sdk iphonesimulator swiftc -O -swift-version 5 -parse-as-library \
    -target "$(uname -m)-apple-ios26.0-simulator" -o "$app/Mando" Sources/*.swift
cp Info.plist "$app/"
xcrun actool Assets.xcassets --compile "$app" --platform iphonesimulator --minimum-deployment-target 26.0 \
    --app-icon AppIcon --output-partial-info-plist build/assets.plist --output-format human-readable-text >/dev/null
codesign --force --sign - "$app"
echo "listo: $(pwd)/$app"

[ "$1" = "--run" ] || exit 0
if ! xcrun simctl list devices booted | grep -q Booted; then
    device=$(xcrun simctl list devices available | awk -F '[()]' '/iPhone/ {print $2; exit}')
    xcrun simctl boot "$device"
fi
# Desde Xcode 27 el simulador se ve en DeviceHub (antes Simulator.app).
open -b com.apple.dt.Devices
xcrun simctl install booted "$app"
xcrun simctl launch booted local.mando
