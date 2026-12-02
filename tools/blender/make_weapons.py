"""Model the weapons (AK-47-style rifle, survival bow, arrow, spear) plus ammunition and animal products, and render
their inventory icons.        blender -b -P make_weapons.py -- <project root>

All geometry is original and built from code. Textures: generated here with numpy (wood grain, meat, fur, brass)
or Poly Haven CC0 scans already in source_assets (grey_metal, brown_leather, hessian_230, lichen_rock, bark_brown_02).

Conventions for these models (Blender, Z up):  +Y = forward (muzzle / arrow tip / spear point), +X = right.
After glTF export (+Y up) that is:  Godot -Z forward, +Y up, +X right, so a weapon at identity points where the
camera looks. Named empties mark gameplay points (Muzzle, Ejection, SightRear, SightFront, TipUpper, TipLower...).
"""
import bpy, bmesh, sys, os, math, random
import numpy as np
from mathutils import Vector, Matrix, noise

# reuse the shared helpers of make_items.py (materials, uv, handle, rock_blob, lashing, studio, ...)
_here = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(_here, "make_items.py")).read().split("\n# models\n")[0]
exec(compile(_src, "make_items_helpers", "exec"))

GEN = os.path.join(root, "source_assets", "generated")
os.makedirs(GEN, exist_ok=True)
rng = np.random.default_rng(7)


# ------------------------------------------------------------------ generated textures

def fbm(h, w, octaves=5, base=4, seed=0):
    r = np.random.default_rng(seed)
    out = np.zeros((h, w))
    amp = 1.0
    for o in range(octaves):
        gh, gw = base * 2 ** o + 1, base * 2 ** o * max(1, w // h) + 1
        g = r.random((gh, gw))
        ys = np.linspace(0, gh - 1.001, h)
        xs = np.linspace(0, gw - 1.001, w)
        y0 = ys.astype(int); x0 = xs.astype(int)
        fy = (ys - y0)[:, None]; fx = (xs - x0)[None, :]
        fy = fy * fy * (3 - 2 * fy); fx = fx * fx * (3 - 2 * fx)
        a = g[y0][:, x0]; b = g[y0][:, x0 + 1]; c = g[y0 + 1][:, x0]; d = g[y0 + 1][:, x0 + 1]
        out += amp * (a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy)
        amp *= 0.5
    out -= out.min(); out /= max(1e-6, out.max())
    return out


def save_img(name, rgb, linear=False):
    """Save an 8-bit sRGB PNG. linear=True: the colours were picked as linear reflectance -> encode to sRGB."""
    if linear:
        rgb = np.clip(rgb, 0, 1) ** (1 / 2.2)
    h, w = rgb.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=False)
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0, 1)
    img.pixels.foreach_set(rgba.ravel())
    path = os.path.join(GEN, name + ".png")
    img.filepath_raw = path
    img.file_format = 'PNG'
    img.save()
    return path


