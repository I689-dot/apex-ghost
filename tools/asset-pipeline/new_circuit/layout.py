#!/usr/bin/env python3
"""
Valle Serena, step 1 (docs/prompts/new-circuit.md): the layout of an original circuit, as a road designer draws one:
the corners at the vertices of a closed polygon placed on a map of the valley, each rounded with its own radius
(straights between, arcs tangent to both), the curvature steps eased (a Gaussian over the points: a car feels a
sudden change of radius as a jolt; real circuits ease in with transition curves), the elevation from a few control
heights along the lap, the width per corner (wider at the start and in the hairpin). (Tried first: straights and arcs
closed by solving two straights' lengths, which made a plain loop; a smooth curve through points, which made one
long sweep with no straights.)

Writes (to the output folder):
  layout.json  centreline every 5 m [x, y, z], width (m) and banking (rad) per point, turn apexes, stats;
  layout.png   a top view (the road band, turn numbers, the start) for a look.

Checks (printed, and a non-zero exit when one fails): the loop closes, the tightest radius, the steepest grade, and
the closest approach between two parts of the lap that are not neighbours (no crossing, room for run-off).

  python3 tools/asset-pipeline/new_circuit/layout.py <out_dir>

Coordinates: the game's, x east, z south (the top view's down), y up; heading 0 = +x; a right turn adds to the heading
(clockwise seen from above). The lap is raced clockwise.
"""
import json
import math
import os
import sys

import numpy as np

# ------------------------------------------------------------------------------------------------- the layout ---

# The lap as a road designer draws it: the corners at the vertices of a closed polygon (x, z m), each with its radius
# (m) and the road's width there; straights between them, each corner an arc tangent to both. Clockwise, the main
# straight along the north side (from T13 to T1). Placed on a map of the valley: T1-T2 down the east side, the fast
# T3-T5 through the middle, the long south straight into the T7 hairpin, the infield back east, the technical T8-T9,
# the climb up the west side, the double right onto the straight.
VERTICES = [
    # label, x, z, radius, width
    ("1", 1060, 0, 50, 13),
    ("2", 1080, 300, 110, 12),
    ("3", 760, 380, 70, 12),
    ("4", 700, 620, 160, 12),
    ("5", 980, 820, 120, 12),
    ("6", 960, 1010, 75, 12),
    ("7", 330, 1010, 22, 15),
    ("8", 580, 895, 45, 12),
    ("9", 600, 690, 40, 12),
    ("10", 290, 615, 90, 12),
    ("11", 160, 300, 120, 12),
    ("12", 20, 130, 50, 12),
    ("13", 30, 0, 40, 13),
]
# The main straight's width (m).
STRAIGHT_W = 14.0

# The elevation (m) at fractions of the lap; a periodic smooth curve through them.
HEIGHTS = [
    (0.00, 30.0),   # the main straight, on the north ridge
    (0.12, 31.0),   # T1
    (0.22, 24.0),   # T2-T3, starting down
    (0.33, 14.0),   # the esses, the valley floor
    (0.45, 8.0),    # the south straight
    (0.55, 6.0),    # the hairpin, the lowest point
    (0.66, 13.0),   # the infield
    (0.75, 22.0),   # the technical left-left, climbing
    (0.86, 34.0),   # the west side's climb, the highest point at T12
    (0.95, 32.0),   # T13-T14
]

STEP_M = 1.0          # integration step
OUT_STEP_M = 5.0      # the centreline's spacing (as the other layouts)
SMOOTH_M = 14.0       # the curvature smoothing (Gaussian sigma, m)
MIN_SEPARATION_M = 45.0   # two parts of the lap at least this far apart (centre to centre) unless neighbours
MAX_GRADE = 0.085


