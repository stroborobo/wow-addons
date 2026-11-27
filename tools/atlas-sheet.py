#!/usr/bin/env python3
"""Contact sheets of the game's texture atlases, to pick UI art by eye.

wago.tools serves each client build's atlas tables and texture files; this
filters the atlas members by name and size, cuts them out of their files
and lays them out as a numbered grid, stretched to the shape they will
take in the addon (--shape), so a candidate is judged as it will look.

    direnv exec . python3 tools/atlas-sheet.py --match 'footer|background' \\
        --min-width 250 --height 36-200 --out /tmp/footers.png
    direnv exec . python3 tools/atlas-sheet.py --large \\
        --shape 346x60 --tile 40 --out /tmp/pick.png NAME NAME ...

Downloads are cached in ~/.cache/bo-wow-atlas/<build>/. Prints the sheet's
path and how many atlases it holds; names it can't find go to stderr.
"""
import argparse
import csv
import io
import os
import re
import struct
import sys
import urllib.request

from PIL import Image, ImageDraw

FOREVER = "1.60.1.71139"
WAGO = "https://wago.tools"


def fetch(url, path):
    if not os.path.exists(path):
        req = urllib.request.Request(url, headers={"User-Agent": "atlas-sheet"})
        with urllib.request.urlopen(req) as r:
            data = r.read()
        with open(path, "wb") as f:
            f.write(data)
    return path


def table(cache, build, name):
    path = fetch("%s/db2/%s/csv?build=%s" % (WAGO, name, build), os.path.join(cache, name + ".csv"))
    return list(csv.DictReader(open(path, newline="")))


def load_blp(path):
    # Pillow reads BLP2 palette and DXT; uncompressed BGRA (encoding 3)
    # it lacks, so that one is read here.
    try:
        return Image.open(path).convert("RGBA")
    except Exception:
        data = open(path, "rb").read()
        if data[:4] != b"BLP2" or data[8] != 3:
            raise
        w, h = struct.unpack_from("<II", data, 12)
        offset = struct.unpack_from("<I", data, 20)[0]
        return Image.frombytes("RGBA", (w, h), data[offset:offset + w * h * 4], "raw", "BGRA")


def crop(cache, member, atlas):
    fid = atlas["FileDataID"]
    path = fetch("%s/api/casc/%s?download" % (WAGO, fid), os.path.join(cache, fid + ".blp"))
    image = load_blp(path)
    # The file may be stored at another size than the atlas table says.
    sx = image.width / int(atlas["AtlasWidth"])
    sy = image.height / int(atlas["AtlasHeight"])
    box = (int(member["CommittedLeft"]) * sx, int(member["CommittedTop"]) * sy,
           int(member["CommittedRight"]) * sx, int(member["CommittedBottom"]) * sy)
    return image.crop(tuple(round(v) for v in box))


def size_range(text):
    low, _, high = text.partition("-")
    return int(low or 0), int(high or 10 ** 6)


def pick(members, args):
    if args.names:
        by_name = {m["CommittedName"].lower(): m for m in members}
        found = []
        for name in args.names:
            m = by_name.get(name.lower())
            if m:
                found.append(m)
            else:
                print("not in this build: " + name, file=sys.stderr)
        return found
    match = re.compile(args.match, re.I) if args.match else None
    exclude = re.compile(args.exclude, re.I) if args.exclude else None
    wlo, whi = size_range(args.width)
    hlo, hhi = size_range(args.height)
    seen, found = set(), []
    for m in members:
        name = m["CommittedName"]
        w, h = int(m["Width"]), int(m["Height"])
        if name.lower() in seen or not (wlo <= w <= whi and hlo <= h <= hhi):
            continue
        if (match and not match.search(name)) or (exclude and exclude.search(name)):
            continue
        seen.add(name.lower())
        found.append(m)
    return sorted(found, key=lambda m: m["CommittedName"].lower())


def sheet(crops, shape, tile, large, first):
    cw, ch = shape
    scale = 2 if large else 1
    cw, ch = cw * scale, ch * scale
    cols = 1 if large else 3
    raw_w = 360 if large else 0
    cell_w = cw + (raw_w + 20 if large else 0)
    rows = (len(crops) + cols - 1) // cols
    out = Image.new("RGBA", (cols * (cell_w + 16) + 16, rows * (ch + 32) + 16), (24, 24, 26, 255))
    draw = ImageDraw.Draw(out)
    for i, (name, image) in enumerate(crops):
        x = 16 + (i % cols) * (cell_w + 16)
        y = 16 + (i // cols) * (ch + 32)
        draw.text((x, y), "%d  %s  (%dx%d)" % (first + i, name, image.width, image.height), fill=(255, 210, 0, 255))
        y += 14
        # the dark of a window's inset behind it, as in the game
        out.paste((30, 30, 30, 255), (x, y, x + cw, y + ch))
        out.alpha_composite(image.resize((cw, ch)), (x, y))
        if tile:
            t, pad = tile * scale, (ch - tile * scale) // 2
            draw.rectangle((x + pad, y + pad, x + pad + t, y + pad + t),
                           fill=(70, 160, 80, 255), outline=(220, 220, 220, 255), width=2)
        if large:
            raw = image.copy()
            raw.thumbnail((raw_w, ch))
            out.alpha_composite(raw, (x + cw + 20, y))
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("names", nargs="*", help="atlas names; without them, the filters pick")
    p.add_argument("--build", default=FOREVER, help="client build (default: Forever %s)" % FOREVER)
    p.add_argument("--match", help="regular expression the name must contain")
    p.add_argument("--exclude", help="regular expression the name must not contain")
    p.add_argument("--width", default="0-", help="width range in pixels, e.g. 250- or 100-400")
    p.add_argument("--height", default="0-", help="height range in pixels")
    p.add_argument("--shape", default="346x60", help="WxH each atlas is stretched to (default 346x60)")
    p.add_argument("--tile", type=int, default=0, help="draw a placeholder item tile of this size")
    p.add_argument("--large", action="store_true", help="one per row at double size, original beside it")
    p.add_argument("--start", type=int, default=0, help="skip this many matches")
    p.add_argument("--limit", type=int, default=60, help="at most this many per sheet (default 60)")
    p.add_argument("--out", required=True, help="PNG to write")
    args = p.parse_args()

    cache = os.path.expanduser(os.path.join("~/.cache/bo-wow-atlas", args.build))
    os.makedirs(cache, exist_ok=True)
    members = table(cache, args.build, "UiTextureAtlasMember")
    atlases = {a["ID"]: a for a in table(cache, args.build, "UiTextureAtlas")}
    chosen = pick(members, args)
    total = len(chosen)
    chosen = chosen[args.start:args.start + args.limit]
    if not chosen:
        sys.exit("no atlas matches")
    crops = [(m["CommittedName"], crop(cache, m, atlases[m["UiTextureAtlasID"]])) for m in chosen]
    w, h = (int(v) for v in args.shape.lower().split("x"))
    image = sheet(crops, (w, h), args.tile, args.large, args.start + 1)
    # no half results: write the finished sheet in one go
    buf = io.BytesIO()
    image.save(buf, "PNG")
    with open(args.out, "wb") as f:
        f.write(buf.getvalue())
    print("%s: %d of %d matches" % (args.out, len(crops), total))


if __name__ == "__main__":
    main()
