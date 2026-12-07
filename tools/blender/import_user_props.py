"""Bring the user's supplied Sketchfab props into the game unchanged in look: only the scale / pivot are fixed.

  military_box.glb  -> assets/models/monument/military_box.glb   (replaces the old military crate models)
  sleeping bag.glb  -> assets/models/survival/sleeping_bag.glb    (placeable sleeping bag)

The Sketchfab wrappers carry 0.01 / 100x scales; every transform is applied, the model is centred on X/Y (Blender),
its lowest point put on Z = 0 (the ground), its longest horizontal side scaled to `length` metres and laid along
Blender Y (= glTF / Godot Z), and the meshes are joined into one object. Materials and textures are kept as supplied.

Run: blender -b -P tools/blender/import_user_props.py -- <src.glb> <out.glb> <length_m> <name> [--icon <out.png>] [--center]
(--icon also renders a 256 px inventory icon with the same studio set-up as the other item icons;
 --center puts the pivot at the middle instead of on the ground)

Starter rock (TEMPORARY stand-in until the user's own rock model arrives - then run the same line on that file):
  blender -b -P tools/blender/import_user_props.py -- assets/models/survival/stone_pickup.glb \
      assets/models/items/rock.glb 0.13 Rock --center --largest-part --icon assets/icons/rock.png
"""
import bpy, sys, math
from mathutils import Vector, Matrix

a = sys.argv[sys.argv.index("--") + 1:]
src, out, length, name = a[0], a[1], float(a[2]), a[3]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
for m in meshes:
    mw = m.matrix_world.copy()
    m.parent = None
    m.matrix_world = mw
for o in list(bpy.data.objects):
    if o.type != 'MESH':
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action='DESELECT')
for m in meshes:
    m.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(meshes) > 1:
    bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active
# --largest-part: keep only the biggest loose piece (a single stone out of a pile)
if "--largest-part" in a:
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=0.0005)     # UV-seam splits would otherwise count as separate pieces
    bpy.ops.mesh.separate(type='LOOSE')
    bpy.ops.object.mode_set(mode='OBJECT')
    parts = [o for o in bpy.data.objects if o.type == 'MESH']
    def vol(o):
        xs = [v.co for v in o.data.vertices]
        lo = Vector(map(min, *zip(*[(c.x, c.y, c.z) for c in xs]))) if False else Vector((min(c.x for c in xs), min(c.y for c in xs), min(c.z for c in xs)))
        hi = Vector((max(c.x for c in xs), max(c.y for c in xs), max(c.z for c in xs)))
        d = hi - lo
        return d.x * d.y * d.z
    keep = max(parts, key=vol)
    for o in parts:
        if o is not keep:
            bpy.data.objects.remove(o, do_unlink=True)
    ob = keep
    bpy.context.view_layer.objects.active = ob
    print("LARGEST PART", len(parts), "parts, kept", len(ob.data.vertices), "verts")
ob.name = name
ob.data.name = name


def bounds():
    lo = Vector((1e9,) * 3)
    hi = Vector((-1e9,) * 3)
    for v in ob.data.vertices:
        lo = Vector(map(min, lo, v.co))
        hi = Vector(map(max, hi, v.co))
    return lo, hi


# straighten: the yaw (about Blender Z) with the smallest footprint (the sleeping bag sits diagonally in its file)
pts = [v.co.copy() for v in ob.data.vertices]
best = (1e18, 0.0)
for step in range(180):
    ang = math.radians(step * 0.5)
    ca, sa = math.cos(ang), math.sin(ang)
    xs = [p.x * ca - p.y * sa for p in pts]
    ys = [p.x * sa + p.y * ca for p in pts]
    area = (max(xs) - min(xs)) * (max(ys) - min(ys))
    if area < best[0]:
        best = (area, ang)
if abs(best[1]) > 1e-4:
    ob.data.transform(Matrix.Rotation(best[1], 4, 'Z'))
    print("STRAIGHTENED", name, round(math.degrees(best[1]), 1), "deg")
lo, hi = bounds()
size = hi - lo
# longest horizontal side along Y (Godot Z)
if size.x > size.y:
    ob.data.transform(Matrix.Rotation(math.pi / 2, 4, 'Z'))
    lo, hi = bounds()
    size = hi - lo
k = length / size.y
c = (lo + hi) * 0.5
# --center: pivot in the middle of the object (held items gripped round their centre, e.g. the starter rock)
ob.data.transform(Matrix.Scale(k, 4) @ Matrix.Translation(Vector((-c.x, -c.y, -c.z if "--center" in a else -lo.z))))
lo, hi = bounds()
for p in ob.data.polygons:
    p.use_smooth = p.use_smooth   # keep supplied shading
print("SIZE", name, tuple(round(x, 3) for x in (hi - lo)))
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, export_animations=False, export_yup=True)
print("WROTE", out)


def studio_icon(path, elev=34, azim=-58, lens=50, pad=1.0):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 96
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = 256
    sc.view_settings.view_transform = 'AgX'
    sc.view_settings.look = 'None'
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.47, 0.5, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    bpy.context.view_layer.update()
    lo, hi = bounds()
    ctr = (lo + hi) / 2
    rad = (hi - lo).length / 2
    for (e, az, energy, col, size) in ((55, -120, 60, (1.0, 0.93, 0.82), 1.2), (20, 70, 25, (0.75, 0.85, 1.0), 2.0), (-10, 180, 18, (1, 1, 1), 1.0)):
        ld = bpy.data.lights.new("l", 'AREA'); ld.energy = energy * (rad / 0.3) ** 2; ld.color = col; ld.size = size * rad
        lo_ = bpy.data.objects.new("l", ld); sc.collection.objects.link(lo_)
        d = Vector((math.cos(math.radians(e)) * math.cos(math.radians(az)), math.cos(math.radians(e)) * math.sin(math.radians(az)), math.sin(math.radians(e))))
        lo_.location = ctr + d * rad * 4
        lo_.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
    cd = bpy.data.cameras.new("c"); cd.lens = lens
    co = bpy.data.objects.new("c", cd); sc.collection.objects.link(co)
    d = Vector((math.cos(math.radians(elev)) * math.cos(math.radians(azim)), math.cos(math.radians(elev)) * math.sin(math.radians(azim)), math.sin(math.radians(elev))))
    fov = 2 * math.atan(18 / lens)
    co.location = ctr + d * (rad * pad / math.sin(fov / 2))
    co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = co
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("ICON", path)


if "--icon" in a:
    studio_icon(a[a.index("--icon") + 1])