def make_textures():
    paths = {}
    # lacquered birch-ply / walnut-like gunstock: long grain along U
    H, W = 512, 1024
    n1 = fbm(H, W, 5, 3, 1); n2 = fbm(H, W, 4, 8, 2)
    yy = np.linspace(0, 1, H)[:, None]
    rings = np.sin((yy * 70 + n1 * 3.0 + n2 * 0.5) * math.pi)
    rings = (rings * 0.5 + 0.5) ** 3.0
    fine = fbm(H, W, 3, 64, 3)
    dark = np.array([0.075, 0.026, 0.011]); light = np.array([0.2, 0.072, 0.03])
    t = np.clip(rings * 0.3 + fine * 0.25 + n2 * 0.55, 0, 1)[:, :, None]
    paths["gunwood"] = save_img("gunwood", dark * (1 - t) + light * t, linear=True)
    # weathered bow wood (ash): paler, long grain
    t2 = np.clip(rings * 0.5 + fine * 0.3 + n1 * 0.3, 0, 1)[:, :, None]
    paths["bowwood"] = save_img("bowwood", np.array([0.23, 0.14, 0.075]) * (1 - t2) + np.array([0.48, 0.33, 0.19]) * t2)
    # raw meat with fat marbling
    H2 = W2 = 512
    m1 = fbm(H2, W2, 5, 4, 5); m2 = fbm(H2, W2, 4, 12, 6)
    fat = np.clip((np.abs(np.sin((m1 * 5 + m2 * 1.5) * math.pi)) - 0.96) * 25, 0, 1) * 0.8
    fibres = fbm(H2, W2, 3, 40, 7)
    red = np.array([0.36, 0.035, 0.03]) * (0.75 + 0.45 * fibres[:, :, None]) + np.array([0.12, 0.0, 0.0]) * m2[:, :, None]
    paths["meat"] = save_img("meat", red * (1 - fat[:, :, None]) + np.array([0.78, 0.66, 0.52]) * fat[:, :, None])
    # grey-brown fur (hide): directional strands
    f1 = fbm(H2, W2, 5, 3, 9)
    g = np.random.default_rng(10).random((24, W2))          # long streaks: coarse along V, fine along U
    strands = np.array([np.interp(np.linspace(0, 23, H2), np.arange(24), g[:, k]) for k in range(W2)]).T
    strands = np.clip((strands - 0.3) * 1.6, 0, 1)
    col = np.array([0.09, 0.07, 0.05]) * (1 - f1[:, :, None]) + np.array([0.3, 0.24, 0.17]) * f1[:, :, None]
    paths["fur"] = save_img("fur", col * (0.55 + 0.6 * strands[:, :, None]))
    bn = fbm(256, 256, 4, 6, 13)
    paths["bone"] = save_img("bone", np.array([0.62, 0.56, 0.44]) * (0.85 + 0.25 * bn[:, :, None]))
    # old phosphate / blued steel: grey-black mottling, rubbed-through patches of bare steel, fine handling
    # scratches along U and a few rust freckles (no shine, no colour: an old field rifle)
    g1 = fbm(512, 512, 6, 4, 14); g2 = fbm(512, 512, 3, 32, 15); g3 = fbm(512, 512, 4, 10, 16)
    wear = np.clip((g1 - 0.66) * 3.5, 0, 1) ** 1.5
    sr = np.random.default_rng(17)
    scratch = np.zeros((512, 512))
    for _ in range(140):
        y0, x0 = sr.integers(0, 512, 2)
        ln = sr.integers(20, 120)
        dy = sr.uniform(-0.12, 0.12)
        for k in range(ln):
            scratch[int(y0 + k * dy) % 512, (x0 + k) % 512] = sr.uniform(0.4, 1.0)
    rust = np.clip((g3 - 0.78) * 6, 0, 1) * np.clip((g2 - 0.5) * 3, 0, 1)
    base = np.array([0.042, 0.043, 0.046]) * (0.75 + 0.5 * g2[:, :, None])
    bare = np.array([0.16, 0.155, 0.15])
    gm = base * (1 - wear[:, :, None]) + bare * wear[:, :, None]
    gm = gm + scratch[:, :, None] * np.array([0.07, 0.068, 0.065])
    gm = gm * (1 - rust[:, :, None] * 0.6) + np.array([0.11, 0.045, 0.02]) * rust[:, :, None] * 0.6
    paths["gunmetal"] = save_img("gunmetal", gm, linear=True)
    # brass
    b1 = fbm(256, 256, 4, 6, 11)
    paths["brass"] = save_img("brass", np.array([0.55, 0.36, 0.12]) * (0.85 + 0.25 * b1[:, :, None]))
    # olive drab paint
    o1 = fbm(256, 256, 5, 4, 12)
    paths["olive"] = save_img("olive", np.array([0.11, 0.12, 0.06]) * (0.8 + 0.4 * o1[:, :, None]), linear=True)
    return paths


