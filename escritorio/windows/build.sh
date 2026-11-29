#!/bin/sh
# Compila build/Mando.exe: desde el Mac con mingw-w64 (brew install mingw-w64) o en Windows con MSYS2 (mingw64).
set -e
cd "$(dirname "$0")"
cc=$(command -v x86_64-w64-mingw32-gcc || command -v gcc)
mkdir -p build
"${cc%gcc}windres" -o build/icono.o Mando.rc
# Windows 10 1809+: DnsServiceRegister, pseudo-handles de BCrypt y DPI por monitor v2.
"$cc" -std=c11 -O2 -Wall -Wextra -D_WIN32_WINNT=0x0A00 -DUNICODE -D_UNICODE -mwindows -static -s \
    -o build/Mando.exe Sources/main.c Sources/actions.c Sources/pairing.c Sources/packet.c Sources/qrcodegen.c build/icono.o \
    -lws2_32 -liphlpapi -ldnsapi -lbcrypt -lpowrprof -lshcore
echo "listo: $(pwd)/build/Mando.exe"
