"""Shared code for the SwiftBar plugins: square icons and click actions.

Icons are drawn with the standard library as 36x36 black template PNGs marked
as 144 dpi, so macOS shows them at 18x18 points (the size of the Wi-Fi item)
and tints them for light and dark menu bars.

- Brightness: the upper half of a sun above the percentage digits.
- Displays: one rounded monitor on a stand, or a stack of two (the front one
  lower right, the back one peeking out upper left) while the external display
  is on.
"""
import base64
import math
import os
from pathlib import Path
import struct
import sys
import zlib

ROOT = Path(__file__).resolve().parent.parent
PATH = '/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin'

SIZE = 36
SAMPLES = 4  # supersampling per axis for anti-aliased curves

# 3x5 pixel digits, one string per row.
DIGITS = {
    '0': ('###', '#.#', '#.#', '#.#', '###'),
    '1': ('.#.', '##.', '.#.', '.#.', '###'),
    '2': ('###', '..#', '###', '#..', '###'),
    '3': ('###', '..#', '.##', '..#', '###'),
    '4': ('#.#', '#.#', '###', '..#', '..#'),
    '5': ('###', '#..', '###', '..#', '###'),
    '6': ('###', '#..', '###', '#.#', '###'),
    '7': ('###', '..#', '.#.', '.#.', '.#.'),
    '8': ('###', '#.#', '###', '#.#', '###'),
    '9': ('###', '#.#', '###', '..#', '###'),
    '-': ('...', '...', '###', '...', '...'),
}


class Canvas:
    """Alpha-only square canvas, 0-255 per pixel."""

    def __init__(self):
        self.alpha = [[0] * SIZE for _ in range(SIZE)]

    def put(self, x, y, value=255):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            self.alpha[y][x] = max(self.alpha[y][x], value)

    def rect(self, left, top, right, bottom, value=255):
        """Fill pixels with left <= x < right and top <= y < bottom."""
        for y in range(top, bottom):
            for x in range(left, right):
                self.put(x, y, value)

    def shape(self, inside):
        """Anti-aliased fill of a region given as inside(x, y) in pixel units."""
        offsets = [(i + 0.5) / SAMPLES for i in range(SAMPLES)]
        for y in range(SIZE):
            for x in range(SIZE):
                hits = sum(inside(x + ox, y + oy) for oy in offsets for ox in offsets)
                if hits:
                    self.put(x, y, round(255 * hits / SAMPLES ** 2))

    def text(self, text, top, scale):
        """Digits in the 3x5 font, horizontally centered."""
        gap = scale
        width = len(text) * 3 * scale + (len(text) - 1) * gap
        left = (SIZE - width) // 2
        for index, char in enumerate(text):
            origin = left + index * (3 * scale + gap)
            for row, line in enumerate(DIGITS[char]):
                for column, cell in enumerate(line):
                    if cell == '#':
                        x, y = origin + column * scale, top + row * scale
                        self.rect(x, y, x + scale, y + scale)


# Upper half of a sun: a half disc on the horizon with five rays.
HORIZON = 16.0
DISC = 7.0
RAY_INNER, RAY_OUTER, RAY_WIDTH = 9.5, 13.0, 2.2
RAY_ANGLES = [math.radians(a) for a in (0, 45, 90, 135, 180)]


def _half_sun(x, y):
    dx, dy = x - SIZE / 2, HORIZON - y
    if dy < 0:
        return False
    distance = math.hypot(dx, dy)
    if distance <= DISC:
        return True
    if not RAY_INNER <= distance <= RAY_OUTER:
        return False
    return any(abs(dx * math.sin(a) - dy * math.cos(a)) <= RAY_WIDTH / 2
               and dx * math.cos(a) + dy * math.sin(a) > 0 for a in RAY_ANGLES)


def sun_alpha(text):
    """Alpha rows: the upper half of a sun over the digits."""
    canvas = Canvas()
    canvas.shape(_half_sun)
    if text:
        canvas.text(text, top=20, scale=3)
    return canvas.alpha


