#!/usr/bin/env python3
# RMdemo - a demo for the Research Machines LINK 480Z
# Copyright (C) 2026 Daniel Jameson
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

"""Generate the demo's data: build/gen.inc (tables, music, font) and build/*.bin (images)."""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from font import glyph_columns, GLYPHS  # noqa: E402
import music  # noqa: E402

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "build")
OUT.mkdir(exist_ok=True)
inc = []


def db(label, data, per=16):
    if label:
        inc.append(f"{label}:")
    data = list(data)
    for i in range(0, len(data), per):
        inc.append("        db " + ",".join(str(v & 0xFF) for v in data[i:i + per]))


def equ(name, v):
    inc.append(f"{name} equ {v}")


def align():
    inc.append("        align 256")


# ---------------------------------------------------------------- pixel encoding (medium res)
def enc_l(c):  # left pixel of a byte: bits 5,4 = high, 1,0 = low
    return ((c & 0x0C) << 2) | (c & 3)


def enc_r(c):
    return enc_l(c) << 2


def enc2(c):
    return enc_l(c) | enc_r(c)


# ---------------------------------------------------------------- note tables
LAT_T = 66  # T-states from zero count to restarting the counter in the voice ISR


def note_entry(midi, clk_hz, duty, prescale, lat_t=LAT_T):
    f = 440.0 * 2 ** ((midi - 69) / 12)
    P = clk_hz / f  # in prescaled ticks
    L = lat_t / prescale
    tch = max(2, round(P * duty - L))
    n = 1
    while True:
        tcl = round((P - (tch + L)) / n - L)
        if tcl <= 256:
            break
        n += 1
    tcl = max(2, tcl)
    return n, tch & 0xFF, tcl & 0xFF


LEAD_DUTIES = [0.5, 0.34, 0.22, 0.13]
align()
inc.append("lead_tab:")
for d in LEAD_DUTIES:
    ent = [note_entry(min(max(m, 36), 108), 250000, d, 16) for m in range(128)]
    db(None, [e[0] for e in ent])
    db(None, [e[1] for e in ent])
    db(None, [e[2] for e in ent])
inc.append("bass_tab:")
# the bass channel has the lower interrupt priority, so it often waits behind a lead interrupt
ent = [note_entry(min(max(m, 24), 100), 15625, 0.3, 256, lat_t=160) for m in range(128)]
db(None, [e[0] for e in ent])
db(None, [e[1] for e in ent])
db(None, [e[2] for e in ent])

# ---------------------------------------------------------------- scroller tables
# text block chars: bit0 TL, bit1 TR, bit2 ML, bit3 MR, bit4 BL, bit5 BR; 0xC0 = bright set
align()
for r in range(3):
    tl = []
    for b in range(256):
        v = 0xC0
        for k, bit in enumerate((0, 2, 4)):
            if (b >> (3 * r + k)) & 1:
                v |= 1 << bit
        tl.append(v)
    db(f"scr_tl{r}", tl)
    db(f"scr_tr{r}", [(v & 0x3F) << 1 for v in tl])

# ---------------------------------------------------------------- font (column bytes, proportional)
chars = [chr(c) for c in range(32, 96)]
font_data, font_ptr = [], []
for ch in chars:
    if ch == " " or ch.upper() in GLYPHS:
        cols = glyph_columns(ch) + [0]  # one blank column after each glyph
    else:
        cols = [0x7F, 0x41, 0x41, 0x7F, 0]
    font_ptr.append(len(font_data))
    font_data += [len(cols)] + cols
inc.append("font_ptrs:")
for p in font_ptr:
    inc.append(f"        dw font_data+{p}")
db("font_data", font_data)

# ---------------------------------------------------------------- sine table (signed, 256 entries, amplitude 127)
align()
db("sin_tab", [round(127 * math.sin(2 * math.pi * i / 256)) for i in range(256)])
# unsigned sine 0..255
db("usin_tab", [round(127.5 + 127.5 * math.sin(2 * math.pi * i / 256)) for i in range(256)])

# pixel encoders
db("encl_tab", [enc_l(c) for c in range(16)])
db("encr_tab", [enc_r(c) for c in range(16)])
db("enc2_tab", [enc2(c) for c in range(16)])

