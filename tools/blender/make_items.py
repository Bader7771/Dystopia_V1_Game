"""Model the held tools (stone hatchet, stone pickaxe, torch) and render inventory icons for all items.
blender -b -P make_items.py -- <project root>
Textures: Poly Haven CC0 (bark_brown_02, lichen_rock, hessian_230, rough_linen, rusty_metal) + scanned stone_01.
Conventions (Blender, Z up): grip at origin, handle along +Z, tool head/blade pointing -Y (becomes forward in Godot).
"""
import bpy, bmesh, sys, os, math, random
from mathutils import Vector, Matrix, noise

root = sys.argv[sys.argv.index("--") + 1]
SRC = os.path.join(root, "source_assets")
OUT_M = os.path.join(root, "assets/models/items")
OUT_I = os.path.join(root, "assets/icons")
os.makedirs(OUT_M, exist_ok=True)
os.makedirs(OUT_I, exist_ok=True)
rnd = random.Random(5)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def tex_path(name, kind, res="1k"):
    for r in (res, "2k"):
        p = os.path.join(SRC, "textures", name, f"{name}_{kind}_{r}.jpg")
        if os.path.exists(p):
            return p
    raise FileNotFoundError(name + kind)


def pbr(name, tex, tint=(1, 1, 1, 1), scale=1.0, metallic=0.0, rough_mul=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale, scale, scale)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])
    col = nt.nodes.new("ShaderNodeTexImage"); col.image = bpy.data.images.load(tex_path(tex, "diffuse"))
    nt.links.new(mp.outputs[0], col.inputs[0])
    mix = nt.nodes.new("ShaderNodeVectorMath"); mix.operation = 'MULTIPLY'
    nt.links.new(col.outputs["Color"], mix.inputs[0]); mix.inputs[1].default_value = tint[:3]
    nt.links.new(mix.outputs[0], bsdf.inputs["Base Color"])
    try:
        nrm = nt.nodes.new("ShaderNodeTexImage"); nrm.image = bpy.data.images.load(tex_path(tex, "nor_gl"))
        nrm.image.colorspace_settings.name = "Non-Color"
        nt.links.new(mp.outputs[0], nrm.inputs[0])
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nrm.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    except FileNotFoundError:
        pass
    bsdf.inputs["Roughness"].default_value = 0.85 * rough_mul
    bsdf.inputs["Metallic"].default_value = metallic
    return m


def uv_unwrap(ob, scale=1.0):
    bpy.context.view_layer.objects.active = ob
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=scale)
    bpy.ops.object.mode_set(mode='OBJECT')


def shade_smooth(ob):
    for p in ob.data.polygons:
        p.use_smooth = True


def handle(length, radius, bottom=-0.09, bend=0.015, mat=None, name="handle"):
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=radius, depth=length, location=(0, 0, bottom + length / 2))
    ob = bpy.context.active_object
    ob.name = name
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) > 0.01], cuts=10)
    for v in bm.verts:
        t = (v.co.z + length / 2) / length
        v.co.x += math.sin(t * math.pi) * bend + noise.noise(v.co * 40) * 0.002
        v.co.y += noise.noise(v.co * 25 + Vector((3, 0, 0))) * 0.002
        r = 1.0 + 0.12 * noise.noise(Vector((0, 0, v.co.z * 15)))
        v.co.x *= r if abs(v.co.x) > 1e-4 else 1
    bm.to_mesh(ob.data); bm.free()
    ob.location.z = bottom + length / 2
    shade_smooth(ob)
    uv_unwrap(ob, 0.3)
    ob.data.materials.append(mat)
    return ob


def rock_blob(size, sharp_end=True, seed=0, mat=None, name="stone"):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=1.0)
    ob = bpy.context.active_object
    ob.name = name
    bm = bmesh.new(); bm.from_mesh(ob.data)
    off = Vector((seed * 7.1, seed * 3.3, seed * 1.7))
    for v in bm.verts:
        p = v.co.copy()
        d = 1.0 + 0.16 * noise.noise(p * 2.2 + off) + 0.05 * noise.noise(p * 7 + off)
        v.co = p * d
        v.co.x *= size[0]; v.co.y *= size[1]; v.co.z *= size[2]
        if sharp_end and v.co.y < 0:
            t = min(1.0, -v.co.y / size[1])
            v.co.x *= (1.0 - 0.85 * t)      # thin knapped edge toward the blade
            v.co.z *= (1.0 - 0.25 * t)
    bm.to_mesh(ob.data); bm.free()
    shade_smooth(ob)
    uv_unwrap(ob, 0.15)
    ob.data.materials.append(mat)
    return ob


