"""Models and icons for the "first survival experience" milestone.
blender -b -P make_survival_assets.py -- <project root> <survivor.glb>

Models (assets/models/survival/):
    loot_crate.glb    weathered supply crate; the lid is a separate node "Lid" hinged at its back edge
    wood_pickup.glb   small bundle of split logs (resource pickup)
    stone_pickup.glb  pile of broken stone chunks (resource pickup)
    pebbles.glb       four pebble / small stone variants (pebble_0..3) for ground scatter
Icons (assets/icons/): shirt, jacket, pants, boots (rendered from the survivor outfit), canned_beans, bandage.
Textures: Poly Haven CC0 (green_rough_planks, weathered_planks, rusty_metal_02, bark_brown_02, lichen_rock,
rough_linen, hessian_230). End-grain texture is generated here.
"""
import bpy, bmesh, sys, os, math, random
from mathutils import Vector, noise

args = sys.argv[sys.argv.index("--") + 1:]
root = args[0]
survivor = args[1] if len(args) > 1 else os.path.join(root, "assets/models/character/survivor.glb")
SRC = os.path.join(root, "source_assets")
OUT_M = os.path.join(root, "assets/models/survival")
OUT_I = os.path.join(root, "assets/icons")
TMP = os.path.join(SRC, "generated")
for d in (OUT_M, OUT_I, TMP):
    os.makedirs(d, exist_ok=True)
rnd = random.Random(11)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def tex_path(name, kind):
    for r in ("1k", "2k"):
        p = os.path.join(SRC, "textures", name, f"{name}_{kind}_{r}.jpg")
        if os.path.exists(p):
            return p
    raise FileNotFoundError(name + kind)


