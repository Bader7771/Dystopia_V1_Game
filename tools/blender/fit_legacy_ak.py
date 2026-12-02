"""Fit the supplied Ak47 Rust model to the game's rifle sockets and review it in Blender.

blender -b -P tools/blender/fit_legacy_ak.py -- --review source.glb out_dir
blender -b out_dir/legacy_ak.blend -P tools/blender/fit_legacy_ak.py -- --export ak47.glb
"""
import sys
from math import pi
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

# Art credit: “Ak47 Rust” by Kuba.Bajster, CC BY 4.0.
# https://sketchfab.com/3d-models/ak47-rust-e62f7e5b297046a9872ed362b9706654
SOURCE_ORIGIN = Vector((-1.39, 0.04, -0.44))
SCALE = 0.0612
CONVERSION = Matrix.Scale(SCALE, 4) @ Matrix.Rotation(pi / 2, 4, 'Z') @ Matrix.Translation(-SOURCE_ORIGIN)
MAGAZINE_PARTS = {"010", "025", "029"}
HANDLE_PART = "021"


def part_number(obj):
    return obj.name.split("_", 1)[0].rsplit(".", 1)[-1]


def combine(objects, name):
    assert objects, f"Missing {name} geometry"
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    result = bpy.context.object
    result.name = name
    result.data.name = name
    return result


def add_socket(name, source_position):
    node = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(node)
    node.location = CONVERSION @ Vector(source_position)


def prepare(source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    parts = [obj for obj in bpy.context.scene.objects if obj.type == 'MESH']
    bpy.context.view_layer.update()
    groups = {"Rifle": [], "Magazine": [], "Bolt": []}
    for obj in parts:
        world = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = CONVERSION @ world
        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        part = part_number(obj)
        group = "Magazine" if part in MAGAZINE_PARTS else "Bolt" if part == HANDLE_PART else "Rifle"
        groups[group].append(obj)
    for name, objects in groups.items():
        combine(objects, name)
    for obj in list(bpy.context.scene.objects):
        if obj.type == 'EMPTY':
            bpy.data.objects.remove(obj, do_unlink=True)

    add_socket("Muzzle", (8.24, 0.04, 0.102))
    add_socket("Ejection", (0.64, -0.44, 0.45))
    add_socket("SightFront", (7.73, 0.04, 0.99))
    add_socket("SightRear", (2.12, 0.04, 0.99))
    bpy.ops.file.pack_all()


def render_review(folder):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 22
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    world = bpy.data.worlds.new("Review ambient")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.36, 0.37, 0.40, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.65
    scene.world = world
    for location, power, size in [((1.05, .32, .98), 135, 1.3), ((-.72, -.6, .75), 65, .95), ((.34, .9, .5), 48, .8)]:
        light = bpy.data.lights.new("Review softbox", 'AREA')
        light.energy, light.shape, light.size = power, 'DISK', size
        obj = bpy.data.objects.new(light.name, light)
        scene.collection.objects.link(obj)
        obj.location = location
        obj.rotation_euler = (-obj.location).to_track_quat('-Z', 'Y').to_euler()
    cam = bpy.data.objects.new("Review camera", bpy.data.cameras.new("Review camera"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.data.type = 'ORTHO'
    for name, camera, target, scale, width, height in (
        ("front", (.64, 1.15, .4), (0, .14, -.015), 1.0, 620, 470),
        ("side", (1.5, .12, .10), (0, .12, -.01), 1.03, 760, 415),
        ("rear", (.65, -.86, .45), (0, .11, -.03), 1.02, 620, 470),
        ("icon", (1.36, .43, .52), (0, .12, -.02), 1.05, 256, 256),
    ):
        cam.location = camera
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        cam.data.ortho_scale = scale
        scene.render.resolution_x, scene.render.resolution_y = width, height
        scene.render.filepath = str(folder / f"{name}.png")
        bpy.ops.render.render(write_still=True)


args = sys.argv[sys.argv.index("--") + 1:]
if args[0] == "--review":
    folder = Path(args[2]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    prepare(Path(args[1]).resolve())
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "legacy_ak.blend"))
    render_review(folder)
elif args[0] == "--export":
    bpy.ops.export_scene.gltf(filepath=str(Path(args[1]).resolve()), export_format='GLB', export_animations=False)
