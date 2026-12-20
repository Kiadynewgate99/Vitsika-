#!/usr/bin/env python3
"""P0 of the ant-rig redefinition: atlas -> game-ready sprite bank.

Reads the painted atlas (animation panels: idle, walk, run, turn, attack, hurt,
die, carry, special), cuts every frame, removes the background, scales it to
game size, reduces it to a shared pixel-art palette and writes:

  assets/ants.bin    RGBA frames, 2 banks (worker = dark recolour, soldier = original red)
  assets/ants.inc    cell size, pivot, frame indices, animation table (%defines)
  assets/ants.json   the same rig in readable form
  docs/ant_rig_preview.png   contact sheet

usage: python3 tools/gen_ants.py [atlas.png]
"""
import json, os, sys
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
ATLAS = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "assets", "ant_atlas.png")
SCALE = 0.22            # atlas px -> game px
NCOLORS = 28            # shared palette size (per bank)

# panel boxes (x0, y0, x1, y1) in atlas pixels, animation name, fps, dilation used to separate frames
PANELS = [
    ("idle",    (547, 60, 1657, 170), 4, 6),
    ("walk",    (547, 230, 1657, 355), 10, 6),
    ("run",     (14, 420, 1028, 537), 14, 3),
    ("turn",    (1042, 420, 1657, 537), 8, 6),
    ("attack",  (14, 600, 986, 720), 10, 6),
    ("hurt",    (1002, 600, 1657, 720), 8, 6),
    ("die",     (14, 800, 626, 910), 6, 6),
    ("carry",   (640, 790, 1148, 910), 8, 6),
    ("special", (1165, 790, 1657, 910), 1, 6),   # queen / drone / big-abdomen variants
]
EXPECT = {"idle": 5, "walk": 8, "run": 7, "turn": 5, "attack": 6, "hurt": 4, "die": 4, "carry": 4, "special": 3}

img = np.array(Image.open(ATLAS).convert("RGB")).astype(int)
r, g, b = img[..., 0], img[..., 1], img[..., 2]
mask = ((r - b) > 12) & (r > 38)               # ant body: red/brown/gold/beige, not the grey UI

frames = []   # (anim, idx, rgba float array cropped, centroid_x, bottom_y)
for name, (x0, y0, x1, y1), fps, dil in PANELS:
    m = mask[y0:y1, x0:x1]
    lab, n = ndi.label(ndi.binary_dilation(m, iterations=dil))
    boxes = []
    for i, sl in enumerate(ndi.find_objects(lab)):
        if (lab[sl] == i + 1).sum() >= 800:
            boxes.append((sl[1].start, sl[0].start, sl[1].stop, sl[0].stop, i + 1))
    boxes.sort()
    assert len(boxes) == EXPECT[name], f"{name}: found {len(boxes)} frames, expected {EXPECT[name]}"
    for k, (bx0, by0, bx1, by1, lid) in enumerate(boxes):
        comp = ndi.binary_fill_holes(ndi.binary_closing(lab == lid, iterations=2) & True)
        sub_mask = comp[by0:by1, bx0:bx1] & ndi.binary_dilation(m[by0:by1, bx0:bx1], iterations=3)
        sub_mask = ndi.binary_fill_holes(sub_mask)
        rgb = img[y0 + by0:y0 + by1, x0 + bx0:x0 + bx1].astype(float)
        a = sub_mask.astype(float)
        ys, xs = np.nonzero(sub_mask)
        frames.append(dict(anim=name, fps=fps, idx=k, rgb=rgb, a=a,
                           cx=xs.mean(), bottom=ys.max() + 1, left=xs.min(), right=xs.max() + 1, top=ys.min()))

# ---- scale to game size -----------------------------------------------------------
def scaled(f):
    h, w = f["a"].shape
    nw, nh = max(1, round(w * SCALE)), max(1, round(h * SCALE))
    prem = f["rgb"] * f["a"][..., None]
    pr = np.dstack([Image.fromarray(prem[..., c].astype(np.float32), mode="F").resize((nw, nh), Image.BOX) for c in range(3)]
                   if False else [np.array(Image.fromarray(prem[..., c].astype(np.float32), mode="F").resize((nw, nh), Image.BOX)) for c in range(3)])
    al = np.array(Image.fromarray(f["a"].astype(np.float32), mode="F").resize((nw, nh), Image.BOX))
    return pr, al, f["cx"] * SCALE, f["bottom"] * SCALE

sc = [scaled(f) for f in frames]
half = max(max(cx, al.shape[1] - cx) for _, al, cx, _ in sc)
up = max(bt for _, _, _, bt in sc)
CW = int(np.ceil(half * 2)) + 4
CH = int(np.ceil(up)) + 4
PX, PY = CW // 2, CH - 2                    # pivot = ground contact point

