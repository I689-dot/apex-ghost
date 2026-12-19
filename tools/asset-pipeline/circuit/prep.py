"""A circuit model (an Assetto Corsa conversion, RESOURCES/CIRCUIT-MODELS/<name>.zip, source/*.glb) made ready for the
map pipeline's track analysis (tools/asset-pipeline/track_analysis.py), driven by the circuit's config
(tools/asset-pipeline/circuit/<id>.json, key "prep"):

 - "rename": materials renamed to the prefixes the pipeline and the game key on (asph_, lines_, curb_, grass_, sand_,
   top2_, trees_, wall_, grail_, fence_, pavement_ ...);
 - "hide": materials whose faces are dropped (a painted sky backdrop: the game draws its own sky);
 - "split" (optional): one material's faces moved to another by where they sit on its texture atlas (u >= uMin:
   Silverstone's asphalt atlas holds the road strips and the run-off);
 - "splitFlat" (optional): a list of {material, into, minUp, glbOnly}: the material's faces that face up (the world
   normal's up component over minUp) moved to another material (Monza: the concrete walls' material also paves the
   chicanes' run-off on the ground, which as "wall" stopped the cars there). glbOnly: only in the glTF (the game's
   collision and render); the USD the track analysis reads keeps them as they were (Monza: as walls they bound the
   first chicane, where the trace, without them, ran wide off its exit);
 - "splitUnsupported" (optional): a list of {material, into, ground, maxGap}: the material's faces with no face of the
   "ground" materials (a regex) within maxGap under their centre moved to another material (Monza: the road paint's
   atlas is an overlay over the road on the grid, but alone as the chicanes' painted run-off, where the cars need its
   collision; as one collision surface with the road, the stacked layers' snapping left holes in the grid);
   "under": instead of moving the paint, that material copied 1 cm under it; "anyPoint": moved when any of seven points of the face has none, not only its centre (a painted face half over a gap
   left a hole in the lap at Monza and Albert Park);
 - "underlay" (optional): a list of {material, base, into, lift}: a see-through paint texture that is the only surface
   there (Interlagos: the grid's slots, the pit boxes and the pit exit's chevrons, white paint over nothing: drawn solid
   they were black): its faces are copied in the "base" material, and the paint, renamed "into", lifted over them;
 - "dropTall" (optional): a list of {material, maxHeight}: that material's taller faces deleted;
 - "synthLines" (optional): edge lines the source paints into a road texture made geometry: a 12 cm strip along every
   outer edge of that material's surface, 1 cm above it; skipNear (a regex): none on an edge where one of those
   materials goes on past it (Suzuka: where the road's strip meets the grid's or the pit lane's across the track);
 - written as glTF (for the collision, the track limits and the render chunks) and as USD, one material a mesh, Y up
   (what the analysis reads).

   blender -b --factory-startup -P tools/asset-pipeline/circuit/prep.py -- <config.json> <source.glb> <out.usdc> <out.glb>

(Silverstone's own tools/asset-pipeline/silverstone/prep.py came first and does the same with its settings written in.)
"""
import bpy, bmesh, json, math, sys
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
CFG = json.load(open(argv[0]))["prep"]
GLB, USD, OUT_GLB = argv[1], argv[2], argv[3]
TAG = "[prep %s]" % CFG.get("code", "?")
RENAME = CFG.get("rename", {})
HIDE = set(CFG.get("hide", []))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
mats = bpy.data.materials
renamed = 0
for m in list(mats):
    if m.name in RENAME:
        m.name = RENAME[m.name]
        renamed += 1
missing = [k for k in RENAME if k not in {m.name for m in mats} and RENAME[k] not in {m.name for m in mats}]
print(TAG, "renamed", renamed, "materials", ("(not in the model: %s)" % ", ".join(missing)) if missing else "", flush=True)

split = CFG.get("split")
lines_cfg = CFG.get("synthLines")
src_split = mats.get(split["material"]) if split else None
dst_split = None
if src_split is not None:
    dst_split = src_split.copy()
    dst_split.name = split["into"]
