"""Review renders of a character GLB: the reference framing (head + torso, 3/4 front, outdoor light) plus
full-body front / side / back and a wireframe close-up. Used to judge character quality against
reference images before anything is swapped into the game.

Run: blender -b -P review_character.py -- <in.glb> <out_dir> [--outfit Outfit_jacket,Outfit_pants] [--tag v2]
Writes <out_dir>/<tag>_portrait.png, _full.png (front | side | back), _wire.png
"""
import bpy, sys, os, math
from mathutils import Vector

a = sys.argv[sys.argv.index("--") + 1:]
src, out = a[0], a[1]
outfit = []
tag = "review"
if "--outfit" in a:
    outfit = [s for s in a[a.index("--outfit") + 1].split(",") if s]
if "--tag" in a:
    tag = a[a.index("--tag") + 1]
os.makedirs(out, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
sc = bpy.context.scene
meshes = [o for o in sc.objects if o.type == 'MESH']
for o in meshes:
    piece = o.name.startswith("Outfit_")
    o.hide_render = piece and not any(o.name.startswith(p) for p in outfit)
    if o.name.startswith("Outfit_shorts") and not outfit:
        o.hide_render = False
vis = [o for o in meshes if not o.hide_render]
tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in vis)
print("REVIEW visible:", [(o.name, len(o.data.vertices)) for o in vis], "tris", tris)

# the clothing mask (vertex colours) only drives discards in the game shader; the glTF importer wires it into
# colour and alpha, which hides the body. Preview materials use the textures directly.
for m in bpy.data.materials:
    nt = m.node_tree
    vc = [n for n in nt.nodes if n.type == 'VERTEX_COLOR']
    if not vc:
        continue
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    tex = next(n for n in nt.nodes if n.type == 'TEX_IMAGE' and n.image and n.image.colorspace_settings.name != 'Non-Color'
               and any(l.to_socket.name == 'A' or l.to_node.type == 'MIX' for l in n.outputs['Color'].links))
    nt.links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
    for l in list(bsdf.inputs['Alpha'].links):
        nt.links.remove(l)
    bsdf.inputs['Alpha'].default_value = 1.0
    m.surface_render_method = 'DITHERED'
for o in vis:
    if o.name.startswith("Icosphere"):      # MPFB helper that came along with the export
        o.hide_render = True
vis = [o for o in vis if not o.hide_render]
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for o in vis:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c)
        lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
H = hi.z - lo.z
cx, cy = (lo.x + hi.x) / 2, (lo.y + hi.y) / 2
front = -1.0 if True else 1.0          # MPFB exports face -Y in Blender (glTF +Z)
front = -1.0      # glTF +Z forward imports as Blender -Y
print("REVIEW height %.3f m, faces %s" % (H, "-Y" if front < 0 else "+Y"))

# outdoor light like the reference: warm low sun from camera-left, blue-ish sky fill
w = bpy.data.worlds.new("w"); sc.world = w
bg = w.node_tree.nodes["Background"]
sky = w.node_tree.nodes.new("ShaderNodeTexSky")
try:
    sky.sky_type = 'MULTIPLE_SCATTERING'
except TypeError:
    pass
sky.sun_elevation = math.radians(35)
sky.sun_rotation = math.radians(200)
w.node_tree.links.new(sky.outputs["Color"], bg.inputs["Color"])
bg.inputs["Strength"].default_value = 0.25
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", 'SUN'))
sun.data.energy = 4.0
sun.data.color = (1.0, 0.93, 0.82)
sun.data.angle = math.radians(2)
sun.rotation_euler = (math.radians(55), 0, math.radians(-35 if front < 0 else 145))
sc.collection.objects.link(sun)
ground = bpy.data.meshes.new("g")
import bmesh
bm = bmesh.new(); bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=20); bm.to_mesh(ground)
g = bpy.data.objects.new("ground", ground); g.location.z = lo.z; sc.collection.objects.link(g)
gm = bpy.data.materials.new("gm"); gm.diffuse_color = (0.18, 0.16, 0.1, 1)
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.16, 0.14, 0.08, 1)
gm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
ground.materials.append(gm)

sc.render.engine = 'BLENDER_EEVEE'
try:
    sc.eevee.use_raytracing = True
    sc.eevee.use_shadows = True
except AttributeError:
    pass
sc.view_settings.view_transform = 'AgX'
sc.render.film_transparent = False

cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam


def shoot(path, eye, target, lens, res):
    cam.location = eye
    cam.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat('-Z', 'Y').to_euler()
    cam.data.lens = lens
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


# portrait: head + torso, slightly from the character's right, eye level (reference framing)
chest = Vector((cx, cy, lo.z + H * 0.80))
eye = Vector((cx + 0.55 * -front * -1 * 0.4, cy + front * 1.25, lo.z + H * 0.86))
shoot(os.path.join(out, tag + "_portrait.png"), eye, chest, 50, (800, 960))
# face close-up
headc = Vector((cx, cy, lo.z + H * 0.925))
shoot(os.path.join(out, tag + "_face.png"), headc + Vector((0.12, front * 0.55, 0.02)), headc, 60, (700, 700))
# full body front / side / back as separate renders (stitched by the caller if wanted)
mid = Vector((cx, cy, lo.z + H * 0.5))
for nm, d in (("front", Vector((0, front, 0))), ("side", Vector((1, 0, 0))), ("back", Vector((0, -front, 0)))):
    shoot(os.path.join(out, "%s_full_%s.png" % (tag, nm)), mid + d * 4.2 + Vector((0, 0, 0.1)), mid, 50, (500, 900))
# wireframe close-up of the head (topology check)
for o in vis:
    m = o.modifiers.new("wf", 'WIREFRAME'); m.thickness = 0.0008; m.use_replace = False
shoot(os.path.join(out, tag + "_wire.png"), headc + Vector((0.2, front * 0.6, 0.05)), headc, 60, (700, 700))
print("REVIEW done", out)