# projection: 8 depth bands (z2+128)>>5, page per band: P[zq][v & 255] = v * scale(zq), signed
align()
inc.append("projq:")
for zq in range(8):
    sc = 0.44 * 200.0 / (200.0 + zq * 32 + 16)
    db(None, [round((v - 256 if v > 127 else v) * sc) for v in range(256)])
db("depth_col", [7, 7, 7, 5, 5, 1, 1, 1])

# ---------------------------------------------------------------- images (160x96, 4 bits per pixel, 80 bytes/row)


def make_image(fn):
    data = bytearray()
    for y in range(96):
        for xb in range(80):
            c0 = fn(xb * 2, y) & 15
            c1 = fn(xb * 2 + 1, y) & 15
            data.append(enc_l(c0) | enc_r(c1))
    return bytes(data)


def tunnel(x, y):
    """Index = angle phase (2 bits) << 2 | depth phase (2 bits). The palette turns phases into a
    checkerboard, so moving either phase in time flies through or rotates the tunnel."""
    X = (x - 79.5) * 4.0  # medium pixels are square on a 4:3 monitor (4 dots wide, 2 lines of 2:1)
    Y = (y - 47.5) * 4.0
    d = math.hypot(X, Y)
    a = (math.atan2(Y, X) / (2 * math.pi)) % 1.0
    z = 1200.0 / max(d, 100.0)  # rings no thinner than a pixel; inside them a pinwheel
    u = a * 32 + z * 1.0  # 16 checks around, with a spiral twist
    aph = int(u) & 3
    vph = int(z * 2) & 3
    return aph << 2 | vph


def plasma(x, y):
    # a black panel (index 0) behind the credits text rows 2..16 (pixel rows 10..85), columns 15..64
    if 8 <= y <= 86 and 26 <= x <= 133:
        return 0
    X, Y = x * 4.0, y * 4.0
    v = (math.sin(X / 37.0) + math.sin(Y / 23.0) + math.sin((X + Y) / 51.0) +
         math.sin(math.hypot(X - 330, Y - 70) / 29.0))
    return 1 + int((v + 4) * 6.0) % 15


(OUT / "tunnel.bin").write_bytes(make_image(tunnel))
(OUT / "plasma.bin").write_bytes(make_image(plasma))