def lashing(center, radius, count, mat, spread=0.03, tilt=0.6, name="lashing"):
    obs = []
    for i in range(count):
        bpy.ops.mesh.primitive_torus_add(major_radius=radius, minor_radius=0.0055, major_segments=24, minor_segments=6)
        t = bpy.context.active_object
        t.location = (center[0], center[1], center[2] + (i - count / 2) * spread / count * 2)
        t.rotation_euler = ((rnd.uniform(-1, 1)) * tilt * 0.3, (1 if i % 2 else -1) * tilt * 0.5, rnd.uniform(0, 3))
        shade_smooth(t)
        uv_unwrap(t, 0.05)
        t.data.materials.append(mat)
        obs.append(t)
    return obs


def join(obs, name):
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return ob


def export(ob, path):
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_image_format='JPEG', export_jpeg_quality=85)


def metal_mat():
    m = bpy.data.materials.new("metal")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 40.0; n.inputs["Detail"].default_value = 8
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.42; ramp.color_ramp.elements[0].color = (0.07, 0.072, 0.078, 1)
    ramp.color_ramp.elements[1].position = 0.7; ramp.color_ramp.elements[1].color = (0.22, 0.11, 0.05, 1)
    nt.links.new(n.outputs[0], ramp.inputs[0]); nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    b.inputs["Metallic"].default_value = 0.7
    b.inputs["Roughness"].default_value = 0.62
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.25
    nt.links.new(n.outputs[0], bump.inputs["Height"]); nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


def char_mat():
    m = bpy.data.materials.new("char_cloth")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 90.0; n.inputs["Detail"].default_value = 6
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.035, 0.028, 0.022, 1)
    ramp.color_ramp.elements[1].color = (0.2, 0.14, 0.09, 1)
    nt.links.new(n.outputs[0], ramp.inputs[0]); nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.95
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.6
    nt.links.new(n.outputs[0], bump.inputs["Height"]); nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


def materials():
    return {
        "wood": pbr("wood", "bark_brown_02", (0.62, 0.46, 0.32, 1), scale=1.0),
        "rock": pbr("rock", "lichen_rock", (0.92, 0.92, 0.9, 1), scale=1.0),
        "rope": pbr("rope", "hessian_230", (0.75, 0.62, 0.45, 1), scale=4.0),
        "cloth": pbr("cloth", "rough_linen", (0.5, 0.43, 0.33, 1), scale=1.5),
        "char": pbr("char", "char_cloth", (1, 1, 1, 1), scale=3.0),
        "metal": pbr("metal", "grey_metal", (1, 1, 1, 1), scale=1.0, metallic=0.85, rough_mul=0.6),
    }


# ------------------------------------------------------------------ tools

def axe_head(mat, length=0.15, seed=1):
    """Knapped stone wedge: thick poll at +Y, fanned thin cutting edge at -Y (forward)."""
    bpy.ops.mesh.primitive_cube_add(size=2.0)
    ob = bpy.context.active_object
    ob.name = "axe_head"
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=4, use_grid_fill=True)
    off = Vector((seed * 3.1, seed * 1.7, seed * 5.3))
    for v in bm.verts:
        u = (1.0 - v.co.y) * 0.5          # 0 at poll (+Y) .. 1 at edge (-Y)
        thick = 0.034 * (1.0 - u) ** 0.9 + 0.003
        height = 0.06 + 0.04 * u ** 1.3
        x = v.co.x * thick * 0.5
        z = v.co.z * height * 0.5
        # rounded cutting edge (arc)
        y = (0.5 - u) * length - 0.012 * (1.0 - v.co.z ** 2) * u
        p = Vector((x, y, z))
        p += Vector((noise.noise(p * 70 + off), noise.noise(p * 70 + off * 2), noise.noise(p * 70 + off * 3))) * 0.0035
        v.co = p
    bm.to_mesh(ob.data); bm.free()
    for p in ob.data.polygons:
        p.use_smooth = False   # faceted flint look
    uv_unwrap(ob, 0.12)
    ob.data.materials.append(mat)
    return ob


def build_hatchet(M):
    h = handle(0.46, 0.016, mat=M["wood"])
    head = axe_head(M["rock"])
    head.location = (0, -0.045, 0.31)
    lash = lashing((0, 0, 0.31), 0.024, 5, M["rope"], spread=0.05)
    return join([h, head] + lash, "stone_hatchet")