# (material, the material its flat faces go to, the up component a face's normal needs)
flat_splits = []
for fs in CFG.get("splitFlat", []):
    src_f = mats.get(fs["material"])
    if src_f is not None:
        dst_f = src_f.copy()
        dst_f.name = fs["into"]
        flat_splits.append((src_f, dst_f, float(fs.get("minUp", 0.7))))
n_flat = 0
# (into-material name -> source material: the glTF-only splits, put back for the USD)
glb_only_back = {}
for src_f, dst_f, _ in flat_splits:
    if any(fs.get("glbOnly") and fs["into"] == dst_f.name for fs in CFG.get("splitFlat", [])):
        glb_only_back[dst_f.name] = src_f
src_lines = mats.get(lines_cfg["material"]) if lines_cfg else None
lines_mat = None
# synthLines.skipNear (a regex): no line on an edge where one of these materials goes on past it (Suzuka: where the
# painted road strip meets the grid's, the pit lane's or the finish line's strip across the track)
near_tree = None
if src_lines is not None:
    lines_mat = bpy.data.materials.new(lines_cfg["name"])
    lines_mat.diffuse_color = (0.9, 0.9, 0.9, 1.0)
    if lines_cfg.get("skipNear"):
        import re
        from mathutils.bvhtree import BVHTree
        near_re = re.compile(lines_cfg["skipNear"])
        nv, np_ = [], []
        for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
            mw = ob.matrix_world
            for poly in ob.data.polygons:
                m_ = ob.material_slots[poly.material_index].material if ob.material_slots else None
                if m_ is None or not near_re.search(m_.name):
                    continue
                base = len(nv)
                nv += [mw @ ob.data.vertices[i].co for i in poly.vertices]
                np_.append(tuple(range(base, base + len(poly.vertices))))
        near_tree = BVHTree.FromPolygons(nv, np_) if np_ else None

# dropTall: a material's faces taller than maxHeight metres deleted (Interlagos: panels up to 22 m high in the concrete
# wall's material along the pit straight, which the source's own game did not draw)
for dt_ in CFG.get("dropTall", []):
    gone = 0
    for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        ids = {i for i, sl in enumerate(ob.material_slots) if sl.material is not None and sl.material.name == dt_["material"]}
        if not ids:
            continue
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        hz = [(ob.matrix_world @ v_.co).z for v_ in bm.verts]
        dead = [f for f in bm.faces if f.material_index in ids and max(hz[v_.index] for v_ in f.verts) - min(hz[v_.index] for v_ in f.verts) > dt_["maxHeight"]]
        gone += len(dead)
        bmesh.ops.delete(bm, geom=dead, context="FACES")
        bm.to_mesh(ob.data)
        bm.free()
    print(TAG, "tall faces dropped", gone, "of", dt_["material"], flush=True)

line_verts, line_faces = [], []
n_hidden = 0
for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
    me = ob.data
    slots = {i: s.material for i, s in enumerate(ob.material_slots)}
    hide_slots = {i for i, m in slots.items() if m is not None and m.name in HIDE}
    slot_split = next((i for i, m in slots.items() if src_split is not None and m == src_split), None)
    slot_lines = next((i for i, m in slots.items() if src_lines is not None and m == src_lines), None)
    flat_slots = [(i, dst, up) for i, m in slots.items() for src, dst, up in flat_splits if m is not None and m == src]
    if not hide_slots and slot_split is None and slot_lines is None and not flat_slots:
        continue
    flat_dst = {}
    for i, dst, up in flat_slots:
        ob.data.materials.append(dst)
        flat_dst[i] = (len(ob.material_slots) - 1, up)
    slot_dst = None
    if slot_split is not None:
        ob.data.materials.append(dst_split)
        slot_dst = len(ob.material_slots) - 1
    bm = bmesh.new()
    bm.from_mesh(me)
    if hide_slots:
        dead = [f for f in bm.faces if f.material_index in hide_slots]
        n_hidden += len(dead)
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    if slot_split is not None:
        uvl = bm.loops.layers.uv.active
        for f in bm.faces:
            if f.material_index == slot_split and sum(l[uvl].uv.x for l in f.loops) / len(f.loops) % 1.0 >= split["uMin"]:
                f.material_index = slot_dst
    if flat_dst:
        r3 = ob.matrix_world.to_3x3()
        for f in bm.faces:
            if f.material_index in flat_dst:
                to_, up_ = flat_dst[f.material_index]
                # (Z up after the glTF import)
                if (r3 @ f.normal).normalized().z > up_:
                    f.material_index = to_
                    n_flat += 1
    if slot_lines is not None:
        mw = ob.matrix_world
        for e in bm.edges:
            rf = [f for f in e.link_faces if f.material_index == slot_lines]
            if len(rf) != 1:
                continue
            a, b = mw @ e.verts[0].co, mw @ e.verts[1].co
            d = b - a
            if d.length < 0.05:
                continue
            nrm = (mw.to_3x3() @ rf[0].normal).normalized()
            cen = mw @ rf[0].calc_center_median()
            side = d.cross(nrm).normalized()
            if side.dot(cen - a) < 0:
                side = -side
            if near_tree is not None:
                # 30 cm past the edge, outwards: a skipNear surface there carries the road on
                from mathutils import Vector
                past = (a + b) * 0.5 - side * 0.3
                if near_tree.ray_cast(past + Vector((0, 0, 0.5)), Vector((0, 0, -1)), 1.0)[0] is not None:
                    continue
            up = nrm * 0.01
            q = [a + up, b + up, b + side * 0.12 + up, a + side * 0.12 + up]
            base = len(line_verts)
            line_verts += [tuple(v) for v in q]
            line_faces.append((base, base + 1, base + 2, base + 3))
    bm.to_mesh(me)
    bm.free()
