#!/usr/bin/env python3
"""What an area of the badge sheet (godot/tests/headlights_sheet.gd MODE=badges, cells of 560 x 315) shows: the
material, the separate piece's box in the car's frame and its place in the texture, for debrand-mesh.json (boxes) and
debrand.json (texture regions). Run it on the models as installed: a car rebuilt with other tyres stands higher.

    python3 tools/godot/badge-trace.py <car id> nose|tail <x0,y0,x1,y1> [nose|tail] [<x0,y0,x1,y1>] ..."""
import json, os, struct, sys
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'godot')
cid = sys.argv[1]
L = next(c for c in json.load(open(f'{ROOT}/data/cars.json'))['cars'] if c['id'] == cid)['dims']['length']
f = open(f'{ROOT}/assets/cars/{cid}/lod0.glb', 'rb'); f.read(12)
n, = struct.unpack('<I', f.read(4)); f.read(4); j = json.loads(f.read(n)); f.read(8); B = f.read()
T = {5126: 'f4', 5125: 'u4', 5123: 'u2', 5121: 'u1'}; K = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}


def acc(i):
    a = j['accessors'][i]; b = j['bufferViews'][a['bufferView']]; t = np.dtype(T[a['componentType']]); k = K[a['type']]
    o = b.get('byteOffset', 0) + a.get('byteOffset', 0); st = b.get('byteStride', t.itemsize * k)
    raw = np.frombuffer(B, np.uint8, st * (a['count'] - 1) + t.itemsize * k, o)
    v = np.lib.stride_tricks.as_strided(raw, (a['count'], t.itemsize * k), (st, 1)).copy().view(t).reshape(a['count'], k)
    return v / np.iinfo(t).max if a.get('normalized') else v


def mat(x):
    if 'matrix' in x: return np.array(x['matrix']).reshape(4, 4).T
    M = np.eye(4); q, w = np.array(x.get('rotation', [0, 0, 0, 1])[:3]), x.get('rotation', [0, 0, 0, 1])[3]
    Q = np.array([[0, -q[2], q[1]], [q[2], 0, -q[0]], [-q[1], q[0], 0]])
    M[:3, :3] = (np.eye(3) + 2 * w * Q + 2 * Q @ Q) @ np.diag(x.get('scale', [1, 1, 1])); M[:3, 3] = x.get('translation', [0, 0, 0])
    return M


V, U, M, C, base = [], [], [], [], 0


def walk(i, P):
    global base
    x = j['nodes'][i]; W = P @ mat(x)
    for p in j['meshes'][x['mesh']]['primitives'] if 'mesh' in x else []:
        v = acc(p['attributes']['POSITION']).astype(float) @ W[:3, :3].T + W[:3, 3]; idx = acc(p['indices']).astype(int).reshape(-1, 3)
        _, inv = np.unique(np.round(v, 4), axis=0, return_inverse=True); a = inv.ravel()[idx]; lab = np.arange(a.max() + 1)
        while True:  # the pieces: the smallest label spreads along the triangles
            new = lab.copy(); lo = lab[a].min(1)
            for k in range(3): np.minimum.at(new, a[:, k], lo)
            new = new[new]
            if (new == lab).all(): break
            lab = new
        V.append(v[idx]); U.append(acc(p['attributes']['TEXCOORD_0'])[idx].astype(float) if 'TEXCOORD_0' in p['attributes'] else np.zeros((len(idx), 3, 2)))
        M.extend([j['materials'][p['material']]['name']] * len(idx)); C.append(lab[a[:, 0]] + base); base += len(lab)
    for c in x.get('children', []): walk(c, W)


for s in j['scenes'][0]['nodes']: walk(s, np.eye(4))
V, U, C = np.concatenate(V), np.concatenate(U), np.concatenate(C)
t = np.tan(np.radians(15))  # the studio camera: 30 degrees across
for arg in sys.argv[2:]:
    if arg in ('nose', 'tail'): s = 1 if arg == 'nose' else -1; continue
    x0, y0, x1, y1 = map(float, arg.split(','))
    cam = np.array([0, 1.05, s * (L / 2 + 1.6)]); d0 = np.array([0, .5, s * L * .4]) - cam; d0 /= np.linalg.norm(d0)
    r = np.cross(d0, [0, 1, 0]); r /= np.linalg.norm(r); u = np.cross(r, d0); q = V - cam; z = q @ d0
    X = 280 + 280 * (q @ r) / (z * t); Y = 157.5 - 280 * (q @ u) / (z * t)
    I = np.where((z > .1).all(1) & (X.max(1) >= x0) & (X.min(1) <= x1) & (Y.max(1) >= y0) & (Y.min(1) <= y1))[0]
    A = V[I, 0]; e1 = V[I, 1] - A; e2 = V[I, 2] - A; hits = {}
    for py in np.linspace(y0, y1, 11):
        for px in np.linspace(x0, x1, 31):
            d = d0 + r * (px - 280) / 280 * t + u * (157.5 - py) / 280 * t
            h = np.cross(d, e2); de = (e1 * h).sum(1); ok = np.abs(de) > 1e-13; iv = 1 / np.where(ok, de, 1)
            S = cam - A; b = (S * h).sum(1) * iv; k = np.cross(S, e1); c = (k @ d) * iv; D = (e2 * k).sum(1) * iv
            ok &= (b >= 0) & (c >= 0) & (b + c <= 1) & (D > .1)
            for o in np.where(ok)[0][np.argsort(D[ok])][:2]:
                g = I[o]; hits.setdefault((M[g], C[g]), []).append(U[g, 0] * (1 - b[o] - c[o]) + U[g, 1] * b[o] + U[g, 2] * c[o])
    print('--', 'nose' if s > 0 else 'tail', arg)
    for (m, c), w in sorted(hits.items(), key=lambda e: -len(e[1])):
        k = C == c; lo, hi = V[k].min((0, 1)), V[k].max((0, 1)); w = np.array(w)
        if len(w) > 60 or (hi - lo).max() < .6:
            print(f'{len(w):4d} hits  {m}  {k.sum()} triangles  box {np.r_[lo, hi].round(3).tolist()}  texture {np.r_[w.min(0), w.max(0)].round(3).tolist()}')
