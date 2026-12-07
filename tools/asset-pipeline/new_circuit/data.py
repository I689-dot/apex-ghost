#!/usr/bin/env python3
"""
Valle Serena, step 2 (docs/prompts/new-circuit.md): the layout (layout.py's layout.json) into what the app reads:

  godot/data/tracks/valle_serena.json   the layout's data as TrackData reads it (the other layouts' format): centreline,
                                        cumS, widths and limits, gates every ~35 m, sectors, the grid (20 boxes), start
                                        and finish lines, the pit lane along the main straight, bounds, collision;
  godot/data/tracks.json                its entry (added once, kept in place after);
  godot/assets/maps/valle_serena/collision.apxc
                                        a first collision: the road (banked), grass verges, the pit lane and the
                                        garages' wall (the boxes find it: PitLaneMonitor.measure_boxes). Step 3's
                                        geometry replaces it; until then the bots can lap it (ailap, tracktest).

Sides as the game's: left of travel = (tz, -tx) for a tangent (tx, tz) (TrackLimits); right = (-tz, tx).

  python3 tools/asset-pipeline/new_circuit/data.py <layout.json> [minLapMs]
"""
import gzip
import json
import math
import os
import struct
import sys

import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../.."))
ID = "valle_serena"
MAP_DIR = f"assets/maps/{ID}"
SURFACES = ["asphalt", "curb", "grass", "gravel", "sand", "wall"]

GATE_SPACING_M = 35.0
# a gate spans the road and this much past each edge (m): run-off still counts as on the lap
GATE_MARGIN_M = 14.0
# the track limits: the painted edge line (m past the asphalt's edge)
LIMIT_PAST_EDGE_M = 0.7
# the grid: 20 boxes, the first this far behind the start line, rows this far apart, staggered across
GRID_N = 20
GRID_FIRST_M = 12.0
GRID_ROW_M = 8.0
GRID_SIDE_M = 2.6
# the pit lane: on the right of the main straight (the lap's inside), its centre this far from the track's centre
PIT_OFFSET_M = 26.0
PIT_W = 11.0
PIT_LEAVE_M = 90.0       # the lane leaves (and rejoins) the track over this length
PIT_STEP_M = 2.5
PIT_BOXES = 20
PIT_BOX_M = 12.5
PIT_LIMIT_KMH = 60
# the garages' front wall, this far past the lane's centre (the boxes sit between it and the fast lane)
GARAGE_WALL_M = 9.0
VERGE_M = 30.0
SHOULDER_M = 3.0


