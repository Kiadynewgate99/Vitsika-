#!/usr/bin/env python3
"""MA-P2: procedural pixel-art decor sprites (mound, rocks, bushes, seeds, eggs, grain).

Writes assets/decor.bin (RGBA, binary alpha), assets/decor.inc (%defines + decor_tab)
and docs/decor_preview.png. Deterministic (fixed seeds).
usage: python3 tools/gen_decor.py
"""
import math, os, random
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0
OUT = (24, 16, 12, 255)

def shade(ramp, v, x, y):
    """ordered-dither pick in a colour ramp for v in 0..1"""
    pos = min(max(v, 0), 0.999) * (len(ramp) - 1)
    i = int(pos)
    return ramp[i + 1] if (pos - i) > BAYER[y % 4, x % 4] else ramp[i]

def dome(w, h, base_h, ramp, light=(-0.5, -0.7), hole=None, seed=1):
    """hemispherical mound: w x h image, ground ellipse occupies the bottom `base_h` rows"""
    rnd = random.Random(seed)
    im = np.zeros((h, w, 4), np.uint8)
    cx, cyg = (w - 1) / 2, h - base_h / 2 - 1
    rx, ry = w / 2 - 0.5, base_h / 2
    for y in range(h):
        for x in range(w):
            nx = (x - cx) / rx
            # dome profile: height grows toward the centre, silhouette = union of ground ellipse and dome
            top = (cyg - ry) - (h - base_h) * math.sqrt(max(0, 1 - nx * nx))
            in_ground = ((x - cx) / rx) ** 2 + ((y - cyg) / ry) ** 2 <= 1
            in_dome = (y >= top) and abs(nx) <= 1 and y <= cyg
            if in_ground or in_dome:
                nz = math.sqrt(max(0, 1 - nx * nx))
                ny = (y - cyg) / max(1, (cyg - top))
                lx = nx * light[0] * -1
                v = 0.55 + 0.35 * (-(nx * light[0]) - (ny * light[1]) * 0.5) * nz + rnd.uniform(-0.06, 0.06)
                im[y, x] = (*shade(ramp, v, x, y), 255)
    if hole:
        hx, hy, hw, hh = hole
        for y in range(hy - hh, hy + hh + 1):
            for x in range(hx - hw, hx + hw + 1):
                d = ((x - hx) / hw) ** 2 + ((y - hy) / hh) ** 2
                if d <= 1 and 0 <= y < h and 0 <= x < w:
                    im[y, x] = (*((30, 18, 12) if d < 0.55 else (70, 44, 28)), 255)
    return im

def outline(im, col=OUT):
    a = im[..., 3] > 0
    pad = np.pad(a, 1)
    edge = ~a & (pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:])[:a.shape[0], :a.shape[1]] if False else None
    out = im.copy()
    h, w = a.shape
    for y in range(h):
        for x in range(w):
            if not a[y, x]:
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < h and 0 <= xx < w and a[yy, xx]:
                        out[y, x] = col
                        break
    return out

def pad(im, n=1):
    return np.pad(im, ((n, n), (n, n), (0, 0)))

def canvas(w, h):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0)); return img, ImageDraw.Draw(img)

def rock(w, h, seed, tone=0):
    img, d = canvas(w, h)
    rnd = random.Random(seed)
    pts = [(2, h - 4), (1, h * 0.5), (w * 0.25, 2), (w * 0.62, 1), (w - 2, h * 0.45), (w - 1, h - 5), (w * 0.55, h - 2)]
    light = [(170, 170, 178), (150, 150, 160), (128, 128, 140)][tone % 3]
    mid = tuple(int(c * 0.82) for c in light)
    dark = tuple(int(c * 0.62) for c in light)
    d.polygon(pts, fill=mid, outline=OUT)
    d.polygon([pts[1], pts[2], pts[3], (w * 0.5, h * 0.45), (w * 0.22, h * 0.52)], fill=light)       # lit top
    d.polygon([pts[4], pts[5], pts[6], (w * 0.5, h * 0.55), (w * 0.62, h * 0.4)], fill=dark)          # shaded side
    d.line([pts[1], pts[2], pts[3], pts[4]], fill=(210, 210, 216), width=1)
    d.polygon(pts, outline=OUT)
    for _ in range(3):
        x, y = rnd.randint(4, w - 5), rnd.randint(4, h - 4)
        d.point((x, y), fill=dark)
    return np.array(img)

