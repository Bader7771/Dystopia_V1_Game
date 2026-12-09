"""Fit and export the survivor's plate carrier and segmented leg guards (its old face guard is superseded by
make_hockey_mask.py -> hockey_mask.glb; Outfit no longer reads Outfit_face_guard from survivor_armor.glb).

blender -b -P tools/blender/make_survivor_armor.py -- PROJECT SURVIVOR_GLB REVIEW_DIR [--export]
"""
import math
import sys
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

root_arg, survivor_arg, output_arg, *options = sys.argv[sys.argv.index("--") + 1:]
root, survivor, output = map(lambda p: Path(p).resolve(), (root_arg, survivor_arg, output_arg))
output.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(survivor))
rig = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
body = bpy.data.objects["Survivor.body"]
surface = BVHTree.FromPolygons([v.co for v in body.data.vertices],
                              [tuple(p.vertices) for p in body.data.polygons])
shorts = bpy.data.objects["Outfit_shorts"]
shorts_surface = BVHTree.FromPolygons([v.co for v in shorts.data.vertices],
                                     [tuple(p.vertices) for p in shorts.data.polygons])
sets = {}
current = []
UP = Vector((0, 0, 1))


def fabric_image(name, base, grain):
    size = 256
    rng = np.random.default_rng(26)
    noise = rng.normal(0, 1, (size, size))
    stripe = np.indices((size, size))
    ripple = np.sin(stripe[0] * math.tau / 4) * np.sin(stripe[1] * math.tau / 4)
    mottled = (np.sin(stripe[0] * .05 + np.cos(stripe[1] * .07)) + np.cos(stripe[1] * .06)) * .4
    pixels = np.ones((size, size, 4), dtype=np.float32)
    for channel, color in enumerate(base):
        pixels[:, :, channel] = np.clip(color * (1 + grain * (noise * .15 + ripple * .20 + mottled * .28)), 0, 1)
    img = bpy.data.images.new(name, size, size)
    img.pixels.foreach_set(pixels.reshape(-1))
    img.update()
    img.pack()
    return img


