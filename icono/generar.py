#!/usr/bin/env python3
"""Dibuja el ícono de Mando y lo escribe en el formato de cada plataforma.

Uso: python3 icono/generar.py  (pide Pillow; en el Mac además usa iconutil para el .icns)
Los archivos generados se versionan, así los build.sh no necesitan Python.
"""
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SS = 4096  # se dibuja a este tamaño y se reduce, para bordes suaves

# Los mismos colores de la app (MainActivity.kt).
ZINC_900 = (24, 24, 27)
ZINC_950 = (9, 9, 11)
ZINC_50 = (250, 250, 250)
LIME = (163, 230, 53)

# Puntero clásico en unidades de 0 a 1 sobre el lienzo, con la punta en (0, 0).
ARROW = [(0, 0), (0, 16), (4, 12.2), (7, 19), (9.6, 17.9), (6.7, 11.2), (12, 11.2)]
TIP = (0.436, 0.352)  # dónde cae la punta del puntero
ARROW_UNIT = 0.026  # largo de una unidad del puntero, en fracción del lienzo


def background(size, radius):
    """Degradé vertical de zinc 900 a 950; radius en fracción del lado (0 = cuadrado)."""
    grad = Image.new("RGB", (1, 256))
    for y in range(256):
        t = y / 255
        grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(ZINC_900, ZINC_950)))
    img = grad.resize((size, size)).convert("RGBA")
    if radius:
        mask = Image.new("L", (size, size))
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius * size, fill=255)
        img.putalpha(mask)
    return img


def glyph(size, scale=1.0):
    """Puntero blanco con el toque en lima bajo la punta, transparente alrededor."""
    img = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(img)
    cx, cy = (0.5 + (TIP[0] - 0.5) * scale) * size, (0.5 + (TIP[1] - 0.5) * scale) * size
    u = ARROW_UNIT * scale * size

    ring, dot = 0.20 * scale * size, 0.105 * scale * size
    d.ellipse((cx - ring, cy - ring, cx + ring, cy + ring), outline=LIME + (90,), width=round(0.022 * scale * size))
    d.ellipse((cx - dot, cy - dot, cx + dot, cy + dot), fill=LIME + (255,))

    pts = [(cx + x * u, cy + y * u) for x, y in ARROW]
    d.polygon(pts, fill=ZINC_50 + (255,))
    return img


def render(px, radius=0.0, inset=0.0, opaque_bg=True, scale=1.0):
    """Ícono final de px lado. inset: margen transparente (fracción) como piden macOS y Linux."""
    body = round(SS * (1 - 2 * inset))
    img = Image.new("RGBA", (SS, SS))
    if opaque_bg:
        bg = background(body, radius)
        img.alpha_composite(bg, (round(SS * inset),) * 2)
    g = glyph(body, scale)
    img.alpha_composite(g, (round(SS * inset),) * 2)
    return img.resize((px, px), Image.LANCZOS)


def write(path, img):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)
    print(path.relative_to(ROOT))


def main():
    # iOS: cuadrado sin transparencia; el sistema le pone las esquinas. Desde iOS 26 tiene que ir
    # en un catálogo de assets (build.sh lo compila con actool), o sale apagado y con una grilla.
    write(ROOT / "movil/ios/Assets.xcassets/AppIcon.appiconset/icon.png", render(1024).convert("RGB"))

    # Android: ícono adaptativo; el dibujo se achica para caber en la zona segura (66 de 108 dp).
    res = ROOT / "movil/android/app/src/main/res"
    write(res / "mipmap-xxxhdpi/ic_launcher_background.png", render(432, scale=0).convert("RGB"))
    write(res / "mipmap-xxxhdpi/ic_launcher_foreground.png", render(432, opaque_bg=False, scale=0.8))

    # macOS: cuadrado redondeado con el margen de la grilla de Apple (824 de 1024).
    mac = dict(radius=0.2237, inset=100 / 1024)
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        for pt in (16, 32, 128, 256, 512):
            render(pt, **mac).save(iconset / f"icon_{pt}x{pt}.png")
            render(pt * 2, **mac).save(iconset / f"icon_{pt}x{pt}@2x.png")
        if shutil.which("iconutil"):
            out = ROOT / "escritorio/mac/AppIcon.icns"
            subprocess.run(["iconutil", "-c", "icns", "-o", out, iconset], check=True)
            print(out.relative_to(ROOT))

    # Windows y Linux: cuadrado redondeado con poco margen, que es lo que se usa en ambos.
    desk = dict(radius=0.18, inset=0.04)
    ico = render(256, **desk)
    path = ROOT / "escritorio/windows/Mando.ico"
    ico.save(path, sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 256)])
    print(path.relative_to(ROOT))
    write(ROOT / "escritorio/linux/mando.png", render(256, **desk))

    write(ROOT / "icono/vista.png", render(1024, **mac))


if __name__ == "__main__":
    main()