def _rounded_rect(x, y, box, radius):
    """Signed distance to a rounded rectangle (left, top, right, bottom); negative inside."""
    left, top, right, bottom = box
    cx, cy = (left + right) / 2, (top + bottom) / 2
    qx = abs(x - cx) - ((right - left) / 2 - radius)
    qy = abs(y - cy) - ((bottom - top) / 2 - radius)
    outside = math.hypot(max(qx, 0), max(qy, 0))
    return outside + min(max(qx, qy), 0) - radius


def _monitor(x, y, box, stroke=2.4, radius=3.5):
    """Inside the outline or stand of a monitor whose screen is box."""
    d = _rounded_rect(x, y, box, radius)
    if -stroke <= d <= 0:
        return True
    left, top, right, bottom = box
    middle = (left + right) / 2
    neck = abs(x - middle) <= 1.4 and bottom <= y <= bottom + 3.5
    foot = _rounded_rect(x, y, (middle - 6.5, bottom + 3.2, middle + 6.5, bottom + 5.6), 1.2) <= 0
    return neck or foot


SINGLE = (3, 5, 33, 25)
BACK, FRONT = (2, 3, 26, 19), (10, 11, 34, 27)


def display_alpha(external_on):
    """Alpha rows: one monitor, or a stack of two while the external display is on."""
    canvas = Canvas()
    if not external_on:
        canvas.shape(lambda x, y: _monitor(x, y, SINGLE))
        return canvas.alpha

    def stack(x, y):
        # The front monitor hides whatever of the back one lies behind its screen.
        if _rounded_rect(x, y, FRONT, 3.5) <= 0:
            return _monitor(x, y, FRONT)
        return _monitor(x, y, FRONT) or _rounded_rect(x, y, BACK, 3.5) <= 0 and _monitor(x, y, BACK)

    canvas.shape(stack)
    return canvas.alpha


def png(alpha_rows):
    """Black RGBA PNG at 144 dpi from alpha rows."""
    height, width = len(alpha_rows), len(alpha_rows[0])
    raw = b''.join(b'\x00' + bytes(v for a in row for v in (0, 0, 0, a)) for row in alpha_rows)

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xFFFFFFFF)

    dpi = 5669  # 144 dpi in pixels per meter: two pixels per point
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0))
            + chunk(b'pHYs', struct.pack('>IIB', dpi, dpi, 1))
            + chunk(b'IDAT', zlib.compress(raw, 9))
            + chunk(b'IEND', b''))


def encode(alpha_rows):
    return base64.b64encode(png(alpha_rows)).decode('ascii')


def brightness_icon(level):
    """Base64 template PNG: half sun over the percentage, or a dash if unknown."""
    text = '-' if level is None else str(max(0, min(100, round(level * 100))))
    return encode(sun_alpha(text))


def display_icon(external_on):
    """Base64 template PNG: one monitor, or two stacked while the external display is on."""
    return encode(display_alpha(external_on))


def quote(text):
    """SwiftBar parameter value: one line, no separators, double-quoted."""
    return '"' + ' '.join(str(text).split()).replace('|', '/').replace('"', "'") + '"'


def header(plugin, image_params, tooltip):
    """Menu bar line; a bash action on it makes a click run the plugin with toggle."""
    return (f'| {image_params} tooltip={quote(tooltip)} bash={quote(Path(plugin).resolve())} '
            'param0=toggle terminal=false refresh=true')


def run(plugin, script, render):
    """Plugin entry point: toggle execs the CLI; otherwise print render()'s line."""
    os.environ['PATH'] = PATH
    if sys.argv[1:] == ['toggle']:
        # Same command as the keyboard shortcut: notification, log, verification.
        os.execv(sys.executable, [sys.executable, str(ROOT / script), 'toggle'])
        return
    sys.path.insert(0, str(ROOT))
    print(render())