def img_mat(name, path, rough=0.6, metallic=0.0, normal_from=None, nscale=1.0, tint=(1, 1, 1)):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = bpy.data.images.load(path)
    if tint != (1, 1, 1):
        mixn = nt.nodes.new("ShaderNodeVectorMath"); mixn.operation = 'MULTIPLY'
        nt.links.new(tex.outputs["Color"], mixn.inputs[0]); mixn.inputs[1].default_value = tint
        nt.links.new(mixn.outputs[0], b.inputs["Base Color"])
    else:
        nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metallic
    if normal_from:
        nrm = nt.nodes.new("ShaderNodeTexImage"); nrm.image = bpy.data.images.load(tex_path(normal_from, "nor_gl"))
        nrm.image.colorspace_settings.name = "Non-Color"
        tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = (nscale, nscale, nscale)
        nt.links.new(tc.outputs["UV"], mp.inputs[0]); nt.links.new(mp.outputs[0], nrm.inputs[0])
        nm = nt.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = 0.6
        nt.links.new(nrm.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    return m


def weapon_materials(T):
    return {
        "steel": img_mat("steel", T["gunmetal"], rough=0.55, metallic=0.55),       # worn, not polished
        "steel_dark": img_mat("steel_dark", T["gunmetal"], rough=0.65, metallic=0.45, tint=(0.6, 0.6, 0.6)),
        "gunwood": img_mat("gunwood", T["gunwood"], rough=0.42),
        "bowwood": img_mat("bowwood", T["bowwood"], rough=0.55, tint=(0.75, 0.7, 0.65)),
        "leather": pbr("leather", "brown_leather", (0.55, 0.42, 0.32, 1), scale=1.5),
        "rope": pbr("rope", "hessian_230", (0.75, 0.62, 0.45, 1), scale=4.0),
        "rock": pbr("rock", "lichen_rock", (0.62, 0.6, 0.58, 1), scale=1.0),
        "wood": pbr("wood", "bark_brown_02", (0.62, 0.46, 0.32, 1), scale=1.0),
        "brass": img_mat("brass", T["brass"], rough=0.3, metallic=1.0),
        "olive": img_mat("olive", T["olive"], rough=0.7, metallic=0.3),
        "meat": img_mat("meat", T["meat"], rough=0.35),
        "fur": img_mat("fur", T["fur"], rough=0.95),
        "feather": img_mat("feather", T["bone"], rough=0.9, tint=(1.1, 1.05, 1.0)),
        "bone": img_mat("bone", T["bone"], rough=0.6),
    }


# ------------------------------------------------------------------ mesh helpers

def box_uv(ob, s=4.0):
    """Planar UVs per face picked by the dominant normal; U always runs along the long (Y) axis where possible,
    so wood grain follows the part."""
    me = ob.data
    if not me.uv_layers:
        me.uv_layers.new()
    uv = me.uv_layers.active.data
    for p in me.polygons:
        n = p.normal
        ax = max(range(3), key=lambda k: abs(n[k]))
        for li in p.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            if ax == 0:
                uv[li].uv = (co.y * s, co.z * s)
            elif ax == 2:
                uv[li].uv = (co.y * s, co.x * s)
            else:
                uv[li].uv = (co.x * s, co.z * s)


def finish(ob, mat, bevel=0.0, segs=2, smooth_angle=0.6, uv=4.0):
    if bevel > 0:
        md = ob.modifiers.new("bevel", 'BEVEL')
        md.width = bevel; md.segments = segs; md.limit_method = 'ANGLE'; md.angle_limit = math.radians(35)
        md.harden_normals = False
        bpy.context.view_layer.objects.active = ob
        for o in bpy.context.scene.objects:
            o.select_set(o == ob)
        bpy.ops.object.modifier_apply(modifier="bevel")
    box_uv(ob, uv)
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    try:
        bpy.ops.object.shade_smooth_by_angle(angle=smooth_angle)
    except Exception:
        for p in ob.data.polygons:
            p.use_smooth = False
    if mat:
        ob.data.materials.append(mat)
    return ob


def prism(name, pts_yz, x0, x1):
    """Extrude a 2D outline (y, z points, counter-clockwise) between x0 and x1."""
    bm = bmesh.new()
    a = [bm.verts.new((x0, y, z)) for (y, z) in pts_yz]
    b = [bm.verts.new((x1, y, z)) for (y, z) in pts_yz]
    bm.faces.new(list(reversed(a)))
    bm.faces.new(b)
    n = len(pts_yz)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((a[i], a[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def tube(name, y0, y1, r, z=0.0, x=0.0, verts=16, r1=None):
    """Cylinder along +Y."""
    bm = bmesh.new()
    r1 = r if r1 is None else r1
    ra, rb = [], []
    for i in range(verts):
        a = i / verts * math.tau
        ra.append(bm.verts.new((x + math.cos(a) * r, y0, z + math.sin(a) * r)))
        rb.append(bm.verts.new((x + math.cos(a) * r1, y1, z + math.sin(a) * r1)))
    bm.faces.new(list(reversed(ra))); bm.faces.new(rb)
    for i in range(verts):
        j = (i + 1) % verts
        bm.faces.new((ra[i], ra[j], rb[j], rb[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def cube(name, lo, hi):
    lo = Vector(lo); hi = Vector(hi)
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(lo + hi) / 2)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = hi - lo
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return ob


def sweep(name, path, radius_fn, verts=10):
    """Tube along a 3D polyline; radius_fn(t) -> (rx, ry) elliptical section (rx along X)."""
    bm = bmesh.new()
    rings = []
    n = len(path)
    for i, p in enumerate(path):
        t = i / (n - 1)
        tan = (path[min(n - 1, i + 1)] - path[max(0, i - 1)]).normalized()
        side = Vector((1, 0, 0))
        up = tan.cross(side).normalized()
        side = up.cross(tan).normalized()
        rx, ry = radius_fn(t)
        ring = []
        for k in range(verts):
            a = k / verts * math.tau
            ring.append(bm.verts.new(p + side * math.cos(a) * rx + up * math.sin(a) * ry))
        rings.append(ring)
    for i in range(n - 1):
        for k in range(verts):
            kk = (k + 1) % verts
            bm.faces.new((rings[i][k], rings[i][kk], rings[i + 1][kk], rings[i + 1][k]))
    bm.faces.new(list(reversed(rings[0]))); bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def empty(name, loc, parent=None):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.02
    bpy.context.scene.collection.objects.link(e)
    e.location = loc
    if parent:
        e.parent = parent
        e.location = Vector(loc) - parent.location
    return e


def join_all(obs, name):
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    return ob


def export_scene(path):
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=False, export_yup=True,
                              export_image_format='JPEG', export_jpeg_quality=88, export_apply=True)
    print("EXPORT", path)


# ------------------------------------------------------------------ AK-47 style rifle
# Origin: trigger point at the bottom of the receiver. Bore axis z = 0.032. Sight line z = 0.079.
BORE_Z = 0.032
SIGHT_Z = 0.079


def build_rifle(M):
    parts_steel, parts_dark, parts_wood = [], [], []
    # receiver with a rounded dust cover
    rec = prism("receiver", [(-0.075, 0.0), (0.172, 0.0), (0.172, 0.05), (-0.075, 0.05)], -0.0205, 0.0205)
    parts_steel.append(finish(rec, None, bevel=0.0025))
    cover = sweep("dust_cover", [Vector((0, y, 0.048)) for y in np.linspace(-0.07, 0.165, 12)],
                  lambda t: (0.0195, 0.0145 * (1.0 if t < 0.92 else 0.7)), verts=14)
    parts_steel.append(finish(cover, None))
    for k in range(3):  # stamped ribs on the dust cover
        r = sweep("rib", [Vector((0, -0.062 + k * 0.012, 0.048)), Vector((0, -0.058 + k * 0.012, 0.048))], lambda t: (0.0205, 0.0155), 14)
        parts_steel.append(finish(r, None))
    # rivets: front trunnion, rear trunnion and the trigger group pins, both sides
    for (ry, rz) in ((0.135, 0.012), (0.152, 0.012), (0.135, 0.034), (0.152, 0.034), (-0.062, 0.03), (-0.048, 0.03),
                     (-0.012, 0.012), (0.018, 0.012), (0.052, 0.006)):
        for sx in (-1, 1):
            bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=0.0028, depth=0.003,
                                                location=(sx * 0.0212, ry, rz), rotation=(0, math.pi / 2, 0))
            rv = bpy.context.active_object
            bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
            parts_steel.append(finish(rv, None, bevel=0.0007))
    # rear trunnion + rear sight block and leaf
    rs = prism("rear_sight", [(0.165, 0.045), (0.215, 0.045), (0.215, 0.068), (0.19, 0.072), (0.165, 0.062)], -0.011, 0.011)
    parts_steel.append(finish(rs, None, bevel=0.0015))
    leaf = prism("sight_leaf", [(0.175, 0.066), (0.215, 0.07), (0.215, 0.074), (0.175, 0.07)], -0.008, 0.008)
    parts_steel.append(finish(leaf, None))
    for sx in (-1, 1):   # notch ears
        ear = cube("notch", (sx * 0.0075 - 0.0025, 0.205, 0.07), (sx * 0.0075 + 0.0025, 0.212, SIGHT_Z))
        parts_steel.append(finish(ear, None))
    # barrel, muzzle brake, gas block, gas tube, front sight
    parts_steel.append(finish(tube("barrel", 0.17, 0.61, 0.0108, z=BORE_Z, r1=0.0095, verts=18), None))
    mb = tube("muzzle", 0.6, 0.645, 0.0125, z=BORE_Z, verts=18)
    bm = bmesh.new(); bm.from_mesh(mb.data)
    for v in bm.verts:   # slanted compensator face
        if v.co.y > 0.62:
            v.co.y -= (v.co.z - BORE_Z) * 0.35 + 0.006 * (v.co.x > 0)
    bm.to_mesh(mb.data); bm.free()
    parts_dark.append(finish(mb, None))
    gb = prism("gas_block", [(0.395, BORE_Z - 0.013), (0.44, BORE_Z - 0.013), (0.44, 0.07), (0.4, 0.07)], -0.0125, 0.0125)
    parts_steel.append(finish(gb, None, bevel=0.002))
    parts_steel.append(finish(tube("gas_tube", 0.2, 0.41, 0.0092, z=0.059, verts=14), None))
    fsb = prism("front_sight_base", [(0.535, BORE_Z - 0.012), (0.575, BORE_Z - 0.012), (0.575, 0.06), (0.548, 0.066), (0.535, 0.06)], -0.0115, 0.0115)
    parts_steel.append(finish(fsb, None, bevel=0.0015))
    post = tube("front_post", 0.553, 0.557, 0.0018, z=0.0, verts=8)
    bm = bmesh.new(); bm.from_mesh(post.data)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0.555, 0), matrix=Matrix.Rotation(math.radians(90), 3, 'X'))
    for v in bm.verts:
        v.co.z = 0.06 + (SIGHT_Z - 0.06) * (1.0 if v.co.z > 0 else 0.0)
    bm.to_mesh(post.data); bm.free()
    parts_steel.append(finish(post, None))
    for sx in (-1, 1):   # front sight hood wings
        w = cube("hood", (sx * 0.0115 - 0.0015 * (sx > 0), 0.546, 0.058), (sx * 0.0115 + 0.0015 * (sx < 0), 0.565, SIGHT_Z + 0.006))
        parts_steel.append(finish(w, None))
    # trigger guard and trigger
    tg = sweep("trigger_guard", [Vector((0, y, z)) for (y, z) in ((-0.022, 0.0), (-0.026, -0.022), (-0.01, -0.034), (0.03, -0.034), (0.046, -0.02), (0.048, 0.0))],
               lambda t: (0.006, 0.0022), verts=8)
    parts_steel.append(finish(tg, None))
    trg = sweep("trigger", [Vector((0, y, z)) for (y, z) in ((0.008, 0.0), (0.006, -0.012), (0.0, -0.022), (-0.006, -0.026))], lambda t: (0.0035, 0.0022 - t * 0.0008), 8)
    parts_steel.append(finish(trg, None))
    # selector lever (right side) and magazine release
    sel = prism("selector", [(-0.03, 0.032), (0.11, 0.04), (0.11, 0.046), (0.02, 0.046), (-0.03, 0.04)], 0.0205, 0.0235)
    parts_steel.append(finish(sel, None, bevel=0.0008))
    mr = cube("mag_release", (-0.006, 0.052, -0.02), (0.006, 0.058, 0.0))
    parts_steel.append(finish(mr, None))
    # ejection port (dark inset on the right)
    port = cube("ejection_port", (0.0195, 0.07, 0.027), (0.0212, 0.135, 0.046))
    parts_dark.append(finish(port, None))
    # pistol grip (wood/bakelite), slight finger swells
    gp = [(-0.066, 0.0), (-0.022, 0.0), (-0.03, -0.03), (-0.046, -0.07), (-0.058, -0.105), (-0.062, -0.118),
          (-0.1, -0.118), (-0.098, -0.1), (-0.09, -0.07), (-0.08, -0.035)]
    grip = prism("pistol_grip", gp, -0.0155, 0.0155)
    parts_wood.append(finish(grip, None, bevel=0.007, segs=3))
    # stock
    sp = [(-0.075, 0.004), (-0.075, 0.046), (-0.16, 0.036), (-0.40, 0.008), (-0.405, 0.002), (-0.405, -0.112), (-0.395, -0.116),
          (-0.3, -0.078), (-0.18, -0.036), (-0.11, -0.012)]
    stock = prism("stock", sp, -0.0195, 0.0195)
    bm = bmesh.new(); bm.from_mesh(stock.data)
    for v in bm.verts:   # taper toward the receiver and rounded edges
        u = min(1.0, max(0.0, (-v.co.y - 0.075) / 0.33))
        v.co.x *= 0.78 + 0.22 * u
    bm.to_mesh(stock.data); bm.free()
    parts_wood.append(finish(stock, None, bevel=0.008, segs=3))
    bp = prism("butt_plate", [(-0.411, 0.002), (-0.403, 0.008), (-0.403, -0.116), (-0.411, -0.112)], -0.0205, 0.0205)
    parts_steel.append(finish(bp, None, bevel=0.002))
    # lower handguard with finger grooves, upper handguard over the gas tube
    lh = [(0.19, -0.012), (0.385, -0.012), (0.39, 0.0), (0.39, 0.046), (0.19, 0.046)]
    lower = prism("lower_handguard", lh, -0.026, 0.026)
    bm = bmesh.new(); bm.from_mesh(lower.data)
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if abs(e.verts[0].co.y - e.verts[1].co.y) > 0.05], cuts=24)
    for v in bm.verts:
        if abs(v.co.x) > 0.02 and v.co.z < 0.03:
            v.co.x *= 1.0 - 0.06 * max(0.0, math.sin((v.co.y - 0.19) / 0.195 * math.pi * 3))
        v.co.x *= 0.9 + 0.1 * min(1.0, (v.co.z + 0.012) / 0.04)
    bm.to_mesh(lower.data); bm.free()
    parts_wood.append(finish(lower, None, bevel=0.007, segs=3))
    upper = sweep("upper_handguard", [Vector((0, y, 0.059)) for y in np.linspace(0.21, 0.375, 10)], lambda t: (0.0175, 0.0165), 16)
    parts_wood.append(finish(upper, None))
    for y in (0.19, 0.385):   # retaining bands
        band = sweep("band", [Vector((0, y - 0.004, 0.024)), Vector((0, y + 0.004, 0.024))], lambda t: (0.0275, 0.04), 16)
        parts_steel.append(finish(band, None))

    body_steel = join_all(parts_steel, "rifle_steel")
    body_steel.data.materials.clear(); body_steel.data.materials.append(M["steel"])
    dark = join_all(parts_dark, "rifle_dark")
    dark.data.materials.clear(); dark.data.materials.append(M["steel_dark"])
    wood = join_all(parts_wood, "rifle_wood")
    wood.data.materials.clear(); wood.data.materials.append(M["gunwood"])
    body = join_all([body_steel, dark, wood], "Rifle")

    # magazine: curved steel box (separate node so the reload can pull it out)
    def mag_back(t):   # rear edge of the 30-round mag: ~0.2 m drop, bottom ~9 cm forward (gentle banana curve)
        return 0.052 + 0.115 * t ** 1.9, -0.2 * t
    mp = [mag_back(k / 12) for k in range(13)]
    front = [(y + 0.062 + 0.014 * (k / 12), z) for k, (y, z) in enumerate(mp)]
    outline = mp + list(reversed(front))
    outline = [(y, z) for (y, z) in outline]
    mag = prism("Magazine", list(reversed(outline)), -0.0135, 0.0135)
    bm = bmesh.new(); bm.from_mesh(mag.data)
    bmesh.ops.subdivide_edges(bm, edges=[e for e in bm.edges if abs(e.verts[0].co.x - e.verts[1].co.x) < 0.001 and (e.verts[0].co - e.verts[1].co).length > 0.02], cuts=4)
    bm.to_mesh(mag.data); bm.free()
    finish(mag, M["steel"], bevel=0.003)
    for k in range(4):   # pressed reinforcement ribs on both sides
        t = 0.22 + k * 0.18
        y, z = mag_back(t)
        y += 0.033
        rib = cube("magrib", (-0.0145, y - 0.014, z - 0.0025), (0.0145, y + 0.014, z + 0.0025))
        finish(rib, M["steel"], bevel=0.001)
        rib.data.materials.clear(); rib.data.materials.append(M["steel"])
        mag = join_all([mag, rib], "Magazine")
    by0, bz0 = mp[-1]; by1, bz1 = front[-1]
    floor = prism("mag_floor", [(by0 - 0.004, bz0 + 0.004), (by1 + 0.006, bz1 + 0.004), (by1 + 0.006, bz1 - 0.008), (by0 - 0.004, bz0 - 0.008)], -0.0145, 0.0145)
    finish(floor, M["steel_dark"], bevel=0.002)
    mag = join_all([mag, floor], "Magazine")
    # charging handle (separate node: the bolt racks back during the reload)
    ch = join_all([finish(tube("ch_rod", 0.11, 0.13, 0.0035, z=0.04, x=0.0, verts=8), None)], "ch")
    bm = bmesh.new(); bm.from_mesh(ch.data)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0.12, 0.04), matrix=Matrix.Rotation(math.radians(90), 3, 'Z'))
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0.03, 0, 0))
    bm.to_mesh(ch.data); bm.free()
    knob = sweep("knob", [Vector((0.038, 0.12, 0.04)), Vector((0.046, 0.12, 0.04))], lambda t: (0.0055, 0.0055), 10)
    finish(knob, None)
    bolt = join_all([ch, knob], "Bolt")
    bolt.data.materials.clear(); bolt.data.materials.append(M["steel"])

    empty("Muzzle", (0, 0.648, BORE_Z))
    empty("Ejection", (0.03, 0.1, 0.04))
    empty("SightRear", (0, 0.208, SIGHT_Z))
    empty("SightFront", (0, 0.555, SIGHT_Z))
    return body


