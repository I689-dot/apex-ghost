"""The cartoon oval (RESOURCES/WEBSITE-ONLY/CIRCUITS/cartoon-race-track-oval.zip, source/CartoonRaceTrackOval.fbx) as
triangle soups per object, in metres and glTF axes (x, y up, z = -Blender y), for tools/asset-pipeline/oval/build.mjs.
Trees, lamps, banners and the deep ground under the island are left out.

   blender -b --factory-startup -P tools/asset-pipeline/oval/dump.py -- <CartoonRaceTrackOval.fbx> <out.json>
"""
import bpy, sys, json

argv = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=argv[0])
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
out = {}
for o in bpy.context.scene.objects:
    if o.type != 'MESH' or o.name.startswith(('tree_', 'prop_lamp', 'prop_banner', 'underground', 'Plane001')):
        continue
    me = o.evaluated_get(dg).to_mesh()
    me.calc_loop_triangles()
    vs = [o.matrix_world @ v.co for v in me.vertices]
    tris = []
    for t in me.loop_triangles:
        for k in t.vertices:
            v = vs[k]
            tris += [round(v.x, 3), round(v.z, 3), round(-v.y, 3)]
    out[o.name] = {'mat': sorted({s.material.name for s in o.material_slots if s.material}), 'tri': tris}
    o.evaluated_get(dg).to_mesh_clear()
json.dump(out, open(argv[1], 'w'))
print('[oval dump]', len(out), 'objects')
