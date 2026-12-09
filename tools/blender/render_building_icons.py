"""Render inventory-selector icons from the actual construction meshes."""
import sys
from pathlib import Path
import bpy
from mathutils import Vector

root, output = (Path(arg).resolve() for arg in sys.argv[sys.argv.index("--")+1:])
output.mkdir(parents=True, exist_ok=True)
for kind in ("foundation", "wall", "doorway", "door", "roof", "storage"):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    asset = "framed_"+kind if kind in ("wall", "doorway") else kind
    bpy.ops.import_scene.gltf(filepath=str(root/"assets/models/building"/(asset+".glb")))
    points = [o.matrix_world @ Vector(v) for o in bpy.context.scene.objects if o.type == "MESH" for v in o.bound_box]
    dimensions = Vector(tuple(max(v[i] for v in points)-min(v[i] for v in points) for i in range(3)))
    center = Vector(tuple((max(v[i] for v in points)+min(v[i] for v in points))/2 for i in range(3)))
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    camera.location = center + Vector((4,-6,4 if kind not in ("wall","doorway","door") else 2.2))
    camera.rotation_euler = (center-camera.location).to_track_quat("-Z","Y").to_euler()
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = max(dimensions) * 1.42
    sc = bpy.context.scene
    sc.camera = camera
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x = sc.render.resolution_y = 144
    sc.render.film_transparent = True
    sc.display.shading.color_type = "SINGLE"
    sc.display.shading.single_color = (.67, .50, .32)
    sc.display.shading.show_cavity = True
    sc.view_settings.view_transform = "Standard"
    sc.render.filepath = str(output/("build_"+kind+".png"))
    bpy.ops.render.render(write_still=True)
