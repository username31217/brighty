#!/usr/bin/env python3
"""Draw the Brighty app icon: two stacked monitors with a sun, in grays.

Dark gradient body, a gray back monitor, and a light front monitor with a
dark sun on its screen.

Writes a 1024x1024 RGBA PNG using only the standard library. Edges are
anti-aliased from signed distances, so one evaluation per pixel suffices.
Usage: make_icon.py OUTPUT.png
"""
import math
import struct
import sys
import zlib

SIZE = 1024


def rounded_box(x, y, box, radius):
    """Signed distance to a rounded rectangle (left, top, right, bottom); negative inside."""
    left, top, right, bottom = box
    qx = abs(x - (left + right) / 2) - ((right - left) / 2 - radius)
    qy = abs(y - (top + bottom) / 2) - ((bottom - top) / 2 - radius)
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius


def capsule(x, y, ax, ay, bx, by, radius):
    """Signed distance to a segment with round caps."""
    px, py, vx, vy = x - ax, y - ay, bx - ax, by - ay
    t = max(0.0, min(1.0, (px * vx + py * vy) / (vx * vx + vy * vy)))
    return math.hypot(px - vx * t, py - vy * t) - radius


def coverage(distance):
    return max(0.0, min(1.0, 0.5 - distance))


# Geometry in 1024-pixel icon units (macOS icon grid: 824-pixel body, 100-pixel margin).
BODY = (100, 100, 924, 924)
SCALE = 1.18  # monitor size relative to the first sketch
FRONT = (295, 324, 810, 676)
MIDDLE = (FRONT[0] + FRONT[2]) / 2
SUN = (MIDDLE, (FRONT[1] + FRONT[3]) / 2)
STAND_BOTTOM = FRONT[3] + (52 + 14 + 18) * SCALE
# The back monitor tucks behind the front one so that the whole drawing is
# centered: left margin equals right margin, top margin equals bottom margin.
_dx = FRONT[0] - (BODY[0] + (BODY[2] - FRONT[2]))
_dy = FRONT[1] - (BODY[1] + (BODY[3] - STAND_BOTTOM))
BACK = (FRONT[0] - _dx, FRONT[1] - _dy, FRONT[2] - _dx, FRONT[3] - _dy)


def sun(x, y):
    sx, sy = SUN
    d = math.hypot(x - sx, y - sy) - 48 * SCALE
    for k in range(8):
        a = k * math.pi / 4
        d = min(d, capsule(x, y, sx + 78 * SCALE * math.cos(a), sy + 78 * SCALE * math.sin(a),
                           sx + 104 * SCALE * math.cos(a), sy + 104 * SCALE * math.sin(a), 12 * SCALE))
    return d


def stand(x, y):
    neck = 52 * SCALE
    return min(capsule(x, y, MIDDLE, FRONT[3], MIDDLE, FRONT[3] + neck, 24 * SCALE),
               capsule(x, y, MIDDLE - 118 * SCALE, FRONT[3] + neck + 14 * SCALE,
                       MIDDLE + 118 * SCALE, FRONT[3] + neck + 14 * SCALE, 18 * SCALE))


def pixel(x, y):
    """RGBA for one pixel: dark gradient body, gray back monitor, light front monitor, dark sun."""
    body = coverage(rounded_box(x, y, BODY, 185))
    if not body:
        return 0, 0, 0, 0
    color = 40 + 50 * (y - BODY[1]) / (BODY[3] - BODY[1])  # darker top, lighter bottom

    def over(value, alpha):
        nonlocal color
        color = color * (1 - alpha) + value * alpha

    over(130, coverage(rounded_box(x, y, BACK, 40 * SCALE)))
    over(225, max(coverage(rounded_box(x, y, FRONT, 44 * SCALE)), coverage(stand(x, y))))
    over(40, coverage(sun(x, y)))
    level = round(color)
    return level, level, level, round(255 * body)


def write_png(path, rows):
    raw = b''.join(b'\x00' + bytes(v for p in row for v in p) for row in rows)

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xFFFFFFFF)

    with open(path, 'wb') as handle:
        handle.write(b'\x89PNG\r\n\x1a\n'
                     + chunk(b'IHDR', struct.pack('>IIBBBBB', SIZE, SIZE, 8, 6, 0, 0, 0))
                     + chunk(b'IDAT', zlib.compress(raw, 9))
                     + chunk(b'IEND', b''))


def main():
    if len(sys.argv) != 2:
        sys.exit('Usage: make_icon.py OUTPUT.png')
    rows = [[pixel(x + 0.5, y + 0.5) for x in range(SIZE)] for y in range(SIZE)]
    write_png(sys.argv[1], rows)


if __name__ == '__main__':
    main()
