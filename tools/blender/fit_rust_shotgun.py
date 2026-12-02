"""Fit and refinish jeod007's Rust Double Barrel Shotgun for the game.

The adapted shotgun model and its icon are CC BY-NC-SA 4.0.
blender -b -P tools/blender/fit_rust_shotgun.py -- --review source.glb output_dir
blender -b output_dir/rust_shotgun.blend -P tools/blender/fit_rust_shotgun.py -- --export shotgun.glb
"""
import sys
from math import pi
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector

SOURCE = "https://sketchfab.com/3d-models/rust-double-barrel-shotgun-d97444ed26ca489ca1b7a82fcf8d79dd"
LICENSE = "https://creativecommons.org/licenses/by-nc-sa/4.0/"
ORIGIN = Vector((-.662, .67, .48))
FIT = Matrix.Scale(.133, 4) @ Matrix.Rotation(pi, 4, 'Z') @ Matrix.Translation(-ORIGIN)


def image(name, rgb, color=True):
    size = rgb.shape[0]
    img = bpy.data.images.new(name, width=size, height=size)
    img.colorspace_settings.name = 'sRGB' if color else 'Non-Color'
    rgba = np.concatenate((rgb, np.ones((size, size, 1))), axis=2)
    img.pixels.foreach_set(rgba.astype('float32').ravel())
    img.pack()
    return img


def noise_layer(rng, size, cells):
    field = rng.random((cells, cells))
    coords = np.arange(size) * cells / size
    low = coords.astype(int)
    high = (low + 1) % cells
    mix = coords - low
    mix = mix * mix * (3 - 2 * mix)
    strip = field[:, low] * (1 - mix) + field[:, high] * mix
    return strip[low, :] * (1 - mix[:, None]) + strip[high, :] * mix[:, None]


def worn_metal():
    size = 512
    rng = np.random.default_rng(911)
    coarse = noise_layer(rng, size, 12)
    medium = noise_layer(rng, size, 34)
    grains = rng.random((size, size))
    rust = np.clip((coarse * 0.65 + medium * 0.35 - 0.63) * 5, 0, 1)
    brushed = (noise_layer(rng, size, 160) * .12 + grains * .07 + .81)[..., None]
    steel = brushed * np.array([.49, .52, .54])
    oxide = (.61 + medium * .35 + grains * .08)[..., None] * np.array([.34, .126, .047])
    albedo = image("SilverPatina", steel * (1 - rust[..., None]) + oxide * rust[..., None])
    roughness = .38 + grains * .13 + rust * .36
    metallic = .74 - rust * .60
    packed = image("SilverPatina_ORM", np.stack((np.ones_like(rust), roughness, metallic), axis=2), False)

    mat = bpy.data.materials.new("Worn silver and iron oxide")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    shader = nodes["Principled BSDF"]
    color_node = nodes.new('ShaderNodeTexImage')
    color_node.image = albedo
    links.new(color_node.outputs["Color"], shader.inputs["Base Color"])
    packed_node = nodes.new('ShaderNodeTexImage')
    packed_node.image = packed
    channels = nodes.new('ShaderNodeSeparateColor')
    links.new(packed_node.outputs["Color"], channels.inputs["Color"])
    links.new(channels.outputs["Green"], shader.inputs["Roughness"])
    links.new(channels.outputs["Blue"], shader.inputs["Metallic"])
    return mat


def finish_stock(mat):
    size = 512
    rng = np.random.default_rng(404)
    u, v = np.meshgrid(np.arange(size) / size, np.arange(size) / size)
    knots = noise_layer(rng, size, 8)
    grain = np.sin(2 * pi * (v * 32 + knots * 1.15 + np.sin(u * pi * 4) * .22))
    pores = rng.random((size, size))
    value = (.79 + grain * .12 + knots * .12 + pores * .085)[..., None]
    tex = image("WeatheredTimber", value * np.array([.34, .205, .103]))
    node = mat.node_tree.nodes.new('ShaderNodeTexImage')
    node.image = tex
    shader = mat.node_tree.nodes["Principled BSDF"]
    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .78


def empty(name, position, parent=None):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    obj.location = position
    return obj


def combine(meshes, name):
    bpy.ops.object.select_all(action='DESELECT')
    for obj in meshes:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    obj.data.name = name
    return obj


def project_finish(obj):
    mesh = obj.data
    uv = mesh.uv_layers.active or mesh.uv_layers.new()
    for polygon in mesh.polygons:
        axis = max(range(3), key=lambda i: abs(polygon.normal[i]))
        u, v = ((1, 2), (0, 2), (0, 1))[axis]
        for i in polygon.loop_indices:
            pos = mesh.vertices[mesh.loops[i].vertex_index].co
            uv.data[i].uv = (pos[u] * 2.7, pos[v] * 2.7)


