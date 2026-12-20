#!/usr/bin/env python3
"""
Fits the bots' line again over stretches where a layout's centreline turns a corner in one or two points (a service
road joining a circuit: the Nürburgring's short link turns 83 degrees at one 7 m segment). raceline.ts moves the line
by offsets across the centreline in smooth steps, and at such a corner the offsets' directions fan out: it left the line
on the corner's outside point with a 5 m radius, which no car can turn at the speed the bots plan, and they ran wide.

Over each stretch: the offsets with the least curvature (and change of curvature), from where the old line was, the
car's centre keeping EDGE_IN (raceline.ts: to the outer edge of its tyres and 0.2 m) from the edge of the asphalt, read
from the collision file. `opt` gets that line, `alt` (the cautious drivers') one ALT_IN from the edge, `lo` / `hi` the
room there. The rest of the file stays as it is.

  python3 tools/sim/raceline_refit.py <track.json> <raceline.json> <out.json> --root godot 1700:1775 1785:1850
"""
import argparse
import gzip
import json
import struct
from itertools import product
from multiprocessing import Pool

import numpy as np

CELL = 0.25  # (m) the asphalt's map
EDGE_IN = 1.18  # (m) as raceline.ts: half the track, half a tyre, 0.2 m to spare
LINE_MARGIN = 0.6  # (m) as AiDriver.line_from_file, which keeps the line that much inside lo / hi
ALT_IN = 2.2  # (m) the cautious line's room to the edge
REACH = 4.0  # (m) how far the distance to the edge is worked out
PAD = 14.0  # (m) the map beyond the centreline
STEPS = 40000
SEG_MIN = 3.5  # (m) between two of the line's points: the bots' aim runs along the lap, and stood still where they met


def collision(path, surfaces):
    """The collision file's parts: (surface, triangles n x 3 x 3)."""
    raw = open(path, "rb").read()
    buf = gzip.decompress(raw) if raw[:2] == b"\x1f\x8b" else raw
    o = 12
    for _ in range(struct.unpack_from("<I", buf, 8)[0]):
        si, nv, ni = struct.unpack_from("<III", buf, o)
        o += 12
        pos = np.frombuffer(buf, "<f4", nv * 3, o).reshape(-1, 3)
        o += nv * 12
        idx = np.frombuffer(buf, "<i4", ni, o).reshape(-1, 3)
        o += ni * 4
        yield surfaces[si], pos[idx].astype(float)


class Ground:
    """The top surface round a stretch: height and whether it is road, per CELL, and the distance to the road's edge."""

    def __init__(self, parts, pts):
        self.x0, self.z0 = pts[:, 0].min() - PAD, pts[:, 2].min() - PAD
        self.w = int((pts[:, 0].max() + PAD - self.x0) / CELL)
        self.h = int((pts[:, 2].max() + PAD - self.z0) / CELL)
        x1, z1 = self.x0 + self.w * CELL, self.z0 + self.h * CELL
        y0, y1 = pts[:, 1].min() - 6, pts[:, 1].max() + 4
        self.top = np.full((self.h, self.w), -1e9)
        road = np.zeros((self.h, self.w), bool)
        for surface, tri in parts:
            if surface == "wall":
                continue
            lo, hi = tri.min(1), tri.max(1)
            near = (hi[:, 0] > self.x0) & (lo[:, 0] < x1) & (hi[:, 2] > self.z0) & (lo[:, 2] < z1) & (lo[:, 1] < y1) & (hi[:, 1] > y0)
            for a, b, c in tri[near]:
                self._fill(a, b, c, y1, road, surface in ("asphalt", "curb"))
        self.edge = np.where(road, REACH, 0.0)
        k = int(REACH / CELL)
        for dz, dx in product(range(-k, k + 1), repeat=2):
            r = np.hypot(dz, dx) * CELL
            if 0 < r < REACH:
                off = np.zeros_like(road)
                off[max(0, -dz) : self.h - max(0, dz), max(0, -dx) : self.w - max(0, dx)] = ~road[
                    max(0, dz) : self.h - max(0, -dz), max(0, dx) : self.w - max(0, -dx)
                ]
                self.edge[off & (self.edge > r)] = r

    def _fill(self, a, b, c, y1, road, is_road):
        ax, az, bx, bz, cx, cz = [v / CELL for v in (a[0] - self.x0, a[2] - self.z0, b[0] - self.x0, b[2] - self.z0, c[0] - self.x0, c[2] - self.z0)]
        i0, i1 = max(0, int(np.ceil(min(ax, bx, cx)))), min(self.w - 1, int(max(ax, bx, cx)))
        j0, j1 = max(0, int(np.ceil(min(az, bz, cz)))), min(self.h - 1, int(max(az, bz, cz)))
        det = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
        if i1 < i0 or j1 < j0 or abs(det) < 1e-9:
            return
        gx, gz = np.meshgrid(np.arange(i0, i1 + 1), np.arange(j0, j1 + 1))
        u = ((bz - cz) * (gx - cx) + (cx - bx) * (gz - cz)) / det
        v = ((cz - az) * (gx - cx) + (ax - cx) * (gz - cz)) / det
        y = u * a[1] + v * b[1] + (1 - u - v) * c[1]
        top = self.top[j0 : j1 + 1, i0 : i1 + 1]
        on = (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (y > top) & (y < y1)
        top[on] = y[on]
        road[j0 : j1 + 1, i0 : i1 + 1][on] = is_road

    def room(self, p):
        """Distance to the road's edge at points (x, z), 0 off it."""
        i = np.clip(((p[:, 0] - self.x0) / CELL).round().astype(int), 0, self.w - 1)
        j = np.clip(((p[:, 1] - self.z0) / CELL).round().astype(int), 0, self.h - 1)
        return self.edge[j, i]


def curvature(p):
    u, v, w = p[1:-1] - p[:-2], p[2:] - p[1:-1], p[2:] - p[:-2]
    return 2 * (u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]) / (np.linalg.norm(u, axis=1) * np.linalg.norm(v, axis=1) * np.linalg.norm(w, axis=1) + 1e-9)


