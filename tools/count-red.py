#!/usr/bin/env python3
"""Count the "red family" pixels of a PNG and print `<w>x<h> red=<n>`.

The drawn box's X edges are pure red (0xAARRGGBB 0xFFFF0000) and 2 px wide; the
Y and Z edges are pure green and pure blue. Nothing else in the offscreen frame
of a stone-floored End arena is strongly red with weak green and blue, so this
count discriminates the box from the scene.

Red family: r >= 200, g <= 80, b <= 80. Standard library only (no Pillow on
this box), so the PNG is decoded by hand: 8-bit, non-interlaced, colour types
0/2/3/4/6, all five filter kinds.

Exit 0 with the count on stdout, exit 1 with a message on stderr when the file
is not a readable PNG.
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
        line = bytearray(raw[at:at + stride])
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
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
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
    red = 0
    for at in range(0, len(pixels), channels):
        if colour in (0,):
            continue
        r, g, b = pixels[at], pixels[at + 1], pixels[at + 2]
        if r >= 200 and g <= 80 and b <= 80:
            red += 1
    print(f"{width}x{height} red={red}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