# ------------------------------------------------------------------ bow, arrow, spear

BOW_TIP_Z = 0.64
BRACE_Y = -0.15


def limb_path(sign):
    pts = []
    for k in range(18):
        t = k / 17
        z = 0.075 + t * (BOW_TIP_Z - 0.075)
        y = -0.115 * t ** 1.7
        if t > 0.86:                    # little recurve at the tip
            y += (t - 0.86) ** 1.5 * 0.9
        pts.append(Vector((0, y, z * sign)))
    return pts


def build_bow(M):
    # riser: thick grip section with a leather wrap
    riser = sweep("riser", [Vector((0, 0.008 * math.cos(z / 0.1 * 1.5), z)) for z in np.linspace(-0.1, 0.1, 9)],
                  lambda t: (0.017 + 0.003 * math.sin(t * math.pi), 0.021), 12)
    finish(riser, M["bowwood"], uv=6)
    wrap = sweep("wrap", [Vector((0, 0.008, z)) for z in np.linspace(-0.06, 0.055, 6)], lambda t: (0.0205, 0.0245), 14)
    finish(wrap, M["leather"], uv=10)
    shelf = sweep("shelf", [Vector((-0.012, 0.004, 0.06)), Vector((-0.024, 0.006, 0.066))], lambda t: (0.004, 0.006), 8)
    finish(shelf, M["leather"])
    lash = lashing((0, 0.008, 0.063), 0.024, 3, M["rope"], spread=0.012)
    lash2 = lashing((0, 0.008, -0.066), 0.024, 3, M["rope"], spread=0.012)
    riser = join_all([riser, wrap, shelf] + lash + lash2, "Riser")
    limbs = []
    for sign, nm in ((1, "LimbUpper"), (-1, "LimbLower")):
        path = limb_path(sign)
        lb = sweep(nm, path, lambda t: (0.021 * (1 - t * 0.6), 0.012 * (1 - t * 0.45)), 10)
        finish(lb, M["bowwood"], uv=6)
        nock = sweep("nock", [path[-1] + Vector((0, 0.002, -sign * 0.03)), path[-1] + Vector((0, 0.002, -sign * 0.016))], lambda t: (0.0075, 0.007), 8)
        finish(nock, M["leather"])
        lb = join_all([lb, nock], nm)
        # pivot at the riser end so the limb can flex
        piv = Vector((0, 0, 0.075 * sign))
        lb.data.transform(Matrix.Translation(-piv))
        lb.location = piv
        empty("TipUpper" if sign > 0 else "TipLower", path[-1] + Vector((0, 0.0, -sign * 0.022)), parent=lb)
        limbs.append(lb)
    empty("Nock", (-0.006, BRACE_Y, 0.07))
    return riser


