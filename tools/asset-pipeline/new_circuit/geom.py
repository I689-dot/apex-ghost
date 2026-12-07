"""
Valle Serena, the geometry (docs/prompts/new-circuit.md, step 3): every piece of the circuit as a mesh part (name, the
chunk kind it goes in, its material, its collision surface or None, positions, triangle indices, uvs), from the layout
and the layout's data. Pure numpy: data.py writes the collision from these parts, blender_build.py the render files,
so what the car drives on is what the eye sees.

Materials are named for what TrackScene, GrassShells and Crowd look for (asph*, curb*, lines*, grass*, gravel*,
terrain_fill*, grail*, walls_new*, pits*, openstand*, building*, pine*).
"""
import math

import numpy as np

# widths (m) past the road's edge
SHOULDER_M = 3.0         # the asphalt apron past the painted limit line
VERGE_M = 26.0           # the mown grass from the apron to the barrier
BARRIER_M = SHOULDER_M + VERGE_M
LINE_W = 0.14            # the painted edge lines
KERB_W = 1.1             # a kerb across
KERB_H = 0.05
KERB_CURVE = 1.0 / 160.0  # kerbs where the centreline turns tighter than this (radius m)
GRAVEL_W = 18.0          # a gravel trap's width out from the apron
TERRAIN_CELL = 16.0
TERRAIN_MARGIN = 520.0   # the terrain past the lap's box
PIT_W = 11.0
GARAGE_WALL_M = 9.0      # the garages' front, past the pit lane's centre
GARAGE_DEPTH = 18.0
GARAGE_H = 6.0
PIT_WALL_H = 1.1


class Part:
    def __init__(self, name, kind, material, surface, pos, idx, uv=None):
        self.name = name
        self.kind = kind
        self.material = material
        self.surface = surface
        self.pos = np.asarray(pos, dtype=np.float32)
        self.idx = np.asarray(idx, dtype=np.int32)
        self.uv = np.asarray(uv, dtype=np.float32) if uv is not None else np.zeros((len(self.pos), 2), dtype=np.float32)


def frames(cl):
    """Per centreline point: the unit tangent (xz), left (tz, -tx), cumulative s."""
    n = len(cl)
    tan = np.roll(cl, -1, axis=0) - np.roll(cl, 1, axis=0)
    tan[:, 1] = 0
    tan /= np.linalg.norm(tan, axis=1)[:, None]
    left = np.stack([tan[:, 2], np.zeros(n), -tan[:, 0]], axis=1)
    seg = np.linalg.norm(np.roll(cl, -1, axis=0) - cl, axis=1)
    cum = np.concatenate([[0.0], np.cumsum(seg)[:-1]])
    return tan, left, cum, float(seg.sum())


def strip(a, b, ua, ub, v, closed=True):
    """A quad strip between point rows a and b (uvs: u per row, v along)."""
    m = len(a)
    pos = np.vstack([a, b])
    uv = np.vstack([np.stack([np.full(m, ua), v], axis=1), np.stack([np.full(m, ub), v], axis=1)])
    idx = []
    last = m if closed else m - 1
    for i in range(last):
        j = (i + 1) % m
        idx += [i, m + i, j, j, m + i, m + j]
    return pos, np.array(idx), uv


ROAD_ACROSS = [-1.0, -0.5, 0.0, 0.5, 1.0]   # RoadWear.ACROSS: right edge (-1) to left edge (+1)


def road_grid(cl, left, half, bank, cum):
    n = len(cl)
    m = len(ROAD_ACROSS)
    up = np.array([0.0, 1.0, 0.0])
    pos = np.zeros((n * m, 3))
    uv = np.zeros((n * m, 2))
    for k, f in enumerate(ROAD_ACROSS):
        w = half * f
        pos[k::m] = cl + left * w[:, None] + up * (w * np.tan(bank))[:, None]
        uv[k::m, 0] = w / 4.0
        uv[k::m, 1] = cum / 4.0
    idx = []
    for i in range(n):
        j = (i + 1) % n
        for k in range(m - 1):
            a = i * m + k
            b = j * m + k
            idx += [a, b, a + 1, a + 1, b, b + 1]
    return pos, np.array(idx), uv


def curvature(cl):
    xz = cl[:, [0, 2]]
    a = np.roll(xz, 1, axis=0)
    b = np.roll(xz, -1, axis=0)
    h1 = np.arctan2((xz - a)[:, 1], (xz - a)[:, 0])
    h2 = np.arctan2((b - xz)[:, 1], (b - xz)[:, 0])
    return ((h2 - h1 + np.pi) % (2 * np.pi) - np.pi) / 5.0


def runs(mask):
    """Index runs [i0, i1] (inclusive, wrapping) where mask is true."""
    n = len(mask)
    if mask.all():
        return [(0, n - 1)]
    start = int(np.argmin(mask))
    out, cur = [], None
    for k in range(n):
        i = (start + k) % n
        if mask[i] and cur is None:
            cur = i
        if not mask[i] and cur is not None:
            out.append((cur, (i - 1) % n))
            cur = None
    if cur is not None:
        out.append((cur, (start - 1) % n))
    return out


def run_idx(r, n):
    i0, i1 = r
    return [(i0 + k) % n for k in range(((i1 - i0) % n) + 1)]