def pbr(name, tex, rough=0.85, metallic=0.0, normal=True, image=None):
    """Image-texture material that survives glTF export (texture plugged straight into the BSDF)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeTexImage")
    col.image = image or bpy.data.images.load(tex_path(tex, "diffuse"))
    nt.links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
    if normal and tex:
        try:
            nrm = nt.nodes.new("ShaderNodeTexImage"); nrm.image = bpy.data.images.load(tex_path(tex, "nor_gl"))
            nrm.image.colorspace_settings.name = "Non-Color"
            nm = nt.nodes.new("ShaderNodeNormalMap")
            nt.links.new(nrm.outputs["Color"], nm.inputs["Color"])
            nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
        except FileNotFoundError:
            pass
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metallic
    return m


def flat_mat(name, color, rough=0.8, metallic=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = color
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metallic
    return m


def select_only(ob):
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob


def uv_cube(ob, size=1.0):
    select_only(ob)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=size)
    bpy.ops.object.mode_set(mode='OBJECT')


def smooth(ob, on=True):
    for p in ob.data.polygons:
        p.use_smooth = on


def box(name, size, loc, mat, uv=1.0, bevel=0.004):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        md = ob.modifiers.new("bv", 'BEVEL'); md.width = bevel; md.segments = 2
        bpy.ops.object.modifier_apply(modifier=md.name)
    # subtle irregularity so boards are not perfect
    for v in ob.data.vertices:
        v.co += Vector((noise.noise(v.co * 9.0), noise.noise(v.co * 9.0 + Vector((4, 0, 0))), noise.noise(v.co * 9.0 + Vector((0, 7, 0))))) * 0.002
    uv_cube(ob, uv)
    ob.data.materials.append(mat)
    return ob


def join(obs, name):
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    return ob


def export(obs, path):
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_image_format='JPEG', export_jpeg_quality=88, export_apply=True)
    print("EXPORTED", path)


# ------------------------------------------------------------------ crate

def build_crate():
    reset()
    planks = pbr("crate_planks", "green_rough_planks", 0.9)
    frame = pbr("crate_frame", "weathered_planks", 0.9)
    metal = pbr("crate_metal", "rusty_metal_02", 0.65, metallic=0.6)
    rope = pbr("crate_rope", "hessian_230", 0.95)
    W, D, H = 0.92, 0.56, 0.44     # x, y, z (Blender); lid thickness separate
    LID = 0.06
    parts = []
    # side boards (3 horizontal boards per long side, 3 per short side)
    nb = 3
    bh = H / nb
    for i in range(nb):
        z = bh * (i + 0.5)
        for sy in (-1, 1):
            parts.append(box("b", (W, 0.022, bh - 0.006), (0, sy * (D / 2 - 0.011), z), planks, 0.9))
        for sx in (-1, 1):
            parts.append(box("b", (0.022, D - 0.044, bh - 0.006), (sx * (W / 2 - 0.011), 0, z), planks, 0.9))
    parts.append(box("floor", (W - 0.04, D - 0.04, 0.02), (0, 0, 0.012), planks, 0.9))
    # frame battens: vertical corners and horizontal top/bottom rails
    t = 0.045
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box("post", (t, t, H), (sx * (W / 2 + 0.004 - t / 2), sy * (D / 2 + 0.004 - t / 2), H / 2), frame, 0.6))
    for z in (0.03, H - 0.03):
        for sy in (-1, 1):
            parts.append(box("rail", (W - 2 * t, 0.03, 0.05), (0, sy * (D / 2 + 0.012), z), frame, 0.6))
        for sx in (-1, 1):
            parts.append(box("rail", (0.03, D - 2 * t, 0.05), (sx * (W / 2 + 0.012), 0, z), frame, 0.6))
    # diagonal brace on the long sides
    for sy in (-1, 1):
        b = box("brace", (math.hypot(W - 2 * t, H - 0.1) - 0.02, 0.026, 0.05), (0, sy * (D / 2 + 0.014), H / 2), frame, 0.6)
        b.rotation_euler = (0, -sy * math.atan2(H - 0.1, W - 2 * t), 0)
        select_only(b); bpy.ops.object.transform_apply(rotation=True)
        parts.append(b)
    # rusty corner brackets
    for sx in (-1, 1):
        for sy in (-1, 1):
            for z in (0.035, H - 0.035):
                parts.append(box("bracket", (0.075, 0.075, 0.07), (sx * (W / 2 - 0.02), sy * (D / 2 - 0.02), z), metal, 0.3, 0.003))
    # rope handles on the short sides
    for sx in (-1, 1):
        bpy.ops.mesh.primitive_torus_add(major_radius=0.07, minor_radius=0.011, major_segments=20, minor_segments=8,
                                         location=(sx * (W / 2 + 0.03), 0, H * 0.62), rotation=(0, math.pi / 2, 0))
        r = bpy.context.active_object
        r.scale = (1.0, 1.0, 0.55)
        select_only(r); bpy.ops.object.transform_apply(scale=True, rotation=True)
        for v in r.data.vertices:
            if v.co.z > H * 0.62:
                v.co.z = H * 0.62 + (v.co.z - H * 0.62) * 0.3
        smooth(r); uv_cube(r, 0.08); r.data.materials.append(rope)
        parts.append(r)
    body = join(parts, "CrateBody")
    # lid: boards + two battens, pivot at the back top edge (+y in Blender = back after export)
    lid_parts = []
    for i in range(4):
        w = (D + 0.02) / 4
        lid_parts.append(box("lb", (W + 0.02, w - 0.006, 0.022), (0, -D / 2 - 0.01 + w * (i + 0.5), H + 0.011), planks, 0.9))
    for sx in (-0.33, 0.33):
        lid_parts.append(box("lbat", (0.06, D + 0.02, 0.03), (sx * W, 0, H + 0.035), frame, 0.6))
    for sx in (-1, 1):
        lid_parts.append(box("lmet", (0.08, D + 0.03, 0.012), (sx * (W / 2 - 0.03), 0, H + 0.028), metal, 0.3, 0.002))
    lid = join(lid_parts, "Lid")
    # move lid origin to the hinge (back edge, top of the box)
    hinge = Vector((0, D / 2 + 0.01, H))
    lid.data.transform(__import__("mathutils").Matrix.Translation(-hinge))
    lid.location = hinge
    lid.parent = body
    export([body, lid], os.path.join(OUT_M, "loot_crate.glb"))
    return body, lid


# ------------------------------------------------------------------ resources

def end_grain_image():
    path = os.path.join(TMP, "end_grain.png")
    n = 256
    img = bpy.data.images.new("end_grain", n, n)
    px = [0.0] * (n * n * 4)
    for j in range(n):
        for i in range(n):
            x = (i / n - 0.5) * 2
            y = (j / n - 0.5) * 2
            r = math.hypot(x, y)
            r += noise.noise(Vector((x * 3, y * 3, 0.5))) * 0.06
            ring = 0.5 + 0.5 * math.sin(r * 58.0)
            ring = ring ** 3
            crack = 1.0 if abs(math.atan2(y, x) - 0.7) < 0.015 * (1 - r) and r < 0.8 else 0.0
            base = (0.74, 0.58, 0.39)
            dark = (0.5, 0.35, 0.21)
            k = 0.35 + 0.45 * ring
            col = [base[c] * (1 - k) + dark[c] * k for c in range(3)]
            if r > 0.9:  # bark rim
                col = [0.24, 0.17, 0.11]
            if crack:
                col = [c * 0.4 for c in col]
            o = (j * n + i) * 4
            px[o:o + 4] = [col[0], col[1], col[2], 1.0]
    img.pixels = px
    img.filepath_raw = path
    img.file_format = 'PNG'
    img.save()
    return bpy.data.images.load(path)


def split_log(length, radius, bark, endm, seed, name):
    bpy.ops.mesh.primitive_cylinder_add(vertices=18, radius=radius, depth=length, rotation=(math.pi / 2, 0, 0))
    o = bpy.context.active_object
    o.name = name
    bm = bmesh.new(); bm.from_mesh(o.data)
    off = Vector((seed * 3.7, seed * 1.3, 0))
    for v in bm.verts:
        n = noise.noise(v.co * 18 + off)
        if abs(v.co.y) < length / 2 - 1e-4 or True:
            v.co.x *= 1 + 0.08 * n
            v.co.z *= 1 + 0.08 * n
        v.co.y += noise.noise(Vector((v.co.x * 20, v.co.z * 20, seed))) * 0.012
    bm.to_mesh(o.data); bm.free()
    o.data.materials.append(bark)
    o.data.materials.append(endm)
    # UVs: bark by cube projection, end caps planar
    select_only(o)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=0.4)
    bpy.ops.object.mode_set(mode='OBJECT')
    uvl = o.data.uv_layers.active.data
    for p in o.data.polygons:
        if abs(p.normal.y) > 0.8:
            p.material_index = 1
            p.use_smooth = False
            for li in p.loop_indices:
                co = o.data.vertices[o.data.loops[li].vertex_index].co
                uvl[li].uv = (co.x / (2.15 * radius) + 0.5, co.z / (2.15 * radius) + 0.5)
        else:
            p.use_smooth = True
    return o


def build_wood_pickup():
    reset()
    bark = pbr("bark", "bark_brown_02", 0.9)
    endm = pbr("end_grain", None, 0.8, normal=False, image=end_grain_image())
    logs = []
    specs = [((-0.075, 0.0, 0.07), 0.07, 0.62, 0.05), ((0.075, 0.03, 0.065), 0.065, 0.58, -0.08), ((0.0, -0.02, 0.18), 0.06, 0.6, 0.12)]
    for k, (loc, r, L, yaw) in enumerate(specs):
        lg = split_log(L, r, bark, endm, k, "log%d" % k)
        lg.location = loc
        lg.rotation_euler = (0, 0, yaw)
        logs.append(lg)
    ob = join(logs, "WoodPickup")
    select_only(ob); bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    export([ob], os.path.join(OUT_M, "wood_pickup.glb"))
    return ob


def rock_chunk(size, seed, mat, name, angular=0.5):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1.0)
    ob = bpy.context.active_object
    ob.name = name
    bm = bmesh.new(); bm.from_mesh(ob.data)
    off = Vector((seed * 7.1, seed * 3.3, seed * 1.7))
    rr = random.Random(seed)
    planes = [(Vector((rr.uniform(-1, 1), rr.uniform(-1, 1), rr.uniform(-1, 1))).normalized(), rr.uniform(0.55, 0.85)) for _ in range(6)]
    for v in bm.verts:
        p = v.co.copy()
        d = 1.0 + 0.14 * noise.noise(p * 2.0 + off) + 0.04 * noise.noise(p * 6 + off)
        p *= d
        # knapped facets: clamp against random planes for broken-stone look
        for nrm, dist in planes:
            h = p.dot(nrm)
            if h > dist:
                p -= nrm * (h - dist) * angular
        v.co = Vector((p.x * size[0], p.y * size[1], p.z * size[2]))
    bm.to_mesh(ob.data); bm.free()
    smooth(ob, True)
    uv_cube(ob, max(size) * 2.2)
    ob.data.materials.append(mat)
    return ob


def build_stone_pickup():
    reset()
    rock = pbr("stone", "lichen_rock", 0.9)
    obs = []
    specs = [((0, 0, 0.06), (0.11, 0.09, 0.07)), ((0.13, 0.05, 0.045), (0.08, 0.07, 0.05)), ((-0.1, 0.07, 0.04), (0.07, 0.06, 0.045)),
             ((0.03, -0.11, 0.04), (0.07, 0.065, 0.045)), ((0.05, 0.02, 0.14), (0.06, 0.05, 0.04))]
    for i, (loc, sz) in enumerate(specs):
        o = rock_chunk(sz, i + 5, rock, "c%d" % i, 0.9)
        o.location = loc
        o.rotation_euler = (rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3), rnd.uniform(0, 6))
        obs.append(o)
    ob = join(obs, "StonePickup")
    select_only(ob); bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    export([ob], os.path.join(OUT_M, "stone_pickup.glb"))


def build_pebbles():
    reset()
    rock = pbr("pebble", "lichen_rock", 0.92)
    obs = []
    specs = [(0.09, 0.07, 0.045, 0.2), (0.12, 0.085, 0.06, 0.6), (0.07, 0.06, 0.05, 0.1), (0.16, 0.11, 0.085, 0.8)]
    for i, (a, b, c, ang) in enumerate(specs):
        o = rock_chunk((a, b, c), 40 + i, rock, "pebble_%d" % i, ang)
        o.location = (i * 0.5, 0, 0)
        obs.append(o)
    # each pebble is its own mesh node; positions are irrelevant (the game reads the meshes)
    export(obs, os.path.join(OUT_M, "pebbles.glb"))


# ------------------------------------------------------------------ icons

def studio(target_obs, name, elev=28, azim=-50, lens=50, pad=1.15):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 96
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = 256
    sc.view_settings.view_transform = 'AgX'
    sc.view_settings.look = 'None'
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.47, 0.5, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in target_obs for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    ctr = (lo + hi) / 2
    rad = (hi - lo).length / 2
    for (e, a, energy, col, size) in ((55, -120, 60, (1.0, 0.93, 0.82), 1.2), (20, 70, 25, (0.75, 0.85, 1.0), 2.0), (-10, 180, 18, (1, 1, 1), 1.0)):
        ld = bpy.data.lights.new("l", 'AREA'); ld.energy = energy * (rad / 0.3) ** 2; ld.color = col; ld.size = size * rad
        lo_ = bpy.data.objects.new("l", ld); sc.collection.objects.link(lo_)
        d = Vector((math.cos(math.radians(e)) * math.cos(math.radians(a)), math.cos(math.radians(e)) * math.sin(math.radians(a)), math.sin(math.radians(e))))
        lo_.location = ctr + d * rad * 4
        lo_.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
    cd = bpy.data.cameras.new("c"); cd.lens = lens
    co = bpy.data.objects.new("c", cd); sc.collection.objects.link(co)
    d = Vector((math.cos(math.radians(elev)) * math.cos(math.radians(azim)), math.cos(math.radians(elev)) * math.sin(math.radians(azim)), math.sin(math.radians(elev))))
    fov = 2 * math.atan(18 / lens)
    dist = rad * pad / math.sin(fov / 2)
    co.location = ctr + d * dist
    co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = co
    sc.render.filepath = os.path.join(OUT_I, name + ".png")
    bpy.ops.render.render(write_still=True)


# Same tints as ClothingDB.TINTS in the game (scripts/inventory/outfit.gd), so icons match the worn look.
CLOTH_TINT = {"shirt": (0.86, 0.8, 0.68), "pants": (0.52, 0.56, 0.58),
              "leather_helmet": (0.24, 0.21, 0.18), "hide_vest": (0.62, 0.55, 0.45), "leather_gloves": (0.15, 0.13, 0.11)}
# (helmet and gloves darker than the in-game tint: the icon studio light is far brighter than the world)


def icon_clothing():
    for piece, icon, elev, azim in (("Outfit_shirt", "shirt", 8, -90), ("Outfit_jacket", "jacket", 8, -90),
                                    ("Outfit_pants", "pants", 8, -90), ("Outfit_boots", "boots", 30, -60),
                                    ("Outfit_helmet", "leather_helmet", 20, -60), ("Outfit_vest", "hide_vest", 8, -90),
                                    ("Outfit_gloves", "leather_gloves", 75, -90)):
        reset()
        bpy.ops.import_scene.gltf(filepath=survivor)
        target = None
        for o in list(bpy.context.scene.objects):
            if o.type == 'MESH' and o.name.startswith(piece):
                target = o
            elif o.type == 'MESH':
                o.hide_render = True
        # vertex colours are game-side masks (clothing_mask), not paint: whiten them or they tint the render
        for ca in target.data.color_attributes:
            for d in ca.data:
                d.color = (1.0, 1.0, 1.0, 1.0)
        # glTF import puts skinned meshes in rest pose; make materials opaque & two-sided for the render
        tint = CLOTH_TINT.get(icon)
        for m in target.data.materials:
            m.use_backface_culling = False
            if tint and m.use_nodes:
                nt = m.node_tree
                b = nt.nodes["Principled BSDF"]
                link = b.inputs["Base Color"].links[0] if b.inputs["Base Color"].links else None
                if link:
                    mul = nt.nodes.new("ShaderNodeVectorMath"); mul.operation = 'MULTIPLY'
                    mul.inputs[1].default_value = tint
                    nt.links.new(link.from_socket, mul.inputs[0])
                    nt.links.new(mul.outputs[0], b.inputs["Base Color"])
                if icon in ("leather_helmet", "hide_vest", "leather_gloves"):
                    # matte leather: the studio's big area lights otherwise wash it out to a pale sheen
                    b.inputs["Specular IOR Level"].default_value = 0.12
                    b.inputs["Roughness"].default_value = 0.92
            if hasattr(m, "surface_render_method"):
                m.surface_render_method = 'DITHERED'
        if piece == "Outfit_gloves":
            # a pair at T-pose arm span reads far too small: keep one glove (seen from above, palm down)
            import bmesh
            bm = bmesh.new(); bm.from_mesh(target.data)
            mw = target.matrix_world
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if (mw @ v.co).x < 0.0], context='VERTS')
            bm.to_mesh(target.data); bm.free()
        studio([target], icon, elev=elev, azim=azim, lens=60, pad=0.9)


def icon_beans():
    reset()
    tin = pbr("tin", "rusty_metal_02", 0.45, metallic=0.75)
    label = flat_mat("label", (0.1, 0.085, 0.04, 1), 0.7)
    obs = []
    bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=0.042, depth=0.11, location=(0, 0, 0.055))
    can = bpy.context.active_object; smooth(can); uv_cube(can, 0.2); can.data.materials.append(tin)
    md = can.modifiers.new("b", 'BEVEL'); md.width = 0.004; md.segments = 3
    obs.append(can)
    bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=0.0428, depth=0.07, location=(0, 0, 0.055))
    lb = bpy.context.active_object; smooth(lb); lb.data.materials.append(label)
    # torn label edge
    for v in lb.data.vertices:
        if v.co.z > 0:
            v.co.z -= max(0.0, noise.noise(Vector((math.atan2(v.co.y, v.co.x) * 3, 0, 0)))) * 0.03
    obs.append(lb)
    for z in (0.012, 0.098):
        bpy.ops.mesh.primitive_torus_add(major_radius=0.042, minor_radius=0.0025, location=(0, 0, z))
        r = bpy.context.active_object; smooth(r); r.data.materials.append(tin); obs.append(r)
    studio(obs, "canned_beans", elev=24, azim=-60, lens=60, pad=1.0)


def icon_bandage():
    reset()
    linen = pbr("linen", "hessian_230", 0.95)
    obs = []
    bpy.ops.mesh.primitive_cylinder_add(vertices=40, radius=0.036, depth=0.04, location=(0, 0, 0.02))
    roll = bpy.context.active_object
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.cylinder_project(); bpy.ops.object.mode_set(mode='OBJECT')
    md = roll.modifiers.new("b", 'BEVEL'); md.width = 0.006; md.segments = 3
    smooth(roll); roll.data.materials.append(linen); obs.append(roll)
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.009, depth=0.042, location=(0, 0, 0.02))
    core = bpy.context.active_object; core.data.materials.append(flat_mat("core", (0.08, 0.07, 0.06, 1))); obs.append(core)
    # loose tail of bandage
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0.075, -0.015, 0.002))
    tail = bpy.context.active_object
    tail.scale = (0.09, 0.04, 1); select_only(tail); bpy.ops.object.transform_apply(scale=True)
    bm = bmesh.new(); bm.from_mesh(tail.data)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=8, use_grid_fill=True)
    for v in bm.verts:
        v.co.z += 0.006 * math.sin(v.co.x * 60) + 0.004
    bm.to_mesh(tail.data); bm.free()
    uv_cube(tail, 0.15); tail.data.materials.append(linen)
    md = tail.modifiers.new("s", 'SOLIDIFY'); md.thickness = 0.002
    obs.append(tail)
    studio(obs, "bandage", elev=34, azim=-55, lens=60, pad=1.0)


def icon_crate_preview():
    """Not an inventory icon: a quick render to check the crate model."""
    reset()
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT_M, "loot_crate.glb"))
    obs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    studio(obs, "_crate_preview", elev=25, azim=-60, lens=50, pad=1.1)
    os.replace(os.path.join(OUT_I, "_crate_preview.png"), os.path.join(TMP, "crate_preview.png"))


what = args[2].split(",") if len(args) > 2 else ["crate", "wood", "stone", "pebbles", "clothing", "beans", "bandage"]
if "crate" in what:
    build_crate()
    icon_crate_preview()
if "wood" in what:
    build_wood_pickup()
if "stone" in what:
    build_stone_pickup()
if "pebbles" in what:
    build_pebbles()
if "clothing" in what:
    icon_clothing()
if "beans" in what:
    icon_beans()
if "bandage" in what:
    icon_bandage()
print("DONE")
