"""
Valle Serena, step 3 (docs/prompts/new-circuit.md): geom.py's parts into the circuit's render files, in Blender:

  godot/assets/maps/valle_serena/map_<kind>.glb   one node per 200 m cell and kind ("chunk_<kind>_<i>_<j>", i and j
                                                   with "m" for minus, as the other maps), a material per surface;
  godot/assets/maps/valle_serena/chunks.json      each chunk's name, kind, centre and radius (data.py puts them in the
                                                   layout's "chunks" and "files").

Materials take the game's own textures (asphalt, concrete, lawn, gravel) and a few made here (kerb stripes, garage
doors, stand seats). Coordinates: the game's (x, y up, z) are Blender's (x, -z, y); the glTF exporter turns them back.

  ~/.local/opt/blender-4.2.3-linux-x64/blender -b --factory-startup -P tools/asset-pipeline/new_circuit/blender_build.py -- <layout.json>
"""
import json
import math
import os
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import geom  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "../../.."))
GODOT = os.path.join(ROOT, "godot")
ID = "valle_serena"
OUT = os.path.join(GODOT, "assets/maps", ID)
CELL_M = 200.0
# the cells' grid shifted off the layout's axes: the main straight runs along z = 0, and a cell edge there split the
# road down its centreline into two chunks drawn in two tones (the user's "different tones on the road")
CELL_OFF = 100.0

# material name -> (base colour, roughness, metallic, texture path or generated name, texture tint)
MATERIALS = {
    # one asphalt made here (fine grain, even tone: the detail photo has metre-wide blotches that read as patches)
    # (dark as real asphalt, ~0.16 albedo: lighter, the road-wear pass's rubber and repair patches stood out as
    # different tones along the lap)
    # (RoadWear's multiply pass halves the road it covers on a circuit without a look of its own: 0.5 x 0.6 x 0.5
    # ~ 0.15 in the end; the aprons, not covered, a touch lighter)
    "asph_valle": ((0.5, 0.5, 0.52), 0.9, 0.0, "gen:asphalt"),
    # the aprons and the pit lane as the road looks under its wear (it halves the road only: at 0.33 the aprons were a
    # light band beside a dark road, "the road mixes tones")
    "asph_valle_apron": ((0.28, 0.28, 0.29), 0.9, 0.0, "gen:asphalt"),
    "pits_asphalt": ((0.29, 0.29, 0.3), 0.9, 0.0, "gen:asphalt"),
    "lines_white": ((0.92, 0.92, 0.9), 0.6, 0.0, None),
    "curb_valle": ((1.0, 1.0, 1.0), 0.65, 0.0, "gen:kerb"),
    "grass_valle": ((0.42, 0.62, 0.3), 0.95, 0.0, "assets/vegetation/lawn.jpg"),
    # the verges' lawn (GroundDetail.use_spa_lawn: Spa's photo, LAWN_TINT) on the meadow too: no seam between them
    "top2_valle_meadow": ((0.62, 1.0, 0.72), 0.97, 0.0, "assets/textures/lawn_spa.jpg"),
    "gravel_valle": ((0.78, 0.7, 0.56), 0.95, 0.0, "assets_static/ground/gravel_detail.png"),
    # galvanised steel, dull (shinier, it mirrored the sky: a white band along the lap)
    "grail_armco": ((0.42, 0.44, 0.46), 0.6, 0.2, None),
    "grail_armco_dark": ((0.3, 0.31, 0.33), 0.6, 0.4, None),
    "galvanized_posts": ((0.36, 0.37, 0.39), 0.65, 0.2, None),
    "fence_valle": ((0.5, 0.52, 0.54), 0.6, 0.2, "gen:fence"),
    "tyrewall_valle": ((1.0, 1.0, 1.0), 0.9, 0.0, "gen:tyres"),
    "signs_board_100": ((1.0, 1.0, 1.0), 0.7, 0.0, "assets/maps/valle_serena/ads/board_100.png"),
    "signs_board_200": ((1.0, 1.0, 1.0), 0.7, 0.0, "assets/maps/valle_serena/ads/board_200.png"),
    "signs_board_300": ((1.0, 1.0, 1.0), 0.7, 0.0, "assets/maps/valle_serena/ads/board_300.png"),
    "marshal_post_valle": ((1.0, 0.42, 0.08), 0.7, 0.0, None),
    "marshal_flag_green": ((0.05, 0.55, 0.12), 0.8, 0.0, None),
    "tent_valle": ((0.92, 0.92, 0.9), 0.8, 0.0, None),
    # the spectator bank: grass where the crowd stands (openstand*: Crowd seats people on its slope)
    "openstand_bank": ((0.2, 0.32, 0.12), 0.95, 0.0, None),
    "details_black_panel": ((0.03, 0.03, 0.035), 0.5, 0.2, None),
    "red_lights_valle": ((0.25, 0.02, 0.02), 0.3, 0.0, None),
    "green_lights_valle": ((0.02, 0.2, 0.04), 0.3, 0.0, None),
    "ad_board_gridcorsa": ((1.0, 1.0, 1.0), 0.6, 0.0, "assets/maps/valle_serena/ads/ad_gridcorsa.png"),
    "ad_board_valle": ((1.0, 1.0, 1.0), 0.6, 0.0, "assets/maps/valle_serena/ads/ad_valle.png"),
    "ad_board_late_apex": ((1.0, 1.0, 1.0), 0.6, 0.0, "assets/maps/valle_serena/ads/ad_late_apex.png"),
    "ad_board_grip": ((1.0, 1.0, 1.0), 0.6, 0.0, "assets/maps/valle_serena/ads/ad_grip.png"),
    "building_glass_valle": ((0.08, 0.12, 0.16), 0.15, 0.6, None),
    # plain concrete: the profile's concrete detail pass gives it its grain (the detail photo as the colour, stretched
    # along the wall, read as a speckled, many-coloured strip)
    "walls_new_concrete": ((0.62, 0.62, 0.6), 0.85, 0.0, None),
    "building_garages": ((1.0, 1.0, 1.0), 0.7, 0.0, "gen:garage"),
    "building_walls": ((0.82, 0.83, 0.85), 0.8, 0.0, None),
    "building_stand": ((0.6, 0.61, 0.62), 0.85, 0.0, None),
    # a grey roof (lighter, it was a white slab from above under the look's sun)
    "paddock_roof_valle": ((0.26, 0.27, 0.29), 0.7, 0.3, None),
    "openstand_seats": ((1.0, 1.0, 1.0), 0.75, 0.0, "gen:seats"),
    "pine_cards": ((0.16, 0.3, 0.14), 0.9, 0.0, None),
}


