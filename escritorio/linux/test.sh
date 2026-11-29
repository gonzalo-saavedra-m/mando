#!/bin/sh
# Prueba packet.c contra protocolo/vectores.txt, y phones.c.
set -e
cd "$(dirname "$0")"
mkdir -p build
cc -O2 -Wall -o build/test Sources/packet.c Sources/phones.c Tests/main.c $(pkg-config --cflags --libs glib-2.0)
build/test ../../protocolo/vectores.txt
