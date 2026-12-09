"""Build the door lock in Blender. Pass a directory after -- for review renders."""
from pathlib import Path
import sys

import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
bpy.ops.wm.read_factory_settings(use_empty=True)


def metal(name, color, metallic):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.diffuse_color = (*color, 1)
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = 0.83
    return mat


def box(name, size, at, mat, bevel, angle=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at, rotation=(0, angle, 0))
    ob = bpy.context.object
    ob.name = name
    ob.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    ob.data.materials.append(mat)
    modifier = ob.modifiers.new("Filed edges", "BEVEL")
    modifier.width = bevel
    modifier.segments = 2
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    modifier = ob.modifiers.new("Face normals", "WEIGHTED_NORMAL")
    bpy.ops.object.modifier_apply(modifier=modifier.name)


iron = metal("Blackened scrap iron", (0.099, 0.069, 0.051), 0.52)
rust = metal("Oxidized edges", (0.225, 0.088, 0.038), 0.24)
bolt = metal("Worn steel", (0.19, 0.145, 0.11), 0.58)
dark = metal("Keyway", (0.014, 0.008, 0.005), 0.08)
# X across the leaf, Z up, -Y out. Origin lies on the mounting plane.
box("Salvaged mounting plate", (0.146, 0.016, 0.192), (0, -0.008, 0), rust, 0.006, 0.025)
box("Overlapping folded case", (0.111, 0.057, 0.133), (-0.006, -0.035, 0.004), iron, 0.012, -0.04)
box("Bolt end", (0.060, 0.025, 0.034), (0.069, -0.029, 0.030), bolt, 0.004)
box("Worn lower lip", (0.082, 0.005, 0.008), (-0.006, -0.064, -0.046), rust, 0.002, -0.04)
for x, z in [(-0.050, 0.073), (0.052, 0.071), (-0.052, -0.074), (0.049, -0.075)]:
    box("Peened rivet", (0.015, 0.009, 0.013), (x, -0.018, z), bolt, 0.004, x * 8)
bpy.ops.mesh.primitive_cylinder_add(vertices=14, radius=0.012, depth=0.004,
                                  location=(-0.013, -0.066, -0.002), rotation=(1.5708, 0, 0))
bpy.context.object.name = "Recessed keyway"
bpy.context.object.data.materials.append(dark)
box("Key slot", (0.011, 0.004, 0.026), (-0.013, -0.066, -0.013), dark, 0.002)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.join()
bpy.context.object.name = "Handmade door lock"
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.export_scene.gltf(filepath=str(ROOT / "assets/models/building/door_lock.glb"), export_format="GLB",
                          use_selection=True, export_yup=True)

scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.film_transparent = True
scene.display.shading.color_type = "MATERIAL"
scene.display.shading.show_cavity = True
scene.render.resolution_x = 256
scene.render.resolution_y = 256
bpy.ops.object.camera_add()
scene.camera = bpy.context.object
scene.camera.data.type = "ORTHO"
scene.camera.data.ortho_scale = 0.265
review = Path(sys.argv[sys.argv.index("--") + 1]) if "--" in sys.argv else None
for name, vector in [("front", (0.35, -1, 0.22)), ("side", (1, -0.22, 0.18)), ("back", (-0.18, 1, 0.28))]:
    if name != "front" and review is None:
        continue
    scene.camera.location = Vector(vector) * 0.65
    scene.camera.rotation_euler = (-scene.camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = str(ROOT / "assets/icons/door_lock.png" if name == "front" else review / f"lock-{name}.png")
    bpy.ops.render.render(write_still=True)
