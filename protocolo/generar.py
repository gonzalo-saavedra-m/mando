"""Regenera vectores.txt: python3 protocolo/generar.py > protocolo/vectores.txt

Usa solo la biblioteca estándar, así no depende de ninguna implementación de Mando.
"""
import hashlib
import hmac
import struct

CODE = "0123456789abcdef0123456789abcdef"
KEY = hashlib.sha256(b"mando:" + CODE.encode()).digest()

# (descripción, seq, tipo, carga) según la tabla de PROTOCOLO.md.
PACKETS = [
    ("hola Pixel 8", 1700000000000000, 7, "Pixel 8".encode()),
    ("mover 1.5 -2", 1700000000000001, 1, struct.pack(">ff", 1.5, -2.0)),
    ("clic derecho", 1700000000000002, 2, bytes([1])),
    ("scroll 0 -12.25", 1700000000000003, 3, struct.pack(">ff", 0.0, -12.25)),
    ("tecla subir volumen", 1700000000000004, 4, bytes([3])),
    ("texto hola ñ", 1700000000000005, 5, "hola ñ".encode()),
    ("energía suspender", 1700000000000006, 6, bytes([0])),
    ("botón presionado", 1700000000000007, 8, bytes([1])),
    ("gesto arriba", 1700000000000008, 9, bytes([0])),
    ("respuesta a hola Pixel 8", 1700000000000009, 0x87, "Pixel 8".encode()),
]

print("# Paquetes de referencia del protocolo (PROTOCOLO.md). Cada implementación tiene un test que los compara byte a byte.")
print("# Primera línea sin #: el código de emparejamiento. Después, una línea por paquete:")
print("# seq tipo carga_hex(- si vacía) paquete_hex  # descripción")
print(CODE)
for desc, seq, kind, payload in PACKETS:
    body = struct.pack(">QB", seq, kind) + payload
    packet = body + hmac.new(KEY, body, hashlib.sha256).digest()[:8]
    print(f"{seq} {kind} {payload.hex() or '-'} {packet.hex()}  # {desc}")
