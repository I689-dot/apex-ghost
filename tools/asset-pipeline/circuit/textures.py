"""A circuit's textures made ready for build_render.py (its textures folder): the download's full-size ones, and over them
what the circuit's config ("textures") asks for, from the model's own images:

 - "keyPaint": [names]: a photo of painted asphalt becomes its paint alone (the asphalt see-through), to lie over the
   game's scanned asphalt (prep "underlay"): kept whole, its own photo made brown stretches in a grey road (Suzuka's
   start straight and pit lane);
 - "fill": {name: "#hex"}: a texture that is black where it is see-through (Assetto Corsa's shader coloured it) laid over
   that colour (Interlagos's buildings and service roads came out black).

   python3 -I tools/asset-pipeline/circuit/textures.py <config.json> <model images dir> <download textures dir> <out dir>
"""
import json, os, sys
import numpy as np
from PIL import Image

cfg, imgs, full, out = sys.argv[1:5]
T = json.load(open(cfg)).get("textures", {})
os.makedirs(out, exist_ok=True)
for f in os.listdir(out):
    os.remove(os.path.join(out, f))
for f in os.listdir(full):
    os.symlink(os.path.abspath(os.path.join(full, f)), os.path.join(out, f))


def put(name, a):
    p = os.path.join(out, name + ".png")
    if os.path.lexists(p):
        os.remove(p)
    Image.fromarray(np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8), "RGBA").save(p)


for name in T.get("keyPaint", []):
    a = np.asarray(Image.open(os.path.join(imgs, name + ".png")).convert("RGBA")).astype(np.float32) / 255
    v = a[..., :3].max(-1)
    sat = (v - a[..., :3].min(-1)) / np.maximum(v, 0.01)
    k = np.clip(np.maximum((v - 0.60) / 0.12, ((sat - 0.42) / 0.15) * (v > 0.3)), 0, 1)
    # the asphalt's texels take the paint's mean colour: the mipmaps blend no grey into the lines' edges
    c = (a[..., :3] * k[..., None]).sum((0, 1)) / max(k.sum(), 1)
    put(name, np.concatenate([np.where(k[..., None] > 0.02, a[..., :3], c), k[..., None]], -1))
    print("[textures] paint of", name, "%.1f %%" % (100 * (k > 0.5).mean()))
for name, hexc in T.get("fill", {}).items():
    a = np.asarray(Image.open(os.path.join(imgs, name + ".png")).convert("RGBA")).astype(np.float32) / 255
    c = np.array([int(hexc[i:i + 2], 16) for i in (1, 3, 5)], np.float32) / 255
    put(name, np.concatenate([a[..., :3] * a[..., 3:] + c * (1 - a[..., 3:]), np.ones_like(a[..., 3:])], -1))
    print("[textures] filled", name)