def build_parts(layout, track):
    cl = np.array(track["centerline"], dtype=float).reshape(-1, 3)
    n = len(cl)
    half = np.array(track["widthL"], dtype=float)
    bank = np.array(layout["bank"], dtype=float)
    tan, left, cum, length = frames(cl)
    right = -left
    up = np.array([0.0, 1.0, 0.0])
    lift = (half * np.tan(bank))[:, None] * up
    road_l = cl + left * half[:, None] + lift
    road_r = cl + right * half[:, None] - lift
    v = cum / 4.0
    parts = []
    # the road: one strip, u across in metres / 8 (the asphalt's detail texture)
    # the road as RoadWear builds its decal: five columns from the right edge to the left at every lap point, each quad
    # split the same way, so the wear (sampled from this surface, 2.5 cm up) lies exactly over it. With two columns
    # the banking's twist made the triangles differ by centimetres and the decal lost the depth test in the distance:
    # lighter blocks across the road. u across and v along in metres / 4 (the texture's square).
    pos, idx, uv = road_grid(cl, left, half, bank, cum)
    parts.append(Part("road", "track", "asph_valle", "asphalt", pos, idx, uv))
    # the aprons past each edge
    sh_l = road_l + left * SHOULDER_M
    sh_r = road_r + right * SHOULDER_M
    for nm, a, b in (("apron_l", sh_l, road_l), ("apron_r", road_r, sh_r)):
        pos, idx, uv = strip(a, b, 0.0, SHOULDER_M / 4.0, v)
        parts.append(Part(nm, "track", "asph_valle_apron", "asphalt", pos, idx, uv))
    # the painted edge lines, a hair above the road
    for nm, edge, side in (("line_l", road_l, left), ("line_r", road_r, right)):
        a = edge - side * LINE_W + up * 0.012
        b = edge + up * 0.012
        pos, idx, uv = strip(a, b, 0.0, 1.0, v)
        parts.append(Part(nm, "track", "lines_white", None, pos, idx, uv))
    # the start / finish line across the road at s = 0, and the grid's boxes
    t0, l0 = tan[0], left[0]
    for nm, s_off, w in (("finish_line", 0.0, 1.0),):
        c = cl[0] + t0 * s_off + up * 0.013
        quad = [c + l0 * half[0], c - l0 * half[0], c - l0 * half[0] + t0 * w, c + l0 * half[0] + t0 * w]
        parts.append(Part(nm, "track", "lines_white", None, quad, [0, 1, 2, 0, 2, 3], [(0, 0), (1, 0), (1, 1), (0, 1)]))
    for k, g in enumerate(track["grid"]):
        p = np.array(g["p"], dtype=float) + up * 0.013
        yaw = g["yaw"]
        f = np.array([math.sin(yaw), 0, math.cos(yaw)])
        s = np.array([f[2], 0, -f[0]])
        # a box's front line and its two sides (an open box, as painted)
        pieces = [(p + f * 2.4 - s * 1.2, p + f * 2.4 + s * 1.2, 0.15), ]
        for a, b, w in pieces:
            d = (b - a) / np.linalg.norm(b - a)
            o = np.cross(d, up) * w
            parts.append(Part(f"grid_{k}", "track", "lines_white", None, [a, b, b + o, a + o], [0, 1, 2, 0, 2, 3], [(0, 0), (1, 0), (1, 1), (0, 1)]))
    # kerbs: on the inside through each corner and on the outside at its exit, over the apron's first metre
    kappa = curvature(cl)
    ks = np.array([kappa[[(i + k) % n for k in range(-3, 4)]].mean() for i in range(n)])
    kerb_parts = []
    for r in runs(np.abs(ks) > KERB_CURVE):
        ids = run_idx(r, n)
        if len(ids) < 3:
            continue
        sign = np.sign(ks[ids[len(ids) // 2]])
        # inside: right side for a right-hander (sign > 0)
        inside_right = sign > 0
        exit_ids = [(ids[-1] + k) % n for k in range(1, max(4, len(ids) // 2))]
        for which, seg_ids in (("in", ids), ("out", exit_ids)):
            on_right = inside_right if which == "in" else not inside_right
            idl = np.array(seg_ids)
            edge = (road_r if on_right else road_l)[idl]
            side = (right if on_right else left)[idl]
            a = edge + up * KERB_H * 0.5
            b = edge + side * KERB_W + up * 0.004
            m = len(idl)
            pos = np.vstack([edge + up * 0.004, a, b])
            uv = np.vstack([np.stack([np.zeros(m), cum[idl] / 2.0], 1), np.stack([np.full(m, 0.2), cum[idl] / 2.0], 1), np.stack([np.ones(m), cum[idl] / 2.0], 1)])
            idx = []
            for i in range(m - 1):
                for (r0, r1) in ((0, 1), (1, 2)):
                    p0, p1 = r0 * m + i, r1 * m + i
                    idx += [p0, p1, p0 + 1, p0 + 1, p1, p1 + 1] if not on_right else [p0, p0 + 1, p1, p0 + 1, p1 + 1, p1]
            kerb_parts.append(Part(f"kerb_{which}_{r[0]}", "track", "curb_valle", "curb", pos, idx, uv))
    parts += kerb_parts
    # grass verges from the apron to the barrier; gravel instead on the outside of the slow corners (T1, the hairpin...)
    gravel = np.zeros(n, dtype=bool)
    slow = np.abs(ks) > 1.0 / 70.0
    for r in runs(slow):
        ids = run_idx(r, n)
        ext = [(ids[0] + k) % n for k in range(-2, len(ids) + 10)]
        gravel[ext] = True
    for side_name, sh, side in (("l", sh_l, left), ("r", sh_r, right)):
        out = sh + side * VERGE_M
        # the outside of a corner: left for a right-hander
        out_side = (ks > 0) if side_name == "l" else (ks < 0)
        g_mask = gravel & out_side
        mid = sh + side * GRAVEL_W
        # grass everywhere at the outer band; the inner band grass or gravel
        pos, idx, uv = strip(mid, out, 0.0, (VERGE_M - GRAVEL_W) / 6.0, v) if side_name == "r" else strip(out, mid, 0.0, (VERGE_M - GRAVEL_W) / 6.0, v)
        parts.append(Part(f"verge_out_{side_name}", "terrain", "grass_valle", "grass", pos, idx, uv))
        for mat, surf, mask in (("grass_valle", "grass", ~g_mask), ("gravel_valle", "gravel", g_mask)):
            for r in runs(mask):
                ids = run_idx(r, n)
                if len(ids) < 2:
                    continue
                ids = ids + [(ids[-1] + 1) % n]
                ia = np.array(ids)
                a, b = (sh[ia], mid[ia]) if side_name == "r" else (mid[ia], sh[ia])
                if surf == "gravel":
                    a = a + up * 0.03
                    b = b + up * 0.03
                # gravel at 1.5 m a tile (at 6 m its pebbles looked like cobbles); grass at 6 m (GroundDetail re-maps the lawn)
                tile = 1.5 if surf == "gravel" else 6.0
                pos, idx, uv = strip(a, b, 0.0, GRAVEL_W / tile, cum[ia] / tile, closed=False)
                parts.append(Part(f"verge_{surf}_{side_name}_{r[0]}", "terrain", mat, surf, pos, idx, uv))
    # armco barriers past the verges (not across the pit lane's side of the main straight, nor its entry and exit)
    pit = track["pitLane"]
    entry_s, exit_s = pit["entryS"], pit["exitS"]
    in_pit = np.array([((s - entry_s) % length) < ((exit_s - entry_s) % length) + 60.0 or ((entry_s - s) % length) < 60.0 for s in cum])
    slow_out = {"l": gravel & (ks > 0), "r": gravel & (ks < 0)}
    for side_name, sh, side in (("l", sh_l, left), ("r", sh_r, right)):
        base = sh + side * VERGE_M
        mask = np.ones(n, dtype=bool) if side_name == "l" else ~in_pit
        for r in runs(mask):
            ids = run_idx(r, n)
            if len(ids) < 2:
                continue
            ia = np.array(ids)
            parts += armco(f"{side_name}_{r[0]}", base[ia], side[ia], cum[ia], side_name == "l")
        # ad banners above the rail along the straights (a board every 20 m, the four in turn)
        straight = np.abs(ks) < 1.0 / 1500.0
        for r in runs(straight & mask):
            ids = run_idx(r, n)
            if len(ids) * 5.0 < 150.0:
                continue
            ia = np.array(ids)
            parts += banners(f"{side_name}_{r[0]}", base[ia] + side[ia] * 0.25, cum[ia], side_name == "l")
        # tyre walls in front of the armco there (the armco stays behind them)
        for r in runs(slow_out[side_name]):
            ids = run_idx(r, n)
            if len(ids) < 3:
                continue
            ia = np.array(ids)
            parts += tyre_wall(f"{side_name}_{r[0]}", base[ia] - side[ia] * 0.9, side[ia], cum[ia])
        # catch fences behind the armco where the cars arrive fastest at the barrier (the slow corners' gravel)
        for r in runs(slow_out[side_name]):
            ids = run_idx(r, n)
            if len(ids) < 3:
                continue
            ia = np.array(ids)
            parts += catch_fence(f"{side_name}_{r[0]}", base[ia] + side[ia] * 1.2, side[ia], cum[ia], side_name == "l")
    # the pit lane: asphalt, the pit wall between it and the track, the garages beyond
    pts = np.array(pit["points"], dtype=float)
    pt = np.gradient(pts, axis=0)
    pt[:, 1] = 0
    pt /= np.linalg.norm(pt, axis=1)[:, None]
    pr = np.stack([-pt[:, 2], np.zeros(len(pts)), pt[:, 0]], axis=1)
    pv = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]) / 4.0
    pos, idx, uv = strip(pts - pr * PIT_W / 2 + up * 0.02, pts + pr * PIT_W / 2 + up * 0.02, 0.0, PIT_W / 4.0, pv, closed=False)
    parts.append(Part("pit_lane", "track", "pits_asphalt", "asphalt", pos, idx, uv))
    b0, b1 = pit["boxFrom"], pit["boxTo"]
    # the pit wall: along the lane's track side where the lane runs alongside (past the leave-in and leave-out curves)
    k0, k1 = 40, len(pts) - 40
    wall = pts[k0:k1] - pr[k0:k1] * (PIT_W / 2 + 0.6)
    pos, idx, uv = strip(wall, wall + up * PIT_WALL_H, 0.0, 1.0, pv[k0:k1], closed=False)
    parts.append(Part("pit_wall", "scenery", "walls_new_concrete", "wall", pos, idx, uv))
    top = wall + up * PIT_WALL_H
    pos, idx, uv = strip(top, top - pr[k0:k1] * 0.5, 0.0, 1.0, pv[k0:k1], closed=False)
    parts.append(Part("pit_wall_top", "scenery", "walls_new_concrete", None, pos, idx, uv))
    # the lane's markings: a solid line along its track side where it leaves and rejoins the track, the limiter lines
    # across it
    leave = int(90.0 / 2.5)
    for nm, sl in (("pit_line_in", slice(0, leave)), ("pit_line_out", slice(len(pts) - leave, len(pts)))):
        e = pts[sl] - pr[sl] * (PIT_W / 2 - 0.1) + up * 0.035
        pos, idx, uv = strip(e, e + pr[sl] * 0.25, 0.0, 1.0, pv[sl], closed=False)
        parts.append(Part(nm, "track", "lines_white", None, pos, idx, uv))
    for nm, k in (("pit_limiter_in", leave + 4), ("pit_limiter_out", len(pts) - leave - 4)):
        c = pts[k] + up * 0.035
        f = np.array([pt[k, 0], 0.0, pt[k, 2]])
        quad = [c - pr[k] * PIT_W / 2, c + pr[k] * PIT_W / 2, c + pr[k] * PIT_W / 2 + f * 0.4, c - pr[k] * PIT_W / 2 + f * 0.4]
        parts.append(Part(nm, "track", "lines_white", None, quad, [0, 2, 1, 0, 3, 2], [(0, 0), (1, 0), (1, 1), (0, 1)]))
    # the garages: a long building with its front at GARAGE_WALL_M (the boxes find it), 20 bays
    g0, g1 = b0 - 8, b1 + 8
    front = pts[g0:g1] + pr[g0:g1] * GARAGE_WALL_M
    back = front + pr[g0:g1] * GARAGE_DEPTH
    gv = pv[g0:g1]
    pos, idx, uv = strip(front, front + up * GARAGE_H, 0.0, 1.0, gv / 3.125, closed=False)
    parts.append(Part("garage_front", "scenery", "building_garages", "wall", pos, idx, uv))
    pos, idx, uv = strip(front + up * GARAGE_H, back + up * GARAGE_H, 0.0, 1.0, gv, closed=False)
    parts.append(Part("garage_roof", "scenery", "paddock_roof_valle", None, pos, idx, uv))
    pos, idx, uv = strip(back + up * GARAGE_H, back, 0.0, 1.0, gv, closed=False)
    parts.append(Part("garage_back", "scenery", "building_walls", None, pos, idx, uv))
    # the hospitality floor above the garages, set back 3 m, glazed towards the track; a roof lip over the doors
    f2 = front + pr[g0:g1] * 3.0 + up * GARAGE_H
    b2 = back + up * GARAGE_H
    pos, idx, uv = strip(f2, f2 + up * 3.4, 0.0, 1.0, gv / 2.0, closed=False)
    parts.append(Part("garage_glass", "scenery", "building_glass_valle", None, pos, idx, uv))
    pos, idx, uv = strip(f2 + up * 3.4, b2 + up * 3.4, 0.0, 1.0, gv, closed=False)
    parts.append(Part("garage_roof2", "scenery", "paddock_roof_valle", None, pos, idx, uv))
    pos, idx, uv = strip(b2 + up * 3.4, b2, 0.0, 1.0, gv, closed=False)
    parts.append(Part("garage_back2", "scenery", "building_walls", None, pos, idx, uv))
    lip = front + up * (GARAGE_H - 0.1)
    pos, idx, uv = strip(lip - pr[g0:g1] * 1.6, lip, 0.0, 1.0, gv, closed=False)
    parts.append(Part("garage_lip", "scenery", "paddock_roof_valle", None, pos, idx, uv))
    # grandstands (the crowd sits on their stepped faces): opposite the pits, outside T1, outside the hairpin
    stands = []
    turns = {t["label"]: t["index"] for t in layout["turns"]}
    stands.append(stand_at(cl, left, tan, cum, length, 0.0, 160.0, "l", sh_l, 6.0))
    stands.append(stand_at(cl, left, tan, cum, length, cum[turns["1"]] - 70.0, 90.0, "l", sh_l, 34.0))
    stands.append(stand_at(cl, left, tan, cum, length, cum[turns["7"]] - 20.0, 70.0, "l", sh_l, 34.0))
    for k, (pos, idx, uv, wall_pos, wall_idx) in enumerate(stands):
        parts.append(Part(f"stand_{k}", "scenery", "openstand_seats", None, pos, idx, uv))
        front = pos[: len(pos) // 2] - np.array([0, 0, 0])
        fl = np.gradient(front, axis=0)
        fl[:, 1] = 0
        fl /= np.maximum(np.linalg.norm(fl, axis=1)[:, None], 1e-6)
        fside = np.stack([fl[:, 2], np.zeros(len(fl)), -fl[:, 0]], axis=1)
        fcum = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(front, axis=0), axis=1))])
        parts += catch_fence(f"stand_{k}", front - fside * 2.0, fside, fcum, True)
        parts.append(Part(f"stand_back_{k}", "scenery", "building_stand", "wall", wall_pos, wall_idx))
    # the start lights under the gantry's banner (the gantry: props(), at the finish line facing the cars coming): a
    # panel, five red lamps over five green (TrackScene.set_start_lights switches the red_lights / green_lights
    # materials' emission)
    f0 = np.array([tan[0, 0], 0.0, tan[0, 2]])
    r0 = -left[0]
    pc = cl[0] - f0 * 0.95 + up * 7.6
    pos, idx, uv = box(pc, f0, r0, 4.2, 0.2, 1.3)
    parts.append(Part("start_panel", "scenery", "details_black_panel", None, pos, idx, uv))
    for row, mat in ((0, "green_lights_valle"), (1, "red_lights_valle")):
        for k in range(5):
            q = pc - f0 * 0.12 + r0 * ((k - 2) * 0.78) + up * (0.25 + row * 0.62)
            quad = [q - r0 * 0.22, q + r0 * 0.22, q + r0 * 0.22 + up * 0.44, q - r0 * 0.22 + up * 0.44]
            parts.append(Part(f"start_lamp_{row}_{k}", "scenery", mat, None, quad, [0, 1, 2, 0, 2, 3], [(0, 0), (1, 0), (1, 1), (0, 1)]))
    # braking markers (300 / 200 / 100 m to the turn-in) before the heaviest stops, outside the turn
    for lab in ("1", "7", "12"):
        apex = turns[lab]
        sign = np.sign(ks[apex])
        side_v = left if sign > 0 else right      # the outside of a right-hander is the left
        edge = sh_l if sign > 0 else sh_r
        turn_in = cum[apex] - 45.0
        for dist in (300, 200, 100):
            i = int(np.searchsorted(cum, (turn_in - dist) % length, side="right") - 1) % n
            c = edge[i] + side_v[i] * 5.0
            parts += sign_board(f"board_{lab}_{dist}", c, tan[i], f"signs_board_{dist}")
    # marshal posts every ~500 m, outside the barrier on the left (or the right where the pit lane is not)
    for k, s_ in enumerate(np.arange(250.0, length, 500.0)):
        i = int(np.searchsorted(cum, s_, side="right") - 1) % n
        side_v, edge = (left, sh_l) if k % 2 == 0 or in_pit[i] else (right, sh_r)
        c = edge[i] + side_v[i] * (VERGE_M + 4.0)
        parts += marshal_post(f"marshal_{k}", c, tan[i], side_v[i])
    # corner numbers outside each apex
    for t in layout["turns"]:
        apex = t["index"]
        outer_left = ks[apex] >= 0
        side_v, edge = (left, sh_l) if outer_left else (right, sh_r)
        parts += sign_board(f"corner_{t['label']}", edge[apex] + side_v[apex] * 4.0, tan[apex], f"signs_corner_{t['label']}")
    # spectator tents behind the T1 and hairpin stands, a spectator bank outside the esses (T5)
    for lab, s0 in (("1", cum[turns["1"]] - 70.0), ("7", cum[turns["7"]] - 20.0)):
        for k in range(6):
            i = int(np.searchsorted(cum, (s0 + k * 13.0) % length, side="right") - 1) % n
            parts += tent(f"tent_{lab}_{k}", sh_l[i] + left[i] * (VERGE_M + 34.0 + 22.0), tan[i], left[i])
    apex5 = turns["5"]
    bank_side, bank_edge = (left, sh_l) if ks[apex5] >= 0 else (right, sh_r)
    ids = [(apex5 + k) % n for k in range(-8, 9)]
    ia = np.array(ids)
    near = bank_edge[ia] + bank_side[ia] * (VERGE_M + 8.0)
    far = near + bank_side[ia] * 14.0 + up * 7.0
    pos, idx, uv = strip(near, far, 0.0, 1.0, cum[ia] / 4.0, closed=False) if ks[apex5] >= 0 else strip(far, near, 0.0, 1.0, cum[ia] / 4.0, closed=False)
    parts.append(Part("spectator_bank", "scenery", "openstand_bank", None, pos, idx, uv))
    # a footbridge over the back straight, its towers beyond the aprons, ads on both faces
    i = turns["10"] + int(0.45 * ((turns["11"] - turns["10"]) % n))
    parts += footbridge(cl[i % n], tan[i % n], left[i % n], float(half[i % n]))
    # the terrain: the valley's slopes past the barriers (the road's height near the lap, hills further out)
    parts.append(terrain(cl, sh_l, sh_r, left))
    # trees: card trees (crossed fins round a shared axis) on the slopes, never within 60 m of the lap
    parts.append(trees(cl))
    return parts


ARMCO_LO, ARMCO_HI = 0.45, 0.78     # the W-beam rail (m above the ground)
ARMCO_POST_M = 4.0
FENCE_H = 3.6


def armco(tag, base, side, cum, flip):
    """A galvanised W-beam rail on posts every ARMCO_POST_M (the rail a wall for the cars, the posts only for the eye)."""
    up = np.array([0.0, 1.0, 0.0])
    out = []
    lo, hi = base + up * ARMCO_LO, base + up * ARMCO_HI
    pos, idx, uv = strip(lo, hi, 0.0, 1.0, cum / 4.0, closed=False) if flip else strip(hi, lo, 0.0, 1.0, cum / 4.0, closed=False)
    out.append(Part(f"armco_{tag}", "scenery", "grail_armco", "wall", pos, idx, uv))
    # a second, darker strip behind the rail's middle: its W profile's shadow, seen from the track
    mid = base + up * ((ARMCO_LO + ARMCO_HI) / 2) + side * 0.06
    pos, idx, uv = strip(mid - up * 0.05, mid + up * 0.05, 0.0, 1.0, cum / 4.0, closed=False)
    out.append(Part(f"armco_groove_{tag}", "scenery", "grail_armco_dark", None, pos, idx, uv))
    pos, idx, uv = [], [], []
    last = -1e9
    for k in range(len(base)):
        if cum[k] - last < ARMCO_POST_M:
            continue
        last = cum[k]
        p = base[k] + side[k] * 0.18
        t = np.cross(up, side[k])
        q = [p - t * 0.06, p + t * 0.06, p + t * 0.06 + side[k] * 0.12, p - t * 0.06 + side[k] * 0.12]
        b0 = len(pos)
        pos += q + [x + up * (ARMCO_HI + 0.05) for x in q]
        uv += [(0, 0)] * 8
        for a_, b_ in ((0, 1), (1, 2), (2, 3), (3, 0)):
            idx += [b0 + a_, b0 + b_, b0 + 4 + b_, b0 + a_, b0 + 4 + b_, b0 + 4 + a_]
    if pos:
        out.append(Part(f"armco_posts_{tag}", "scenery", "galvanized_posts", None, pos, idx, uv))
    return out


def box(c, fwd, right, w, d, h, y0=0.0):
    """An axis box on the ground at c: w across (right), d along (fwd), h tall."""
    up = np.array([0.0, 1.0, 0.0])
    o = c + up * y0
    corners = [o + right * sx * w / 2 + fwd * sz * d / 2 for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    pos = corners + [p + up * h for p in corners]
    idx = []
    for a, b in ((0, 1), (1, 2), (2, 3), (3, 0)):
        idx += [a, b, 4 + b, a, 4 + b, 4 + a]
    idx += [4, 5, 6, 4, 6, 7]
    uv = [(0, 0), (1, 0), (1, 0), (0, 0), (0, 1), (1, 1), (1, 1), (0, 1)]
    return pos, idx, uv


def sign_board(tag, c, tan_i, material):
    """A braking marker: a 1.4 m board on a post, facing the cars coming."""
    up = np.array([0.0, 1.0, 0.0])
    fwd = np.array([tan_i[0], 0.0, tan_i[2]])
    right = np.array([-fwd[2], 0.0, fwd[0]])
    out = []
    pos, idx, uv = box(c, fwd, right, 0.1, 0.1, 1.4)
    out.append(Part(f"{tag}_post", "scenery", "galvanized_posts", None, pos, idx, uv))
    # the board's face towards the oncoming cars (-fwd), 1.4 m square from 1.3 m up
    q = c - fwd * 0.06 + up * 1.3
    face = [q - right * 0.7, q + right * 0.7, q + right * 0.7 + up * 1.4, q - right * 0.7 + up * 1.4]
    out.append(Part(f"{tag}_face", "scenery", material, None, face, [0, 1, 2, 0, 2, 3], [(0, 0), (1, 0), (1, 1), (0, 1)]))
    return out


def marshal_post(tag, c, tan_i, side_v):
    """A marshal's cabin (2 x 2 x 2.4 m, orange and white) with its roof and a flag pole."""
    fwd = np.array([tan_i[0], 0.0, tan_i[2]])
    right = np.array([-fwd[2], 0.0, fwd[0]])
    out = []
    pos, idx, uv = box(c, fwd, right, 2.0, 2.0, 2.4)
    out.append(Part(f"{tag}_cabin", "scenery", "marshal_post_valle", None, pos, idx, uv))
    pos, idx, uv = box(c, fwd, right, 2.5, 2.5, 0.15, 2.4)
    out.append(Part(f"{tag}_roof", "scenery", "paddock_roof_valle", None, pos, idx, uv))
    pole = c - side_v * 1.2 + fwd * 1.2
    pos, idx, uv = box(pole, fwd, right, 0.06, 0.06, 4.5)
    out.append(Part(f"{tag}_pole", "scenery", "galvanized_posts", None, pos, idx, uv))
    up = np.array([0.0, 1.0, 0.0])
    q = pole + up * 3.8
    flag = [q, q + fwd * 0.9, q + fwd * 0.9 + up * 0.6, q + up * 0.6]
    out.append(Part(f"{tag}_flag", "scenery", "marshal_flag_green", None, flag, [0, 1, 2, 0, 2, 3], [(0, 0), (1, 0), (1, 1), (0, 1)]))
    return out


def tent(tag, c, tan_i, left_i):
    """A white marquee: 4 x 4 m, 2.2 m walls, a pyramid roof to 4 m."""
    fwd = np.array([tan_i[0], 0.0, tan_i[2]])
    up = np.array([0.0, 1.0, 0.0])
    pos, idx, uv = box(c, fwd, left_i, 4.0, 4.0, 2.2)
    out = [Part(f"{tag}_walls", "scenery", "tent_valle", None, pos, idx, uv)]
    corners = [c + left_i * sx * 2.1 + fwd * sz * 2.1 + up * 2.2 for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    apex = c + up * 4.0
    rpos = corners + [apex]
    ridx = []
    for a_ in range(4):
        ridx += [a_, (a_ + 1) % 4, 4]
    out.append(Part(f"{tag}_roof", "scenery", "tent_valle", None, rpos, ridx, [(0, 0), (1, 0), (1, 1), (0, 1), (0.5, 0.5)]))
    return out


def footbridge(c, tan_i, left_i, half_i):
    """A footbridge across the track: two towers past the aprons (walls for the cars), a deck 7.5 m up with ad panels
    on both faces."""
    up = np.array([0.0, 1.0, 0.0])
    fwd = np.array([tan_i[0], 0.0, tan_i[2]])
    out = []
    reach = half_i + SHOULDER_M + 8.0
    for k, sgn in enumerate((1, -1)):
        t = c + left_i * sgn * reach
        pos, idx, uv = box(t, fwd, left_i, 3.0, 4.0, 10.0)
        out.append(Part(f"bridge_tower_{k}", "scenery", "walls_new_concrete", "wall", pos, idx, uv))
    span = 2 * reach
    pos, idx, uv = box(c, fwd, left_i, span, 3.0, 1.4, 7.5)
    out.append(Part("bridge_deck", "scenery", "building_walls", None, pos, idx, uv))
    # ad panels on the deck's two long faces (towards the cars both ways)
    for k, (sgn, ad) in enumerate(((-1, "ad_board_gridcorsa"), (1, "ad_board_valle"))):
        q = c + fwd * sgn * 1.55 + up * 7.55
        a = q - left_i * span / 2
        b = q + left_i * span / 2
        # read left to right from the side it faces (left_i is the viewer's left when facing -fwd: the cars coming)
        face = [b, a, a + up * 1.3, b + up * 1.3] if sgn < 0 else [a, b, b + up * 1.3, a + up * 1.3]
        tiles = span / 2.6   # the board is 2:1, 1.3 m tall
        out.append(Part(f"bridge_ad_{k}", "scenery", ad, None, face, [0, 1, 2, 0, 2, 3], [(0, 0), (tiles, 0), (tiles, 1), (0, 1)]))
    # a railing on top
    pos, idx, uv = box(c + up * 8.9, fwd, left_i, span, 3.0, 1.0)
    out.append(Part("bridge_rail", "scenery", "fence_valle", None, pos, idx, uv))
    return out


BANNER_LO, BANNER_HI = 0.95, 1.85
BANNER_ADS = ["ad_board_gridcorsa", "ad_board_valle", "ad_board_late_apex", "ad_board_grip"]


def banners(tag, base, cum, flip):
    """Ad boards on a band above the armco, 20 m each, the four boards in turn (2:1 boards: one tile per 1.8 m)."""
    up = np.array([0.0, 1.0, 0.0])
    out = []
    seg = 4   # points a board: 4 x 5 m
    for b in range(0, len(base) - 1, seg):
        ia = slice(b, min(b + seg + 1, len(base)))
        lo, hi = base[ia] + up * BANNER_LO, base[ia] + up * BANNER_HI
        v = (cum[ia] - cum[b]) / ((BANNER_HI - BANNER_LO) * 2.0)
        # read left to right from the track: the left side's boards face right (towards the road)
        a_, b_ = (hi, lo) if flip else (lo, hi)
        m = len(lo)
        pos = np.vstack([a_, b_])
        uv = np.vstack([np.stack([v, np.full(m, 0.0 if flip else 1.0)], 1), np.stack([v, np.full(m, 1.0 if flip else 0.0)], 1)])
        idx = []
        for i in range(m - 1):
            idx += [i, m + i, i + 1, i + 1, m + i, m + i + 1]
        out.append(Part(f"banner_{tag}_{b}", "scenery", BANNER_ADS[(b // seg) % 4], None, pos, idx, uv))
    return out


TYRE_R = 0.32
TYRE_STACK_H = 0.78   # three tyres


def tyre_wall(tag, base, side, cum):
    """Stacks of three tyres side by side (six-sided prisms, the tyres in the texture), their front face a wall."""
    up = np.array([0.0, 1.0, 0.0])
    pos, idx, uv = [], [], []
    last = -1e9
    for k in range(len(base)):
        # stacks every tyre's width along the polyline (the points are 5 m apart: fill between them)
        k2 = min(k + 1, len(base) - 1)
        seg = base[k2] - base[k]
        L = float(np.linalg.norm(seg))
        steps = max(1, int(L / (2 * TYRE_R)))
        for q in range(steps):
            c = base[k] + seg * (q / steps)
            b0 = len(pos)
            for a in range(6):
                ang = a * math.pi / 3
                d = np.array([math.cos(ang), 0, math.sin(ang)]) * TYRE_R
                pos += [c + d, c + d + up * TYRE_STACK_H]
                uv += [(a / 6.0, 0.0), (a / 6.0, 1.0)]
            for a in range(6):
                i0, i1 = b0 + 2 * a, b0 + 2 * ((a + 1) % 6)
                idx += [i0, i1, i0 + 1, i1, i1 + 1, i0 + 1]
            top = len(pos)
            pos.append(c + up * TYRE_STACK_H)
            uv.append((0.5, 0.95))
            for a in range(6):
                idx += [b0 + 2 * a + 1, b0 + 2 * ((a + 1) % 6) + 1, top]
        if k2 == k:
            break
    out = [Part(f"tyres_{tag}", "scenery", "tyrewall_valle", None, pos, idx, uv)]
    # the wall the cars meet: the stacks' front
    front = base - side * TYRE_R
    wpos, widx, wuv = strip(front, front + up * TYRE_STACK_H, 0.0, 1.0, cum / 4.0, closed=False)
    out.append(Part(f"tyres_wall_{tag}", "scenery", "collision_only", "wall", wpos, widx, wuv))
    return out


def catch_fence(tag, base, side, cum, flip):
    """A tall wire catch fence (alpha-masked mesh texture, one tile a metre) on posts every 4 m."""
    up = np.array([0.0, 1.0, 0.0])
    top = base + up * FENCE_H
    pos, idx, uv = strip(base, top, 0.0, FENCE_H, cum, closed=False)
    out = [Part(f"fence_{tag}", "scenery", "fence_valle", None, pos, idx, uv)]
    ppos, pidx = [], []
    last = -1e9
    for k in range(len(base)):
        if cum[k] - last < 4.0:
            continue
        last = cum[k]
        t = np.cross(up, side[k])
        p = base[k]
        q = [p - t * 0.05 - side[k] * 0.05, p + t * 0.05 - side[k] * 0.05, p + t * 0.05 + side[k] * 0.05, p - t * 0.05 + side[k] * 0.05]
        b0 = len(ppos)
        ppos += q + [x + up * (FENCE_H + 0.2) for x in q]
        for a_, b_ in ((0, 1), (1, 2), (2, 3), (3, 0)):
            pidx += [b0 + a_, b0 + b_, b0 + 4 + b_, b0 + a_, b0 + 4 + b_, b0 + 4 + a_]
    if ppos:
        out.append(Part(f"fence_posts_{tag}", "scenery", "galvanized_posts", None, ppos, pidx, np.zeros((len(ppos), 2))))
    return out


def stand_at(cl, left, tan, cum, length, s0, span, side_name, sh, gap):
    """Seating facing the track (a sloped face, rows in its texture), from lap metre s0 over span m, gap m past the
    verge's edge on the left side, and its back wall."""
    n = len(cl)
    ids = [i for i in range(n) if ((cum[i] - s0) % length) < span]
    ids.sort(key=lambda i: (cum[i] - s0) % length)
    ia = np.array(ids)
    rows = 12
    rise, depth = 0.55, 0.85
    base = sh[ia] + left[ia] * (VERGE_M + gap)
    m = len(ia)
    # one sloped face (the rows are the texture's): the crowd sits on faces sloped up away from the track
    # (Crowd.seats_on_stands: 0.2 < normal.y < 0.92; a stepped riser and tread are neither)
    top = base + left[ia] * (rows * depth) + np.array([0, rows * rise, 0])
    pos = list(base) + list(top)
    uv = [(cum[i] / 4.0, 0.0) for i in ia] + [(cum[i] / 4.0, float(rows)) for i in ia]
    idx = []
    for i in range(m - 1):
        idx += [i, i + 1, m + i, i + 1, m + i + 1, m + i]
    # the back wall (collision: nobody drives into the stands)
    back = base + left[ia] * (rows * depth)
    wpos = list(back) + list(back + np.array([0, rows * rise + 2.0, 0]))
    widx = []
    for i in range(m - 1):
        widx += [i, i + 1, m + i, i + 1, m + i + 1, m + i]
    return np.array(pos), np.array(idx), np.array(uv), np.array(wpos), np.array(widx)


def terrain(cl, sh_l, sh_r, left):
    """A height grid over the map: under the verges the road's height (a little below), rising into the valley's slopes
    past the barriers (a few smooth hills); never above the road within the barriers."""
    lo = cl.min(axis=0) - TERRAIN_MARGIN
    hi = cl.max(axis=0) + TERRAIN_MARGIN
    xs = np.arange(lo[0], hi[0] + TERRAIN_CELL, TERRAIN_CELL)
    zs = np.arange(lo[2], hi[2] + TERRAIN_CELL, TERRAIN_CELL)
    X, Z = np.meshgrid(xs, zs)
    P = np.stack([X.ravel(), Z.ravel()], axis=1)
    Y = terrain_height(cl, P)
    pos = np.stack([P[:, 0], Y, P[:, 1]], axis=1)
    nx = len(xs)
    idx = []
    for j in range(len(zs) - 1):
        for i in range(nx - 1):
            a = j * nx + i
            idx += [a, a + nx, a + 1, a + 1, a + nx, a + nx + 1]
    # the lawn photo the verges wear (GroundDetail.use_spa_lawn: world space, 5.5 m a tile) at the same scale; named
    # top2_* (GroundDetail: ground, no mowing stripes, no close detail; TrackScene: not a lawn for the grass shells):
    # as terrain_fill it was mown lawn to the horizon, its stripes and shells shifting tone as the car went by
    uv = np.stack([P[:, 0] / 5.5, P[:, 1] / 5.5], axis=1)
    return Part("terrain", "terrain", "top2_valle_meadow", "grass", pos, idx, uv)


def terrain_height(cl, P):
    """The ground's height at points P (N x 2: x, z): the nearest lap point's height a little down within the barriers,
    rising into the valley's hills (a few broad bumps and a bowl) past them."""
    pts = cl[:, [0, 2]]
    H = np.zeros(len(P))
    D = np.zeros(len(P))
    for k in range(0, len(P), 4000):
        q = P[k:k + 4000]
        d2 = ((q[:, None, :] - pts[None, :, :]) ** 2).sum(axis=2)
        j = d2.argmin(axis=1)
        H[k:k + 4000] = cl[j, 1]
        D[k:k + 4000] = np.sqrt(d2[np.arange(len(q)), j])
    cx, cz = pts.mean(axis=0)
    hill = (22.0 * np.sin(P[:, 0] / 310.0 + 0.7) * np.cos(P[:, 1] / 270.0 - 0.4) + 18.0 * np.sin((P[:, 0] + P[:, 1]) / 520.0)
            + 0.00004 * ((P[:, 0] - cx) ** 2 + (P[:, 1] - cz) ** 2))
    rise = np.clip((D - (BARRIER_M + 12.0)) / 160.0, 0.0, 1.0)
    rise = rise * rise * (3 - 2 * rise)
    # under the road, aprons and verges (their own meshes) well down: the 16 m grid's triangles blend heights from
    # different lap points and poked through the banked road's low edge (grey teeth along the road from above); back up
    # to just under the verge's outer edge behind the barrier
    under = np.clip((D - (BARRIER_M - 1.0)) / 4.0, 0.0, 1.0)
    return H - 1.2 + 1.15 * under + rise * np.maximum(hill, -4.0)


def trees(cl):
    """Card trees (each four fins round its own axis: one connected piece, as TrackScene.extract_card_trees reads
    them), scattered on the slopes in clumps; heights 9-22 m; pines (material pine_*) on the higher ground."""
    rng = np.random.default_rng(20261207)
    lo = cl.min(axis=0) - 380
    hi = cl.max(axis=0) + 380
    pts = cl[:, [0, 2]]
    pos, idx, uv = [], [], []
    centres = rng.uniform([lo[0], lo[2]], [hi[0], hi[2]], size=(140, 2))
    # a sparse treeline 80-140 m from the lap all round (the valley's edge), as single trees and pairs
    tan_, left_, cum_, L_ = frames(cl)
    for i in range(0, len(cl), 6):
        for sgn in (1, -1):
            if rng.random() < 0.55:
                d_ = rng.uniform(80, 140)
                q = cl[i, [0, 2]] + left_[i, [0, 2]] * sgn * d_
                centres = np.vstack([centres, q])
    for c in centres:
        for _ in range(rng.integers(12, 40)):
            p = c + rng.normal(0, 38, 2)
            d = np.sqrt(((pts - p) ** 2).sum(axis=1)).min()
            if d < 60.0:
                continue
            h = rng.uniform(9, 22)
            r = h * 0.28
            y = float(terrain_height(cl, np.array([p]))[0]) - 0.3
            base = len(pos)
            pos += [(p[0], y, p[1]), (p[0], y + h, p[1])]
            uv += [(0.5, 1), (0.5, 0)]
            for a in range(4):
                ang = a * math.pi / 2 + rng.uniform(0, 0.5)
                ox, oz = math.cos(ang) * r, math.sin(ang) * r
                k = len(pos)
                pos += [(p[0] + ox, y, p[1] + oz), (p[0] + ox, y + h, p[1] + oz)]
                uv += [(1, 1), (1, 0)]
                idx += [base, k, base + 1, base + 1, k, k + 1]
    return Part("trees", "trees", "pine_cards", None, np.array(pos), np.array(idx), np.array(uv))


# ---------------------------------------------------------------------------------------------- props (models) ---

# Sketchfab models (CC BY; credits in godot/assets_credits.md), in RESOURCES/SKETCHFAB/<uid>/model.glb (git-ignored):
# blender_build.py places them where props() says, their real brands' ads replaced by ads.py's boards.
PROP_MODELS = {
    "gantry": {"uid": "ecb35b3e5b424f9dbf54174e6c5907de", "width": 26.0,
               "ads": {"Ad_1": "ad_gridcorsa", "Ad_2": "ad_late_apex"}},
    "ad_tower": {"uid": "f5da73b8050a4e7d9fce53b6171ccbc7", "height": 9.0,
                 "ads": {"lambert2SG": "ad_valle", "lambert3SG": "ad_grip", "lambert4SG": "ad_gridcorsa"}},
    "floodlight": {"uid": "920292e13f6445db8c66cd62cdf13755", "height": 11.0, "ads": {}},
    "control_tower": {"uid": "a9c07d507e504adc85cf5c5dbdbcf597", "height": 18.0, "ads": {}},
}


def props(layout, track):
    """Where the models stand: [(kind, position (game x, y, z), facing (game x, z: where the model's front looks))]."""
    cl = np.array(track["centerline"], dtype=float).reshape(-1, 3)
    n = len(cl)
    half = np.array(track["widthL"], dtype=float)
    tan, left, cum, length = frames(cl)
    out = []
    # the start gantry over the finish line, its banner towards the cars coming
    out.append(("gantry", cl[0], -tan[0, [0, 2]]))

    def at(s, off):
        i = int(np.searchsorted(cum, s % length, side="right") - 1) % n
        return cl[i] + left[i] * off, i

    # ad towers along the main straight's outside (the north side, left of travel) and past T1 and the hairpin
    turns = {t["label"]: t["index"] for t in layout["turns"]}
    spots = [length - 380, length - 140, 120, 360]
    spots += [cum[turns["1"]] - 10, cum[turns["7"]] - 15, cum[turns["12"]]]
    for s_ in spots:
        p, i = at(s_, float(half[0]) + BARRIER_M + 14.0)
        out.append(("ad_tower", p, -left[i, [0, 2]]))
    # floodlights behind the garages and along the main straight's outside
    pit = track["pitLane"]
    pts = np.array(pit["points"], dtype=float)
    pt = np.gradient(pts, axis=0)
    pt[:, 1] = 0
    pt /= np.linalg.norm(pt, axis=1)[:, None]
    pr = np.stack([-pt[:, 2], np.zeros(len(pts)), pt[:, 0]], axis=1)
    # race control at the garages' end nearer the line, behind them
    kt = max(0, pit["boxFrom"] - 22)
    out.append(("control_tower", pts[kt] + pr[kt] * (GARAGE_WALL_M + GARAGE_DEPTH * 0.5), -pr[kt, [0, 2]]))
    for k in range(pit["boxFrom"] - 8, pit["boxTo"] + 9, 24):
        out.append(("floodlight", pts[k] + pr[k] * (GARAGE_WALL_M + GARAGE_DEPTH + 4.0), -pr[k, [0, 2]]))
    for s_ in (length - 260, length - 20, 240):
        p, i = at(s_, float(half[0]) + BARRIER_M + 6.0)
        out.append(("floodlight", p, -left[i, [0, 2]]))
    return out