def build_arrow(M, with_root=True):
    """Origin at the nock, tip forward along +Y. Length 0.76 m."""
    shaft = tube("shaft", 0.0, 0.7, 0.0042, verts=8)
    finish(shaft, M["wood"], uv=20)
    head = rock_blob((0.0075, 0.03, 0.0025), True, 4, M["rock"], "head")
    bm = bmesh.new(); bm.from_mesh(head.data)
    for v in bm.verts:
        v.co.y = -v.co.y   # sharp end forward
    bm.to_mesh(head.data); bm.free()
    head.location = (0, 0.725, 0)
    bpy.context.view_layer.objects.active = head
    lash = lashing((0, 0.0, 0.0), 0.0055, 2, M["rope"], spread=0.01)
    for l in lash:
        l.rotation_euler = (math.pi / 2, 0, 0)
        l.location = (0, 0.7, 0)
    nock = tube("nock", -0.012, 0.012, 0.0055, verts=8)
    finish(nock, M["steel_dark"])
    vanes = []
    for k in range(3):
        a = k * math.tau / 3 + math.pi / 2
        bm = bmesh.new()
        pts = [(0.0, 0.025), (0.0, 0.14), (0.017, 0.12), (0.02, 0.05), (0.014, 0.025)]
        vs = [bm.verts.new((math.cos(a) * (0.004 + r), y, math.sin(a) * (0.004 + r))) for (r, y) in pts]
        bm.faces.new(vs)
        me = bpy.data.meshes.new("vane"); bm.to_mesh(me); bm.free()
        vo = bpy.data.objects.new("vane", me); bpy.context.scene.collection.objects.link(vo)
        sol = vo.modifiers.new("s", 'SOLIDIFY'); sol.thickness = 0.0012
        finish(vo, M["feather"], uv=30)
        vanes.append(vo)
    ob = join_all([shaft, head, nock] + lash + vanes, "Arrow")
    return ob


