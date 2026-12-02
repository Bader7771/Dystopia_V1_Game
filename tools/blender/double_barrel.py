"""Author and review the side-by-side in Blender before exporting its reviewed scene.

blender -b -P tools/blender/double_barrel.py -- --review /absolute/review-folder
blender -b /absolute/review-folder/double_barrel.blend -P tools/blender/double_barrel.py -- --export /absolute/shotgun.glb
"""
import math
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Vector


def material(name, color, roughness, metallic=0.0, texture=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    if texture:
        node = mat.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = texture
        mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    return mat


def painted_texture(name, wood=False):
    size = 256
    u, v = np.meshgrid(np.linspace(0, 1, size, endpoint=False), np.linspace(0, 1, size, endpoint=False))
    rng = np.random.default_rng(37 if wood else 23)
    grain = rng.random((size, size))
    marks = np.sin(u * 13 * math.tau + v * 9) * np.sin(v * 7 * math.tau - u * 10)
    if wood:
        pores = np.sin(u * 82 * math.tau + np.sin(v * math.tau) * 2.1 + marks * 0.8)
        factor = 0.86 + 0.12 * pores + 0.09 * marks + 0.14 * grain
        rgb = factor[..., None] * [0.24, 0.115, 0.043]
    else:
        oxide = np.clip((marks + grain * 0.55 - 0.59) * 0.85, 0, 1)[..., None]
        rgb = (0.86 + grain * 0.2)[..., None] * [0.105, 0.113, 0.112] + oxide * [0.18, 0.063, 0.012]
    img = bpy.data.images.new(name, width=size, height=size)
    img.pixels.foreach_set(np.concatenate((rgb, np.ones((size, size, 1))), axis=2).astype("float32").ravel())
    img.pack()
    return img


def ring_mesh(name, sections, surface, x=0.0, segments=24, closed=False, lining=None):
    # Rings are laid out along Blender +Y, which is forward after glTF export.
    vertices = [(x + rx * math.cos(i * math.tau / segments), y, z + rz * math.sin(i * math.tau / segments))
                for y, z, rx, rz in sections for i in range(segments)]
    span = len(sections) if closed else len(sections) - 1
    faces = [(r * segments + i, ((r + 1) % len(sections)) * segments + i,
              ((r + 1) % len(sections)) * segments + (i + 1) % segments, r * segments + (i + 1) % segments)
             for r in range(span) for i in range(segments)]
    if not closed:
        faces += [tuple(range(segments)), tuple(len(vertices) - 1 - j for j in range(segments))]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(ob)
    mesh.materials.append(surface)
    if lining:
        mesh.materials.append(lining)
    uv = mesh.uv_layers.new()
    for face in mesh.polygons:
        face.use_smooth = face.index < span * segments
        ring = face.index // segments
        if lining and ring in (4, 5, 6):
            face.material_index = 1
        for idx in face.loop_indices:
            vi = mesh.loops[idx].vertex_index
            angle = vi % segments
            if angle == 0 and face.index % segments == segments - 1:
                angle = segments
            uv.data[idx].uv = (angle / segments, (vertices[vi][1] + 0.44) * 2.0)
    return ob


def box(name, location, size, mat, bevel=0.003):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = obj.modifiers.new("Soft edges", "BEVEL")
    mod.width, mod.segments = bevel, 3
    obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
    obj.data.materials.append(mat)
    return obj


def empty(name, location, parent=None):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.parent, obj.location = parent, location
    return obj


def set_local(obj, parent):
    obj.parent = parent
    obj.location -= parent.location


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    steel = material("Oxidized steel", (0.28, 0.26, 0.24), 0.72, 0.53, painted_texture("OxidizedSteel"))
    wood = material("Oiled walnut", (0.39, 0.24, 0.13), 0.79, texture=painted_texture("OiledWalnut", True))
    bore = material("Dark bore", (0.023, 0.022, 0.019), 0.85, 0.25)
    brass = material("Dull brass", (0.39, 0.25, 0.078), 0.65, 0.34)
    ring_mesh("WalnutStock", [(-0.427, -0.052, .022, .064), (-0.409, -.05, .024, .065),
              (-.34, -.046, .025, .056), (-.24, -.027, .021, .043),
              (-.16, -.021, .017, .038), (-.11, -.012, .017, .035), (-.064, .007, .021, .032)], wood)
    ring_mesh("ButtPlate", [(-.438, -.052, .020, .060), (-.433, -.052, .022, .064),
              (-.425, -.052, .023, .065)], steel)
    ring_mesh("Receiver", [(-.08, .016, .022, .034), (-.064, .014, .024, .037),
              (.021, .019, .028, .039), (.057, .021, .034, .04), (.064, .019, .034, .039), (.092, .01, .025, .024)], steel)
    box("OpeningLatch", (0.0, -.044, .051), (.023, .05, .008), steel)
    box("TriggerGuard", (0.0, .005, -.039), (.013, .085, .007), steel)
    for y in (-.034, .046):
        box("GuardReturn", (0.0, y, -.026), (.013, .009, .027), steel)
    trigger = box("Trigger", (0.0, .012, -.022), (.007, .014, .026), steel)
    trigger.rotation_euler.x = -.28
    pivot = empty("BreakAction", (0, .085, .001))
    for side, x in (("L", -.017), ("R", .017)):
        # Outside, muzzle bevel, dark interior and open chamber form one continuous hollow mesh.
        barrel = ring_mesh("Barrel" + side, [(.055, .041, .0155, .0155), (.126, .041, .0155, .0155),
            (.21, .041, .0128, .0128), (.601, .041, .0119, .0119), (.606, .041, .0113, .0113),
            (.606, .041, .0085, .0085), (.15, .041, .0085, .0085), (.055, .041, .009, .009)],
            steel, x, closed=True, lining=bore)
        set_local(barrel, pivot)
        empty("Muzzle" + side, (x, .611 - .085, .040), pivot)
        empty("Chamber" + side, (x, .051 - .085, .040), pivot)
    fore = ring_mesh("WalnutForeEnd", [(.116, .011, .020, .019), (.137, .009, .027, .023),
                     (.20, .009, .029, .024), (.285, .011, .027, .021), (.335, .016, .019, .014)], wood)
    set_local(fore, pivot)
    set_local(box("TopRib", (0, .334, .050), (.01, .53, .006), steel, .0012), pivot)
    set_local(box("Bead", (0, .594, .055), (.0035, .009, .005), brass, .0012), pivot)
    empty("SightRear", (0, .086, .058))
    empty("SightFront", (0, .594, .058))
    for sx in (-1, 1):
        pin = box("HingePin", (sx * .027, .068, .013), (.004, .017, .017), steel, .004)
        pin.rotation_euler.x = math.pi / 8


def review(folder):
    folder.mkdir(parents=True, exist_ok=True)
    build()
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "double_barrel.blend"))
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 20
    scene.cycles.use_denoising = True
    scene.world = bpy.data.worlds.new("Studio ambient")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.36, .37, .39, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .6
    for xyz, power, size in (((-1.1, .45, 1.15), 95, 1), ((.7, -.45, .7), 36, .8), ((.35, .78, .5), 48, .7)):
        light = bpy.data.lights.new("Softbox", "AREA")
        light.energy, light.shape, light.size = power, "DISK", size
        obj = bpy.data.objects.new("Softbox", light)
        scene.collection.objects.link(obj)
        obj.location = xyz
        obj.rotation_euler = (-obj.location).to_track_quat("-Z", "Y").to_euler()
    cam = bpy.data.objects.new("Review camera", bpy.data.cameras.new("Review camera"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.type = "ORTHO"
    scene.render.film_transparent = True
    for name, eye, scale, size in (
        ("front", (.065, 1.5, .13), .18, 512),
        ("side", (1.65, .14, .40), 1.24, 640),
        ("rear", (.53, -.95, .28), .86, 560),
        ("icon", (1.28, .67, .77), 1.14, 256),
    ):
        cam.location = eye
        target = Vector((0, .55 if name == "front" else .07, 0))
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        cam.data.ortho_scale = scale
        scene.render.resolution_x = scene.render.resolution_y = size
        scene.render.filepath = str(folder / (name + ".png"))
        bpy.ops.render.render(write_still=True)


args = sys.argv[sys.argv.index("--") + 1:]
if args[0] == "--review":
    review(Path(args[1]).resolve())
elif args[0] == "--export":
    bpy.ops.export_scene.gltf(filepath=str(Path(args[1]).resolve()), export_format="GLB",
                             export_apply=True, export_animations=False)
