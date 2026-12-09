"""Fit the supplied GLBs without replacing their geometry or textures.

Run in Blender with -- PROJECT SOURCE_DIRECTORY REVIEW_DIRECTORY [--export].
"""
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

root, source, review = map(Path, sys.argv[sys.argv.index("--") + 1:][:3])
export = "--export" in sys.argv
review.mkdir(parents=True, exist_ok=True)


def load_meshes(file):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source / file))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    transforms = [o.matrix_world.copy() for o in meshes]
    for mesh, matrix in zip(meshes, transforms):
        mesh.parent = None
        mesh.matrix_world = Matrix.Identity(4)
        mesh.data.transform(matrix)
    for node in list(bpy.context.scene.objects):
        if node not in meshes:
            bpy.data.objects.remove(node, do_unlink=True)
    return meshes


def split(mesh, name, height, lower):
    part = mesh.copy()
    part.data = mesh.data.copy()
    part.name = name
    bpy.context.collection.objects.link(part)
    edit = bmesh.new()
    edit.from_mesh(part.data)
    bmesh.ops.bisect_plane(edit, geom=[*edit.verts, *edit.edges, *edit.faces],
                          plane_co=(0, 0, height), plane_no=(0, 0, 1),
                          clear_outer=lower, clear_inner=not lower, dist=0.000001)
    if not lower:
        for vertex in edit.verts:
            vertex.co.z -= height
        part.location.z = height
    edit.normal_update()
    edit.to_mesh(part.data)
    edit.free()
    return part


def render(name, dimensions):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 384
    scene.render.resolution_y = 384
    scene.render.film_transparent = True
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.display.shading.show_cavity = True
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    scene.camera = camera
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = max(dimensions) * 1.28
    camera.data.clip_start = .002
    focus = Vector((0, 0, 0 if name == "cigarette_pack" else .042))
    for side, direction in (("front", (.43, -1, .30)), ("side", (1, -.16, .16)), ("back", (-.25, 1, .24))):
        camera.location = focus + Vector(direction) * .35
        camera.rotation_euler = (focus - camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(review / f"{name}-{side}.png")
        bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(camera, do_unlink=True)


def save(name):
    bpy.ops.export_scene.gltf(filepath=str(root / f"assets/models/items/{name}.glb"), export_format="GLB")
    bpy.data.images.load(str(review / f"{name}-front.png"), check_existing=True).scale(192, 192)
    icon = bpy.data.images.get(f"{name}-front.png")
    icon.filepath_raw = str(root / f"assets/icons/{name}.png")
    icon.file_format = "PNG"
    icon.save()


pack = load_meshes("marlboro_pack_of_20_cigarettes.glb")
for mesh in pack:
    material = mesh.data.materials[0].name
    mesh.name = {"CIGARETTE": "PackedFilters", "TABACO": "PackedTips",
                 "CIGARETTE_WHITE": "PackedPaper"}.get(material, mesh.name)
    for vertex in mesh.data.vertices:
        vertex.co = (vertex.co - Vector((0, .42, 1.67))) * .0296
render("cigarette_pack", (.056, .056, .105))
if export:
    save("cigarette_pack")

[cigarette] = load_meshes("cigarette.glb")
for vertex in cigarette.data.vertices:
    x, y, z = vertex.co
    vertex.co = Vector((x, z, 2.612493 - y)) * (.084 / 5.418923)
split(cigarette, "Filter", .027, True)
split(cigarette, "Paper", .027, False)
bpy.data.objects.remove(cigarette, do_unlink=True)
render("cigarette", (.009, .009, .084))
if export:
    save("cigarette")