# the corner numbers' boards (ads.py)
for _n in range(1, 14):
    MATERIALS[f"signs_corner_{_n}"] = ((1.0, 1.0, 1.0), 0.7, 0.0, f"assets/maps/valle_serena/ads/corner_{_n}.png")


def gen_texture(name, path):
    """The small textures made here: kerb stripes (red / white along v), garage doors, stand seats."""
    w, h = 64, 128
    img = bpy.data.images.new(name, w, h, alpha=True)
    px = np.zeros((h, w, 4), dtype=np.float32)
    px[..., 3] = 1.0
    if name == "kerb":
        # 1 m red, 1 m white along the kerb (v = 2 m a tile)
        px[: h // 2, :, :3] = (0.78, 0.06, 0.05)
        px[h // 2:, :, :3] = (0.95, 0.95, 0.93)
    elif name == "garage":
        # a door per tile: a light frame round a dark grey roller door
        px[..., :3] = (0.86, 0.87, 0.88)
        px[int(h * 0.05): int(h * 0.62), int(w * 0.12): int(w * 0.88), :3] = (0.3, 0.32, 0.35)
        for k in range(int(h * 0.05), int(h * 0.62), 6):
            px[k, int(w * 0.12): int(w * 0.88), :3] = (0.22, 0.23, 0.26)
    elif name == "asphalt":
        # tileable fine grain: white noise blurred twice (wrapped), a faint slower mottle; mean ~0.6
        w = h = 256
        img.scale(w, h)
        rng = np.random.default_rng(7)
        g = rng.random((h, w))
        for sigma in (1, 1):
            g = (g + np.roll(g, 1, 0) + np.roll(g, -1, 0) + np.roll(g, 1, 1) + np.roll(g, -1, 1)) / 5.0
        m = rng.random((8, 8))
        m = np.kron(m, np.ones((h // 8, w // 8)))
        for _ in range(6):
            m = (m + np.roll(m, 4, 0) + np.roll(m, -4, 0) + np.roll(m, 4, 1) + np.roll(m, -4, 1)) / 5.0
        v = 0.6 + (g - g.mean()) * 0.35 + (m - m.mean()) * 0.03
        px = np.zeros((h, w, 4), dtype=np.float32)
        px[..., 0] = px[..., 1] = px[..., 2] = np.clip(v, 0, 1)
        px[..., 3] = 1.0
    elif name == "fence":
        # a wire grid, 4 cells a metre (the tile is a metre), the rest clear
        w = h = 128
        img.scale(w, h)
        px = np.zeros((h, w, 4), dtype=np.float32)
        px[..., :3] = 0.7
        for k in range(0, w, 32):
            px[:, k:k + 2, 3] = 1.0
            px[k:k + 2, :, 3] = 1.0
    elif name == "tyres":
        # three tyres a stack: black rubber, the tread lighter at each tyre's middle, a white belt on the middle one
        px[..., :3] = 0.06
        for t in range(3):
            y0 = int(h * t / 3)
            band = px[y0 + int(h / 3 * 0.3): y0 + int(h / 3 * 0.7)]
            band[..., :3] = 0.1
        px[int(h * 0.44): int(h * 0.56), :, :3] = 0.85
    elif name == "seats":
        px[..., :3] = (0.12, 0.32, 0.72)
        px[h // 2:, :, :3] = (0.6, 0.6, 0.62)
    img.pixels = px.ravel()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


def make_material(name):
    col, rough, metal, tex = MATERIALS.get(name, ((0.6, 0.6, 0.6), 0.8, 0.0, None))
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = False
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*col, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    # the start lamps glow in their colour (the game sets the strength: TrackScene.set_start_lights)
    if name.startswith("red_lights") or name.startswith("green_lights"):
        bsdf.inputs["Emission Color"].default_value = (1.0, 0.05, 0.03, 1.0) if name.startswith("red") else (0.1, 1.0, 0.2, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 1.0
    if tex is not None:
        if tex.startswith("gen:"):
            img = gen_texture(tex[4:], os.path.join(OUT, f"tex_{tex[4:]}.png"))
        else:
            img = bpy.data.images.load(os.path.join(GODOT, tex))
        node = m.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = img
        if name == "fence_valle":
            # wire: alpha-masked (glTF MASK)
            m.blend_method = "CLIP"
            m.node_tree.links.new(node.outputs["Alpha"], bsdf.inputs["Alpha"])
        if col != (1.0, 1.0, 1.0):
            mix = m.node_tree.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs[7].default_value = (*col, 1.0)
            m.node_tree.links.new(node.outputs["Color"], mix.inputs[6])
            m.node_tree.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
        else:
            m.node_tree.links.new(node.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def load_prop(key, spec):
    """The model joined into one object: its ads replaced (planar UVs, upright as seen from the front), its base at
    z = 0, centred, scaled to the spec's width or height. None when the file is missing (RESOURCES is not in git)."""
    path = os.path.join(ROOT, "RESOURCES/SKETCHFAB", spec["uid"], "model.glb")
    if not os.path.exists(path):
        print(f"[blender] prop {key}: {path} missing, skipped")
        return None
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new if o.type == "MESH"]
    for o in meshes:
        for m in o.data.materials:
            if m is not None and m.name.split(".")[0] in spec["ads"]:
                set_ad(o, m, spec["ads"][m.name.split(".")[0]])
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    names = [o.name for o in new]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    # the import's empties and nodes (the joined meshes are gone already)
    for nm in names:
        o = bpy.data.objects.get(nm)
        if o is not None and o != obj:
            bpy.data.objects.remove(o)
    import mathutils
    vs = [v.co for v in obj.data.vertices]
    lo = mathutils.Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    hi = mathutils.Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    size = hi - lo
    k = spec["width"] / size.x if "width" in spec else spec["height"] / size.z
    shift = mathutils.Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
    for v in obj.data.vertices:
        v.co = (v.co - shift) * k
    obj.name = f"prop_{key}"
    obj.hide_render = True
    bpy.context.scene.collection.objects.unlink(obj) if obj.name in bpy.context.scene.collection.objects else None
    print(f"[blender] prop {key}: {len(obj.data.polygons)} faces, {tuple(round(c * k, 1) for c in size)} m")
    return obj


def set_ad(obj, mat, ad):
    """The material's base colour image -> our board; the faces with it get planar UVs, upright from the front."""
    img = bpy.data.images.load(os.path.join(OUT, "ads", f"{ad}.png"))
    for n in mat.node_tree.nodes:
        if n.type == "BSDF_PRINCIPLED":
            for link in list(n.inputs["Base Color"].links):
                src = link.from_node
                if src.type == "TEX_IMAGE":
                    src.image = img
            # the source's normal / roughness maps belonged to the old art
            for nm in ("Normal", "Roughness", "Metallic"):
                for link in list(n.inputs[nm].links):
                    mat.node_tree.links.remove(link)
    import mathutils
    me = obj.data
    slot = [i for i, m in enumerate(me.materials) if m == mat]
    uvl = me.uv_layers.active.data
    mw = obj.matrix_world
    for poly in me.polygons:
        if poly.material_index not in slot:
            continue
        nrm = (mw.to_3x3() @ poly.normal).normalized()
        right = (-nrm).cross(mathutils.Vector((0, 0, 1)))
        if right.length < 1e-6:
            continue
        right.normalize()
        ws = [mw @ me.vertices[me.loops[li].vertex_index].co for li in poly.loop_indices]
        hs = [w.dot(right) for w in ws]
        zs = [w.z for w in ws]
        for li, h, z in zip(poly.loop_indices, hs, zs):
            uvl[li].uv = ((h - min(hs)) / max(1e-6, max(hs) - min(hs)), (z - min(zs)) / max(1e-6, max(zs) - min(zs)))


def place_props(layout, track):
    """Copies of the props into scenery chunk objects (by cell): returns the extra objects per chunk name."""
    import mathutils
    loaded = {k: load_prop(k, spec) for k, spec in geom.PROP_MODELS.items()}
    placed = {}
    for key, pos, face in geom.props(layout, track):
        src = loaded.get(key)
        if src is None:
            continue
        o = src.copy()
        o.data = src.data.copy()
        # game (x, y, z) -> Blender (x, -z, y); the model's front (-Y) to `face`
        fx, fy = float(face[0]), float(-face[1])
        ang = math.atan2(fy, fx) + math.pi / 2
        o.matrix_world = mathutils.Matrix.Translation((float(pos[0]), float(-pos[2]), float(pos[1]))) @ mathutils.Matrix.Rotation(ang, 4, "Z")
        o.hide_render = False
        bpy.context.scene.collection.objects.link(o)
        name = f"chunk_scenery_{cell_name(int(math.floor((pos[0] + CELL_OFF) / CELL_M)))}_{cell_name(int(math.floor((pos[2] + CELL_OFF) / CELL_M)))}"
        placed.setdefault(name, []).append(o)
    return placed


def cell_name(i):
    return f"m{-i}" if i < 0 else str(i)


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    layout = json.load(open(args[0]))
    track = json.load(open(os.path.join(GODOT, "data/tracks", f"{ID}.json")))
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts = geom.build_parts(layout, track)
    mats = {}
    # (kind, i, j) -> lists of positions, uvs, triangles (as vertex triples), material per triangle
    cells = {}
    for p in parts:
        # collision only (data.py's): not drawn
        if p.material == "collision_only":
            continue
        tri = p.idx.reshape(-1, 3)
        cent = p.pos[tri].mean(axis=1)
        ci = np.floor((cent[:, 0] + CELL_OFF) / CELL_M).astype(int)
        cj = np.floor((cent[:, 2] + CELL_OFF) / CELL_M).astype(int)
        for key in set(zip(ci.tolist(), cj.tolist())):
            sel = tri[(ci == key[0]) & (cj == key[1])]
            c = cells.setdefault((p.kind, key[0], key[1]), {"pos": [], "uv": [], "tri": [], "mat": []})
            used, inv = np.unique(sel.ravel(), return_inverse=True)
            base = sum(len(a) for a in c["pos"])
            c["pos"].append(p.pos[used])
            c["uv"].append(p.uv[used])
            c["tri"].append(inv.reshape(-1, 3) + base)
            if p.material not in mats:
                mats[p.material] = make_material(p.material)
            c["mat"].append(np.full(len(sel), list(mats).index(p.material)))
    mat_list = list(mats.values())
    chunks = []
    for (kind, i, j), c in sorted(cells.items()):
        pos = np.vstack(c["pos"])
        uv = np.vstack(c["uv"])
        tri = np.vstack(c["tri"])
        mi = np.concatenate(c["mat"])
        name = f"chunk_{kind}_{cell_name(i)}_{cell_name(j)}"
        mesh = bpy.data.meshes.new(name)
        verts = [(float(x), float(-z), float(y)) for x, y, z in pos]
        mesh.from_pydata(verts, [], [tuple(map(int, t)) for t in tri])
        used = sorted(set(mi.tolist()))
        for k in used:
            mesh.materials.append(mat_list[k])
        remap = {k: n for n, k in enumerate(used)}
        mesh.polygons.foreach_set("material_index", [remap[int(k)] for k in mi])
        uvl = mesh.uv_layers.new(name="UVMap")
        loop_v = np.zeros(len(mesh.loops), dtype=np.int64)
        mesh.loops.foreach_get("vertex_index", loop_v)
        uvl.data.foreach_set("uv", uv[loop_v].ravel())
        mesh.update()
        for poly in mesh.polygons:
            poly.use_smooth = kind in ("terrain", "track")
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj["kind"] = kind
        lo = pos.min(axis=0)
        hi = pos.max(axis=0)
        chunks.append({"name": name, "kind": kind, "center": [round(float(v), 3) for v in (lo + hi) / 2],
                       "radius": round(float(np.linalg.norm(hi - lo) / 2), 3)})
    for name, objs in place_props(layout, track).items():
        target = bpy.data.objects.get(name)
        if target is None:
            mesh = bpy.data.meshes.new(name)
            target = bpy.data.objects.new(name, mesh)
            bpy.context.scene.collection.objects.link(target)
            target["kind"] = "scenery"
            chunks.append({"name": name, "kind": "scenery", "center": [0, 0, 0], "radius": 0})
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        target.select_set(True)
        bpy.context.view_layer.objects.active = target
        bpy.ops.object.join()
    # chunk extents from the final objects (game coordinates)
    for c in chunks:
        o = bpy.data.objects[c["name"]]
        vs = [o.matrix_world @ v.co for v in o.data.vertices]
        if not vs:
            continue
        lo = np.array([min(v.x for v in vs), min(v.z for v in vs), min(-v.y for v in vs)])
        hi = np.array([max(v.x for v in vs), max(v.z for v in vs), max(-v.y for v in vs)])
        c["center"] = [round(float(x), 3) for x in (lo + hi) / 2]
        c["radius"] = round(float(np.linalg.norm(hi - lo) / 2), 3)
    for kind in sorted({c["kind"] for c in chunks}):
        bpy.ops.object.select_all(action="DESELECT")
        for obj in bpy.context.scene.objects:
            obj.select_set(obj.get("kind") == kind)
        path = os.path.join(OUT, f"map_{kind}.glb")
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                                  export_apply=False, export_extras=False, export_materials="EXPORT")
        print(f"[blender] {path}: {sum(1 for c in chunks if c['kind'] == kind)} chunks")
    json.dump(chunks, open(os.path.join(OUT, "chunks.json"), "w"))
    print(f"[blender] {len(chunks)} chunks, {len(mats)} materials")


main()
