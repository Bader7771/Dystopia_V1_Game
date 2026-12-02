"""Review renders of a prop / weapon GLB (Blender +Y forward after import of a -Z-forward glTF is -Y... handled by
measuring the bounds): right side, left side, 3/4 front, 3/4 rear, a close-up and a wireframe, HDRI lit.

Run: blender -b -P review_prop.py -- <in.glb> <out_dir> <tag> [--hdri file.hdr] [--focus x,y,z,dist]
"""
import bpy, sys, os, math
from mathutils import Vector

a = sys.argv[sys.argv.index("--") + 1:]
src, out, tag = a[0], a[1], a[2]
hdri = a[a.index("--hdri") + 1] if "--hdri" in a else None
focus = [float(v) for v in a[a.index("--focus") + 1].split(",")] if "--focus" in a else None
os.makedirs(out, exist_ok=True)
ALBEDO = "--albedo" in a
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
sc = bpy.context.scene
obs = [o for o in sc.objects if o.type == 'MESH']
if ALBEDO:          # debug: show exactly what the base colour texture puts on each surface
    for m in bpy.data.materials:
        nt_ = m.node_tree
        t_ = next((n for n in nt_.nodes if n.type == 'TEX_IMAGE' and n.image.colorspace_settings.name == 'sRGB'), None)
        o_ = next(n for n in nt_.nodes if n.type == 'OUTPUT_MATERIAL')
        if t_:
            em_ = nt_.nodes.new("ShaderNodeEmission"); nt_.links.new(t_.outputs[0], em_.inputs[0]); em_.inputs[1].default_value = 4.0
            nt_.links.new(em_.outputs[0], o_.inputs[0])
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for o in obs:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
ctr = (lo + hi) / 2
size = (hi - lo).length
print("PROP bounds", tuple(round(v, 3) for v in (hi - lo)))
w = bpy.data.worlds.new("w"); sc.world = w
nt = w.node_tree
bg = nt.nodes["Background"]
if hdri:
    env = nt.nodes.new("ShaderNodeTexEnvironment"); env.image = bpy.data.images.load(hdri)
    nt.links.new(env.outputs["Color"], bg.inputs["Color"]); bg.inputs["Strength"].default_value = 0.6
else:
    bg.inputs["Color"].default_value = (0.6, 0.62, 0.65, 1)
# ground: a pure-sky HDRI has no lower hemisphere; without it metals reflect black and matte parts read too light
import bmesh
gm_ = bpy.data.meshes.new("ground"); bm_ = bmesh.new(); bmesh.ops.create_grid(bm_, x_segments=1, y_segments=1, size=30); bm_.to_mesh(gm_)
gro = bpy.data.objects.new("ground", gm_); gro.location.z = lo.z - 0.25; sc.collection.objects.link(gro)
gmat = bpy.data.materials.new("ground"); gmat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.11, 0.09, 1)
gm_.materials.append(gmat)
key = bpy.data.objects.new("key", bpy.data.lights.new("key", 'AREA'))
key.data.energy = 60; key.data.size = 1.0
key.location = ctr + Vector((0.8, -0.6, 1.2)); key.rotation_euler = (Vector(ctr) - key.location).to_track_quat('-Z', 'Y').to_euler()
sc.collection.objects.link(key)
sc.render.engine = 'CYCLES'; sc.cycles.samples = 64; sc.cycles.device = 'CPU'
sc.view_settings.view_transform = 'AgX'
sc.render.film_transparent = False
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam


def shoot(name, d, lens=70, res=(1400, 700), target=None, dist=None):
    t = Vector(target) if target else ctr
    dist = dist or size * 2.1 * 70 / lens
    cam.location = t + Vector(d).normalized() * dist
    cam.rotation_euler = (t - cam.location).to_track_quat('-Z', 'Y').to_euler()
    cam.data.lens = lens
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = os.path.join(out, "%s_%s.png" % (tag, name))
    bpy.ops.render.render(write_still=True)


# the long axis decides what "side" means
long_ax = max(range(3), key=lambda i: (hi - lo)[i])
side = Vector((1, 0, 0)) if long_ax == 1 else Vector((0, 1, 0))
fwd = Vector((0, 0, 0)); fwd[long_ax] = 1.0
shoot("right", side + Vector((0, 0, 0.05)))
shoot("left", -side + Vector((0, 0, 0.05)))
shoot("q_front", side + fwd * 0.9 + Vector((0, 0, 0.5)), res=(1200, 900))
shoot("q_rear", side - fwd * 0.9 + Vector((0, 0, 0.45)), res=(1200, 900))
if focus:
    shoot("close", side + fwd * 0.4 + Vector((0, 0, 0.35)), lens=60, res=(1200, 900), target=focus[:3], dist=focus[3])
for o in obs:
    m = o.modifiers.new("wf", 'WIREFRAME'); m.thickness = 0.0004; m.use_replace = False
shoot("wire", side + Vector((0, 0, 0.05)))
print("PROP done")