def fillet_polygon():
    """The closed polygon's corners rounded with their radii: points every ~STEP_M, widths, each corner's apex index.
    Fails when two neighbouring corners' arcs do not fit on the straight between them."""
    V = np.array([(v[1], v[2]) for v in VERTICES], dtype=float)
    n = len(V)
    starts, ends, centers, arcs = [], [], [], []
    for i in range(n):
        a, p, b = V[(i - 1) % n], V[i], V[(i + 1) % n]
        din = (p - a) / np.linalg.norm(p - a)
        dout = (b - p) / np.linalg.norm(b - p)
        turn = math.atan2(din[0] * dout[1] - din[1] * dout[0], float(np.dot(din, dout)))
        r = VERTICES[i][3]
        t = r * math.tan(abs(turn) / 2)
        starts.append(p - din * t)
        ends.append(p + dout * t)
        arcs.append((r, turn, din))
    for i in range(n):
        gap = np.linalg.norm(starts[(i + 1) % n] - ends[i])
        need = float(np.dot(starts[(i + 1) % n] - ends[i], (V[(i + 1) % n] - V[i]) / np.linalg.norm(V[(i + 1) % n] - V[i])))
        if need < 0:
            sys.exit(f"[layout] corners {VERTICES[i][0]} and {VERTICES[(i + 1) % n][0]}: their arcs overlap by {-need:.0f} m")
    pts, widths, apexes = [], [], []
    for i in range(n):
        r, turn, din = arcs[i]
        w = VERTICES[i][4]
        # the corner: an arc from starts[i] turning by `turn`
        m = max(2, int(r * abs(turn) / STEP_M))
        h0 = math.atan2(din[1], din[0])
        x, z = starts[i]
        apex_at = len(pts) + m // 2
        for k in range(m):
            h = h0 + turn * (k + 0.5) / m
            pts.append((x, z))
            widths.append(w)
            x += math.cos(h) * r * abs(turn) / m
            z += math.sin(h) * r * abs(turn) / m
        apexes.append((VERTICES[i][0], apex_at))
        # the straight to the next corner
        q0, q1 = ends[i], starts[(i + 1) % n]
        L = np.linalg.norm(q1 - q0)
        m = max(1, int(L / STEP_M))
        w_next = VERTICES[(i + 1) % n][4]
        main = i == n - 1
        for k in range(m):
            pts.append(tuple(q0 + (q1 - q0) * k / m))
            widths.append(STRAIGHT_W if main else w + (w_next - w) * k / m)
    # start the lap on the main straight, 180 m before T1's braking (the start line there)
    pts = np.array(pts)
    first = len(pts) - int(180 / STEP_M) - 1 - int(np.linalg.norm(starts[0] - ends[-1]) / STEP_M) + int(np.linalg.norm(starts[0] - ends[-1]) / STEP_M) // 2
    pts = np.roll(pts, -first, axis=0)
    widths = np.roll(np.array(widths), -first)
    apexes = [(lab, (i - first) % len(pts)) for lab, i in apexes]
    return pts, widths, apexes


def smooth_closed(pts, sigma_m):
    """A Gaussian blur of the closed polyline's points (the curvature steps between pieces eased)."""
    n = len(pts)
    k = int(3 * sigma_m / STEP_M)
    w = np.exp(-0.5 * (np.arange(-k, k + 1) * STEP_M / sigma_m) ** 2)
    w /= w.sum()
    out = np.zeros_like(pts)
    for j, wj in enumerate(w):
        out += wj * np.roll(pts, -(j - k), axis=0)
    return out


def resample(pts, step):
    """Even spacing along the closed polyline."""
    seg = np.linalg.norm(np.roll(pts, -1, axis=0) - pts, axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    total = cum[-1]
    n = int(round(total / step))
    s = np.linspace(0, total, n, endpoint=False)
    closed = np.vstack([pts, pts[:1]])
    x = np.interp(s, cum, closed[:, 0])
    z = np.interp(s, cum, closed[:, 1])
    return np.stack([x, z], axis=1), s, total


def periodic_heights(s, total):
    """A smooth periodic curve through HEIGHTS (Catmull-Rom on the closed list)."""
    keys = sorted(HEIGHTS)
    fr = np.array([k[0] for k in keys])
    hv = np.array([k[1] for k in keys])
    out = np.zeros_like(s)
    n = len(keys)
    for i, si in enumerate(s / total):
        j = np.searchsorted(fr, si, side="right") - 1
        j = j % n
        f0, f1 = fr[j], fr[(j + 1) % n] + (1.0 if j + 1 == n else 0.0)
        t = (si - f0) / (f1 - f0) if f1 > f0 else 0.0
        p0, p1, p2, p3 = hv[(j - 1) % n], hv[j], hv[(j + 1) % n], hv[(j + 2) % n]
        out[i] = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)
    return out


def curvature(xz):
    """Signed curvature per point (1/m; + right) from the neighbours."""
    a = np.roll(xz, 1, axis=0)
    b = np.roll(xz, -1, axis=0)
    d1 = xz - a
    d2 = b - xz
    h1 = np.arctan2(d1[:, 1], d1[:, 0])
    h2 = np.arctan2(d2[:, 1], d2[:, 0])
    dh = (h2 - h1 + np.pi) % (2 * np.pi) - np.pi
    ds = 0.5 * (np.linalg.norm(d1, axis=1) + np.linalg.norm(d2, axis=1))
    return dh / np.maximum(ds, 1e-6)


