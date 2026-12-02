#!/usr/bin/env python3
"""Writes src/Bo_Glam/media/Bar.tga: the fill of Glam's unit bars.

Grayscale with full alpha, so SetStatusBarColor tints it. Vertical shading
only, like the classic smooth bars: a light band in the upper third, darker
towards the bottom edge, and a 1 px darker line at the top and the bottom.
No horizontal gradient: that is the tint's job.

Usage: direnv exec . python3 tools/make-bar-texture.py
"""
from pathlib import Path
from PIL import Image

WIDTH, HEIGHT = 256, 32  # powers of two: the game needs that for a plain file
PEAK = 0.22              # where the light band peaks, from the top (0..1)
TOP, BOTTOM = 0.90, 0.58  # brightness at the top edge and the bottom edge
EDGE = 0.80              # the top and bottom pixel rows keep this much of theirs
OUT = Path(__file__).resolve().parent.parent / "src" / "Bo_Glam" / "media" / "Bar.tga"


def brightness(row: int) -> float:
    t = row / (HEIGHT - 1)
    if t < PEAK:
        value = TOP + (1.0 - TOP) * (t / PEAK)
    else:
        value = 1.0 + (BOTTOM - 1.0) * ((t - PEAK) / (1.0 - PEAK))
    if row in (0, HEIGHT - 1):
        value *= EDGE
    return value


def main() -> None:
    image = Image.new("RGBA", (WIDTH, HEIGHT))
    for row in range(HEIGHT):
        gray = round(255 * brightness(row))
        for column in range(WIDTH):
            image.putpixel((column, row), (gray, gray, gray, 255))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUT, format="TGA", compression=None)  # uncompressed, 32 bit


main()