if n_hidden:
    print(TAG, "hidden", n_hidden, "faces of", ", ".join(sorted(HIDE)), flush=True)
if n_flat:
    print(TAG, "flat faces moved", n_flat, "(%s)" % ", ".join("%s -> %s" % (a.name, b.name) for a, b, _ in flat_splits), flush=True)
if line_faces:
    lm = bpy.data.meshes.new(lines_cfg["name"])
    lm.from_pydata(line_verts, [], line_faces)
    lm.materials.append(lines_mat)
    lo = bpy.data.objects.new(lines_cfg["name"], lm)
    bpy.context.scene.collection.objects.link(lo)
    print(TAG, "edge-line pieces", len(line_faces), flush=True)

# paint that is the only surface: the base under it, the paint lifted over it (underlay)
for ul in CFG.get("underlay", []):
    src_p, base_p = mats.get(ul["material"]), mats.get(ul["base"])
    if ul.get("copyOf"):
        # (the base takes the paint's old name: the analysis's lists and the surface rules stay as they were)
        src_p.name = ul["into"]
        base_p = mats[ul["copyOf"]].copy()
        base_p.name = ul["base"]
    if src_p is None or base_p is None:
        raise SystemExit("%s underlay: no material %s or %s" % (TAG, ul["material"], ul["base"]))
    bv, bf = [], []
    for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        slot_ids = {i for i, sl in enumerate(ob.material_slots) if sl.material == src_p}
        if not slot_ids:
            continue
        mw = ob.matrix_world
        lift = mw.inverted().to_3x3() @ Vector((0, 0, float(ul.get("lift", 0.01))))
        up_verts = set()
        for poly in ob.data.polygons:
            if poly.material_index not in slot_ids:
                continue
            at = len(bv)
            bv += [tuple(mw @ ob.data.vertices[i].co) for i in poly.vertices]
            bf.append(tuple(range(at, at + len(poly.vertices))))
            up_verts.update(poly.vertices)
        # (a vertex another material shares would tear: the source keeps one mesh per material)
        for i in up_verts:
            ob.data.vertices[i].co += lift
    bm_ = bpy.data.meshes.new(ul["into"] + "_base")
    bm_.from_pydata(bv, [], bf)
    bm_.uv_layers.new(name="UVMap")
    bm_.materials.append(base_p)
    bpy.context.scene.collection.objects.link(bpy.data.objects.new(bm_.name, bm_))
    src_p.name = ul["into"]
    print(TAG, "underlay", len(bf), "faces of", ul["base"], "under", ul["into"], flush=True)