# ---------------------------------------------------------------- zoom texture: 256 x 32 texels, 1 byte (2 equal pixels) each
# Colours are the fixed zoom palette's indices: 0 black, 1 blue, 2 red, 3 magenta, 4 green, 5 cyan, 6 yellow, 7 white
tile_w, tile_h = 64, 32
word = "480Z"
glyphs = [glyph_columns(ch) for ch in word]
text_w = sum(len(g) + 1 for g in glyphs) - 1
tex = [[0] * 256 for _ in range(tile_h)]
rainbow = [2, 2, 6, 6, 4, 4, 5, 5, 7, 7, 5, 5, 4, 4]
for ty in range(tile_h):
    for tx in range(256):
        # background: dark checker of blue / black, 8 x 8 texels
        tex[ty][tx] = 1 if ((tx // 8) + (ty // 8)) & 1 else 0
x0 = (tile_w - text_w) // 2
for rep in range(256 // tile_w):
    x = rep * tile_w + x0
    for g in glyphs:
        for cx, col in enumerate(g):
            for fy in range(7):
                if (col >> fy) & 1:
                    for k in range(2):  # a texel is 2 pixels wide, 1 high: 2 rows make a square
                        ty = 9 + fy * 2 + k
                        tex[ty][x + cx] = rainbow[ty - 9]
        x += len(g) + 1
(OUT / "texture.bin").write_bytes(bytes(enc2(c) for row in tex for c in row[:tile_w]))  # one tile; tiled at run time

# ---------------------------------------------------------------- 3D shapes: 64 points each, x,y,z signed bytes
NPTS = 64


def sphere():
    pts = []
    for i in range(NPTS):
        y = 1 - 2 * (i + 0.5) / NPTS
        r = math.sqrt(1 - y * y)
        a = i * math.pi * (3 - math.sqrt(5))
        pts.append((r * math.cos(a) * 72, y * 72, r * math.sin(a) * 72))
    return pts


def cube():
    s = 56
    c = [(x, y, z) for x in (-s, s) for y in (-s, s) for z in (-s, s)]
    pts = list(c)
    for i in range(8):
        for j in range(i + 1, 8):
            a, b = c[i], c[j]
            if sum(1 for k in range(3) if a[k] != b[k]) == 1:
                for t in (0.2, 0.4, 0.6, 0.8):
                    pts.append(tuple(a[k] + (b[k] - a[k]) * t for k in range(3)))
    for k in range(3):  # face centres
        for sg in (-s, s):
            p = [0, 0, 0]
            p[k] = sg
            pts.append(tuple(p))
    pts += [(0, 0, 0)] * 2
    return pts[:NPTS]


def torus():
    pts = []
    for i in range(16):
        for j in range(4):
            a = 2 * math.pi * i / 16
            b = 2 * math.pi * j / 4 + i * 0.4
            r = 52 + 22 * math.cos(b)
            pts.append((r * math.cos(a), 22 * math.sin(b), r * math.sin(a)))
    return pts


def spiral():
    pts = []
    for i in range(NPTS):
        t = i / NPTS
        a = t * 6 * math.pi
        pts.append((math.cos(a) * 60 * (1 - t * 0.4), (t - 0.5) * 140, math.sin(a) * 60 * (1 - t * 0.4)))
    return pts


inc.append(f"NPTS equ {NPTS}")
inc.append("shapes:")
for shp in (sphere(), cube(), torus(), spiral()):
    assert len(shp) == NPTS
    flat = []
    for p in shp:
        flat += [round(v) for v in p]
    db(None, flat)

# ---------------------------------------------------------------- intro screen (24 x 80 characters)
scr = [[32] * 80 for _ in range(24)]


def put(row, col, text):
    for i, ch in enumerate(text):
        scr[row][col + i] = ord(ch)


def big(text, row, col):
    """Font scaled so a font pixel is 2x2 block sub-pixels; returns the width in columns."""
    sub = {}
    x = 0
    for ch in text:
        cols = glyph_columns(ch)
        for cx, c in enumerate(cols):
            for fy in range(7):
                if (c >> fy) & 1:
                    for dx in range(2):
                        for dy in range(2):
                            sub[(x + cx * 2 + dx, fy * 2 + dy)] = 1
        x += len(cols) * 2 + 2
    width = (x - 2 + 1) // 2
    for cy in range(5):
        for cx in range(width):
            v = 0
            for k, (dx, dy) in enumerate(((0, 0), (1, 0), (0, 1), (1, 1), (0, 2), (1, 2))):
                if sub.get((cx * 2 + dx, cy * 3 + dy)):
                    v |= 1 << k
            if v:
                scr[row + cy][col + cx] = 0xC0 | v
    return width


w = big("480Z", 0, 0)
scr = [[32] * 80 for _ in range(24)]
big("480Z", 3, (80 - w) // 2)


def centre(row, text):
    put(row, (80 - len(text)) // 2, text)


centre(1, "R E S E A R C H   M A C H I N E S      L I N K")
centre(9, "-  a  d e m o  -")
for c in range(14, 66):
    scr[11][c] = 0xC0 | 0x0C  # a thin bar (middle sub-row)
db("intro_screen", [v for row in scr for v in row])
inc.append("intro_type:")
for row, text in [(13, "Z80 at 4 MHz.  128K of RAM.  A one-bit speaker.  HRG colour graphics."),
                  (15, "No sprites.  No sound chip.  Every pixel goes out through an I/O port."),
                  (17, "Two voices of music come from the CTC timers, under interrupt."),
                  (21, "Press any key to return to CP/M.")]:
    inc.append(f"        db {row},{(80 - len(text)) // 2}")
    inc.append('        db "' + text + '",0')
inc.append("        db 0FFh")

# ---------------------------------------------------------------- music
inc += music.emit()

(OUT / "gen.inc").write_text("; generated by tools/gen.py - do not edit\n" + "\n".join(inc) + "\n")
print(f"{OUT}/gen.inc: {len(inc)} lines")
