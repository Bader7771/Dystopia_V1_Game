"""Review the game's hand poses on the skinned survivor in Blender.

blender -b -P tools/blender/review_hand_grips.py -- PROJECT OUTPUT [POSE ...]
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Quaternion, Vector

project, output, *requested = sys.argv[sys.argv.index("--") + 1:]
project, output = Path(project), Path(output)
output.mkdir(parents=True, exist_ok=True)
data = (project / "scripts/player/hand_poses.gd").read_text()
poses = json.loads(data.split("const POSES := ", 1)[1].split("\n\n\nstatic func", 1)[0])
digits = ("thumb", "index", "middle", "ring", "pinky")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(project / "assets/models/character/survivor.glb"))
arm = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
for obj in bpy.context.scene.objects:
    if obj.type == "MESH":
        obj.hide_render = obj.name.startswith("Outfit")
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x = 540
scene.render.resolution_y = 400
scene.render.resolution_percentage = 100
scene.display.shading.light = "STUDIO"
scene.display.shading.show_cavity = True
bpy.ops.object.camera_add()
camera = bpy.context.object
camera.data.type = "ORTHO"
camera.data.ortho_scale = .265
scene.camera = camera


def anatomy(side):
    bones = arm.data.bones
    fingers = [[bones[f"{name}_{joint:02}_{side}"] for joint in range(1, 4)] for name in digits]
    wrist = bones[f"hand_{side}"].head_local
    index = fingers[1][0].head_local
    pinky = fingers[4][0].head_local
    knuckles = sum((chain[0].head_local for chain in fingers[1:]), Vector()) / 4
    forward = (knuckles - wrist).normalized()
    across = index - pinky
    x = (across - forward * across.dot(forward)).normalized()
    normal = forward.cross(x).normalized()
    if normal.dot(fingers[0][2].head_local - wrist) < 0:
        normal.negate()
    center = wrist.lerp(knuckles, .65) + normal * .013
    return fingers, forward, x, normal, center


def pose_hand(side, pose):
    fingers, forward, across, normal, center = anatomy(side)
    for digit, chain in enumerate(fingers):
        first = (chain[1].head_local - chain[0].head_local).normalized()
        plane = first.cross(normal).normalized()
        for joint, bone in enumerate(chain):
            rest = bone.matrix_local.to_3x3()
            inverse = rest.inverted()
            direction = ((chain[joint + 1].head_local - bone.head_local).normalized()
                         if joint < 2 else rest.col[1].normalized())
            axis = (plane - direction * plane.dot(direction)).normalized()
            if digit == 0:
                across_palm = (normal * .38 - across * (.82 if joint == 0 else .58) + forward * .32).normalized()
                axis = direction.cross(across_palm).normalized()
            rotation = Quaternion(inverse @ axis, math.radians(pose["flex"][digit][joint]))
            if joint == 0:
                if digit == 0:
                    roll = pose["opposition"] * (-1 if side == "r" else 1)
                    rotation @= Quaternion(inverse @ direction, math.radians(roll))
                spread = (inverse @ direction.cross(across)).normalized()
                rotation = Quaternion(spread, math.radians(pose["spread"][digit])) @ rotation
            pb = arm.pose.bones[bone.name]
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = rotation
    return forward, across, normal, center


for name in requested or poses:
    for side in ("l", "r"):
        forward, across, normal, center = pose_hand(side, poses[name])
        bpy.context.view_layer.update()
        if name == "cigarette":
            palm = Matrix((across, normal, across.cross(normal)))
            for distance in (.28, .62, .94):
                joints = [arm.pose.bones[f"{f}_01_{side}"].head.lerp(
                    arm.pose.bones[f"{f}_02_{side}"].head, distance) for f in ("index", "middle")]
                print("CIGARETTE", side, distance, "gap in palm", tuple(palm @ ((joints[0] + joints[1]) * .5 - center)))
        aim = arm.matrix_world @ (center + forward * .016)
        for view, direction in (("palm", normal + forward * .25), ("side", across + normal * .25), ("back", -normal - forward * .25)):
            camera.location = aim + arm.matrix_world.to_3x3() @ direction * .52
            camera.rotation_euler = (aim - camera.location).to_track_quat("-Z", "Y").to_euler()
            scene.render.filepath = str(output / f"{name}-{side}-{view}.png")
            bpy.ops.render.render(write_still=True)