def build_spear(M):
    """Origin at the rear (right-hand) grip, point forward along +Y. Overall 1.9 m."""
    path = [Vector((math.sin(t * math.pi) * 0.008, -0.62 + t * 1.78, math.sin(t * 2.3) * 0.004)) for t in np.linspace(0, 1, 24)]
    shaft = sweep("shaft", path, lambda t: (0.0145 - 0.003 * t, 0.0145 - 0.003 * t), 12)
    finish(shaft, M["wood"], uv=8)
    head = rock_blob((0.022, 0.12, 0.008), True, 9, M["rock"], "point")
    bm = bmesh.new(); bm.from_mesh(head.data)
    for v in bm.verts:
        v.co.y = -v.co.y
    bm.to_mesh(head.data); bm.free()
    head.location = (0, 1.24, 0)
    lash = lashing((0, 0, 0), 0.016, 6, M["rope"], spread=0.05)
    for l in lash:
        l.rotation_euler.x += math.pi / 2
        l.location = (0, 1.15 + l.location.z, 0)
    grip = sweep("grip_wrap", [Vector((0, y, 0)) for y in np.linspace(-0.09, 0.09, 6)], lambda t: (0.0168, 0.0168), 12)
    finish(grip, M["leather"], uv=12)
    return join_all([shaft, head, grip] + lash, "Spear")


