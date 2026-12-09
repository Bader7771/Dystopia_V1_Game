"""Replay runtime grip frames with the real item and skinned survivor.

blender -b -P tools/blender/review_item_grips.py -- PROJECT POSES OUTPUT [ITEM ...]
Set GRIP_SAVE_BLEND=1 to save editable scenes alongside the renders.
"""
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.dont_write_bytecode = True

import bpy
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

project_arg, poses_arg, output_arg, *requested = sys.argv[sys.argv.index("--") + 1:]
project, output = Path(project_arg).resolve(), Path(output_arg).resolve()
output.mkdir(parents=True, exist_ok=True)
frames = json.loads(Path(poses_arg).read_text())

# Godot +Y up to Blender +Z up. Use skinning deltas because the two glTF
# importers can assign a different local basis to the same bind joint.
to_blender = Matrix.Rotation(1.5707963267948966, 4, "X")
to_godot = to_blender.inverted()
digits = ("thumb", "index", "middle", "ring", "pinky")
fit_output = os.environ.get("GRIP_FIT_OUTPUT")
fits = {}


def transform(columns):
    matrix = Matrix.Identity(4)
    for col, xyz in enumerate(columns):
        for row, value in enumerate(xyz):
            matrix[row][col] = value
    return to_blender @ matrix @ to_godot


def import_model(path):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    return set(bpy.context.scene.objects) - before


def diagnostic_surface(objects, space=Matrix.Identity(4)):
    vertices, faces = [], []
    for obj in objects:
        if obj.type != "MESH":
            continue
        start = len(vertices)
        vertices.extend(space @ obj.matrix_world @ vertex.co for vertex in obj.data.vertices)
        faces.extend(tuple(start + i for i in face.vertices) for face in obj.data.polygons)
    return BVHTree.FromPolygons(vertices, faces)


def contact_report(body, surface, sides):
    evaluated = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    groups = {group.name: group.index for group in body.vertex_groups}
    for side in sides:
        results = {}
        for digit in digits:
            group = groups[f"{digit}_03_{side}"]
            signed = []
            for point in mesh.vertices:
                if not any(g.group == group and g.weight > 0.65 for g in point.groups):
                    continue
                world = evaluated.matrix_world @ point.co
                hit, normal, _, distance = surface.find_nearest(world)
                if hit is not None:
                    signed.append(distance if (world - hit).dot(normal) >= 0 else -distance)
            if signed:
                results[digit] = tuple(round(1000 * n, 1) for n in
                                       (min(signed), min(map(abs, signed))))
        print(f"CONTACT {side} distal skin min/nearest mm {results}")
    evaluated.to_mesh_clear()


def trim_review_mesh(body, sides):
    """Crop the review mesh at the upper arms using its original skin weights."""
    prefixes = ("upperarm", "lowerarm", "hand", *digits)
    groups = {group.index for group in body.vertex_groups
              if group.name.endswith(tuple("_" + side for side in sides))
              and group.name.startswith(prefixes)}
    keep = {vertex.index for vertex in body.data.vertices
            if sum(weight.weight for weight in vertex.groups if weight.group in groups) > .35}
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    bmesh.ops.delete(mesh, geom=[vertex for vertex in mesh.verts if vertex.index not in keep],
                     context="VERTS")
    mesh.to_mesh(body.data)
    mesh.free()


def review(name, frame):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    character = import_model(project / "assets/models/character/survivor.glb")
    arm = next(obj for obj in character if obj.type == "ARMATURE")
    body = next(obj for obj in character if obj.name == "Survivor.body")
    for obj in character:
        if obj.type == "MESH" and obj != body:
            obj.hide_render = True
    rest = {bone.name: bone.matrix_local.copy() for bone in arm.data.bones}
    # Skeleton pose in camera space. Item geometry remains in its authored GLB
    # space until both rigs are expressed in the same coordinate system.
    arm.matrix_world = transform(frame["skeleton"])
    for bone in arm.pose.bones:
        if bone.name in frame["bones"]:
            bind, pose = map(transform, frame["bones"][bone.name])
            bone.matrix = pose @ bind.inverted() @ rest[bone.name]
            bpy.context.view_layer.update()

    item = import_model(project / frame["model"])
    item_matrix = transform(frame["item"])
    for obj in item:
        if obj.parent not in item:
            obj.matrix_world = item_matrix @ obj.matrix_world
    bpy.context.view_layer.update()
    print("ITEM", name)
    surface = diagnostic_surface(item)
    contact_report(body, surface, frame["sockets"])
    if fit_output:
        from fit_item_grips import fit_hand
        if frame["id"] != "cigarette":
            # Fit in item space so sway, view rotation and camera tilt do not enter the results.
            item_surface = diagnostic_surface(item, item_matrix.inverted())
            fits[name] = {side: fit_hand(side, frame, arm, body, item_matrix, item_surface,
                                        transform, to_godot, digits) for side in frame["sockets"]}
        return
    trim_review_mesh(body, frame["sockets"])
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 900
    scene.render.resolution_y = 640
    scene.render.resolution_percentage = 100
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.display.shading.show_cavity = True
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    scene.camera = camera

    palms = [item_matrix @ transform(socket).translation for socket in frame["sockets"].values()]
    center = sum(palms, Vector()) / len(palms)
    span = max((p - center).length for p in palms)
    views = {
        "front": Vector((-.04, .55, .12)),
        "side": Vector((.52, -.04, .10)),
        "top": Vector((.03, .08, .57)),
        "perspective": Vector((-.26, -.47, .21)),
    }
    for view, offset in views.items():
        offset *= max(1.0, span * 8.0)
        camera.location = center + offset
        camera.rotation_euler = (-offset).to_track_quat("-Z", "Y").to_euler()
        camera.data.type = "PERSP" if view == "perspective" else "ORTHO"
        camera.data.ortho_scale = max(.34, span * 2 + .25)
        camera.data.lens = 46
        camera.data.clip_start = .01
        scene.render.filepath = str(output / f"{name}-{view}.png")
        bpy.ops.render.render(write_still=True)
    if os.environ.get("GRIP_SAVE_BLEND") == "1":
        bpy.ops.wm.save_as_mainfile(filepath=str(output / f"{name}.blend"))


for name in requested or frames:
    review(name, frames[name])

if fit_output:
    from fit_item_grips import write_fits
    write_fits(Path(fit_output), fits)