def to_cell(pr, al, cx, bt):
    cell = np.zeros((CH, CW, 4), dtype=np.uint8)
    ox, oy = int(round(PX - cx)), int(round(PY - bt))
    h, w = al.shape
    sel = al > 0.5
    col = np.where(al[..., None] > 0.01, pr / np.maximum(al[..., None], 0.01), 0).clip(0, 255)
    for yy in range(h):
        for xx in range(w):
            if sel[yy, xx]:
                x, y = xx + ox, yy + oy
                assert 0 <= x < CW and 0 <= y < CH, "frame does not fit its cell"
                cell[y, x, :3] = col[yy, xx]
                cell[y, x, 3] = 255
    return cell

cells = [to_cell(*s) for s in sc]

# ---- shared palette (pixel-art look) -------------------------------------------------
def quantize(cells_, ncol):
    px = np.concatenate([c[c[..., 3] > 0][:, :3] for c in cells_])
    pal_img = Image.fromarray(px.reshape(-1, 1, 3).astype(np.uint8)).quantize(ncol, method=Image.MEDIANCUT)
    pal = np.array(pal_img.getpalette()[:ncol * 3]).reshape(-1, 3)
    out = []
    for c in cells_:
        c = c.copy()
        m = c[..., 3] > 0
        d = ((c[m][:, None, :3].astype(int) - pal[None]) ** 2).sum(2)
        c[m, :3] = pal[d.argmin(1)]
        out.append(c)
    return out, pal

soldier, pal_s = quantize(cells, NCOLORS)

def worker_recolor(c):
    """Workers: dark brown/black body, keeps eye, antenna tips, egg and crown readable."""
    c = c.copy()
    m = c[..., 3] > 0
    rgb = c[..., :3].astype(float)
    red = (rgb[..., 0] - rgb[..., 2]) > 40
    lum = rgb.mean(2)
    dark = np.stack([lum * 0.85 + 40, lum * 0.66 + 30, lum * 0.52 + 22], -1)
    keep = ~red                               # egg / eye white / crown keep their own colours
    # red body -> dark; gold crown (high red & green) and cream egg (high blue) are not "red body"
    body = red & (rgb[..., 1] < 120)
    out = np.where(body[..., None], dark, rgb)
    c[..., :3] = out.clip(0, 255).astype(np.uint8)
    return c

worker, pal_w = quantize([worker_recolor(c) for c in soldier], NCOLORS)

# ---- write assets -----------------------------------------------------------------------
os.makedirs(os.path.join(ROOT, "assets"), exist_ok=True)
os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)
blob = b"".join(c.tobytes() for c in worker) + b"".join(c.tobytes() for c in soldier)
open(os.path.join(ROOT, "assets", "ants.bin"), "wb").write(blob)

anims, first = {}, 0
for f in frames:
    a = anims.setdefault(f["anim"], dict(first=first, count=0, fps=f["fps"]))
    a["count"] += 1
    first += 1
total = len(frames)
inc = ["; generated by tools/gen_ants.py -- do not edit", "",
       f"%define ANT_CELL_W {CW}", f"%define ANT_CELL_H {CH}", f"%define ANT_PIVOT_X {PX}", f"%define ANT_PIVOT_Y {PY}",
       f"%define ANT_FRAMES {total}", "%define ANT_BANKS 2", "%define BANK_WORKER 0", "%define BANK_SOLDIER 1", ""]
for n, a in anims.items():
    U = n.upper()
    inc += [f"%define ANIM_{U}_FIRST {a['first']}", f"%define ANIM_{U}_COUNT {a['count']}", f"%define ANIM_{U}_FPS {a['fps']}"]
open(os.path.join(ROOT, "assets", "ants.inc"), "w").write("\n".join(inc) + "\n")
json.dump(dict(cell=[CW, CH], pivot=[PX, PY], scale=SCALE, banks=["worker", "soldier"], animations=anims,
               palette_soldier=pal_s.tolist(), palette_worker=pal_w.tolist(), facing="right"),
          open(os.path.join(ROOT, "assets", "ants.json"), "w"), indent=1)

# ---- preview sheet ----------------------------------------------------------------------
Z = 3
cols = 8
rows_ = [(n, a) for n, a in anims.items()]
sheet = Image.new("RGBA", (cols * CW * Z + 140, len(rows_) * 2 * CH * Z + 4), (30, 40, 34, 255))
from PIL import ImageDraw
d = ImageDraw.Draw(sheet)
for r_i, (n, a) in enumerate(rows_):
    for bank, cs in enumerate((worker, soldier)):
        y = (r_i * 2 + bank) * CH * Z
        if bank == 0: d.text((4, y + 4), n, fill=(255, 255, 255, 255))
        for k in range(a["count"]):
            im = Image.fromarray(cs[a["first"] + k]).resize((CW * Z, CH * Z), Image.NEAREST)
            sheet.alpha_composite(im, (140 + k * CW * Z, y))
        # pivot tick on the first frame
sheet.save(os.path.join(ROOT, "docs", "ant_rig_preview.png"))
print(f"{total} frames, cell {CW}x{CH}, pivot ({PX},{PY}), {len(blob)} bytes; animations:",
      {n: (a['first'], a['count']) for n, a in anims.items()})
