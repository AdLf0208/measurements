#!/usr/bin/env python3
"""Count colour families in a PNG screenshot and print `red=<n> green=<n> ...`.

The drawn box's families (all from the upstream draw config):
- yellow: the default line (diffuse 0xFED83D) and default text (0xFFFF00)
  — r >= 200, g >= 170, b <= 130.
- magenta: a configured line (diffuse 0xC74EBD) / label (0xFF00FF)
  — r >= 150, g <= 120, b >= 140.
- red / green / blue: the pure text colours of an XYZRGB config
  (0xFF0000 / 0x00FF00 / 0x0000FF) — one channel dominant at >= 180.

Nothing in the offscreen End arena (stone floor, void sky, HUD) falls in the
yellow or magenta families, so they discriminate the box from the scene. The
bottom 15% of the frame (the held tape's own yellow texture and the hotbar)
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
    counts = dict.fromkeys(("red", "green", "blue", "yellow", "magenta"), 0)
    top = int(height * 0.85)
    for y in range(top):
        row = y * width * channels
        for x in range(width):
            if colour in (0,):
                continue
            at = row + x * channels
            r, g, b = pixels[at], pixels[at + 1], pixels[at + 2]
            if r >= 200 and g <= 80 and b <= 80:
                counts["red"] += 1
            if g >= 180 and r <= 110 and b <= 110:
                counts["green"] += 1
            if b >= 180 and r <= 110 and g <= 110:
                counts["blue"] += 1
            if r >= 200 and g >= 170 and b <= 130:
                counts["yellow"] += 1
            if r >= 150 and g <= 120 and b >= 140:
                counts["magenta"] += 1
    print(
        f"{width}x{height} red={counts['red']} green={counts['green']} "
        f"blue={counts['blue']} yellow={counts['yellow']} magenta={counts['magenta']}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