def fit(job):
    """The offsets of the stretch's points (the first and last three held), by random smooth changes kept when better."""
    cl, nrm, off, ground, need, seed = job
    rng = np.random.default_rng(seed)
    idx = np.arange(len(off))
    f = np.array([0, 0.25, 0.5, 0.75])[None, :, None]

    def cost(o):
        p = cl + nrm * o[:, None]
        k = curvature(p)
        seg = np.linalg.norm(np.diff(p, axis=0), axis=1)
        dense = (p[:-1, None] * (1 - f) + p[1:, None] * f).reshape(-1, 2)
        short = np.maximum(0, need - ground.room(dense))
        return 100 * np.sum(k**2 * (seg[1:] + seg[:-1]) / 2) + 150 * np.sum(np.diff(k) ** 2) + 0.02 * seg.sum() + 30 * np.sum(short**2) + 2 * np.sum(np.maximum(0, SEG_MIN - seg) ** 2)

    best, size = cost(off), 1.5
    for step in range(STEPS):
        q = off + rng.normal() * size * np.exp(-(((idx - rng.integers(3, len(off) - 3)) / rng.choice([0.4, 1, 2, 4])) ** 2) / 2)
        q[:3], q[-3:] = off[:3], off[-3:]
        c = cost(q)
        if c < best:
            off, best = q, c
        if step % 4000 == 3999:
            size *= 0.6
    return best, off


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("track")
    ap.add_argument("line")
    ap.add_argument("out")
    ap.add_argument("stretches", nargs="+", help="from:to (lap metres)")
    ap.add_argument("--root", default="godot", help="where the track's asset paths start")
    ap.add_argument("--jobs", type=int, default=2)
    a = ap.parse_args()
    track, line = json.load(open(a.track)), json.load(open(a.line))
    c3 = np.array(track["centerline"]).reshape(-1, 3)
    cl, cum = c3[:, [0, 2]], np.array(track["cumS"])
    tan = np.roll(cl, -1, 0) - np.roll(cl, 1, 0)
    tan /= np.linalg.norm(tan, axis=1)[:, None]
    nrm = np.stack([tan[:, 1], -tan[:, 0]], 1)
    parts = list(collision(f"{a.root}/{track['collision']['file'].split('?')[0]}", track["collision"]["surfaces"]))
    lo, hi = np.array(line["lo"]) / 100, np.array(line["hi"]) / 100
    for stretch in a.stretches:
        s0, s1 = map(float, stretch.split(":"))
        i = np.where((cum >= s0) & (cum <= s1))[0]
        i = np.arange(i[0] - 3, i[-1] + 4)
        ground = Ground(parts, c3[i])
        # from the line as the game drives it: inside lo / hi by its margin
        m = np.minimum(LINE_MARGIN, (hi[i] - lo[i]) * 0.25)
        jobs = []
        for key, need in (("opt", EDGE_IN + LINE_MARGIN * 0.5), ("alt", ALT_IN)):
            start = np.clip(np.array(line[key])[i] / 100, lo[i] + m, hi[i] - m)
            jobs += [(cl[i], nrm[i], start, ground, need, seed) for seed in (1, 2)]
        with Pool(a.jobs) as pool:
            found = pool.map(fit, jobs)
        for key, start, two in (("opt", jobs[0][2], found[:2]), ("alt", jobs[2][2], found[2:])):
            best = min(two, key=lambda r: r[0])[1]
            k0, k1 = (np.abs(curvature(cl[i] + nrm[i] * o[:, None])).max() for o in (start, best))
            room = ground.room(cl[i] + nrm[i] * best[:, None]).min()
            print(f"{stretch} {key}: tightest radius {1 / k0:.1f} -> {1 / k1:.1f} m, {room:.2f} m from the edge at the least")
            for q, o in zip(i, best):
                line[key][q] = round(float(o) * 100)
                # the room round the line, so the game's own margin leaves it where it is
                line["lo"][q] = min(line["lo"][q], line[key][q] - round(LINE_MARGIN * 100))
                line["hi"][q] = max(line["hi"][q], line[key][q] + round(LINE_MARGIN * 100))
    json.dump(line, open(a.out, "w"), separators=(",", ":"))


if __name__ == "__main__":
    main()
