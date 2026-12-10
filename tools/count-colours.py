#!/usr/bin/env python3
"""Count colour families in a PNG screenshot and print `red=<n> green=<n> ...`.

Each family is one vanilla dye, counted by nearest target: a pixel belongs to
a dye when its nearest of the dye's two upstream colours (the line diffuse
`getTextureDiffuseColor` and the label text colour `getTextColor`, see
`runtime::Dye`) is within 15 per channel euclidean distance. Line cores land
within a few units of the diffuse (alpha 0.95 over the scene), labels are
exact text colours, and antialiased fringe pixels fall outside — so the
count measures the drawn core, not the halo. The saturated dyes (orange,
magenta, light_blue, yellow, lime, pink, cyan, purple, blue, brown, green,
red) count ~0 in the bare End arena; the greyscale dyes (white, gray,
light_gray, black) match sky/stone/HUD and are reported only for the record.

Field order keeps the historical `red green blue yellow magenta` first and
puts `light_gray` before `gray` and `light_blue` before `blue`, so the
harness's `name=<n>` sed extraction stays unambiguous.

The bottom 15% of the frame (the held tape's own texture and the hotbar)
is excluded: it counts a constant 234 yellow pixels in frames with no box.
Standard library only; the PNG decoder is `count-red.py`'s.

Exit 0 with the counts on stdout, exit 1 when the file is not a readable PNG.
"""

import struct
import sys
import zlib


def _channels(colour_type: int) -> int:
    return {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colour_type]


def _unfilter(raw: bytes, width: int, height: int, channels: int) -> bytearray:
    stride = width * channels
    out = bytearray()
    prev = bytearray(stride)
    at = 0
    for _ in range(height):
        kind = raw[at]
        at += 1
        line = bytearray(raw[at : at + stride])
        at += stride
        if kind == 1:
            for x in range(channels, stride):
                line[x] = (line[x] + line[x - channels]) & 0xFF
        elif kind == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 0xFF
        elif kind == 3:
            for x in range(stride):
                left = line[x - channels] if x >= channels else 0
                line[x] = (line[x] + ((left + prev[x]) >> 1)) & 0xFF
        elif kind == 4:
            for x in range(stride):
                left = line[x - channels] if x >= channels else 0
                up = prev[x]
                corner = prev[x - channels] if x >= channels else 0
                p = left + up - corner
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - corner)
                if pa <= pb and pa <= pc:
                    add = left
                elif pb <= pc:
                    add = up
                else:
                    add = corner
                line[x] = (line[x] + add) & 0xFF
        elif kind != 0:
            raise ValueError(f"unknown PNG filter {kind}")
        out += line
        prev = line
    return out


def main(path: str) -> int:
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        print(f"{path}: not a PNG", file=sys.stderr)
        return 1
    pos, idat, width, height, depth, colour = 8, b"", 0, 0, 8, 6
    while pos < len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        kind = data[pos + 4 : pos + 8]
        body = data[pos + 8 : pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, colour = struct.unpack(">IIBB", body[:10])
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
        pos += 12 + length
    if depth != 8:
        print(f"{path}: only 8-bit PNGs are read (got depth {depth})", file=sys.stderr)
        return 1
    channels = _channels(colour)
    pixels = _unfilter(zlib.decompress(idat), width, height, channels)
    # (field, diffuse RGB, text RGB) per dye, in `runtime::Dye` id order.
    dyes = [
        ("white", 0xF9FFFE, 0xFFFFFF),
        ("orange", 0xF9801D, 0xFF681F),
        ("magenta", 0xC74EBD, 0xFF00FF),
        ("light_blue", 0x3AB3DA, 0x9AC0CD),
        ("yellow", 0xFED83D, 0xFFFF00),
        ("lime", 0x80C71F, 0xBFFF00),
        ("pink", 0xF38BAA, 0xFF69B4),
        ("gray", 0x474F52, 0x808080),
        ("light_gray", 0x9D9D97, 0xD3D3D3),
        ("cyan", 0x169C9C, 0x00FFFF),
        ("purple", 0x8932B8, 0xA020F0),
        ("blue", 0x3C44AA, 0x0000FF),
        ("brown", 0x835432, 0x8B4513),
        ("green", 0x5E7C16, 0x00FF00),
        ("red", 0xB02E26, 0xFF0000),
        ("black", 0x1D1D21, 0x000000),
    ]
    targets = []
    for name, diffuse, text in dyes:
        for rgb in (diffuse, text):
            targets.append((name, (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF))
    # Historical field order first; `light_gray` before `gray`, `light_blue`
    # before `blue` (see module docstring).
    order = (
        "red", "green", "yellow", "magenta", "white", "orange", "lime",
        "pink", "light_gray", "gray", "light_blue", "cyan", "purple",
        "brown", "black", "blue",
    )
    counts = dict.fromkeys(order, 0)
    limit = 15 * 15
    cache = {}
    top = int(height * 0.85)
    for y in range(top):
        row = y * width * channels
        for x in range(width):
            if colour in (0,):
                continue
            at = row + x * channels
            key = (pixels[at] << 16) | (pixels[at + 1] << 8) | pixels[at + 2]
            name = cache.get(key, "")
            if name == "":
                r, g, b = pixels[at], pixels[at + 1], pixels[at + 2]
                best_name, best_dist = None, limit + 1
                for cand, tr, tg, tb in targets:
                    dist = (r - tr) ** 2 + (g - tg) ** 2 + (b - tb) ** 2
                    if dist < best_dist:
                        best_name, best_dist = cand, dist
                name = best_name
                cache[key] = name
            if name is not None:
                counts[name] += 1
    fields = " ".join(f"{name}={counts[name]}" for name in order)
    print(f"{width}x{height} {fields}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
