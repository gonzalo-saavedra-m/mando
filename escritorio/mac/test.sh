#!/bin/sh
# Prueba Packet.swift contra protocolo/vectores.txt, y el código pendiente de Phones.swift.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -o build/test Sources/Packet.swift Sources/Phones.swift Tests/main.swift
build/test