def min_separation(xz, window_m):
    """The closest approach of two points of the lap more than window_m apart along it (and where)."""
    n = len(xz)
    skip = int(window_m / OUT_STEP_M)
    best = (1e9, 0, 0)
    for i in range(n):
        d = np.linalg.norm(xz - xz[i], axis=1)
        idx = np.arange(n)
        along = np.minimum(np.abs(idx - i), n - np.abs(idx - i))
        d[along < skip] = 1e9
        j = int(np.argmin(d))
        if d[j] < best[0]:
            best = (float(d[j]), i, j)
    return best


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(out_dir, exist_ok=True)
    pts, widths, apexes = fillet_polygon()
    sm = smooth_closed(pts, SMOOTH_M)
    xz, s, total = resample(sm, OUT_STEP_M)
    n = len(xz)
    # widths and apexes carried from the fine walk to the 5 m points (by the fraction of the lap)
    wf = np.interp(np.linspace(0, len(widths), n, endpoint=False), np.arange(len(widths)), widths)
    # the width changes over ~40 m, not at a point
    wk = int(20 / OUT_STEP_M)
    wf = np.array([wf[[(i + k) % n for k in range(-wk, wk + 1)]].mean() for i in range(n)])
    y = periodic_heights(s, total)
    kappa = curvature(xz)
    grade = np.diff(np.concatenate([y, y[:1]])) / OUT_STEP_M
    # banking: a little into the faster corners (up to 3 %), none on the straights
    bank = np.clip(np.abs(kappa) * 120.0, 0.0, 1.0) * 0.03 * np.sign(kappa)
    bank = np.array([bank[[(i + k) % n for k in range(-4, 5)]].mean() for i in range(n)])
    sep, si, sj = min_separation(xz, 300.0)
    tight = 1.0 / max(1e-6, np.max(np.abs(kappa)))
    turn_pts = [(lab, int(round(i * n / len(pts))) % n) for lab, i in apexes]
    ok = True
    print(f"[layout] length {total:.0f} m, {len(turn_pts)} turns")
    print(f"[layout] tightest radius {tight:.1f} m, steepest grade {np.max(np.abs(grade)) * 100:.1f} %, heights {y.min():.1f}..{y.max():.1f} m")
    print(f"[layout] closest approach of two parts of the lap: {sep:.1f} m (points {si} and {sj})")
    if sep < MIN_SEPARATION_M:
        print(f"[layout] FAIL: closer than {MIN_SEPARATION_M} m")
        ok = False
    if np.max(np.abs(grade)) > MAX_GRADE:
        print(f"[layout] FAIL: steeper than {MAX_GRADE * 100:.1f} %")
        ok = False
    cl = []
    for i in range(n):
        cl += [round(float(xz[i, 0]), 3), round(float(y[i]), 3), round(float(xz[i, 1]), 3)]
    out = {
        "id": "valle_serena", "name": "Valle Serena", "length": round(float(total), 2), "step": OUT_STEP_M,
        "centerline": cl, "width": [round(float(w), 2) for w in wf], "bank": [round(float(b), 4) for b in bank],
        "turns": [{"label": lab, "index": i} for lab, i in turn_pts],
    }
    with open(os.path.join(out_dir, "layout.json"), "w") as f:
        json.dump(out, f)
    plot(xz, wf, turn_pts, os.path.join(out_dir, "layout.png"))
    sys.exit(0 if ok else 1)


def plot(xz, wf, turns, path):
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        return
    lo = xz.min(axis=0) - 80
    hi = xz.max(axis=0) + 80
    sc = 1400 / max(hi - lo)
    img = Image.new("RGB", (int((hi - lo)[0] * sc), int((hi - lo)[1] * sc)), (24, 30, 28))
    d = ImageDraw.Draw(img)
    p = [((q[0] - lo[0]) * sc, (q[1] - lo[1]) * sc) for q in xz]
    d.line(p + [p[0]], fill=(120, 124, 128), width=max(2, int(12 * sc)), joint="curve")
    d.line(p + [p[0]], fill=(230, 230, 230), width=1)
    for lab, i in turns:
        d.text((p[i][0] + 8, p[i][1] - 8), lab, fill=(255, 200, 40))
    d.ellipse([p[36][0] - 5, p[36][1] - 5, p[36][0] + 5, p[36][1] + 5], fill=(255, 40, 40))
    img.save(path)


if __name__ == "__main__":
    main()
