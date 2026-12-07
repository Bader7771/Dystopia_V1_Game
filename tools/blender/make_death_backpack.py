"""Small worn canvas rucksack dropped where a player dies (holds everything he carried): scripts/loot/death_backpack.gd.

Lying on its back on the ground: a stuffed, slumped canvas body with a leather-trimmed top flap, a front pocket,
two shoulder straps and buckles. Hessian (sack cloth) + brown leather, both from source_assets/textures (Poly Haven,
CC0). ~0.5 x 0.36 x 0.24 m. Origin at the ground, centred.

Run: blender -b -P tools/blender/make_death_backpack.py -- <project root> [--review <dir>]
"""
import bpy, bmesh, sys, os, math
from mathutils import Vector

a = sys.argv[sys.argv.index("--") + 1:]
root = a[0]
TEX = os.path.join(root, "source_assets/textures")
OUT = os.path.join(root, "assets/models/survival/death_backpack.glb")

bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, folder, tint=(1, 1, 1), uv_scale=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])

    def img(suffix, colour):
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(os.path.join(TEX, folder, "%s_%s_1k.jpg" % (folder, suffix)))
        if not colour:
            t.image.colorspace_settings.name = "Non-Color"
        nt.links.new(mp.outputs["Vector"], t.inputs["Vector"])
        return t
    d = img("diffuse", True)
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = 'RGBA'
    mix.blend_type = 'MULTIPLY'
    mix.inputs["Factor"].default_value = 1.0
    mix.inputs["B"].default_value = (*tint, 1)
    nt.links.new(d.outputs["Color"], mix.inputs["A"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    r = img("rough", False)
    nt.links.new(r.outputs["Color"], bsdf.inputs["Roughness"])
    n = img("nor_gl", False)
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return m


CANVAS = material("Backpack_canvas", "hessian_230", (0.42, 0.38, 0.29), 2.0)   # worn, dirty canvas
LEATHER = material("Backpack_leather", "brown_leather", (0.8, 0.7, 0.6), 1.5)
METAL = bpy.data.materials.new("Backpack_buckle")
METAL.use_nodes = True
METAL.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.32, 0.3, 0.27, 1)
METAL.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 1.0
METAL.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.55


def rounded_box(name, size, loc, mat, bevel=0.04, sag=0.0, subdiv=2):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    md = o.modifiers.new("bevel", 'BEVEL'); md.width = bevel; md.segments = 4
    md = o.modifiers.new("sub", 'SUBSURF'); md.levels = subdiv; md.render_levels = subdiv
    bpy.ops.object.modifier_apply(modifier="bevel")
    bpy.ops.object.modifier_apply(modifier="sub")
    # slump: the stuffed canvas bulges in the middle and sags under its own weight
    for v in o.data.vertices:
        p = v.co
        bulge = (1.0 - (p.x / (size[0] * 0.5)) ** 2) * (1.0 - (p.y / (size[1] * 0.5)) ** 2)
        v.co.z += max(bulge, 0.0) * sag
        v.co.x *= 1.0 + 0.06 * max(0.0, -p.z / size[2])
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=0.4)
    bpy.ops.object.mode_set(mode='OBJECT')
    o.data.materials.append(mat)
    for poly in o.data.polygons:
        poly.use_smooth = True
    return o


parts = []
# main body lying on its back (Blender: Y = length, Z = up) and the front pocket on top
body = rounded_box("Body", (0.34, 0.48, 0.2), (0, 0, 0.1), CANVAS, 0.06, 0.03)
pocket = rounded_box("Pocket", (0.22, 0.18, 0.07), (0, -0.08, 0.2), CANVAS, 0.03, 0.012)
parts += [body, pocket]