# faces with no ground under them (splitUnsupported): a ray down from each face's centre against the ground's faces
for us in CFG.get("splitUnsupported", []):
    import re
    from mathutils.bvhtree import BVHTree
    from mathutils import Vector
    src_u = mats.get(us["material"])
    if src_u is None:
        continue
    dst_u = src_u.copy()
    dst_u.name = us["into"]
    ground_re = re.compile(us["ground"])
    gap = float(us.get("maxGap", 0.25))
    verts, polys = [], []
    for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        mw = ob.matrix_world
        for poly in ob.data.polygons:
            m_ = ob.material_slots[poly.material_index].material if ob.material_slots else None
            if m_ is None or m_ == src_u or not ground_re.search(m_.name):
                continue
            base = len(verts)
            verts += [mw @ ob.data.vertices[i].co for i in poly.vertices]
            polys.append(tuple(range(base, base + len(poly.vertices))))
    tree = BVHTree.FromPolygons(verts, polys)
    moved = 0
    under_v, under_f = [], []
    for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        slot = next((i for i, sl in enumerate(ob.material_slots) if sl.material == src_u), None)
        if slot is None:
            continue
        ob.data.materials.append(dst_u)
        to_ = len(ob.material_slots) - 1
        mw = ob.matrix_world
        for poly in ob.data.polygons:
            if poly.material_index != slot:
                continue
            c = mw @ poly.center
            probes = [c]
            if us.get("anyPoint"):
                co = [mw @ ob.data.vertices[i].co for i in poly.vertices]
                probes += [c.lerp(v_, 0.85) for v_ in co] + [c.lerp((a_ + b_) * 0.5, 0.85) for a_, b_ in zip(co, co[1:] + co[:1])]
            # (from 30 cm up: an overlay may lie a little under the surface it decorates)
            if any(tree.ray_cast(q_ + Vector((0, 0, 0.3)), Vector((0, 0, -1)), gap + 0.3)[0] is None for q_ in probes):
                moved += 1
                if us.get("under"):
                    at = len(under_v)
                    under_v += [tuple(mw @ ob.data.vertices[i].co - Vector((0, 0, 0.01))) for i in poly.vertices]
                    under_f.append(tuple(range(at, at + len(poly.vertices))))
                else:
                    poly.material_index = to_
    print(TAG, "faces with no ground under them moved", moved, "(%s -> %s)" % (src_u.name, dst_u.name), flush=True)
    if under_f:
        me_ = bpy.data.meshes.new(us["into"])
        me_.from_pydata(under_v, [], under_f)
        me_.uv_layers.new(name="UVMap")
        me_.materials.append(mats[us["under"]])
        bpy.context.scene.collection.objects.link(bpy.data.objects.new(me_.name, me_))
    if us.get("glbOnly"):
        glb_only_back[dst_u.name] = src_u

bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format="GLB", export_yup=True, export_apply=True, export_texcoords=True, export_normals=True, export_materials="EXPORT", export_image_format="AUTO")
print(TAG, "wrote", OUT_GLB, flush=True)
# the glTF-only splits back to their material for the USD
back = glb_only_back
if back:
    for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        for sl in ob.material_slots:
            if sl.material is not None and sl.material.name in back:
                sl.material = back[sl.material.name]
    print(TAG, "for the USD, back to their material:", ", ".join(back), flush=True)
# one mesh per material (the analysis reads one material per mesh: the USD export keeps a mesh's materials as subsets of
# it), and back to the glTF frame (Y up, as the other maps' USD: the import turned it Z up)
bpy.ops.object.select_all(action="DESELECT")
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
for ob in meshes:
    ob.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.separate(type="MATERIAL")
bpy.ops.object.mode_set(mode="OBJECT")
to_gltf = Matrix.Rotation(-math.pi / 2, 4, "X")
n_obj = 0
for ob in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
    ob.data.transform(to_gltf @ ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)
    used = {p.material_index for p in ob.data.polygons}
    if len(used) == 1 and ob.material_slots:
        m = ob.material_slots[next(iter(used))].material
        ob.data.materials.clear()
        ob.data.materials.append(m)
        for p in ob.data.polygons:
            p.material_index = 0
    n_obj += 1
print(TAG, n_obj, "meshes, one material each", flush=True)
bpy.ops.wm.usd_export(filepath=USD, export_materials=True, export_textures=False, selected_objects_only=False, export_uvmaps=True, export_normals=True)
print(TAG, "wrote", USD, flush=True)