def build_pickaxe(M):
    h = handle(0.56, 0.017, mat=M["wood"])
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=12, radius=1.0)
    head = bpy.context.active_object
    bm = bmesh.new(); bm.from_mesh(head.data)
    L = 0.17
    for v in bm.verts:
        y = v.co.y
        t = abs(y)
        s = (1.0 - t ** 1.6 * 0.88)
        v.co.x *= 0.026 * s
        v.co.z *= 0.032 * s
        v.co.y *= L
        v.co.z -= (y ** 2) * 0.07
        v.co += Vector((noise.noise(v.co * 60), noise.noise(v.co * 60 + Vector((5, 0, 0)) ), noise.noise(v.co * 60 + Vector((0, 9, 0))))) * 0.003
    bm.to_mesh(head.data); bm.free()
    shade_smooth(head); uv_unwrap(head, 0.12); head.data.materials.append(M["rock"])
    head.location = (0, 0, 0.40)
    lash = lashing((0, 0, 0.40), 0.026, 5, M["rope"], spread=0.05)
    return join([h, head] + lash, "stone_pickaxe")


def build_torch(M):
    h = handle(0.48, 0.017, bottom=-0.12, bend=0.008, mat=M["wood"])
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=0.036, depth=0.12, location=(0, 0, 0.36))
    wrap = bpy.context.active_object
    bm = bmesh.new(); bm.from_mesh(wrap.data)
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) > 0.01], cuts=6)
    for v in bm.verts:
        z = v.co.z
        bulge = 1.0 + 0.25 * math.cos(z / 0.06 * math.pi * 0.5) + 0.06 * noise.noise(v.co * 50)
        v.co.x *= bulge; v.co.y *= bulge
    bm.to_mesh(wrap.data); bm.free()
    shade_smooth(wrap); uv_unwrap(wrap, 0.08); wrap.data.materials.append(M["char"])
    lash = lashing((0, 0, 0.30), 0.03, 3, M["rope"], spread=0.02)
    return join([h, wrap] + lash, "torch")


# ------------------------------------------------------------------ icon studio

def studio(target_obs, name, elev=28, azim=-50, lens=50, pad=1.15):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 96
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = 256
    sc.view_settings.view_transform = 'AgX' if 'AgX' in [i.identifier for i in sc.view_settings.bl_rna.properties['view_transform'].enum_items] else 'Filmic'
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


def icon_tool(builder, name, rot):
    reset(); M = materials()
    ob = builder(M)
    ob.rotation_euler = rot
    studio([ob], name, elev=18, azim=-90, lens=60, pad=0.82)


def icon_wood():
    reset(); M = materials()
    endm = bpy.data.materials.new("end"); endm.use_nodes = True
    nt = endm.node_tree; b = nt.nodes["Principled BSDF"]
    wave = nt.nodes.new("ShaderNodeTexWave"); wave.wave_type = 'RINGS'; wave.inputs["Scale"].default_value = 6; wave.inputs["Distortion"].default_value = 3
    tc = nt.nodes.new("ShaderNodeTexCoord"); nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.45, 0.3, 0.17, 1); ramp.color_ramp.elements[1].color = (0.72, 0.55, 0.36, 1)
    nt.links.new(wave.outputs[0], ramp.inputs[0]); nt.links.new(ramp.outputs[0], b.inputs["Base Color"])
    obs = []
    for (x, z, r, rot) in ((-0.06, 0.05, 0.05, 0.1), (0.06, 0.05, 0.055, -0.05), (0.0, 0.135, 0.048, 0.2)):
        bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=r, depth=0.42, location=(x, 0, z), rotation=(math.pi / 2, 0, rot))
        o = bpy.context.active_object
        uv_unwrap(o, 0.25)
        o.data.materials.append(pbr("logbark", "knotted_pine_bark", (0.75, 0.66, 0.58, 1), scale=2.0)); o.data.materials.append(endm)
        for p in o.data.polygons:
            if abs(p.normal.y) > 0.9 or abs(p.normal.x) > 0.99 and len(p.vertices) > 4:
                p.material_index = 1
            p.use_smooth = len(p.vertices) == 4
        obs.append(o)
    studio(obs, "wood", elev=25, azim=-35, lens=50, pad=1.05)


