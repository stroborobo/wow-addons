#!/usr/bin/env python3
"""Renders Twirl's controller pictures: tools/twirl-art/*.svg become
src/Bo_Twirl/media/*.tga (128x128, 32 bit with alpha: the game needs a power
of two for a plain file). The pictures are Twirl's own drawings, in the
colours of the client's controller icon; no logos, no copied textures.

Usage: direnv exec . python3 tools/make-twirl-art.py   (needs ImageMagick with librsvg)
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "tools" / "twirl-art"
MEDIA = ROOT / "src" / "Bo_Twirl" / "media"


def main():
    MEDIA.mkdir(parents=True, exist_ok=True)
    svgs = sorted(SOURCE.glob("*.svg"))
    if not svgs:
        sys.exit("no SVG in " + str(SOURCE))
    for svg in svgs:
        out = MEDIA / (svg.stem + ".tga")
        subprocess.run(["magick", "-background", "none", "-density", "576", str(svg),
                        "-resize", "128x128", "-depth", "8", "TGA:" + str(out)], check=True)
        print(out.relative_to(ROOT))


if __name__ == "__main__":
    main()