# ------------------------------------------------------------------ ammo / animal products

def build_cartridge(M, loc=(0, 0, 0), rot=(0, 0, 0)):
    case = sweep("case", [Vector((0, 0, z)) for z in (0.0, 0.03, 0.034, 0.038)], lambda t: (0.0057 - t * 0.0015, 0.0057 - t * 0.0015), 14)
    finish(case, M["brass"])
    bullet = sweep("bullet", [Vector((0, 0, 0.037 + k * 0.005)) for k in range(5)], lambda t: (0.0039 * (1 - t ** 2 * 0.85), 0.0039 * (1 - t ** 2 * 0.85)), 12)
    finish(bullet, M["steel"])
    ob = join_all([case, bullet], "cartridge")
    ob.location = loc; ob.rotation_euler = rot
    return ob


def build_ammo_box(M):
    can = cube("can", (-0.06, -0.035, 0.0), (0.06, 0.035, 0.075))
    finish(can, M["olive"], bevel=0.004)
    lid = cube("lid", (-0.062, -0.037, 0.068), (0.062, 0.037, 0.08))
    finish(lid, M["olive"], bevel=0.003)
    handle_ = sweep("handle", [Vector((x, 0, 0.08 + 0.012 * math.sin((x + 0.025) / 0.05 * math.pi))) for x in np.linspace(-0.025, 0.025, 6)], lambda t: (0.003, 0.003), 8)
    finish(handle_, M["steel_dark"])
    return join_all([can, lid, handle_], "AmmoBox")


def build_meat(M):
    ob = rock_blob((0.075, 0.1, 0.045), False, 21, M["meat"], "meat")
    bm = bmesh.new(); bm.from_mesh(ob.data)
    for v in bm.verts:
        v.co.z = max(v.co.z, -0.03) if v.co.z < 0 else v.co.z   # flat-ish bottom
    bm.to_mesh(ob.data); bm.free()
    bone = tube("bone", 0.06, 0.15, 0.011, z=0.005, verts=10)
    finish(bone, M["bone"])
    knob = sweep("knob", [Vector((0, 0.148, 0.005)), Vector((0, 0.165, 0.005))], lambda t: (0.017, 0.015), 10)
    finish(knob, M["bone"])
    return join_all([ob, bone, knob], "RawMeat")