def prepare(source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    body = bpy.data.objects["Body"]
    action = bpy.data.objects["Cube.001"]
    cartridge_roots = [bpy.data.objects[name] for name in ("Cylinder.014", "Cylinder.017")]
    excluded = {n for root in cartridge_roots for n in [root, *root.children_recursive]}
    meshes = [o for o in body.children_recursive if o.type == 'MESH' and o not in excluded]
    moving = set(action.children_recursive)
    silver = worn_metal()
    finish_stock(bpy.data.materials["DB_Wood"])
    brass = bpy.data.materials["DB_Yellow"].node_tree.nodes["Principled BSDF"]
    brass.inputs["Base Color"].default_value = (.27, .18, .064, 1)
    brass.inputs["Roughness"].default_value = .67
    bpy.context.view_layer.update()
    for obj in meshes:
        matrix = FIT @ obj.matrix_world
        obj.parent = None
        obj.matrix_world = matrix
        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        for slot in obj.material_slots:
            material = slot.material
            if material and material.name.startswith(("DB_Redmetal", "DB_Copper", "DB_Ageddarkmetal", "DB_Brightmetal", "DB_Newdarkmetal")):
                slot.material = silver
    for obj in list(bpy.context.scene.objects):
        if obj not in meshes:
            bpy.data.objects.remove(obj, do_unlink=True)

    stationary = [o for o in meshes if o not in moving]
    hinged = [o for o in meshes if o in moving]
    receiver = combine(stationary, "Receiver")
    barrels = combine(hinged, "BarrelAssembly")
    for obj in (receiver, barrels):
        project_finish(obj)
        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.material_slot_remove_unused()
    pivot = FIT @ Vector((-.662, -1.314, .635))
    hinge = empty("BreakAction", pivot)
    barrels.parent = hinge
    barrels.location = -pivot
    for side, x in (("L", -.336), ("R", -.988)):
        empty("Muzzle" + side, FIT @ Vector((x, -4.24, 1.046)) - pivot, hinge)
        empty("Chamber" + side, FIT @ Vector((x, -.74, 1.046)) - pivot, hinge)
    empty("SightFront", FIT @ Vector((-.662, -3.97, 1.325)) - pivot, hinge)
    empty("SightRear", FIT @ Vector((-.662, -.87, 1.25)))
    receiver["creator"] = "jeod007"
    receiver["source"] = SOURCE
    receiver["license"] = LICENSE
    receiver["changes"] = "Rescaled, silver/iron-oxide finish, animated-part separation and game sockets"
    bpy.ops.file.pack_all()


def review(folder):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 22
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    world = bpy.data.worlds.new("Studio")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (.35, .37, .41, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = .58
    scene.world = world
    for at, power in (((1.1, .3, 1.0), 105), ((-.7, -.55, .75), 68), ((.35, .9, .4), 38)):
        light = bpy.data.lights.new("Softbox", 'AREA')
        light.energy, light.shape, light.size = power, 'DISK', 1.0
        lamp = bpy.data.objects.new(light.name, light)
        scene.collection.objects.link(lamp)
        lamp.location = at
        lamp.rotation_euler = (-lamp.location).to_track_quat('-Z', 'Y').to_euler()
    camera = bpy.data.objects.new("Review camera", bpy.data.cameras.new("Review camera"))
    scene.collection.objects.link(camera)
    scene.camera = camera
    camera.data.type = 'ORTHO'
    for label, at, target, scale, width, height in (
        ("front", (.30, 1.35, .37), (0, .29, .05), .77, 640, 460),
        ("side", (1.6, .12, .14), (0, .10, -.01), 1.13, 760, 440),
        ("rear", (.60, -.87, .43), (0, .11, .01), 1.12, 640, 470),
        ("open", (.83, -.25, .50), (0, .23, .001), .85, 640, 470),
        ("icon", (1.30, .45, .53), (0, .10, -.015), 1.07, 256, 256),
    ):
        bpy.data.objects["BreakAction"].rotation_euler.x = -.64 if label == "open" else 0
        camera.location = at
        camera.rotation_euler = (Vector(target) - camera.location).to_track_quat('-Z', 'Y').to_euler()
        camera.data.ortho_scale = scale
        scene.render.resolution_x, scene.render.resolution_y = width, height
        scene.render.filepath = str(folder / f"{label}.png")
        bpy.ops.render.render(write_still=True)


args = sys.argv[sys.argv.index("--") + 1:]
if args[0] == "--review":
    folder = Path(args[2]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    prepare(Path(args[1]).resolve())
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "rust_shotgun.blend"))
    review(folder)
elif args[0] == "--export":
    bpy.ops.export_scene.gltf(filepath=str(Path(args[1]).resolve()), export_format='GLB',
                             export_animations=False, export_extras=True)