def icon_stone():
    reset(); M = materials()
    obs = []
    for i, (loc, sz) in enumerate((((0, 0, 0.04), (0.07, 0.085, 0.05)), ((0.1, 0.05, 0.03), (0.055, 0.06, 0.04)), ((0.03, -0.08, 0.025), (0.045, 0.05, 0.035)))):
        o = rock_blob(sz, False, i + 3, M["rock"], "s%d" % i)
        o.location = loc; o.rotation_euler = (0.2 * i, 0.3, i * 1.3)
        obs.append(o)
    studio(obs, "stone", elev=32, azim=-40, lens=50, pad=1.0)


def _unused_scan_stone():
    reset(); M = materials()
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "models/stone_01/stone_01.gltf"))
    base = [o for o in bpy.context.scene.objects if o.type == 'MESH'][0]
    obs = [base]
    if base.parent:
        mw = base.matrix_world.copy(); base.parent = None; base.matrix_world = mw
    base.scale = (1.4, 1.4, 1.4); base.location = (0, 0, 0)
    for (loc, rot, s) in (((0.11, 0.05, 0.0), (0.3, 0.2, 1.4), 1.1), ((0.04, -0.06, 0.07), (1.2, 0.5, 2.2), 0.9)):
        o = base.copy(); o.data = base.data; bpy.context.scene.collection.objects.link(o)
        o.location = loc; o.rotation_euler = rot; o.scale = (s, s, s); obs.append(o)
    studio(obs, "stone", elev=30, azim=-40, lens=50, pad=1.05)


def icon_metal():
    reset(); M = materials()
    obs = []
    for i, (loc, s) in enumerate((((0, 0, 0), 0.06), ((0.09, 0.03, 0.0), 0.045), ((-0.07, 0.05, 0.01), 0.04), ((0.02, -0.07, 0.0), 0.038), ((0.05, 0.1, 0.035), 0.03))):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=s, location=loc)
        o = bpy.context.active_object
        bm = bmesh.new(); bm.from_mesh(o.data)
        for v in bm.verts:
            v.co *= rnd.uniform(0.6, 1.3)
            v.co.z *= 0.55
        bm.to_mesh(o.data); bm.free()
        o.rotation_euler = (rnd.uniform(0, 3), rnd.uniform(0, 3), rnd.uniform(0, 3))
        mod = o.modifiers.new("b", 'BEVEL'); mod.width = 0.004; mod.segments = 2
        uv_unwrap(o, 0.1)
        o.data.materials.append(M["metal"])
        obs.append(o)
    studio(obs, "metal", elev=38, azim=-40, lens=50, pad=1.05)


def icon_cloth():
    reset(); M = materials()
    obs = []
    for i in range(3):
        bpy.ops.mesh.primitive_cube_add(size=1, location=(rnd.uniform(-0.01, 0.01), rnd.uniform(-0.01, 0.01), i * 0.034))
        o = bpy.context.active_object
        o.scale = (0.24, 0.17, 0.03)
        o.rotation_euler = (0, 0, rnd.uniform(-0.12, 0.12))
        bpy.ops.object.transform_apply(scale=True, rotation=True)
        mod = o.modifiers.new("b", 'BEVEL'); mod.width = 0.012; mod.segments = 4
        sub = o.modifiers.new("s", 'SUBSURF'); sub.levels = 2; sub.render_levels = 2
        tex = bpy.data.textures.new("n", 'CLOUDS'); tex.noise_scale = 0.08
        dis = o.modifiers.new("d", 'DISPLACE'); dis.texture = tex; dis.strength = 0.006
        uv_unwrap(o, 0.2)
        shade_smooth(o)
        tint = [(0.78, 0.68, 0.52, 1), (0.6, 0.5, 0.38, 1), (0.7, 0.62, 0.48, 1)][i]
        mat = pbr("cloth%d" % i, "hessian_230", tint, scale=3.0)
        o.data.materials.append(mat)
        obs.append(o)
    studio(obs, "cloth", elev=35, azim=-45, lens=50, pad=1.08)


# models
for builder, name in ((build_hatchet, "stone_hatchet"), (build_pickaxe, "stone_pickaxe"), (build_torch, "torch")):
    reset(); M = materials()
    ob = builder(M)
    export(ob, os.path.join(OUT_M, name + ".glb"))
    print("MODEL", name, len(ob.data.polygons))

# icons
icon_tool(build_hatchet, "stone_hatchet", (0, math.radians(-45), 0))
icon_tool(build_pickaxe, "stone_pickaxe", (0, math.radians(-45), 0))
icon_tool(build_torch, "torch", (0, math.radians(-40), 0))
icon_wood()
icon_stone()
icon_metal()
icon_cloth()
print("ITEMS DONE")