def bush(w, h, seed):
    img, d = canvas(w, h)
    rnd = random.Random(seed)
    greens = [(58, 112, 44), (78, 140, 56), (104, 168, 70), (140, 196, 92)]
    d.ellipse((1, h - 8, w - 2, h - 1), fill=(150, 112, 70, 255))       # earth patch
    for k in range(9):
        cx = rnd.randint(5, w - 6); cy = rnd.randint(5, h - 8); r = rnd.randint(4, 6)
        for i, c in enumerate(greens[:3]):
            d.ellipse((cx - r + i, cy - r + i // 2, cx + r - i, cy + r - i), fill=c)
    for k in range(8):
        cx = rnd.randint(4, w - 5); cy = rnd.randint(3, h - 9)
        d.ellipse((cx - 2, cy - 1, cx + 2, cy + 1), fill=greens[3])
    # big blades
    for k in range(3):
        x = rnd.randint(6, w - 7)
        d.line([(x, h - 6), (x + rnd.randint(-5, 5), 1 + k)], fill=greens[2], width=2)
    return outline(np.array(img), (28, 58, 24, 255))

def tuft(seed):
    img, d = canvas(12, 10)
    rnd = random.Random(seed)
    for k in range(6):
        x = 2 + k * 1.6
        d.line([(x, 9), (x + rnd.randint(-2, 2), 2 + rnd.randint(0, 3))], fill=[(88,140,56,255),(120,170,70,255)][k % 2])
    return np.array(img)

def pebbles(seed):
    img, d = canvas(16, 7)
    rnd = random.Random(seed)
    for (x, y, r) in [(3, 4, 3), (9, 3, 2), (12, 5, 2)]:
        d.ellipse((x - r, y - r // 2 - 1, x + r, y + r // 2 + 1), fill=(150, 148, 156, 255), outline=(70, 66, 76, 255))
        d.point((x - 1, y - 1), fill=(200, 200, 206, 255))
    return np.array(img)

def seeds(n, spread, seed):
    w, h = spread * 2 + 8, spread + 8
    img, d = canvas(w, h)
    rnd = random.Random(seed)
    pts = []
    for _ in range(n):
        a = rnd.uniform(0, 2 * math.pi); r = spread * math.sqrt(rnd.random())
        pts.append((w / 2 + r * math.cos(a), h - 5 - abs(r * math.sin(a)) * 0.55))
    pts.sort(key=lambda p: p[1])
    for (x, y) in pts:
        d.ellipse((x - 2, y - 1, x + 2, y + 1), fill=(236, 190, 70, 255), outline=(120, 80, 20, 255))
        d.point((x - 1, y - 1), fill=(255, 236, 150, 255))
    return np.array(img)

def eggs(n, spread, seed):
    w, h = spread * 2 + 10, spread + 12
    img, d = canvas(w, h)
    rnd = random.Random(seed)
    pts = sorted(((w / 2 + rnd.uniform(-spread, spread), h - 7 - rnd.uniform(0, spread * 0.55)) for _ in range(n)), key=lambda p: p[1])
    for (x, y) in pts:
        d.ellipse((x - 3, y - 3, x + 3, y + 2), fill=(244, 236, 206, 255), outline=(130, 112, 80, 255))
        d.point((x - 1, y - 2), fill=(255, 255, 240, 255)); d.point((x + 1, y + 1), fill=(214, 200, 164, 255))
    return np.array(img)

def grain(n, spread, seed):
    w, h = spread * 2 + 10, spread + 12
    img, d = canvas(w, h)
    rnd = random.Random(seed)
    pts = sorted(((w / 2 + rnd.uniform(-spread, spread) * (1 - 0.0), h - 6 - rnd.uniform(0, spread * 0.6)) for _ in range(n)), key=lambda p: p[1])
    for (x, y) in pts:
        d.ellipse((x - 2, y - 1, x + 2, y + 1), fill=(244, 200, 60, 255), outline=(130, 84, 16, 255))
        d.point((x - 1, y - 1), fill=(255, 240, 160, 255))
    return np.array(img)

def insect(seed):
    """dead insect: segmented body, curled legs, still antennae."""
    img, d = canvas(24, 14)
    body = (120, 62, 34, 255); dark = (70, 34, 20, 255); lite = (168, 96, 54, 255)
    d.ellipse((4, 5, 17, 12), fill=body, outline=dark)
    for x in (8, 11, 14):
        d.line([(x, 6), (x - 1, 11)], fill=dark, width=1)
    d.ellipse((16, 6, 21, 11), fill=dark)
    d.point((19, 8), fill=(20, 10, 8, 255))
    for sx, sy in ((17, 6), (18, 11)):
        d.line([(sx, sy), (sx + 3, sy - 3 if sy < 8 else sy + 3)], fill=dark)
    for lx, ly in ((6, 11), (10, 12), (14, 11), (6, 6), (10, 5), (14, 6)):
        d.line([(lx, ly), (lx - 2, ly + (3 if ly > 6 else -3))], fill=dark)
    d.line([(6, 8), (15, 8)], fill=lite)
    return outline(np.array(img), (40, 20, 12, 255))

def carcass(seed):
    """animal carcass patch: flesh mound, ribs, pale bone ends."""
    img, d = canvas(40, 20)
    rnd = random.Random(seed)
    flesh = (150, 74, 58, 255); dark = (96, 38, 32, 255); bone = (232, 222, 196, 255)
    d.ellipse((3, 8, 34, 18), fill=flesh, outline=dark)
    d.ellipse((8, 5, 26, 14), fill=(172, 92, 70, 255), outline=dark)
    for x in (13, 18, 23):
        d.arc((x - 4, 5, x + 4, 16), 270, 90, fill=bone, width=2)
    d.ellipse((30, 9, 38, 16), fill=(186, 104, 80, 255), outline=dark)   # head end
    d.point((35, 12), fill=(30, 16, 12, 255))
    for (x, y) in ((5, 16), (16, 17), (28, 16), (35, 15)):
        d.line([(x, y), (x + (4 if x < 20 else -4), y + 2)], fill=bone, width=2)
    for _ in range(5):
        d.point((rnd.randint(6, 32), rnd.randint(8, 15)), fill=dark)
    return outline(np.array(img), (52, 22, 18, 255))

def fruit(seed):
    """fallen fruit cluster: round fruits with stems and a leaf."""
    img, d = canvas(24, 16)
    rnd = random.Random(seed)
    cols = [(214, 62, 52), (238, 132, 48), (246, 196, 64)]
    spots = [(6, 8, 5), (13, 6, 6), (17, 10, 5), (10, 12, 4)]
    for i, (cx, cy, r) in enumerate(spots):
        c = cols[(i + seed) % 3]
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=c + (255,), outline=(96, 40, 24, 255))
        d.arc((cx - r, cy - r, cx + r, cy + r), 180, 300, fill=(255, 240, 210, 255), width=1)
        d.line([(cx, cy - r), (cx + 2, cy - r - 3)], fill=(96, 64, 32, 255))
    d.polygon([(14, 1), (20, 2), (15, 6)], fill=(88, 150, 56, 255), outline=(52, 92, 34, 255))
    for _ in range(4):
        d.point((rnd.randint(3, 20), rnd.randint(10, 14)), fill=(120, 80, 40, 255))
    return outline(np.array(img), (70, 34, 20, 255))

sprites = []     # (name, array, pivot x, pivot y)
def add(name, arr, px=None, py=None):
    ys, xs = np.nonzero(arr[..., 3])
    arr = arr[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    h, w = arr.shape[:2]
    sprites.append((name, arr, w // 2 if px is None else px, h - 2 if py is None else py))

ramp = [(78, 48, 30), (112, 70, 44), (150, 96, 60), (186, 128, 84), (214, 160, 108)]
mound = dome(64, 44, 22, ramp, hole=(41, 33, 8, 5), seed=7)
add("MOUND", outline(mound), None, None)
for i, (w, h, tone) in enumerate([(26, 20, 0), (20, 15, 1), (32, 25, 2)]):
    add(f"ROCK{i}", rock(w, h, 10 + i, tone))
add("BUSH0", bush(26, 24, 3)); add("BUSH1", bush(30, 26, 8))
def flower(seed):
    img, d = canvas(14, 12)
    rnd = random.Random(seed)
    for k, (x, y, c) in enumerate([(3, 4, (246, 246, 236)), (8, 2, (250, 214, 70)), (11, 6, (236, 120, 150))]):
        d.line([(x, 10), (x, y + 1)], fill=(88, 140, 56, 255))
        d.ellipse((x - 1, y - 1, x + 1, y + 1), fill=c + (255,)); d.point((x, y), fill=(250, 190, 40, 255))
    d.line([(2, 10), (12, 10)], fill=(88, 140, 56, 255))
    return np.array(img)

add("TUFT", tuft(2)); add("PEBBLES", pebbles(4)); add("FLOWER", flower(9))
add("SEEDS_S", outline(seeds(7, 5, 1), (90, 60, 20, 255)))
add("SEEDS_M", outline(seeds(18, 8, 2), (90, 60, 20, 255)))
add("SEEDS_L", outline(seeds(36, 12, 3), (90, 60, 20, 255)))
add("EGGS", eggs(9, 9, 5)); add("GRAIN", grain(26, 11, 6))
add("INSECT", insect(3)); add("CARCASS", carcass(5)); add("FRUIT", fruit(7))

blob = bytearray(); tab = []
for name, arr, px, py in sprites:
    h, w = arr.shape[:2]
    tab.append((name, w, h, px, py, len(blob)))
    blob += arr.astype(np.uint8).tobytes()
open(f"{ROOT}/assets/decor.bin", "wb").write(blob)
inc = ["; generated by tools/gen_decor.py -- do not edit", ""]
inc += [f"%define DECOR_{n} {i}" for i, (n, *_r) in enumerate(tab)]
inc += [f"%define DECOR_COUNT {len(tab)}", ""]
open(f"{ROOT}/assets/decor.inc", "w").write("\n".join(inc) + "\n")
with open(f"{ROOT}/assets/decor_tab.inc", "w") as f:
    f.write("; generated by tools/gen_decor.py -- w, h, pivot x, pivot y, byte offset\ndecor_tab:\n")
    for n, w, h, px, py, off in tab:
        f.write(f"    dd {w}, {h}, {px}, {py}, {off}      ; {n}\n")

Z = 3
sheet = Image.new("RGBA", (sum(t[1] * Z + 12 for t in tab) // 2 + 40, 2 * 150 * 1), (200, 160, 100, 255))
x = y = 4
for (n, w, h, px, py, off), (_, arr, _, _) in zip(tab, sprites):
    if x + w * Z > sheet.width - 4: x, y = 4, y + 140
    sheet.alpha_composite(Image.fromarray(arr).resize((w * Z, h * Z), Image.NEAREST), (x, y)); x += w * Z + 10
sheet.save(f"{ROOT}/docs/decor_preview.png")
print(len(tab), "sprites,", len(blob), "bytes:", [(n, w, h) for n, w, h, *_ in tab])
