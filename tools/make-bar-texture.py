#!/usr/bin/env python3
"""Writes src/Bo_Glam/media/Bar.tga (the fill of Glam's unit bars) and
Shield.tga (the fill of the shield bar, see below).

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
# Gray at the left and the right end, linear in between. The bright end is
# 255: a tint can only darken, so UnitBars.lua scales each bar down from here.
LEFT, RIGHT = 255, 113
EDGE = 255               # gray of the top and bottom pixel row (a 1 px line, lighter than the ramp beside it)
MEDIA = Path(__file__).resolve().parent.parent / "src" / "Bo_Glam" / "media"
OUT = MEDIA / "Bar.tga"

# Shield.tga: white (tinted in the game), the same along the bar, with an
# alpha that is low in the vertical middle and high at the top and bottom
# edge, so white numbers stay readable on it: alpha(t) = MID + (EDGE - MID) * t^2,
# t = 0 in the middle, 1 at the edge of the part of the bar you can see.
# PlayerBars.lua sizes the shield bar to the part of the health bar the
# container's mask leaves visible (inset from the health bar's rect), so the
# texture spans exactly that and t = 1 is the top and bottom row.
SHIELD_SIZE = (64, 32)
SHIELD_MID, SHIELD_EDGE = 0.2, 0.9
SHIELD_OUT = MEDIA / "Shield.tga"


def gray(row: int, column: int) -> int:
    if row in (0, HEIGHT - 1):
        return EDGE
    return round(LEFT + (RIGHT - LEFT) * column / (WIDTH - 1))


def shield_alpha(row: int, height: int) -> int:
    middle = (height - 1) / 2
    t = abs(row - middle) / middle
    return round(255 * (SHIELD_MID + (SHIELD_EDGE - SHIELD_MID) * t * t))


def write(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="TGA", compression=None)  # uncompressed, 32 bit


def main() -> None:
    image = Image.new("RGBA", (WIDTH, HEIGHT))
    for row in range(HEIGHT):
        for column in range(WIDTH):
            value = gray(row, column)
            image.putpixel((column, row), (value, value, value, 255))
    write(image, OUT)

    width, height = SHIELD_SIZE
    shield = Image.new("RGBA", SHIELD_SIZE)
    for row in range(height):
        alpha = shield_alpha(row, height)
        for column in range(width):
            shield.putpixel((column, row), (255, 255, 255, alpha))
    write(shield, SHIELD_OUT)


main()