def main():
    layout = json.load(open(sys.argv[1]))
    # the fastest plausible lap: ~0.65 of the bots' (ailap 1:30 at skill 0.97), as the other layouts
    min_lap_ms = int(sys.argv[2]) if len(sys.argv) > 2 else 58500
    cl = np.array(layout["centerline"], dtype=float).reshape(-1, 3)
    width = np.array(layout["width"], dtype=float)
    bank = np.array(layout["bank"], dtype=float)
    n = len(cl)
    nxt = np.roll(cl, -1, axis=0)
    seg = np.linalg.norm(nxt - cl, axis=1)
    cum = np.concatenate([[0.0], np.cumsum(seg)[:-1]])
    length = float(np.sum(seg))
    tan = np.roll(cl, -1, axis=0) - np.roll(cl, 1, axis=0)
    tan[:, 1] = 0
    tan /= np.linalg.norm(tan, axis=1)[:, None]
    left = np.stack([tan[:, 2], np.zeros(n), -tan[:, 0]], axis=1)
    right = -left
    half = width / 2.0

    def at_s(s):
        """The centreline point, tangent and index at lap distance s (wraps)."""
        s = s % length
        i = int(np.searchsorted(cum, s, side="right") - 1) % n
        f = (s - cum[i]) / max(1e-6, seg[i])
        p = cl[i] + (cl[(i + 1) % n] - cl[i]) * f
        return p, tan[i], i

    r3 = lambda v: [round(float(c), 3) for c in v]
    d3 = lambda t: [round(float(t[0]), 5), 0, round(float(t[2]), 5)]

    # gates: every ~35 m from the finish line (index 0)
    gates = []
    ng = int(length // GATE_SPACING_M)
    for g in range(ng):
        s = g * length / ng
        p, t, i = at_s(s)
        gates.append({"s": round(s, 3), "p": r3(p), "d": d3(t), "hw": round(float(half[i] + GATE_MARGIN_M), 2)})
    sector_gates = [ng // 3, 2 * ng // 3]
    p0, t0, _ = at_s(0.0)
    finish = {"p": r3(p0), "d": d3(t0), "hw": round(float(half[0]), 3)}
    start = {"p": r3(p0), "d": d3(t0), "hw": 8}
    # the grid: pole on the right (T1 is a right), rows back from the line
    grid = []
    for k in range(GRID_N):
        s = -(GRID_FIRST_M + k * GRID_ROW_M)
        p, t, i = at_s(s)
        side = GRID_SIDE_M if k % 2 == 0 else -GRID_SIDE_M
        q = p + right[i] * side
        grid.append({"p": r3(q), "yaw": round(math.atan2(t[0], t[2]), 5)})

    # the pit lane: leaves the main straight after T13, alongside it on the right, rejoins before T1's braking
    main_len = main_straight(cl, layout)
    entry_s = (-(main_len * 0.5) + 10.0) % length       # just after T13's exit (the straight's start)
    exit_s = (main_len * 0.5 - 140.0) % length          # well before T1's braking
    lane_len = (exit_s - entry_s) % length
    pts = []
    m = int(lane_len / PIT_STEP_M)
    for k in range(m + 1):
        s = entry_s + lane_len * k / m
        p, t, i = at_s(s)
        a = s - entry_s
        b = lane_len - a
        # out over PIT_LEAVE_M (smooth), across, back in over PIT_LEAVE_M
        u = min(1.0, a / PIT_LEAVE_M, b / PIT_LEAVE_M)
        off = (half[i] + 1.0) + (PIT_OFFSET_M - half[i] - 1.0) * (0.5 - 0.5 * math.cos(math.pi * u))
        pts.append(p + right[i] * off)
    pts = np.array(pts)
    plen = float(np.sum(np.linalg.norm(np.diff(pts, axis=0), axis=1)))
    mid = len(pts) // 2
    span = int(PIT_BOXES * PIT_BOX_M / PIT_STEP_M)
    box_from, box_to = mid - span // 2, mid + span // 2
    pit = {"points": [r3(q) for q in pts], "length": round(plen, 1), "entryS": round(entry_s, 1), "exitS": round(exit_s, 1),
           "boxFrom": box_from, "boxTo": box_to, "speedLimitKmh": PIT_LIMIT_KMH}

    lo = cl.min(axis=0) - 400
    hi = cl.max(axis=0) + 400
    track = {
        "version": 1, "id": ID, "name": layout["name"], "length": round(length, 2),
        "centerline": [round(float(v), 3) for v in cl.reshape(-1)],
        "cumS": [round(float(v), 3) for v in cum],
        "widthL": [round(float(h), 2) for h in half], "widthR": [round(float(h), 2) for h in half],
        "limitL": [round(float(h + LIMIT_PAST_EDGE_M), 2) for h in half], "limitR": [round(float(h + LIMIT_PAST_EDGE_M), 2) for h in half],
        "gates": gates, "sectorGates": sector_gates, "firstGate": 0, "minLapMs": min_lap_ms,
        "grid": grid, "startLine": start, "finishLine": finish,
        "bounds": {"min": r3(lo), "max": r3(hi)}, "lights": [], "pitLane": pit,
        "chunks": [], "files": {},
        "collision": {"file": f"{MAP_DIR}/collision.apxc", "surfaces": SURFACES},
    }
    out_track = os.path.join(ROOT, "godot/data/tracks", f"{ID}.json")
    json.dump(track, open(out_track, "w"))
    idx_path = os.path.join(ROOT, "godot/data/tracks.json")
    idx = json.load(open(idx_path))
    entry = {"id": ID, "name": layout["name"], "length": round(length, 2), "turns": len(layout["turns"]),
             "file": f"assets/tracks/{ID}.json", "default": False, "map": ID}
    idx["tracks"] = [e for e in idx["tracks"] if e.get("id") != ID] + [entry]
    json.dump(idx, open(idx_path, "w"), indent=1)

    # the first collision
    meshes = []
    # banked into the corner: bank > 0 in a right-hander raises the left (outer) edge (the first build had it the other
    # way round: off-camber corners)
    road_l = cl + left * half[:, None] + np.array([0, 1, 0]) * (half * np.tan(bank))[:, None]
    road_r = cl + right * half[:, None] - np.array([0, 1, 0]) * (half * np.tan(bank))[:, None]
    meshes.append((0, ribbon(road_l, road_r)))
    # an asphalt apron past each edge (beyond the painted limit line): a car a little wide keeps its grip, as on a modern
    # circuit; then the grass. (Without it the bots at 60 Hz went off and spun at T6 and T13: ailap 2 resets.)
    sh_l = road_l + left * SHOULDER_M
    sh_r = road_r + right * SHOULDER_M
    meshes.append((0, ribbon(sh_l, road_l)))
    meshes.append((0, ribbon(road_r, sh_r)))
    out_l = sh_l + left * VERGE_M
    out_r = sh_r + right * VERGE_M
    meshes.append((2, ribbon(out_l, sh_l)))
    meshes.append((2, ribbon(sh_r, out_r)))
    # the ground everywhere else (a car that runs wide lands on grass, not in the void): a coarse grid under the map at
    # the nearest centreline point's height, 0.4 m down (the verges and the road sit on it)
    meshes.append((2, ground_grid(cl, lo, hi)))
    # the pit lane's asphalt and the garages' wall beyond it
    pt = np.gradient(pts, axis=0)
    pt[:, 1] = 0
    pt /= np.linalg.norm(pt, axis=1)[:, None]
    pr = np.stack([-pt[:, 2], np.zeros(len(pts)), pt[:, 0]], axis=1)
    lift = np.array([0, 0.02, 0])
    meshes.append((0, ribbon(pts - pr * PIT_W / 2 + lift, pts + pr * PIT_W / 2 + lift, closed=False)))
    wall_base = pts[box_from - 8: box_to + 8] + pr[box_from - 8: box_to + 8] * GARAGE_WALL_M
    meshes.append((5, ribbon(wall_base, wall_base + np.array([0, 4.0, 0]), closed=False)))
    os.makedirs(os.path.join(ROOT, "godot", MAP_DIR), exist_ok=True)
    write_apxc(os.path.join(ROOT, "godot", MAP_DIR, "collision.apxc"), meshes)
    print(f"[data] {ID}: {length:.0f} m, {len(gates)} gates, sectors at {sector_gates}, grid {len(grid)}, pit lane {plen:.0f} m "
          f"(entry s {entry_s:.0f}, exit s {exit_s:.0f}, boxes {box_from}-{box_to}), main straight {main_len:.0f} m")


GROUND_CELL_M = 20.0


def ground_grid(cl, lo, hi):
    """A height grid over the map: each node at the nearest centreline point's height, 0.4 m down."""
    xs = np.arange(lo[0], hi[0] + GROUND_CELL_M, GROUND_CELL_M)
    zs = np.arange(lo[2], hi[2] + GROUND_CELL_M, GROUND_CELL_M)
    pos = []
    for z in zs:
        for x in xs:
            d = (cl[:, 0] - x) ** 2 + (cl[:, 2] - z) ** 2
            pos.append((x, cl[int(np.argmin(d)), 1] - 0.4, z))
    nx = len(xs)
    idx = []
    for j in range(len(zs) - 1):
        for i in range(nx - 1):
            a = j * nx + i
            idx += [a, a + 1, a + nx, a + nx, a + 1, a + nx + 1]
    return np.array(pos, dtype=np.float32), np.array(idx, dtype=np.int32)


def main_straight(cl, layout):
    """The main straight's length: the run of near-zero curvature through index 0."""
    xz = cl[:, [0, 2]]
    n = len(xz)
    a = np.roll(xz, 1, axis=0)
    b = np.roll(xz, -1, axis=0)
    h1 = np.arctan2(*(xz - a).T[::-1])
    h2 = np.arctan2(*(b - xz).T[::-1])
    k = np.abs((h2 - h1 + np.pi) % (2 * np.pi) - np.pi) / 5.0
    straight = k < 1.0 / 2000.0
    i0 = 0
    fwd = 0
    while straight[(i0 + fwd) % n] and fwd < n:
        fwd += 1
    back = 0
    while straight[(i0 - back) % n] and back < n:
        back += 1
    return (fwd + back) * 5.0


def ribbon(a, b, closed=True):
    """Two rows of points into triangles (a quad strip); closed joins the last pair to the first."""
    m = len(a)
    pos = np.vstack([a, b]).astype(np.float32)
    idx = []
    last = m if closed else m - 1
    for i in range(last):
        j = (i + 1) % m
        idx += [i, j, m + i, m + i, j, m + j]
    return pos, np.array(idx, dtype=np.int32)


def write_apxc(path, meshes):
    """The app's collision format (TrackCollision.read_file): gzip of "APXC", u32 version, u32 count, then per mesh
    u32 surface, u32 vertices, u32 indices, float32 xyz, int32 indices."""
    buf = bytearray(b"APXC") + struct.pack("<II", 1, len(meshes))
    for surface, (pos, idx) in meshes:
        buf += struct.pack("<III", surface, len(pos), len(idx))
        buf += pos.astype("<f4").tobytes()
        buf += idx.astype("<i4").tobytes()
    with open(path, "wb") as f:
        f.write(gzip.compress(bytes(buf)))


if __name__ == "__main__":
    main()
