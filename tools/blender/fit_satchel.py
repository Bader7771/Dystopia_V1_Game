"""Fit the supplied satchel OBJ. Keep its MTL and images beside the OBJ when available.

blender -b -P tools/blender/fit_satchel.py -- /path/to/satchel.obj /tmp/satchel-review
"""
from pathlib import Path
import sys

import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
source, review = map(Path, sys.argv[sys.argv.index("--") + 1:])
review.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
r = bpy.ops.wm.obj_import(filepath=str(source), forward_axis="NEGATIVE_Y", up_axis="Z")
if "FINISHED" not in r:
    raise RuntimeError(f"Failed to import {source}")
objects = [ob for ob in bpy.context.selected_objects if ob.type == "MESH"]
if not objects:
    raise RuntimeError("No satchel geometry in the OBJ")


def geometry(ob):
    return (tuple(tuple(ob.matrix_world @ v.co) for v in ob.data.vertices),
            tuple(tuple(p.vertices) for p in ob.data.polygons))


# The supplied OBJ exports two coincident copies of each of its two meshes.
# Keep one copy of each in the assembled model to avoid z-fighting.
unique = []
for ob in sorted(objects, key=lambda item: item.name, reverse=True):
    if any(geometry(ob) == geometry(other) for other in unique):
        bpy.data.objects.remove(ob, do_unlink=True)
    else:
        unique.append(ob)

library = next((line[7:].strip() for line in source.read_text().splitlines() if line.startswith("mtllib ")), "")
if library and not (source.parent / library).is_file():
    print(f"Missing material library: {library}. Using temporary colors with original UVs.")
    for ob in unique:
        is_bag = len(ob.data.vertices) < 1400
        color = (0.19, 0.147, 0.086, 1.0) if is_bag else (0.115, 0.092, 0.06, 1.0)
        mat = ob.data.materials[0] if ob.data.materials else bpy.data.materials.new("Temporary satchel material")
        mat.use_nodes = True
        mat.diffuse_color = color
        shader = mat.node_tree.nodes.get("Principled BSDF")
        shader.inputs["Base Color"].default_value = color
        shader.inputs["Roughness"].default_value = 0.9
        if not ob.data.materials:
            ob.data.materials.append(mat)
else:
    bpy.ops.file.pack_all()

points = [ob.matrix_world @ v.co for ob in unique for v in ob.data.vertices]
lo = Vector(min(p[axis] for p in points) for axis in range(3))
hi = Vector(max(p[axis] for p in points) for axis in range(3))
print(f"Imported bounds {lo} to {hi}, dimensions {hi - lo}, meshes {len(unique)}")
center = (lo + hi) * 0.5

# Original +Y faces outward. Export with Blender -Y out (Godot +Z).
# Center the origin on the bag, so the same asset works in the hands and on a wall.
for ob in unique:
    ob.data.transform(Matrix.Translation(-center) @ ob.matrix_world)
    ob.matrix_world.identity()
    ob.data.update()

dest = ROOT / "assets/models/items/satchel_charge.glb"
bpy.ops.export_scene.gltf(filepath=str(dest), export_format="GLB", use_selection=True, export_yup=True)

scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.film_transparent = True
scene.render.resolution_x = 320
scene.render.resolution_y = 320
scene.display.shading.color_type = "MATERIAL"
scene.display.shading.show_cavity = True
bpy.ops.object.camera_add()
scene.camera = bpy.context.object
scene.camera.data.type = "ORTHO"
scene.camera.data.ortho_scale = 0.43
for name, direction in [("front", (0.32, -1, 0.19)), ("side", (1, -0.12, 0.14)), ("back", (-0.15, 1, 0.23))]:
    scene.camera.location = Vector(direction) * 0.85
    scene.camera.rotation_euler = (-scene.camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = str(review / f"satchel-{name}.png")
    bpy.ops.render.render(write_still=True)
    if name == "front":
        (ROOT / "assets/icons/satchel_charge.png").write_bytes(Path(scene.render.filepath).read_bytes())
