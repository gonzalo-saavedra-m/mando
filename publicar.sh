#!/bin/sh
# Compila Mac, Windows, Linux y Android y los sube como release de GitHub: ./publicar.sh v0.1.0
# Corre en el Mac. Linux se compila por ssh en el host "server" (Ubuntu 24.04 con libgtk-4-dev).
# La llave de Android vive en ~/.config/mando-firma/mando.jks y su contraseña en el llavero (servicio mando-keystore).
# shortcut: se compila en máquinas propias y no en CI; si el repo recibe contribuciones, pasar a GitHub Actions.
set -e
version=${1:?uso: ./publicar.sh v0.1.0}
cd "$(dirname "$0")"
[ -z "$(git status --porcelain)" ] || { echo "hay cambios sin commitear"; exit 1; }
dist=build/dist
rm -rf "$dist" && mkdir -p "$dist"

for t in escritorio/mac escritorio/windows; do "$t/test.sh"; done
MANDO_FIRMA=- escritorio/mac/build.sh
ditto -c -k --keepParent escritorio/mac/build/Mando.app "$dist/Mando-mac.zip"
escritorio/windows/build.sh
cp escritorio/windows/build/Mando.exe "$dist/Mando-windows.exe"

rsync -aR --delete --exclude build escritorio/linux protocolo server:mando-release/
ssh server 'cd mando-release && escritorio/linux/test.sh && escritorio/linux/build.sh && tar -czf mando-linux.tar.gz -C escritorio --transform s,^linux,mando-linux, linux/build/mando linux/instalar.sh linux/desinstalar.sh linux/mando.png linux/build.sh linux/Sources'
scp server:mando-release/mando-linux.tar.gz "$dist/Mando-linux-x86_64.tar.gz"

export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
MANDO_KEYSTORE="$HOME/.config/mando-firma/mando.jks" \
MANDO_KEYSTORE_PASSWORD=$(security find-generic-password -a mando -s mando-keystore -w) \
    movil/android/gradlew -p movil/android testDebugUnitTest assembleRelease
cp movil/android/app/build/outputs/apk/release/app-release.apk "$dist/Mando-android.apk"

(cd "$dist" && shasum -a 256 Mando-* > SHA256SUMS)
git tag -a "$version" -m "$version" && git push origin "$version"
gh release create "$version" "$dist"/* --title "Mando $version" --notes "Cómo instalar cada versión: https://github.com/gonzalo-saavedra-m/mando#instalar"
