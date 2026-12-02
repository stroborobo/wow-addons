#!/usr/bin/env python3
"""Writes src/Bo_Glam/media/Bar.tga: the fill of Glam's unit bars.

Grayscale with full alpha, so SetStatusBarColor tints it. Drawn after the
look of the classic smooth bars (BantoBar and friends): one horizontal ramp,
lighter on the left and darker on the right, the same on every row, and a
1 px lighter line along the top and the bottom. The dark right end is where
the number on the right of the bar sits, so white text reads on it. The
numbers come from tools/test-bar-contrast.lua, which fails if they stop
giving enough contrast.

Usage: direnv exec . python3 tools/make-bar-texture.py
"""
from pathlib import Path
from PIL import Image

WIDTH, HEIGHT = 256, 32  # powers of two: the game needs that for a plain file
LEFT, RIGHT = 156, 69    # gray at the left and at the right end, linear in between
EDGE = 159               # gray of the top and bottom pixel row
OUT = Path(__file__).resolve().parent.parent / "src" / "Bo_Glam" / "media" / "Bar.tga"


def gray(row: int, column: int) -> int:
    if row in (0, HEIGHT - 1):
        return EDGE
    return round(LEFT + (RIGHT - LEFT) * column / (WIDTH - 1))


def main() -> None:
    image = Image.new("RGBA", (WIDTH, HEIGHT))
    for row in range(HEIGHT):
        for column in range(WIDTH):
            value = gray(row, column)
            image.putpixel((column, row), (value, value, value, 255))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUT, format="TGA", compression=None)  # uncompressed, 32 bit


main()
