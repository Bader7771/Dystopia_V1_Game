"""Author the construction meshes. Run with Blender -b -t 4 -P this_file -- PROJECT [REVIEW_DIR]."""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(sys.argv[sys.argv.index("--") + 1])
REVIEW = sys.argv[sys.argv.index("--") + 2:]
OUT = ROOT / "assets/models/building"
GRAIN = ROOT / "assets/models/survival/loot_crate_weathered_planks_diffuse_1k.jpg"
RNG = random.Random(381)


def material(name, color, metal=0, image=None):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    shader = nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = 0.87
    shader.inputs["Metallic"].default_value = metal
    if image:
        grain = nodes.new("ShaderNodeTexImage")
        grain.image = bpy.data.images.load(str(image), check_existing=True)
        mat.node_tree.links.new(grain.outputs["Color"], shader.inputs["Base Color"])
    return mat


def board(name, size, pos, mat, bevel=0.007, angle=0, grain=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    ob = bpy.context.object
    ob.name = name
    ob.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        mod = ob.modifiers.new("Worn edges", "BEVEL")
        mod.width = bevel
        mod.segments = 1
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if grain is not None:
        u, v = RNG.random(), RNG.random()
        uv = ob.data.uv_layers.active.data
        for polygon in ob.data.polygons:
            axes = [i for i in range(3) if i != grain]
            cross = min(axes, key=lambda i: abs(polygon.normal[i]))
            end_grain = abs(polygon.normal[grain]) > .8
            for loop in polygon.loop_indices:
                point = ob.data.vertices[ob.data.loops[loop].vertex_index].co
                uv[loop].uv = (point[cross] * 1.45 + u,
                               point[axes[1 - axes.index(cross)] if end_grain else grain] * .52 + v)
    ob.rotation_euler.y = angle
    ob.data.materials.append(mat)
    return ob


def nail(pos, mat, vertical=False):
    bpy.ops.mesh.primitive_cylinder_add(vertices=7, radius=0.012, depth=0.008, location=pos)
    ob = bpy.context.object
    ob.name = "Hammered nail"
    if not vertical:
        ob.rotation_euler.x = math.pi / 2
    ob.data.materials.append(mat)
    return ob


def join(objects, name, pivot=(0, 0, 0)):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = name
    bpy.context.scene.cursor.location = pivot
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    return ob


def door(wood, iron):
    bits = []
    for j in range(6):
        x = .089 + j * .174
        h = RNG.uniform(1.96, 2.005)
        bits.append(board("Door plank", (.169, .074, h), (x, 0, .055 + h / 2), wood, grain=2))
        for z in (.37, 1.67):
            bits.append(nail((x + .032, -.088, z), iron))
    for z in (.37, 1.67):
        bits.append(board("Door strap", (1.006, .054, .132), (.527, -.062, z), wood, grain=0))
        bits.append(board("Hinge", (.205, .036, .063), (.107, -.102, z), iron))
    bits.append(board("Diagonal door brace", (.109, .048, 1.42), (.54, .055, 1.015), wood, angle=.52, grain=2))
    for y in (-.102, .102):
        bits.append(board("Forged handle", (.147, .063, .033), (.887, y, 1.02), iron))
        bits.append(board("Latch plate", (.09, .035, .14), (.948, y * .72, 1.02), iron))
    return [join(bits, "Hinged wooden door")]


def storage(wood, iron):
    bits, lid = [], []
    for y in (-.32, .32):
        bits.append(board("Skid", (1.65, .13, .12), (0, y, .013), wood, grain=0))
    bits.append(board("Box floor", (1.62, .86, .089), (0, 0, .105), wood, grain=0))
    for i in range(3):
        z = .21 + i * .183
        for y in (-.428, .428):
            bits.append(board("Long board", (1.65, .069, .174), (0, y, z), wood, grain=0))
        for x in (-.802, .802):
            bits.append(board("End board", (.067, .80, .174), (x, 0, z), wood, grain=0))
    for x in (-.68, .68):
        for y in (-.466, .466):
            bits.append(board("Box brace", (.13, .067, .65), (x, y, .358), wood, grain=2))
            for z in (.17, .37, .57):
                bits.append(nail((x, y + math.copysign(.036, y), z), iron))
    for i in range(5):
        lid.append(board("Lid board", (1.76, .186, .086), (0, -.38 + i * .19, .69), wood, grain=0))
    for x in (-.57, .57):
        lid.append(board("Lid cleat", (.115, .91, .065), (x, 0, .756), wood, grain=2))
        lid.append(board("Hinge plate", (.17, .093, .035), (x, .40, .762), iron))
    for x in (-.05, .05):
        lid.append(nail((x, -.42, .797), iron, vertical=True))
    lid.append(board("Latch", (.13, .045, .133), (0, -.492, .66), iron))
    return [join(bits, "Storage body"), join(lid, "Lid", (0, .445, .675))]


def plan(blue, pale, edge):
    bits = [board("Blue paper", (.425, .008, .279), (0, 0, 0), blue, .002)]
    for x in (-.211, .211):
        bits.append(board("Folded edge", (.017, .014, .282), (x, -.001, 0), edge, .004))
    for i in range(13):
        bits.append(board("Grid", (.00075, .001, .24), ((i - 6) * .03, -.005, 0), edge, 0))
    for i in range(9):
        bits.append(board("Grid", (.37, .001, .00075), (0, -.005, (i - 4) * .03), edge, 0))
    for x, z, w, h in [(-.055, .08, .22, .003), (-.165, 0, .003, .16), (.055, .024, .003, .113),
                       (-.105, -.08, .12, .003), (.029, -.08, .054, .003), (.055, .002, .047, .003),
                       (.129, -.031, .092, .003), (.13, -.047, .092, .002), (.13, -.063, .07, .002),
                       (.133, .084, .07, .004), (.14, .062, .045, .002)]:
        bits.append(board("Plan ink", (w, .001, h), (x, -.006, z), pale, 0))
    return [join(bits, "Blue building plan")]


def render(objects, name, dest):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 420
    scene.render.resolution_y = 340
    scene.render.resolution_percentage = 100
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.display.shading.show_cavity = True
    scene.display.shading.show_shadows = True
    points = [o.matrix_world @ Vector(p) for o in objects for p in o.bound_box]
    center = sum(points, Vector()) / len(points)
    size = max(max(p[i] for p in points) - min(p[i] for p in points) for i in range(3))
    bpy.ops.object.camera_add()
    scene.camera = bpy.context.object
    scene.camera.data.type = "ORTHO"
    scene.camera.data.ortho_scale = size * 1.35
    for side, direction in [("front", (0.16, -1, .18)), ("side", (1, -.22, .26)), ("back", (-.1, 1, .27))]:
        scene.camera.location = center + Vector(direction) * size * 2.5
        scene.camera.rotation_euler = (center - scene.camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(dest / f"{name}-{side}.png")
        bpy.ops.render.render(write_still=True)


def structural_segment(wood, iron, frame, legacy=False):
    bottom, top = (-.24, 2.30) if legacy else (0, 2.32)
    header = 2.06
    bits = []

    def timber(name, x0, x1, z0, z1, y, depth, grain):
        ob = board(name, (x1 - x0, depth, z1 - z0), ((x0 + x1) / 2, y, (z0 + z1) / 2),
                   wood, .003, grain=grain)
        # Mitre the ends of the outermost timbers where perpendicular panels meet.
        if x0 <= -1.19 or x1 >= 1.19:
            for v in ob.data.vertices:
                x = v.co.x + ob.location.x
                if abs(x) > 1.08:
                    v.co.x -= math.copysign(abs(v.co.y + y) * (abs(x) - 1.08) / .12, x)
        bits.append(ob)

    sections = [(-1.2, -.55), (.55, 1.2)] if frame else [(-1.2, 1.2)]
    for left, right in sections:
        timber("Sill plate", left, right, bottom, bottom + .095, 0, .214, 0)
        timber("Head plate", left, right, top - .103, top, 0, .214, 0)
        for x in (left + .06, right - .06):
            timber("Framing post", x - .06, x + .06, bottom + .095, top - .103, -.044, .116, 2)
        width = right - left
        count = 3 if frame else 10
        for i in range(count):
            a, b = left + width * i / count, left + width * (i + 1) / count
            timber("Sawn cladding board", a + .001, b - .001,
                   bottom + .095, top - .103, .047, .082, 2)
            if i:
                timber("Rebated plank joint", a - .013, a + .013,
                       bottom + .095, top - .103, .006, .014, 2)
            for z in (bottom + .35, top - .37):
                bits.append(nail(((a + b) / 2, .088, z), iron))
        for z in (bottom + .35, top - .37):
            timber("Cladding rail", left + .12, right - .12, z - .064, z + .064, -.042, .096, 0)
    if frame:
        timber("Door header", -.55, .55, header, header + .12, 0, .214, 0)
        timber("Door head plate", -.55, .55, top - .103, top, 0, .214, 0)
        for i in range(5):
            a = -.55 + i * .22
            timber("Header cladding", a, a + .22, header + .12, top - .103, .047, .082, 2)
    else:
        for sign in (-1, 1):
            # Each brace lands between the rails and bears against a post.
            a = Vector((sign * 1.055, -.076, bottom + .42 if sign < 0 else top - .44))
            b = Vector((0, -.076, (top + bottom) * .5))
            angle = math.atan2((b - a).x, (b - a).z)
            bits.append(board("Racking brace", (.11, .065, (b - a).length),
                              (a + b) / 2, wood, .006, angle, 2))
    return [join(bits, "Framed doorway" if frame else "Timber wall panel")]


def deck(wood, iron, roof):
    bits = []
    surface = .225 if roof else 0
    deck_depth = .073
    underside = surface - deck_depth
    rim_depth = .146 if roof else .21
    joist_y = underside - rim_depth / 2

    for x in (-1.145, 1.145):
        bits.append(board("Long rim", (.11, 2.4, rim_depth), (x, 0, joist_y), wood, .003, grain=1))
    for y in (-1.145, -.57, 0, .57, 1.145):
        bits.append(board("Ceiling joist" if roof else "Floor joist", (2.18, .11, rim_depth),
                          (0, y, joist_y), wood, .003, grain=0))
    for x in (-.63, 0, .63):
        for y in (-.856, -.285, .285, .856):
            bits.append(board("Joist blocking", (.089, .46, rim_depth * .66),
                              (x, y, joist_y + .017), wood, .002, grain=1))
    if not roof:
        for x in (-.96, .96):
            for y in (-.99, .99):
                bits.append(board("Pier", (.24, .26, .23), (x, y, -.355), wood, .009, grain=2))
        for x in (-.96, .96):
            bits.append(board("Bearing beam", (.23, 2.22, .092), (x, 0, -.296), wood, .004, grain=1))
    for i in range(10):
        x = -1.08 + i * .24
        bits.append(board("Roof plank" if roof else "Deck plank", (.237, 2.4, deck_depth),
                          (x, 0, surface - deck_depth / 2), wood, .003, grain=1))
        if i:
            bits.append(board("Tongue beneath seam", (.018, 2.4, .02),
                              (x - .12, 0, surface - .034), wood, 0, grain=1))
        for y in (-1.145, -.57, 0, .57, 1.145):
            bits.append(nail((x + .072, y, surface - .0033), iron, vertical=True))
    return [join(bits, "Weathered roof" if roof else "Wooden foundation floor")]


def assembly_review(dest):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    timber = material("Weathered island timber", (.32, .23, .14), image=GRAIN)
    nails = material("Blackened iron", (.084, .059, .041), metal=.55)
    for x in (0, 2.4):
        for y in (0, 2.4):
            deck(timber, nails, False)[0].location = (x, y, 0)
            deck(timber, nails, True)[0].location = (x, y, 2.32)
    for x in (0, 2.4):
        for y in (-1.2, 3.6):
            ob = structural_segment(timber, nails, x == 0 and y == -1.2)[0]
            ob.location = (x, y, 0)
    for y in (0, 2.4):
        for x in (-1.2, 3.6):
            ob = structural_segment(timber, nails, False)[0]
            ob.location = (x, y, 0)
            ob.rotation_euler.z = math.pi / 2
    leaf = door(timber, nails)[0]
    leaf.location = (-.55, -1.2, 0)
    leaf.rotation_euler.z = math.pi / 2
    for ob in storage(timber, nails):
        ob.location += Vector((2.2, 2.1, .044))
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 840
    scene.render.resolution_y = 560
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.display.shading.show_cavity = True
    bpy.ops.object.camera_add()
    scene.camera = bpy.context.object
    for name, location, look in (
        ("outside", (8, -10, 6), (1, 1, 1)),
        ("above", (4, 3, 10), (1, 1, 0)),
        ("inside", (-.24, -.88, 1.52), (2.2, 2.2, 1.04)),
    ):
        scene.camera.location = location
        scene.camera.rotation_euler = (Vector(look) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(dest / f"base-{name}.png")
        bpy.ops.render.render(write_still=True)


STRUCTURAL = ("foundation", "roof", "framed_wall", "framed_doorway", "wall", "doorway")
options = REVIEW.copy()
structural_only = "--structure" in options
if structural_only:
    options.remove("--structure")
if options and structural_only:
    dest = Path(options[0])
    dest.mkdir(parents=True, exist_ok=True)
    assembly_review(dest)

for name in STRUCTURAL if structural_only else ("door", "storage", "building_plan", *STRUCTURAL):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if name == "building_plan":
        objects = plan(material("Blueprint blue", (.015, .14, .36)),
                       material("Ink", (.65, .84, .88)), material("Folds and grid", (.075, .31, .53)))
    else:
        timber = material("Weathered island timber", (.32, .23, .14), image=GRAIN)
        nails = material("Blackened iron", (.084, .059, .041), metal=.55)
        if name in ("wall", "doorway"):
            objects = structural_segment(timber, nails, name == "doorway", legacy=True)
        elif name in ("framed_wall", "framed_doorway"):
            objects = structural_segment(timber, nails, name == "framed_doorway")
        elif name in ("foundation", "roof"):
            objects = deck(timber, nails, name == "roof")
        elif name == "door":
            objects = door(timber, nails)
        else:
            objects = storage(timber, nails)
    if options:
        dest = Path(options[0])
        dest.mkdir(parents=True, exist_ok=True)
        render(objects, name, dest)
    else:
        for ob in objects:
            ob.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB",
                                  use_selection=True, export_yup=True, export_image_format="JPEG",
                                  export_jpeg_quality=82)
