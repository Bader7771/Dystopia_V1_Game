"""Render foliage card textures (albedo+alpha and tangent-space normal) from Poly Haven CC0 scans.
blender -b -P render_cards.py -- <source_assets/models dir> <out dir>
"""
import bpy, bmesh, sys, math, os
from mathutils import Vector

src, out = sys.argv[sys.argv.index("--") + 1:][:2]
os.makedirs(out, exist_ok=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 48
    sc.cycles.use_denoising = False
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.render.filter_size = 1.0
    world = bpy.data.worlds.new("w")
    sc.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (1, 1, 1, 1)
    bg.inputs[1].default_value = 1.0
    return sc


def import_obj(path, keep):
    bpy.ops.import_scene.gltf(filepath=path)
    keepers = []
    for ob in list(bpy.data.objects):
        if ob.type == 'MESH' and any(ob.name.startswith(k) for k in keep):
            keepers.append(ob)
        elif ob.type == 'MESH':
            bpy.data.objects.remove(ob)
    return keepers


def wedge(ob, half_angle_deg, min_z=0.0):
    """Keep only faces whose centroid lies in a wedge along +X (Blender coords, Z up)."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    kill = []
    for f in bm.faces:
        c = f.calc_center_median()
        ang = math.degrees(math.atan2(c.y, c.x))
        if abs(ang) > half_angle_deg or c.z < min_z:
            kill.append(f)
    bmesh.ops.delete(bm, geom=kill, context='FACES')
    bm.to_mesh(ob.data)
    bm.free()


def camera(sc, loc, rot, ortho, rx, ry):
    cam = bpy.data.cameras.new("c")
    cam.type = 'ORTHO'
    cam.ortho_scale = ortho
    co = bpy.data.objects.new("c", cam)
    sc.collection.objects.link(co)
    co.location = loc
    co.rotation_euler = rot
    sc.camera = co
    sc.render.resolution_x = rx
    sc.render.resolution_y = ry
    return co


def normal_override(sc):
    """Material that emits the camera-space normal, encoded 0..1 (OpenGL tangent convention for a card facing camera)."""
    m = bpy.data.materials.new("nrm")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    xf = nt.nodes.new("ShaderNodeVectorTransform")
    xf.vector_type = 'NORMAL'
    xf.convert_from = 'WORLD'
    xf.convert_to = 'CAMERA'
    nt.links.new(geo.outputs["Normal"], xf.inputs[0])
    # camera space: +x right, +y up, -z forward -> tangent normal = (x, y, -z)
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(xf.outputs[0], sep.inputs[0])
    neg = nt.nodes.new("ShaderNodeMath"); neg.operation = 'MULTIPLY'; neg.inputs[1].default_value = -1
    nt.links.new(sep.outputs[2], neg.inputs[0])
    comb = nt.nodes.new("ShaderNodeCombineXYZ")
    nt.links.new(sep.outputs[0], comb.inputs[0]); nt.links.new(sep.outputs[1], comb.inputs[1]); nt.links.new(neg.outputs[0], comb.inputs[2])
    mad = nt.nodes.new("ShaderNodeVectorMath"); mad.operation = 'MULTIPLY_ADD'
    mad.inputs[1].default_value = (0.5, 0.5, 0.5); mad.inputs[2].default_value = (0.5, 0.5, 0.5)
    nt.links.new(comb.outputs[0], mad.inputs[0])
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(mad.outputs[0], em.inputs[0])
    o = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(em.outputs[0], o.inputs[0])
    return m


def render_pair(sc, name):
    sc.view_settings.view_transform = 'Standard'
    sc.render.filepath = os.path.join(out, name + "_albedo.png")
    bpy.ops.render.render(write_still=True)
    sc.view_layers[0].material_override = normal_override(sc)
    sc.view_settings.view_transform = 'Raw' if 'Raw' in [i.identifier for i in sc.view_settings.bl_rna.properties['view_transform'].enum_items] else 'Standard'
    sc.cycles.samples = 16
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = 0.0
    sc.render.filepath = os.path.join(out, name + "_normal.png")
    bpy.ops.render.render(write_still=True)
    sc.view_layers[0].material_override = None
    sc.cycles.samples = 48
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = 1.0


def branch_card(model, obj_prefix, name):
    """Top-down render of a wedge of a sapling = one branch spray, base at left, tip at right."""
    sc = reset()
    obs = import_obj(f"{src}/{model}/{model}.gltf", [obj_prefix[:-2]])
    for o in bpy.context.scene.objects:
        o.select_set(False)
    for i, ob in enumerate(obs):
        if ob.parent:
            mw = ob.matrix_world.copy(); ob.parent = None; ob.matrix_world = mw
        ob.location = (0, 0, 0)
        ob.rotation_euler = (0, 0, math.radians(i * 47))
        bpy.context.view_layer.update()
        bpy.context.view_layer.objects.active = ob
        ob.select_set(True)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=False)
        ob.select_set(False)
        wedge(ob, 30, min_z=0.08)
    bpy.context.view_layer.update()
    bb = [ob.matrix_world @ Vector(c) for ob in obs for c in ob.bound_box]
    xmax = max(v.x for v in bb)
    ymax = max(abs(v.y) for v in bb)
    w = xmax
    h = 2 * ymax
    ortho = max(w, h * 2) * 1.02
    camera(sc, (w / 2, 0, 5), (0, 0, 0), ortho, 1024, 512)
    render_pair(sc, name)


def side_card(model, obj_prefix, name):
    sc = reset()
    ob = import_obj(f"{src}/{model}/{model}.gltf", [obj_prefix])[0]
    ob.location = (0, 0, 0)
    bpy.context.view_layer.update()
    bb = [ob.matrix_world @ Vector(c) for c in ob.bound_box]
    h = max(v.z for v in bb)
    camera(sc, (0, -5, h / 2), (math.radians(90), 0, 0), h * 1.02, 512, 512)
    render_pair(sc, name)


def grass_card():
    sc = reset()
    obs = import_obj(f"{src}/grass_medium_01/grass_medium_01.gltf", ["grass_medium_01_mid", "grass_medium_01_large", "grass_medium_01_small"])
    order = [o for o in sorted(obs, key=lambda o: o.name) if not (o.name.startswith("grass_medium_01_mid_a") or o.name.startswith("grass_medium_01_mid_b"))]
    x = 0.0
    for ob in order:
        ob.location = (0, 0, 0)
        bpy.context.view_layer.update()
        bb = [Vector(c) for c in ob.bound_box]
        w = max(v.x for v in bb) - min(v.x for v in bb)
        ob.location = (x - min(v.x for v in bb), 0, -min(v.z for v in bb))
        x += w * 0.72
    total = x
    camera(sc, (total / 2, -5, total / 8), (math.radians(90), 0, 0), total, 2048, 512)
    render_pair(sc, "grass_card")


branch_card("fir_sapling", "fir_sapling_a", "fir_branch")
branch_card("pine_sapling_small", "pine_sapling_small_a", "pine_branch")
side_card("fir_sapling", "fir_sapling_a", "fir_side")
side_card("pine_sapling_small", "pine_sapling_small_a", "pine_side")
grass_card()
print("CARDS DONE")
