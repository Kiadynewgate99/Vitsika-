#!/usr/bin/env python3
"""Consistency checks for the ant rig produced by tools/gen_ants.py."""
import json, os, re, sys
import numpy as np
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
rig = json.load(open(f"{root}/assets/ants.json"))
inc = dict(re.findall(r"%define (\w+) (\d+)", open(f"{root}/assets/ants.inc").read()))
cw, ch = rig["cell"]; px, py = rig["pivot"]
assert (int(inc["ANT_CELL_W"]), int(inc["ANT_CELL_H"])) == (cw, ch), "inc/json cell size differ"
n = int(inc["ANT_FRAMES"]); banks = int(inc["ANT_BANKS"])
blob = open(f"{root}/assets/ants.bin", "rb").read()
assert len(blob) == banks * n * cw * ch * 4, f"ants.bin size {len(blob)} != {banks*n*cw*ch*4}"
fr = np.frombuffer(blob, np.uint8).reshape(banks, n, ch, cw, 4)
exp = {"idle": 5, "walk": 8, "run": 7, "turn": 5, "attack": 6, "hurt": 4, "die": 4, "carry": 4, "special": 3}
nxt = 0
for name, cnt in exp.items():
    a = rig["animations"][name]
    assert a["count"] == cnt and a["first"] == nxt, f"{name}: {a}"
    assert int(inc[f"ANIM_{name.upper()}_FIRST"]) == nxt and int(inc[f"ANIM_{name.upper()}_COUNT"]) == cnt
    nxt += cnt
assert nxt == n
for b in range(banks):
    for f in range(n):
        al = fr[b, f, ..., 3]
        assert set(np.unique(al)) <= {0, 255}, "alpha must be binary"
        ys, xs = np.nonzero(al)
        assert len(ys) > 40, f"bank {b} frame {f} nearly empty"
        assert ys.max() <= py + 1, f"bank {b} frame {f}: feet below the pivot"
        assert xs.min() >= 1 and xs.max() <= cw - 2 and ys.min() >= 1, f"bank {b} frame {f} touches the cell edge"
        # horizontal anchor = centroid: must sit near the pivot column
        assert abs(xs.mean() - px) <= 4, f"bank {b} frame {f}: centroid {xs.mean():.1f} vs pivot {px}"
print(f"ok ant rig: {n} frames x {banks} banks, cell {cw}x{ch}, pivot ({px},{py}), binary alpha, anchored")
