#!/usr/bin/env python3
"""Before / after pictures of the racing-line assist's drawn line, from the data (never a top view in the game).

  OUT=<dir> tools/godot/gd.sh tests/raceline_smooth_test.gd     (writes <dir>/<layout>.json)
  python3 -I tools/godot/raceline_display_plot.py <dir>           (writes <dir>/plot_<layout>.png)

Each picture: three top views 100 m across where the new line differs most from the old drawn line (red: the bots' line,
kinks eased), with the drivable band (grey) and the centreline (blue dots), and the new one (green: RacingLineFx.
display_line); below, the longest straight unrolled: the lap's distance along, the distance from the line's chord
across, forty times enlarged. Needs Pillow.
"""
import json, math, os, sys
from PIL import Image, ImageDraw

W, H = 1500, 980
CROP = 480


def turns(x, z):
    n = len(x)
    out = []
    for i in range(n):
        a, b = (i - 1) % n, (i + 1) % n
        h1 = math.atan2(z[i] - z[a], x[i] - x[a])
        h2 = math.atan2(z[b] - z[i], x[b] - x[i])
        out.append(math.degrees((h2 - h1 + math.pi) % (2 * math.pi) - math.pi))
    return out


def normals(cx, cz):
    n = len(cx)
    out = []
    for i in range(n):
        a, b = (i - 1) % n, (i + 1) % n
        tx, tz = cx[b] - cx[a], cz[b] - cz[a]
        l = math.hypot(tx, tz) or 1.0
        out.append((tz / l, -tx / l))
    return out


def plot(d, path):
    cx, cz, bx, bz, sx, sz = d["cx"], d["cz"], d["bx"], d["bz"], d["sx"], d["sz"]
    n = len(cx)
    nr = normals(cx, cz)
    # bx, bz: the old drawn line as the game drew it (the bots' line, kinks eased)
    tb = turns(bx, bz)
    # the places the new line differs most from the old (a kink, a narrowing of the band), then the roughest
    rough = [math.hypot(bx[i] - sx[i], bz[i] - sz[i]) for i in range(n)]
    picks = []
    for i in sorted(range(n), key=lambda i: -rough[i]):
        if all(min(abs(i - j), n - abs(i - j)) > 40 for j in picks):
            picks.append(i)
        if len(picks) == 3:
            break
    img = Image.new("RGB", (W, H), (18, 21, 25))
    dr = ImageDraw.Draw(img)
    dr.text((10, 6), f"{d['id']}: red the old drawn line, green the new; grey the drivable band, blue the centreline", fill=(225, 225, 225))
    for k, c in enumerate(picks):
        ox, oy = 10 + k * (CROP + 10), 24
        half = 50.0
        sc = CROP / (2 * half)
        sub = Image.new("RGB", (CROP, CROP), (18, 21, 25))
        ds = ImageDraw.Draw(sub)
        P = lambda x, z: ((x - cx[c]) * sc + CROP / 2, (z - cz[c]) * sc + CROP / 2)
        idx = [(c + j) % n for j in range(-25, 26)]
        if d.get("lo"):
            for e in ("lo", "hi"):
                ds.line([P(cx[i] + nr[i][0] * d[e][i], cz[i] + nr[i][1] * d[e][i]) for i in idx], fill=(105, 105, 105), width=2)
        for i in idx:
            x, y = P(cx[i], cz[i])
            ds.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(70, 80, 170))
        ds.line([P(bx[i], bz[i]) for i in idx], fill=(255, 70, 60), width=3)
        ds.line([P(sx[i], sz[i]) for i in idx], fill=(90, 255, 90), width=2)
        ds.rectangle([0, 0, CROP - 1, CROP - 1], outline=(60, 60, 60))
        ds.text((4, 4), f"point {c} ({d['cum'][c]:.0f} m), 100 m across", fill=(200, 200, 200))
        img.paste(sub, (ox, oy))
    # the longest straight (the centreline turning under 0.6 degrees a point), unrolled
    tc = turns(cx, cz)
    best, run, start, bstart = 0, 0, 0, 0
    for i in range(2 * n):
        if abs(tc[i % n]) < 0.6:
            if run == 0:
                start = i
            run += 1
            if run > best and run <= n:
                best, bstart = run, start
        else:
            run = 0
    cnt = min(best, 120)
    s0 = bstart + (best - cnt) // 2
    oy = 24 + CROP + 20
    hh = H - oy - 10
    panel = Image.new("RGB", (W - 20, hh), (18, 21, 25))
    pd = ImageDraw.Draw(panel)
    idx = [(s0 + j) % n for j in range(cnt)]
    # across: the distance from the line's chord over the straight (its first point to its last)
    ax, az = sx[idx[0]], sz[idx[0]]
    ux, uz = sx[idx[-1]] - ax, sz[idx[-1]] - az
    ul = math.hypot(ux, uz) or 1.0
    ux, uz = ux / ul, uz / ul
    off = lambda x, z: (x - ax) * uz - (z - az) * ux
    mid = 0.0
    ys = 40.0 * (W - 20) / (cnt * 5.0)  # forty times the along scale
    X = lambda j: j * (W - 21) / max(1, cnt - 1)
    Y = lambda v: hh / 2 - (v - mid) * ys
    if d.get("lo"):
        for e in ("lo", "hi"):
            pd.line([(X(j), Y(off(cx[i] + nr[i][0] * d[e][i], cz[i] + nr[i][1] * d[e][i]))) for j, i in enumerate(idx)], fill=(105, 105, 105), width=2)
    pd.line([(X(j), Y(off(bx[i], bz[i]))) for j, i in enumerate(idx)], fill=(255, 70, 60), width=2)
    pd.line([(X(j), Y(off(sx[i], sz[i]))) for j, i in enumerate(idx)], fill=(90, 255, 90), width=2)
    pd.text((4, 4), f"the longest straight unrolled: points {idx[0]}..{idx[-1]} ({cnt * 5} m along), the distance from the line's chord across x40 (1 m = {ys:.0f} px)", fill=(200, 200, 200))
    pd.rectangle([0, 0, W - 21, hh - 1], outline=(60, 60, 60))
    img.paste(panel, (10, oy))
    img.save(path)


def main():
    src = sys.argv[1]
    for f in sorted(os.listdir(src)):
        if f.endswith(".json"):
            d = json.load(open(os.path.join(src, f)))
            plot(d, os.path.join(src, "plot_" + f[:-5] + ".png"))
            print("plot_" + f[:-5] + ".png")


if __name__ == "__main__":
    main()
