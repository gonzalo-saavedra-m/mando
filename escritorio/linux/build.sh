#!/bin/sh
# Compila build/mando. Necesita libgtk-4-dev.
set -e
cd "$(dirname "$0")"
mkdir -p build
cc -O2 -Wall -o build/mando Sources/*.c $(pkg-config --cflags --libs gtk4)
echo "listo: $(pwd)/build/mando"