def wrap_strip(name, w, length, loc, mat, thick, target, cuts=24, offset=0.003, rot=0.0):
    """A cloth / leather strip laid over `target`: a subdivided plane snapped to the nearest surface, then thickened."""
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=max(2, int(w / 0.02)), y_subdivisions=cuts, size=1, location=loc)
    o = bpy.context.object
    o.name = name
    o.scale = (w, length, 1)
    o.rotation_euler.z = rot
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    md = o.modifiers.new("wrap", 'SHRINKWRAP')
    md.target = target
    md.wrap_method = 'NEAREST_SURFACEPOINT'
    md.wrap_mode = 'OUTSIDE_SURFACE'
    md.offset = offset
    sm = o.modifiers.new("smooth", 'SMOOTH'); sm.factor = 0.5; sm.iterations = 4
    so = o.modifiers.new("thick", 'SOLIDIFY'); so.thickness = thick; so.offset = 1.0
    for m in ("wrap", "smooth", "thick"):
        bpy.ops.object.modifier_apply(modifier=m)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=0.3)
    bpy.ops.object.mode_set(mode='OBJECT')
    o.data.materials.append(mat)
    for poly in o.data.polygons:
        poly.use_smooth = True
    return o


# canvas target for the strips: body + pocket
bpy.ops.object.select_all(action='DESELECT')
tgt_b = body.copy(); tgt_b.data = body.data.copy(); bpy.context.scene.collection.objects.link(tgt_b)
tgt_p = pocket.copy(); tgt_p.data = pocket.data.copy(); bpy.context.scene.collection.objects.link(tgt_p)
tgt_b.select_set(True); tgt_p.select_set(True)
bpy.context.view_layer.objects.active = tgt_b
bpy.ops.object.join()
target = bpy.context.object
target.name = "WrapTarget"
# top flap folded over the opening, hanging down over the top end of the bag
flap = wrap_strip("Flap", 0.3, 0.26, (0, 0.17, 0.26), CANVAS, 0.012, target, 18, 0.002)
parts.append(flap)
# flap + canvas as the target for the straps
tgt_f = flap.copy(); tgt_f.data = flap.data.copy(); bpy.context.scene.collection.objects.link(tgt_f)
bpy.ops.object.select_all(action='DESELECT')
target.select_set(True); tgt_f.select_set(True)
bpy.context.view_layer.objects.active = target
bpy.ops.object.join()
target = bpy.context.object
# two leather straps from the flap down over the pocket, with buckles where they meet the pocket
for x in (-0.07, 0.07):
    parts.append(wrap_strip("Strap", 0.03, 0.34, (x, 0.05, 0.3), LEATHER, 0.005, target, 30, 0.001))
    bpy.ops.mesh.primitive_cube_add(size=1, location=(x, -0.035, 0.0))
    b = bpy.context.object
    b.scale = (0.04, 0.03, 0.01)
    # sit the buckle on the strap surface
    hit = target.closest_point_on_mesh(Vector((x, -0.035, 0.4)))
    b.location.z = hit[1].z + 0.009
    b.data.materials.append(METAL)
    parts.append(b)
# shoulder straps lying flat on the ground beside the bag, slack, ends curled
for side in (-1, 1):
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=2, y_subdivisions=16, size=1, location=(0, 0, 0))
    o = bpy.context.object
    o.scale = (0.045, 0.42, 1)
    bpy.ops.object.transform_apply(scale=True)
    for v in o.data.vertices:
        t = v.co.y / 0.42 + 0.5          # 0 at the bag end, 1 at the free end
        v.co.x += side * (0.19 + 0.06 * math.sin(t * 2.4))
        v.co.z = 0.004 + 0.05 * max(0.0, 0.25 - t) * 4.0     # rises into the bag at its root
    so = o.modifiers.new("thick", 'SOLIDIFY'); so.thickness = 0.006
    bpy.ops.object.modifier_apply(modifier="thick")
    o.rotation_euler.z = side * math.radians(10)
    o.location.y = -0.05
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=0.3); bpy.ops.object.mode_set(mode='OBJECT')
    o.data.materials.append(LEATHER)
    parts.append(o)
bpy.data.objects.remove(target, do_unlink=True)

bpy.ops.object.select_all(action='DESELECT')
for p in parts:
    p.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
bpy.ops.object.join()
bag = bpy.context.object
bag.name = "DeathBackpack"
lo = min((bag.matrix_world @ v.co).z for v in bag.data.vertices)
bag.location.z -= lo
bpy.ops.object.transform_apply(location=True)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', export_yup=True, export_animations=False)
dims = bag.dimensions
print("BACKPACK", tuple(round(x, 3) for x in dims), len(bag.data.polygons), "faces ->", OUT)
