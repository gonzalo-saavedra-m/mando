#!/bin/sh
# Prueba packet.c contra protocolo/vectores.txt. Desde el Mac solo compila; test.exe se corre en Windows.
set -e
cd "$(dirname "$0")"
cc=$(command -v x86_64-w64-mingw32-gcc || command -v gcc)
mkdir -p build
"$cc" -std=c11 -Wall -Wextra -D_WIN32_WINNT=0x0A00 -static -o build/test.exe Sources/packet.c Tests/test.c -lbcrypt
case "$(uname -s)" in
    MINGW* | MSYS*) build/test.exe ../../protocolo/vectores.txt ;;
    *) printf "%s\n" "compilado: $(pwd)/build/test.exe (en Windows: build\\test.exe ..\\..\\protocolo\\vectores.txt)" ;;
esac
