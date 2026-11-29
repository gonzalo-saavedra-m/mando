#!/bin/sh
# Prueba Link.swift y Pairing.swift contra protocolo/vectores.txt. Corre en el Mac, sin Xcode.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -o build/test Sources/Link.swift Sources/Pairing.swift Tests/main.swift
build/test
