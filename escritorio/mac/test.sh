#!/bin/sh
# Prueba Packet.swift contra protocolo/vectores.txt.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -o build/test Sources/Packet.swift Tests/main.swift
build/test
