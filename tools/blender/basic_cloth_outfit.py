"""Make and review the cream field clothes on the game's existing survivor rig.

blender -b -P tools/blender/basic_cloth_outfit.py -- --review survivor.glb review_folder
blender -b review_folder/basic_cloth_outfit.blend -P tools/blender/basic_cloth_outfit.py -- --export basic_cloth_outfit.glb
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector

GARMENTS = {
    "cloth_facewrap": "Outfit_facewrap",
    "canvas_shirt": "Outfit_canvas_shirt",
    "canvas_pants": "Outfit_canvas_pants",
    "canvas_boots": "Outfit_canvas_boots",
}


def textile(name, tint, seed):
    size = 256
    rng = np.random.default_rng(seed)
    u, v = np.meshgrid(np.arange(size) / size, np.arange(size) / size)
    fibre = np.cos(u * 2 * math.pi * 48) * np.cos(v * 2 * math.pi * 52)
    wear = .54 * np.sin(13 * u + np.sin(v * 25)) + .46 * np.cos(13 * v - u * 11)
    variation = .93 + .12 * wear + .04 * fibre + .07 * rng.random((size, size))
    tex = bpy.data.images.new(name, width=size, height=size)
    rgb = np.clip(variation[..., None] * np.array(tint), 0, 1)
    tex.pixels.foreach_set(np.concatenate((rgb, np.ones((size, size, 1))), axis=2).astype('float32').ravel())
    tex.pack()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    node = mat.node_tree.nodes.new('ShaderNodeTexImage')
    node.image = tex
    shader = mat.node_tree.nodes["Principled BSDF"]
    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .89
    return mat


def recolor(source, name, base, edge=None, edge_height=0):
    original = bpy.data.objects[source]
    copy = original.copy()
    copy.data = original.data.copy()
    bpy.context.collection.objects.link(copy)
    copy.name = name
    copy.data.name = name
    copy.data.materials.clear()
    copy.data.materials.append(base)
    if name == GARMENTS["canvas_pants"]:
        # Give the loose canvas a little more clearance over the calves during crouches.
        for vertex in copy.data.vertices:
            z = (copy.matrix_world @ vertex.co).z
            taper = max(0, min(1, (z - .16) / .10, (.80 - z) / .13))
            outward = Vector((vertex.normal.x, vertex.normal.y, 0))
            vertex.co += outward * (.006 * taper)
    if edge:
        copy.data.materials.append(edge)
        bm = bmesh.new()
        bm.from_mesh(copy.data)
        bmesh.ops.bisect_plane(
            bm, geom=[*bm.verts, *bm.edges, *bm.faces], dist=0.00001,
            plane_co=copy.matrix_world.inverted() @ Vector((0, 0, edge_height)),
            plane_no=copy.matrix_world.to_3x3().transposed() @ Vector((0, 0, 1)),
        )
        bm.to_mesh(copy.data)
        bm.free()
    for polygon in copy.data.polygons:
        if edge:
            height = sum((copy.matrix_world @ copy.data.vertices[i].co).z for i in polygon.vertices) / len(polygon.vertices)
            polygon.material_index = 1 if height < edge_height else 0
        else:
            polygon.material_index = 0
    return copy


def facewrap(rig, canvas, hem):
    # Loose lower-face scarf with an exposed crown, layered hem and an asymmetric drape.
    rings = [
        (1.700, 1.663, 1.644, .091, .122, .099, .055),
        (1.694, 1.657, 1.638, .091, .123, .100, .055),
        (1.661, 1.626, 1.607, .091, .125, .099, .051),
        (1.631, 1.597, 1.587, .088, .128, .095, .043),
        (1.597, 1.581, 1.579, .084, .127, .092, .033),
        (1.577, 1.572, 1.573, .083, .146, .088, .028),
        (1.554, 1.562, 1.566, .085, .119, .086, .026),
        (1.518, 1.551, 1.561, .089, .138, .085, .023),
        (1.475, 1.538, 1.551, .100, .111, .080, .022),
    ]
    segments = 48
    vertices, faces = [], []
    for row, (tip, side, back, width, depth, rear, center) in enumerate(rings):
        for step in range(segments):
            angle = math.tau * step / segments
            forward = math.cos(angle)
            across = math.sin(angle)
            toward = max(forward, 0)
            behind = max(-forward, 0)
            fold = math.sin(angle * 3 + row * 1.3) * (.001 + .00045 * row)
            height = side + (tip - side) * toward ** 2.7 + (back - side) * behind ** 1.5
            height += math.sin(angle + .45) * .006 * toward * row / len(rings)
            vertices.append(((width + fold) * across, -(center + forward * ((depth if forward >= 0 else rear) + fold)), height))
    for row in range(len(rings) - 1):
        for i in range(segments):
            nxt = (i + 1) % segments
            faces.append((row * segments + i, (row + 1) * segments + i,
                          (row + 1) * segments + nxt, row * segments + nxt))

    # Sewn tie ends on the right rear quarter. The strips taper and follow the neck.
    for offset in (0.0, .020):
        base = len(vertices)
        for x, y, z, width in ((.052, .053, 1.627, .022), (.065, .063, 1.603, .018),
                               (.075, .059, 1.566, .015), (.069, .054, 1.535, .012)):
            vertices.extend([(x - width / 2 + offset, y, z + offset * .42),
                             (x + width / 2 + offset, y - .006, z + offset * .42)])
        for i in range(3):
            faces.append(tuple(base + j for j in (2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2)))
    mesh = bpy.data.meshes.new("Field scarf")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(GARMENTS["cloth_facewrap"], mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(canvas)
    mesh.materials.append(hem)
    uv = mesh.uv_layers.new()
    for poly in mesh.polygons:
        poly.use_smooth = True
        poly.material_index = 1 if poly.index < segments or poly.index >= (len(rings) - 1) * segments else 0
        for i in poly.loop_indices:
            index = mesh.loops[i].vertex_index
            if index < len(rings) * segments:
                row, section = divmod(index, segments)
                section = segments if section == 0 and poly.index % segments == segments - 1 else section
                uv.data[i].uv = (section / segments, row / (len(rings) - 1))
            else:
                uv.data[i].uv = ((index % 2) * .15, (index % 8) * .13)
    obj.parent = rig
    obj.matrix_parent_inverse = rig.matrix_world.inverted()
    mod = obj.modifiers.new("Survivor rig", "ARMATURE")
    mod.object = rig
    head = obj.vertex_groups.new(name="head")
    neck = obj.vertex_groups.new(name="neck_01")
    for vertex in mesh.vertices:
        weight = max(0, min(1, (vertex.co.z - 1.51) / .12))
        if weight > 0:
            head.add([vertex.index], weight, 'REPLACE')
        if weight < 1:
            neck.add([vertex.index], 1 - weight, 'REPLACE')


def prepare(source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    bpy.context.view_layer.update()
    rig = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
    cotton = textile("WeatheredIvoryCotton", (.76, .73, .64), 55)
    canvas = textile("UndyedFieldCanvas", (.83, .79, .686), 69)
    wrap = textile("OatmealScarf", (.65, .595, .48), 95)
    trim = textile("DustyCanvasTrim", (.47, .405, .31), 17)
    boot = textile("SandBootCanvas", (.58, .506, .375), 84)
    sole = textile("WornBootSole", (.295, .254, .19), 12)
    recolor("Outfit_shirt", GARMENTS["canvas_shirt"], cotton)
    recolor("Outfit_pants", GARMENTS["canvas_pants"], canvas, trim, .19)
    recolor("Outfit_boots", GARMENTS["canvas_boots"], boot, sole, .036)
    facewrap(rig, wrap, trim)


def review(folder):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 22
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.world = bpy.data.worlds.new("Fitting studio")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (.39, .42, .44, 1)
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = .54
    for at, power in (((1.2, -2, 3), 190), ((-1.5, .6, 2.3), 120), ((.4, -2, 2.6), 80)):
        lamp = bpy.data.lights.new("Softbox", 'AREA')
        lamp.energy, lamp.shape, lamp.size = power, 'DISK', 2.2
        obj = bpy.data.objects.new(lamp.name, lamp)
        sc.collection.objects.link(obj)
        obj.location = at
        obj.rotation_euler = (Vector((0, 0, 1)) - obj.location).to_track_quat('-Z', 'Y').to_euler()
    cam = bpy.data.objects.new("Fitting camera", bpy.data.cameras.new("Fitting camera"))
    sc.collection.objects.link(cam)
    cam.data.type = 'ORTHO'
    sc.camera = cam
    models = [o for o in sc.objects if o.type == 'MESH']
    for ob in models:
        # The body colour attribute is the game's clothing-discard mask.
        if ".body" not in ob.name:
            continue
        for mat in ob.data.materials:
            shader = mat.node_tree.nodes.get("Principled BSDF")
            for node in mat.node_tree.nodes:
                if node.type == 'TEX_IMAGE' and node.image and node.image.colorspace_settings.name == 'sRGB':
                    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
                    break
            for link in list(shader.inputs["Alpha"].links):
                mat.node_tree.links.remove(link)
            mask = mat.node_tree.nodes.new("ShaderNodeVertexColor")
            mask.layer_name = ob.data.color_attributes[0].name
            channels = mat.node_tree.nodes.new("ShaderNodeVectorMath")
            channels.operation = 'DOT_PRODUCT'
            channels.inputs[1].default_value = (1.0, 0.0, 1.0)
            mat.node_tree.links.new(mask.outputs["Color"], channels.inputs[0])
            total = mat.node_tree.nodes.new("ShaderNodeMath")
            total.operation = 'ADD'
            mat.node_tree.links.new(channels.outputs["Value"], total.inputs[0])
            mat.node_tree.links.new(mask.outputs["Alpha"], total.inputs[1])
            keep = mat.node_tree.nodes.new("ShaderNodeMath")
            keep.operation = 'LESS_THAN'
            keep.inputs[1].default_value = 0.5
            mat.node_tree.links.new(total.outputs[0], keep.inputs[0])
            mat.node_tree.links.new(keep.outputs[0], shader.inputs["Alpha"])

    def shot(label, visible, pos, target, scale, size):
        for obj in models:
            obj.hide_render = obj.name not in visible
        cam.location = pos
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        cam.data.ortho_scale = scale
        sc.render.resolution_x, sc.render.resolution_y = size
        sc.render.filepath = str(folder / (label + ".png"))
        bpy.ops.render.render(write_still=True)

    dressed = set(GARMENTS.values()) | {m.name for m in models if m.name.endswith((".body", ".high-poly", ".eyebrow001", ".eyelashes02"))}
    for label, pos in (("front", (.32, -3, 1.23)), ("side", (3, -.06, 1.26)), ("back", (-.25, 3, 1.26))):
        shot(label, dressed, pos, (0, 0, .91), 2.02, (530, 690))
    for id, name in GARMENTS.items():
        obj = bpy.data.objects[name]
        points = [obj.matrix_world @ Vector(p) for p in obj.bound_box]
        lo = Vector(map(min, zip(*points)))
        hi = Vector(map(max, zip(*points)))
        target = (lo + hi) / 2
        shot(id, {name}, target + Vector((.34, -1.2, .34)), target, max(hi - lo) * 1.24, (256, 256))


def export(path):
    bpy.ops.object.select_all(action='DESELECT')
    for name in GARMENTS.values():
        bpy.data.objects[name].select_set(True)
    next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE').select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format='GLB', use_selection=True,
                             export_vertex_color='ACTIVE', export_animations=False)


args = sys.argv[sys.argv.index("--") + 1:]
if args[0] == "--review":
    folder = Path(args[2]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    prepare(Path(args[1]).resolve())
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "basic_cloth_outfit.blend"))
    review(folder)
elif args[0] == "--export":
    export(Path(args[1]).resolve())