def finish(name, base, metallic, roughness, grain):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*base, 1)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base, 1)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    image = nodes.new("ShaderNodeTexImage")
    image.image = fabric_image(name + " Color", base, grain)
    mat.node_tree.links.new(image.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


shell = finish("Slate coated plate", (.34, .39, .39), .48, .52, .32)
edge = finish("Gunmetal trim", (.20, .24, .25), .62, .42, .23)
webbing = finish("Graphite webbing", (.16, .18, .16), 0, .83, .52)
carrier = finish("Olive canvas", (.33, .36, .28), 0, .87, .53)
fastener = finish("Brushed steel", (.54, .56, .51), .72, .40, .23)
gasket = finish("Charcoal padding", (.13, .15, .14), 0, .90, .45)


def ray(x, z, front=True, target=surface):
    point, _, _, _ = target.ray_cast(Vector((x, -1 if front else 1, z)),
                                      Vector((0, 1 if front else -1, 0)))
    return point.y if point else None


def bind(obj, weights):
    names = {}
    for vertex in obj.data.vertices:
        for name, value in weights(vertex.co).items():
            if value < .001:
                continue
            if name not in names:
                names[name] = obj.vertex_groups.new(name=name)
            names[name].add([vertex.index], value, 'REPLACE')
    obj.parent = rig
    mod = obj.modifiers.new("Survivor skin", "ARMATURE")
    mod.object = rig
    current.append(obj)


def weights_one(bone):
    return lambda _: {bone: 1.0}


def torso_weight(vertex):
    mix = min(1.0, max(0.0, (vertex.z - 1.10) / .13))
    return {"spine_02": 1 - mix, "spine_03": mix}


def mesh(name, coords, faces, material, weights, uv):
    data = bpy.data.meshes.new(name)
    data.from_pydata(coords, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    data.materials.append(material)
    layer = data.uv_layers.new(name="Armor UV")
    for polygon in data.polygons:
        polygon.use_smooth = True
        for corner in polygon.loop_indices:
            layer.data[corner].uv = uv[data.loops[corner].vertex_index]
    return obj


def apply(obj, mod):
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def panel(name, rows, offset, thickness, material, weights, front=True, columns=14, crown=0, finish_shape=None):
    # Rows provide the designed silhouette. The shell tracks the surface across each row.
    coords, uv, faces = [], [], []
    for i, (z, center, width) in enumerate(rows):
        for j in range(columns + 1):
            u = (j / columns) * 2 - 1
            x = center + width * u
            y = ray(x, z, front)
            if y is None:
                y = ray(center + width * u * .7, z, front)
            if y is None:
                y = ray(center, z, front) or 0
            side = -1 if front else 1
            coords.append(finish_shape(x, z, u) if finish_shape else (x, y + side * (offset + crown * (1 - u * u)), z))
            uv.append((j / columns, i / (len(rows) - 1)))
    for i in range(len(rows) - 1):
        for j in range(columns):
            q = i * (columns + 1) + j
            face = (q, q + 1, q + columns + 2, q + columns + 1)
            faces.append(face if front else face[::-1])
    obj = mesh(name, coords, faces, material, weights, uv)
    smooth = obj.modifiers.new("Formed surface", "SMOOTH")
    smooth.factor, smooth.iterations = .48, 4
    apply(obj, smooth)
    solid = obj.modifiers.new("Turned edge", "SOLIDIFY")
    solid.thickness, solid.offset = thickness, -1
    apply(obj, solid)
    bevel = obj.modifiers.new("Rounded edge", "BEVEL")
    bevel.width, bevel.segments = min(.0024, thickness * .3), 3
    apply(obj, bevel)
    bind(obj, weights)
    return obj


def strap(name, path, width, thickness, weights, material=webbing, cross_axis=None):
    centers = [Vector(v) for v in path]
    coords, faces, uv = [], [], []
    for i, p in enumerate(centers):
        tangent = centers[min(i + 1, len(centers) - 1)] - centers[max(i - 1, 0)]
        outward = Vector((p.x, p.y, 0)).normalized()
        across = cross_axis if cross_axis is not None else outward.cross(tangent).normalized()
        for j, step in enumerate((-.5, .5)):
            coords.append(p + across * width * step)
            uv.append((j, i / max(1, len(centers) - 1)))
        if i:
            faces.append((2*i-2, 2*i-1, 2*i+1, 2*i))
    obj = mesh(name, coords, faces, material, weights, uv)
    solid = obj.modifiers.new("Woven thickness", "SOLIDIFY")
    solid.thickness, solid.offset = thickness, 0
    apply(obj, solid)
    bind(obj, weights)


def fitting(name, p, dims, material, weights, angle=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=p)
    obj = bpy.context.object
    obj.name = name
    obj.scale = dims
    obj.rotation_euler.y = angle
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    obj.data.materials.append(material)
    bevel = obj.modifiers.new("Machined corners", "BEVEL")
    bevel.width, bevel.segments = min(dims) * .22, 3
    apply(obj, bevel)
    bind(obj, weights)


def rivet(name, x, y, z, radius, weights):
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=radius, depth=.0036,
                                      location=(x, y, z), rotation=(math.pi*.5, 0, 0))
    obj = bpy.context.object
    obj.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    obj.data.materials.append(fastener)
    bevel = obj.modifiers.new("Rivet radius", "BEVEL")
    bevel.width, bevel.segments = .0008, 2
    apply(obj, bevel)
    bind(obj, weights)


def torso_band(z, width):
    points = []
    for i in range(41):
        theta = i * math.tau / 40
        direction = Vector((math.cos(theta), math.sin(theta), 0))
        origin = Vector((0, .012, z))
        hit = surface.ray_cast(origin + direction, -direction)[0]
        if hit is not None and (hit - origin).length < .25:
            points.append(hit + direction * .031)
    strap("Cummerbund", points, width, .007, torso_weight, carrier, cross_axis=UP)


# Shaped front and rear pockets carry smaller beveled steel plates.
for front in (True, False):
    direction = -1 if front else 1
    panel("Carrier backing", [(1.115,0,.107),(1.14,0,.127),(1.24,0,.136),(1.36,0,.152),
          (1.432,0,.125),(1.467,0,.090)], .030, .014, carrier, torso_weight, front, crown=.013)
    panel("Main protective plate", [(1.196,0,.086),(1.220,0,.113),(1.275,0,.118),
          (1.386,0,.122),(1.433,0,.087)], .050, .013, shell, torso_weight, front, crown=.012)
    panel("Floating lower plate", [(1.129,0,.082),(1.150,0,.111),(1.173,0,.110),
          (1.192,0,.090)], .046, .008, edge, torso_weight, front, crown=.010)
    for side in (-1, 1):
        for x, z in ((side*.082, 1.422), (side*.096, 1.236)):
            y = ray(x,z,front) + direction * .058
            rivet("Plate rivet", x, y, z, .0044, torso_weight)
for side in (-1, 1):
    shoulder = [(side*.106, -.172, 1.372), (side*.107, -.15, 1.449)]
    for y in (-.102, -.080, -.054, -.02, .016, .05, .079, .102):
        x = side*.116
        hit = surface.ray_cast(Vector((x,y,2)),Vector((0,0,-1)))[0]
        if hit and hit.z > 1.42:
            shoulder.append((x,y,hit.z+.017))
    shoulder.append((side*.101, (ray(side*.10,1.40,False) or .09)+.044, 1.40))
    strap("Shoulder harness", shoulder, .035, .006, torso_weight, cross_axis=Vector((1,0,0)))
    for x in (side*.086, side*.124):
        fitting("Harness buckle", (x,-.158,1.432), (.006,.013,.027), fastener, torso_weight)
    fitting("Buckle bridge", (side*.105,-.166,1.442), (.042,.006,.005), fastener, torso_weight)
torso_band(1.19, .050)
sets["Outfit_plate_carrier"] = current[:]
current.clear()


def legs_band(center, z, width, weights, target=surface):
    points = []
    origin = Vector((center, -.014, z))
    for i in range(49):
        angle = i*math.tau/48
        direction = Vector((math.cos(angle), math.sin(angle),0))
        hit = target.ray_cast(origin + direction * .135, -direction)[0]
        if hit and (hit-origin).length < .107:
            points.append(hit + direction*.006)
    strap("Retention strap", points, width, .005, weights, cross_axis=UP)


def thigh_finish(x, z, _u, clearance):
    skin = ray(x,z) or -.07
    cloth = ray(x,z,target=shorts_surface)
    return (x, min(skin, cloth) - clearance if cloth is not None else skin - clearance, z)


for side, suffix in ((-1,"r"), (1,"l")):
    thigh = weights_one("thigh_" + suffix)
    lower = weights_one("calf_" + suffix)
    center = side * .129
    panel("Thigh pad", [(.651,center,.040),(.68,center,.055),(.764,center,.065),
          (.824,side*.125,.058),(.849,side*.12,.043)], 0,.006, carrier, thigh,
          finish_shape=lambda x,z,u: thigh_finish(x,z,u,.010))
    panel("Thigh plate", [(.688,center,.034),(.708,center,.048),(.778,center,.054),
          (.814,side*.124,.043),(.831,side*.122,.031)], 0,.007, shell, thigh,
          finish_shape=lambda x,z,u: thigh_finish(x,z,u,.018))
    legs_band(center, .735, .030, thigh, shorts_surface)
    knee = side*.146
    panel("Knee cushion", [(.487,knee,.030),(.510,knee,.047),(.563,knee,.050),
          (.595,knee,.039),(.610,knee,.023)], .018,.012, gasket, lower, crown=.009)
    panel("Knee cap", [(.505,knee,.025),(.522,knee,.044),(.555,knee,.046),
          (.578,knee,.040),(.591,knee,.026)], .035,.009, shell, lower, crown=.008)
    panel("Upper shin plate", [(.399,side*.175,.024),(.421,side*.172,.041),(.473,side*.158,.038),
          (.484,side*.157,.027)], .019,.007, edge, lower)
    legs_band(side*.169, .452, .022, lower)
    x,z = center + side*.037,.793
    rivet("Thigh hardware",x,thigh_finish(x,z,0,.020)[1],z,.004,thigh)
    x,z = knee + side*.033,.551
    rivet("Knee hardware",x,(ray(x,z) or -.08)-.041,z,.004,lower)
sets["Outfit_leg_guards"] = current[:]
current.clear()

face = weights_one("head")

# Pressed shell. The top follows the forehead and the lower corners tuck into the jaw.
# The profile leaves a small clearance at the nose without pushing the cheeks outward.
face_rows = [
    (1.559,.026), (1.568,.043), (1.585,.055), (1.613,.066), (1.649,.075),
    (1.688,.082), (1.725,.083), (1.756,.081), (1.777,.072), (1.792,.054),
    (1.806,.026),
]
face_heights, face_widths = map(np.array, zip(*face_rows))


def mask_shape(x, z, u=0):
    z += .008 * abs(u)**1.7 * max(0.0,min(1.0,(1.603-z)/.044))
    z -= .006 * abs(u)**1.7 * max(0.0,min(1.0,(z-1.770)/.036))
    front_line = np.interp(z, [1.558,1.578,1.599,1.621,1.654,1.676,1.704,1.735,1.765,1.809],
                          [-.113,-.130,-.143,-.170,-.189,-.191,-.174,-.164,-.166,-.156])
    y = front_line + .120 * (abs(x)/.084)**2.15
    skin = ray(x,z)
    if skin is not None:
        y = min(y, skin - .010)
    return (x,y,z)


def ivory_finish():
    paint = finish("Aged ivory composite", (.72,.68,.585), .03, .63, .16)
    image = next(node.image for node in paint.node_tree.nodes if node.type == "TEX_IMAGE")
    n = image.size[0]
    u,v = np.meshgrid(np.linspace(0,1,n), np.linspace(0,1,n))
    pixels = np.empty(n*n*4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    pixels = pixels.reshape(n,n,4)
    stains = .019 * (np.sin(u*32 + np.cos(v*31)) + np.cos(v*44 - u*17))
    edge_wear = .11 * np.exp(-np.minimum(np.minimum(u,1-u), np.minimum(v,1-v))*25)
    rng = np.random.default_rng(472)
    abrasion = np.zeros((n,n))
    for _ in range(25):
        x,z = rng.uniform(.06,.94,2)
        length = rng.uniform(.012,.065)
        angle = rng.uniform(0,math.tau)
        longitudinal = (u-x)*math.cos(angle) + (v-z)*math.sin(angle)
        cross = (v-z)*math.cos(angle) - (u-x)*math.sin(angle)
        abrasion += .11*np.exp(-(cross/.0028)**2) * np.maximum(0,1-np.abs(longitudinal)/length)
    pixels[:,:,:3] *= (1 + stains - edge_wear - np.minimum(.21,abrasion))[:,:,None]
    image.pixels.foreach_set(pixels.reshape(-1))
    image.update()
    image.pack()
    return paint


# Interpolate the drawn outline before forming the shell. The original mesh is made
# from rows of quads, then solidified and cut with actual through-holes.
dense_rows = [(z,0,float(np.interp(z,face_heights,face_widths)))
              for z in np.linspace(face_rows[0][0],face_rows[-1][0],42)]
mask_shell = panel("Ivory one-piece mask", dense_rows, 0,.004,ivory_finish(),face,
                   columns=42,finish_shape=mask_shape)
mask_shell.modifiers.remove(mask_shell.modifiers["Survivor skin"])


def aperture(name, center_x, center_z, half_width, half_height, sweep=0.0, exponent=1.0, lined=True):
    # The depth of the cutter exceeds the curved shell. The final cavity is real
    # geometry and passes through both the paint and the composite backing.
    coords = []
    samples = 28
    for depth in (-.26,.085):
        for i in range(samples):
            a = i*math.tau/samples
            cx,cz = math.cos(a),math.sin(a)
            x = math.copysign(abs(cx)**exponent,cx)
            z = math.copysign(abs(cz)**exponent,cz)
            coords.append((center_x+half_width*x,depth,center_z+half_height*z+sweep*x))
    faces = [tuple(reversed(range(samples))), tuple(range(samples,2*samples))]
    faces.extend((i,(i+1)%samples,(i+1)%samples+samples,i+samples) for i in range(samples))
    cutter = mesh(name,coords,faces,edge,face,[(0,0)]*len(coords))
    # Recalculate the winding once before applying the exact boolean.
    shape = bmesh.new()
    shape.from_mesh(cutter.data)
    bmesh.ops.recalc_face_normals(shape, faces=list(shape.faces))
    shape.to_mesh(cutter.data)
    shape.free()
    cut = mask_shell.modifiers.new(name,"BOOLEAN")
    cut.operation, cut.object = "DIFFERENCE", cutter
    apply(mask_shell,cut)
    bpy.data.objects.remove(cutter,do_unlink=True)
    if lined:
        # A recessed baffle leaves space for airflow around its sides while
        # keeping skin and reflected light off the front of the vent.
        lining = []
        for i in range(samples):
            angle = i*math.tau/samples
            x = center_x + .96*half_width*math.cos(angle)
            z = center_z + .96*half_height*math.sin(angle)
            _, y, _ = mask_shape(x,z)
            lining.append((x,y+.007,z))
        uv = [(0.5+math.cos(i*math.tau/samples)*.5,0.5+math.sin(i*math.tau/samples)*.5)
              for i in range(samples)]
        center = sum((Vector(p) for p in lining), Vector()) / samples
        lining.append(center)
        uv.append((.5,.5))
        triangles = [(samples,i,(i+1)%samples) for i in range(samples)]
        liner = mesh("Recessed vent backing",lining,triangles,gasket,face,uv)
        bind(liner,face)


for side in (-1,1):
    aperture("Open eye port",side*.036,1.724,.025,.013,side*.005,.77,lined=False)
    # Outer holes relieve cheek heat. A larger pair beside the nose serves the
    # breathing cavity while the solid ridge above it takes contact.
    for x,z,r in ((.052,1.687,.0055),(.063,1.666,.0045),(.046,1.657,.0040),(.029,1.670,.0054)):
        aperture("Cheek vent",side*x,z,r,r)
    for x,z in ((.013,1.618),(.034,1.626),(.021,1.601)):
        aperture("Mouth vent",side*x,z,.0037,.0037)
    aperture("Brow vent",side*.019,1.769,.0032,.0032)
aperture("Chin drain",0,1.588,.0044,.0023,exponent=.82)
cut_edges = mask_shell.modifiers.new("Soft aperture rims","BEVEL")
cut_edges.width,cut_edges.segments = .00065,2
cut_edges.limit_method = "ANGLE"
apply(mask_shell,cut_edges)
rest_bind = mask_shell.modifiers.new("Survivor skin","ARMATURE")
rest_bind.object = rig

# Cloth gasket follows the perimeter. It is split at the corners so it never
# bridges across an eye opening or covers the vents.
gasket_rows = [row for row in dense_rows if 1.580 <= row[0] <= 1.765]
for side in (-1,1):
    rail = []
    for z,_,width in gasket_rows:
        x = side * width * .957
        _,y,_ = mask_shape(x,z)
        rail.append((x,y+.005,z))
    strap("Padded jaw and temple lining", rail, .0055, .0028, face, gasket)
    for z,x in ((1.705,.075),(1.649,.068)):
        _,y,_ = mask_shape(side*x,z)
        rivet("Low-profile strap anchor",side*x,y-.002,z,.0031,face)

for start_z, width, mount_x, rise in ((1.705,.016,.075,.021),(1.649,.015,.068,.030)):
    route = []
    for i in range(45):
        angle = -.43 + i/44*(math.pi+.86)
        direction = Vector((math.cos(angle),math.sin(angle),0))
        origin = Vector((0,-.038,start_z + rise*max(0,math.sin(angle))))
        hit = surface.ray_cast(origin + direction*.24,-direction)[0]
        if hit and (hit-origin).length < .153:
            route.append(hit + direction*.0065)
    if route:
        _,y,_ = mask_shape(mount_x,start_z)
        route.insert(0,Vector((mount_x,y+.005,start_z)))
        route.append(Vector((-mount_x,y+.005,start_z)))
        strap("Adjustable leather head strap",route,width,.004,face,webbing,cross_axis=UP)
        buckle = route[len(route)//4]
        fitting("Strap length adjuster",buckle, (.010,.018,.013),edge,face)
sets["Outfit_face_guard"] = current[:]
current.clear()


def assemble(name, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        obj.modifiers.remove(obj.modifiers["Survivor skin"])
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    if name == "Outfit_face_guard":
        fitted = bmesh.new()
        fitted.from_mesh(obj.data)
        bmesh.ops.remove_doubles(fitted, verts=list(fitted.verts), dist=.000001)
        bmesh.ops.dissolve_degenerate(fitted, edges=list(fitted.edges), dist=.0000008)
        bmesh.ops.triangulate(fitted, faces=list(fitted.faces))
        fitted.to_mesh(obj.data)
        fitted.free()
        obj.data.validate(clean_customdata=False)
        obj.data.update()
        # The boolean cuts introduce vertices. Bind the finished shell,
        # aperture walls and fittings after all topology operations.
        obj.vertex_groups.clear()
        head = obj.vertex_groups.new(name="head")
        head.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
    mod = obj.modifiers.new("Survivor skin", "ARMATURE")
    mod.object = rig
    return obj


pieces = {name: assemble(name, parts) for name, parts in sets.items()}
portrait_meshes = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"
                   and (obj in (body, shorts) or obj.name.lower().startswith(("high-poly","eyebrow","eyelashes")))]
for obj in bpy.context.scene.objects:
    if obj.type == "MESH" and obj not in portrait_meshes and obj not in pieces.values():
        obj.hide_render = True
scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
scene.render.resolution_x = 700
scene.render.resolution_y = 700
scene.display.shading.light = "STUDIO"
scene.display.shading.color_type = "MATERIAL"
scene.display.shading.show_cavity = True
scene.display.shading.show_shadows = True
scene.view_settings.view_transform = "Standard"
bpy.ops.object.camera_add()
camera = bpy.context.object
camera.data.type = "ORTHO"
scene.camera = camera
views = {"front": (0,-1,.05), "side": (1,-.1,.05), "back": (0,1,.05), "perspective": (.55,-1,.24)}
cards = {"Outfit_plate_carrier": ("chest_armor",1.31,.62),
         "Outfit_leg_guards": ("leg_armor",.63,.70),
         "Outfit_face_guard": ("face_armor",1.695,.39)}


def render(name, center, direction, scale, path):
    camera.location = Vector(center) + Vector(direction) * 3
    camera.rotation_euler = (Vector(center)-camera.location).to_track_quat("-Z","Y").to_euler()
    camera.data.ortho_scale = scale
    scene.render.filepath = str(path / (name+".png"))
    bpy.ops.render.render(write_still=True)


for name,(icon,z,scale) in cards.items():
    for label, direction in views.items():
        render(icon+"-"+label,(0,0,z),direction,scale,output)
    for obj in portrait_meshes:
        obj.hide_render = True
    for candidate,obj in pieces.items():
        obj.hide_render = candidate != name
    scene.render.resolution_x = scene.render.resolution_y = 192
    scene.render.film_transparent = True
    render(icon,(0,0,z),views["perspective"],scale*.80,output)
    scene.render.film_transparent = False
    scene.render.resolution_x = scene.render.resolution_y = 700
    for obj in portrait_meshes:
        obj.hide_render = False
    for obj in pieces.values():
        obj.hide_render = False

bpy.ops.wm.save_as_mainfile(filepath=str(output / "survivor-armor.blend"))
if "--export" in options:
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    for obj in pieces.values():
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(output/"survivor_armor.glb"),export_format="GLB",
                             export_animations=False,export_skins=True,use_selection=True)