def build_hide(M):
    bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=0.06, depth=0.3, rotation=(0, math.pi / 2, 0))
    roll = bpy.context.active_object
    bm = bmesh.new(); bm.from_mesh(roll.data)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=3)
    for v in bm.verts:
        v.co += Vector((noise.noise(v.co * 18), noise.noise(v.co * 18 + Vector((4, 0, 0))), noise.noise(v.co * 18 + Vector((0, 7, 0))))) * 0.01
        v.co.z *= 0.75
    bm.to_mesh(roll.data); bm.free()
    roll.location.z = 0.045
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    uv_unwrap(roll, 0.2)
    shade_smooth(roll)
    roll.data.materials.append(M["fur"])
    flap = cube("flap", (-0.12, -0.065, 0.0), (0.1, 0.03, 0.006))
    flap.rotation_euler.z = 0.2
    finish(flap, M["leather"], bevel=0.003)
    cords = []
    for x in (-0.08, 0.08):
        bpy.ops.mesh.primitive_torus_add(major_radius=0.052, minor_radius=0.004, location=(x, 0, 0.045), rotation=(0, math.pi / 2, 0))
        t = bpy.context.active_object
        t.scale = (1, 1, 0.8)
        uv_unwrap(t, 0.05); t.data.materials.append(M["rope"])
        cords.append(t)
    return join_all([roll, flap] + cords, "AnimalHide")


# ------------------------------------------------------------------ run

def fresh():
    reset()
    return weapon_materials(TEX)


TEX = make_textures()

PREVIEW = os.environ.get("DYS_PREVIEW")   # e.g. DYS_PREVIEW=/tmp/dir : big renders of each model, nothing exported
if PREVIEW:
    import builtins
    OUT_I = PREVIEW
    only = os.environ.get("DYS_ONLY", "")
    for nm, b, rot, el, az in (("rifle", build_rifle, (0, 0, -math.pi / 2), 5, -90), ("rifle_q", build_rifle, (0, 0, -2.3), 25, -90),
                               ("bow", build_bow, (0, 0, -math.pi / 2), 5, -90), ("bow_q", build_bow, (0, 0, -0.5), 15, -90),
                               ("arrow", build_arrow, (0, 0, -math.pi / 2), 15, -90), ("spear", build_spear, (0.5, 0, -math.pi / 2), 15, -90),
                               ("meat", build_meat, (0, 0, 0), 35, -40), ("hide", build_hide, (0, 0, 0), 35, -50), ("ammo", build_ammo_box, (0, 0, 0), 30, -50)):
        if only and not nm.startswith(only):
            continue
        M = fresh(); b(M)
        obs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
        r_ = bpy.data.objects.new("root", None); bpy.context.scene.collection.objects.link(r_)
        for o in obs:
            if o.parent is None:
                o.parent = r_
        r_.rotation_euler = rot
        bpy.context.view_layer.update()
        bpy.context.scene.cycles.samples = 48
        studio(obs, nm, elev=el, azim=az, lens=60, pad=0.85)
        bpy.context.scene.render.resolution_x = 1400; bpy.context.scene.render.resolution_y = 1400
        bpy.ops.render.render(write_still=True)
    sys.exit(0)

# models (one GLB each)
M = fresh(); build_rifle(M); export_scene(os.path.join(OUT_M, "ak47.glb"))
M = fresh(); build_bow(M); export_scene(os.path.join(OUT_M, "bow.glb"))
M = fresh(); build_arrow(M); export_scene(os.path.join(OUT_M, "arrow.glb"))
M = fresh(); build_spear(M); export_scene(os.path.join(OUT_M, "spear.glb"))
M = fresh(); build_ammo_box(M); export_scene(os.path.join(OUT_M, "rifle_ammo.glb"))
M = fresh(); build_meat(M); export_scene(os.path.join(OUT_M, "raw_meat.glb"))
M = fresh(); build_hide(M); export_scene(os.path.join(OUT_M, "animal_hide.glb"))


def icon(name, builder, rot=(0, 0, 0), elev=18, azim=-90, lens=60, pad=0.82, extra=None):
    M = fresh()
    builder(M)
    obs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    root_ = bpy.data.objects.new("root", None); bpy.context.scene.collection.objects.link(root_)
    for o in obs:
        if o.parent is None:
            o.parent = root_
    root_.rotation_euler = rot
    bpy.context.view_layer.update()
    studio(obs, name, elev=elev, azim=azim, lens=lens, pad=pad)


# icons: long items diagonal, seen from the right side
icon("ak47", build_rifle, rot=(0, 0, math.radians(-90)), elev=8, azim=-90, pad=0.95)
icon("bow", build_bow, rot=(math.radians(-40), 0, math.radians(-90)), elev=10, azim=-90, pad=0.8)
icon("arrow", build_arrow, rot=(math.radians(40), 0, math.radians(-90)), elev=10, azim=-90, pad=0.78)
icon("spear", build_spear, rot=(math.radians(40), 0, math.radians(-90)), elev=10, azim=-90, pad=0.78)


def _ammo_icon(M):
    for k, (x, y) in enumerate(((-0.012, 0.0), (0.0, 0.004), (0.012, -0.002), (0.024, 0.006))):
        build_cartridge(M, (x, y, 0.0), (0.08 * k - 0.1, 0.12 * (k % 2) - 0.05, 0))
    c = build_cartridge(M, (0.005, -0.03, 0.006), (math.radians(90), 0, math.radians(40)))


icon("rifle_ammo", _ammo_icon, elev=22, azim=-60, lens=55, pad=1.0)
icon("raw_meat", build_meat, elev=35, azim=-40, lens=50, pad=1.0)
icon("animal_hide", build_hide, elev=35, azim=-50, lens=50, pad=1.0)
print("WEAPONS DONE")
