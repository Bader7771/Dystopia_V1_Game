"""Military items for the abandoned supply station: M4-style carbine, pump shotgun, revolver, their ammunition,
weapon parts, medical supplies, the three military loot crates, and inventory icons (armour icons are recoloured
from the existing clothing icons, since armour reuses the survivor's outfit meshes).

    blender -b -P make_military_items.py -- <project root>

Same conventions as make_weapons.py (whose helpers are reused): Blender +Y forward, +Z up, origin at the trigger.
Crates: origin at the floor centre, front face toward -Y (Godot +Z), the "Lid" object's origin is the hinge on the
back top edge, so LootContainer opens it by rotating about X.
"""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector

_here = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(_here, "make_weapons.py")).read().split("# ------------------------------------------------------------------ run")[0]
exec(compile(_src, "make_weapons_helpers", "exec"))

TEX = make_textures()
OUT_C = os.path.join(root, "assets/models/monument")
os.makedirs(OUT_C, exist_ok=True)
SRC_T = os.path.join(root, "source_assets/textures")


# ------------------------------------------------------------------ textures (painted, worn, rusty metal)

def load_rgb(path):
    img = bpy.data.images.load(path)
    w, h = img.size
    a = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)[:, :, :3]
    bpy.data.images.remove(img)
    return a


def resize(a, n):
    h, w = a.shape[:2]
    yi = (np.arange(n) * h // n); xi = (np.arange(n) * w // n)
    return a[yi][:, xi]


def worn_paint(name, color, rust=0.35, seed=1, n=1024):
    """Paint colour (sRGB) worn through to rust: rust where rusty_metal_02's spots are, plus large fbm patches and
    vertical run-off streaks. Returns a PNG path."""
    spots = resize(load_rgb(os.path.join(SRC_T, "rusty_metal_02/rusty_metal_02_diffuse_1k.jpg")), n)
    rustc = resize(load_rgb(os.path.join(SRC_T, "rust_coarse_01/rust_coarse_01_diffuse_1k.jpg")), n)
    lum = spots.mean(axis=2)
    spot_mask = np.clip((0.72 - lum) * 3.0, 0, 1)
    patches = fbm(n, n, 5, 4, seed)
    patch_mask = np.clip((patches - (0.75 - rust * 0.4)) * 4.0, 0, 1)
    streak = fbm(n, 8, 3, 2, seed + 5)
    streak = np.repeat(streak, n // 8, axis=1)[:, :n]
    streak = np.clip((streak - 0.6) * 3.0, 0, 1) * np.linspace(0.2, 1.0, n)[:, None]
    m = np.clip(spot_mask * rust * 1.6 + patch_mask * rust + streak * rust * 0.5, 0, 1)[:, :, None]
    grime = (0.82 + 0.3 * fbm(n, n, 4, 16, seed + 9))[:, :, None]
    paint = np.array(color)[None, None, :] * grime
    out = paint * (1 - m) + rustc * m
    return save_img(name, out)


def mat_img(name, path, rough=0.75, metallic=0.35, normal_tex=None, tint=(1, 1, 1)):
    m = img_mat(name, path, rough=rough, metallic=metallic, tint=tint)
    if normal_tex:
        nt = m.node_tree
        b = nt.nodes["Principled BSDF"]
        nrm = nt.nodes.new("ShaderNodeTexImage"); nrm.image = bpy.data.images.load(tex_path(normal_tex, "nor_gl"))
        nrm.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap"); nm.inputs["Strength"].default_value = 0.5
        nt.links.new(nrm.outputs["Color"], nm.inputs["Color"]); nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    return m


def flat(name, rgb, rough=0.8, metallic=0.0, emit=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metallic
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = 2.0
    return m


PAINT = {
    "olive": worn_paint("mil_olive", (0.33, 0.35, 0.21), 0.38, 3),
    "slate": worn_paint("mil_slate", (0.2, 0.23, 0.21), 0.3, 4),
    "medic": worn_paint("mil_medic", (0.47, 0.49, 0.41), 0.28, 5),
}


def mil_materials():
    M = weapon_materials(TEX)
    M["olive_paint"] = mat_img("olive_paint", PAINT["olive"], 0.72, 0.3, "rusty_metal")
    M["slate_paint"] = mat_img("slate_paint", PAINT["slate"], 0.7, 0.35, "rusty_metal")
    M["medic_paint"] = mat_img("medic_paint", PAINT["medic"], 0.7, 0.3, "rusty_metal")
    M["rust"] = pbr("rust", "rusty_metal", (0.85, 0.8, 0.75, 1), scale=1.0, metallic=0.4)
    M["stencil_white"] = flat("stencil_white", (0.72, 0.7, 0.62), 0.85)
    M["stencil_yellow"] = flat("stencil_yellow", (0.75, 0.55, 0.08), 0.8)
    M["red"] = flat("red_cross", (0.55, 0.05, 0.04), 0.7)
    M["white"] = flat("white", (0.8, 0.79, 0.74), 0.6)
    M["polymer"] = flat("polymer", (0.045, 0.045, 0.043), 0.6, 0.1)
    M["shell_red"] = flat("shell_red", (0.5, 0.06, 0.04), 0.45)
    M["orange"] = flat("pill_orange", (0.75, 0.32, 0.06), 0.35)
    M["cardboard"] = flat("cardboard", (0.5, 0.38, 0.22), 0.9)
    M["canvas"] = pbr("canvas", "hessian_230", (0.42, 0.45, 0.3, 1), scale=3.0)
    return M


def fresh_mil():
    reset()
    return mil_materials()


FONT = None


def stencil(text, size, loc, rot, mat, align='CENTER', extrude=0.0006):
    """Stencilled lettering as real geometry (glTF has no decals)."""
    FONT = bpy.data.fonts.load(os.path.join(root, "assets/fonts/Oswald.ttf"), check_existing=True)
    cu = bpy.data.curves.new("txt", 'FONT')
    cu.body = text; cu.font = FONT; cu.size = size; cu.align_x = align; cu.align_y = 'CENTER'; cu.extrude = extrude
    ob = bpy.data.objects.new("txt", cu)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc; ob.rotation_euler = rot
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.convert(target='MESH')
    ob = bpy.context.active_object
    ob.data.materials.append(mat)
    box_uv(ob, 4.0)
    return ob


def cross(size, loc, rot, mats):
    """White square with a red cross, flat on a face."""
    plate = cube("plate", (-size / 2, -0.001, -size / 2), (size / 2, 0.0, size / 2)); finish(plate, mats[0])
    L, T = size * 0.32, size * 0.1
    plus = [(-T, -L), (T, -L), (T, -T), (L, -T), (L, T), (T, T), (T, L), (-T, L), (-T, T), (-L, T), (-L, -T), (-T, -T)]
    a = prism("ca", plus, -0.0018, -0.0008)       # outline in (y, z), extruded along x ...
    a.rotation_euler.z = math.pi / 2                # ... turned so it lies on the -Y face
    bpy.context.view_layer.update()
    for o in bpy.context.scene.objects:
        o.select_set(o == a)
    bpy.context.view_layer.objects.active = a
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    finish(a, mats[1])
    ob = join_all([plate, a], "cross")
    ob.rotation_euler = rot; ob.location = loc
    return ob


# ------------------------------------------------------------------ military crates

FRONT = (math.pi / 2, 0, 0)          # text plane facing -Y (the crate front)
TOP = (0, 0, 0)


def mil_crate(M, w, d, h, paint, kind):
    hb = h * 0.76                     # body height, lid above
    parts = []
    body = cube("body", (-w / 2, -d / 2, 0.06), (w / 2, d / 2, hb)); finish(body, M[paint], bevel=0.008, uv=1.2)
    parts.append(body)
    for z in (0.06 + 0.05, hb - 0.05):  # reinforcing bands
        band = cube("band", (-w / 2 - 0.006, -d / 2 - 0.006, z - 0.025), (w / 2 + 0.006, d / 2 + 0.006, z + 0.025))
        parts.append(finish(band, M["steel_dark"], bevel=0.004, uv=3.0))
    for sx in (-1, 1):
        for sy in (-1, 1):            # corner protectors
            x0, x1 = sorted((sx * (w / 2 - 0.035), sx * (w / 2 + 0.008)))
            y0, y1 = sorted((sy * (d / 2 - 0.035), sy * (d / 2 + 0.008)))
            c = cube("corner", (x0, y0, 0.04), (x1, y1, hb))
            parts.append(finish(c, M["steel_dark"], bevel=0.005, uv=3.0))
        # side handles
        hd = sweep("handle", [Vector((sx * (w / 2 + 0.005 + 0.03 * math.sin(t * math.pi)), -0.08 + 0.16 * t, hb * 0.62)) for t in np.linspace(0, 1, 8)], lambda t: (0.007, 0.007), 8)
        parts.append(finish(hd, M["steel"]))
    for sx in (-w * 0.32, w * 0.32):  # skids
        sk = cube("skid", (sx - 0.04, -d / 2, 0.0), (sx + 0.04, d / 2, 0.065)); parts.append(finish(sk, M["steel_dark"], bevel=0.004))
    for sx in (-w * 0.28, w * 0.28):  # latches on the front
        la = cube("latch", (sx - 0.03, -d / 2 - 0.014, hb - 0.07), (sx + 0.03, -d / 2, hb + 0.02)); parts.append(finish(la, M["steel"], bevel=0.003))
    # markings
    if kind == "weapon":
        parts.append(stencil("WEAPONS", h * 0.2, (-w * 0.05, -d / 2 - 0.0035, hb * 0.5), FRONT, M["stencil_white"]))
        parts.append(stencil("CAL 7.62 / 5.56   LOT 47-B", h * 0.065, (-w * 0.05, -d / 2 - 0.0035, hb * 0.27), FRONT, M["stencil_white"]))
        parts.append(stencil("→", h * 0.22, (w * 0.38, -d / 2 - 0.0035, hb * 0.48), FRONT, M["stencil_yellow"]))
    elif kind == "armor":
        parts.append(stencil("EQUIPMENT", h * 0.15, (0, -d / 2 - 0.0035, hb * 0.56), FRONT, M["stencil_white"]))
        parts.append(stencil("BODY ARMOR  CL-III", h * 0.075, (0, -d / 2 - 0.0035, hb * 0.32), FRONT, M["stencil_yellow"]))
    else:
        parts.append(cross(h * 0.42, (-w * 0.2, -d / 2 - 0.001, hb * 0.46), (0, 0, 0), (M["white"], M["red"])))
        parts.append(stencil("MEDICAL", h * 0.14, (w * 0.17, -d / 2 - 0.0035, hb * 0.5), FRONT, M["stencil_white"]))
    body_ob = join_all(parts, "Body")

    # lid: origin on the hinge (back top edge)
    lid_parts = []
    hl = h - hb
    lid = cube("lid", (-w / 2 - 0.008, -d - 0.008, 0.0), (w / 2 + 0.008, 0.008, hl)); finish(lid, M[paint], bevel=0.008, uv=1.2)
    lid_parts.append(lid)
    rim = cube("rim", (-w / 2 - 0.012, -d - 0.012, 0.0), (w / 2 + 0.012, 0.012, 0.035)); lid_parts.append(finish(rim, M["steel_dark"], bevel=0.004, uv=3.0))
    for sx in (-w * 0.3, w * 0.3):
        hg = tube("hinge", -0.06, 0.06, 0.011, z=0.008, verts=10); hg.rotation_euler.z = math.pi / 2; hg.location.x = sx
        lid_parts.append(finish(hg, M["steel"]))
    if kind == "weapon":
        st = cube("stripe", (-w * 0.06, -d - 0.008, hl), (w * 0.06, 0.008, hl + 0.0015)); lid_parts.append(finish(st, M["stencil_yellow"]))
        lid_parts.append(stencil("US ARMY  •  SMALL ARMS", h * 0.07, (-w * 0.3, -d / 2, hl + 0.0025), TOP, M["stencil_white"]))
    elif kind == "armor":
        lid_parts.append(stencil("▲ THIS SIDE UP ▲", h * 0.07, (0, -d / 2, hl + 0.0025), TOP, M["stencil_white"]))
    else:
        lid_parts.append(cross(min(w, d) * 0.55, (0, -d / 2, hl + 0.002), (-math.pi / 2, 0, 0), (M["white"], M["red"])))
    lid_ob = join_all(lid_parts, "Lid")
    # move the lid geometry so the object origin sits on the hinge at (0, d/2, hb)
    lid_ob.location = (0, d / 2, hb)
    # inner shadow: dark floor so an open crate reads as hollow
    inner = cube("Inner", (-w / 2 + 0.02, -d / 2 + 0.02, hb - 0.004), (w / 2 - 0.02, d / 2 - 0.02, hb - 0.001))
    finish(inner, M["polymer"])
    return body_ob, lid_ob


def build_crate(kind):
    M = fresh_mil()
    if kind == "weapon":
        mil_crate(M, 1.25, 0.52, 0.5, "olive_paint", kind)
    elif kind == "armor":
        mil_crate(M, 0.95, 0.66, 0.62, "slate_paint", kind)
    else:
        mil_crate(M, 0.78, 0.48, 0.5, "medic_paint", kind)


# ------------------------------------------------------------------ guns (origin = trigger, bore along +Y)

def build_m4(M):
    S, D = [], []
    up = cube("upper", (-0.0135, -0.09, 0.0), (0.0135, 0.135, 0.05)); D.append(finish(up, None, bevel=0.002))
    lo = cube("lower", (-0.0125, -0.065, -0.032), (0.0125, 0.105, 0.0)); D.append(finish(lo, None, bevel=0.002))
    mw = cube("magwell", (-0.0145, 0.035, -0.07), (0.0145, 0.1, -0.01)); D.append(finish(mw, None, bevel=0.002))
    grip_ = prism("grip", [(-0.005, -0.03), (-0.035, -0.03), (-0.088, -0.118), (-0.06, -0.122), (-0.022, -0.06)][::-1], -0.0125, 0.0125)
    D.append(finish(grip_, None, bevel=0.003))
    tg = sweep("guard", [Vector((0, y, -0.04 - 0.012 * math.sin((y + 0.005) / 0.045 * math.pi))) for y in np.linspace(-0.005, 0.04, 8)], lambda t: (0.004, 0.003), 8)
    D.append(finish(tg, None))
    trig = prism("trigger", [(0.0, -0.032), (0.006, -0.032), (-0.004, -0.052), (-0.008, -0.05)][::-1], -0.003, 0.003)
    S.append(finish(trig, None))
    buf = tube("buffer", -0.33, -0.09, 0.015, z=0.03, verts=14); D.append(finish(buf, None))
    stock = prism("stock", [(-0.37, -0.045), (-0.21, 0.0), (-0.21, 0.052), (-0.37, 0.058)], -0.019, 0.019)
    D.append(finish(stock, None, bevel=0.004))
    pad = cube("buttpad", (-0.02, -0.378, -0.05), (0.02, -0.366, 0.06)); D.append(finish(pad, None, bevel=0.003))
    hg = tube("handguard", 0.135, 0.37, 0.024, z=0.032, verts=8); D.append(finish(hg, None, bevel=0.002))
    for (x0, x1, z0, z1) in ((-0.006, 0.006, 0.052, 0.06), (-0.006, 0.006, 0.004, 0.012), (0.02, 0.028, 0.026, 0.038), (-0.028, -0.02, 0.026, 0.038)):
        r = cube("rail", (x0, 0.14, z0), (x1, 0.365, z1))   # quad rail
        D.append(finish(r, None))
    topr = cube("toprail", (-0.0095, -0.085, 0.05), (0.0095, 0.13, 0.058)); D.append(finish(topr, None))
    bar = tube("barrel", 0.37, 0.53, 0.0085, z=0.032, verts=14); S.append(finish(bar, None))
    fh = tube("flash", 0.53, 0.575, 0.011, z=0.032, verts=10); D.append(finish(fh, None))
    fs = prism("fsight", [(0.375, 0.02), (0.405, 0.02), (0.398, 0.088), (0.382, 0.088)], -0.006, 0.006)
    D.append(finish(fs, None))
    rs = cube("rsight", (-0.009, -0.07, 0.058), (0.009, -0.045, 0.09)); D.append(finish(rs, None, bevel=0.002))
    ej = cube("port", (0.0135, 0.02, 0.018), (0.0145, 0.07, 0.04)); S.append(finish(ej, None))
    body = join_all(D, "M4")
    body.data.materials.append(M["polymer"])
    steel = join_all(S, "M4Steel"); steel.data.materials.append(M["steel"])
    mag = prism("Magazine", [(0.04, -0.005), (0.098, -0.005), (0.11, -0.2), (0.056, -0.205)][::-1], -0.012, 0.012)
    finish(mag, M["steel_dark"], bevel=0.002)
    ch = cube("Bolt", (-0.012, -0.11, 0.04), (0.012, -0.088, 0.05)); finish(ch, M["steel"])
    empty("Muzzle", (0, 0.578, 0.032)); empty("Ejection", (0.015, 0.045, 0.03))
    empty("SightRear", (0, -0.055, 0.088)); empty("SightFront", (0, 0.39, 0.088))


def build_shotgun(M):
    S, W = [], []
    rec = cube("receiver", (-0.016, -0.085, -0.005), (0.016, 0.12, 0.055)); S.append(finish(rec, None, bevel=0.003))
    bar = tube("barrel", 0.12, 0.64, 0.0115, z=0.038, verts=16); S.append(finish(bar, None))
    rib = cube("rib", (-0.003, 0.12, 0.049), (0.003, 0.64, 0.053)); S.append(finish(rib, None))
    mt = tube("magtube", 0.12, 0.57, 0.0115, z=0.01, verts=14); S.append(finish(mt, None))
    cap = tube("cap", 0.57, 0.59, 0.013, z=0.01, verts=14); S.append(finish(cap, None))
    bead = tube("bead", 0.625, 0.632, 0.003, z=0.055, verts=8); S.append(finish(bead, None))
    tg = sweep("guard", [Vector((0, y, -0.01 - 0.016 * math.sin((y + 0.02) / 0.06 * math.pi))) for y in np.linspace(-0.02, 0.04, 8)], lambda t: (0.004, 0.003), 8)
    S.append(finish(tg, None))
    trig = prism("trigger", [(0.0, -0.005), (0.006, -0.005), (-0.004, -0.028), (-0.008, -0.026)][::-1], -0.003, 0.003)
    S.append(finish(trig, None))
    stock = prism("stock", [(-0.08, 0.045), (-0.08, -0.012), (-0.115, -0.06), (-0.165, -0.065), (-0.43, -0.125),
                            (-0.44, -0.112), (-0.44, 0.03), (-0.2, 0.04), (-0.12, 0.047)][::-1], -0.02, 0.02)
    W.append(finish(stock, None, bevel=0.006, uv=6.0))
    pad = cube("pad", (-0.022, -0.455, -0.128), (0.022, -0.44, 0.034)); finish(pad, M["polymer"], bevel=0.004)
    steel = join_all(S, "Shotgun"); steel.data.materials.append(M["steel_dark"])
    wood = join_all(W, "ShotgunStock"); wood.data.materials.append(M["gunwood"])
    pump = tube("Pump", 0.2, 0.36, 0.021, z=0.016, verts=16); finish(pump, M["gunwood"], uv=6.0)
    empty("Muzzle", (0, 0.645, 0.038)); empty("Ejection", (0.017, 0.05, 0.03))
    empty("SightRear", (0, 0.1, 0.056)); empty("SightFront", (0, 0.628, 0.056))


def build_revolver(M):
    S = []
    fr = prism("frame", [(-0.035, -0.002), (0.055, -0.002), (0.055, 0.052), (0.0, 0.058), (-0.035, 0.05)][::-1], -0.011, 0.011)
    S.append(finish(fr, None, bevel=0.003))
    bar = tube("barrel", 0.05, 0.2, 0.0095, z=0.038, verts=16); S.append(finish(bar, None))
    rib = cube("rib", (-0.004, 0.05, 0.044), (0.004, 0.2, 0.051)); S.append(finish(rib, None))
    ej = tube("ejrod", 0.05, 0.17, 0.004, z=0.018, verts=8); S.append(finish(ej, None))
    fs = prism("fsight", [(0.185, 0.05), (0.198, 0.05), (0.198, 0.058), (0.19, 0.058)], -0.0018, 0.0018); S.append(finish(fs, None))
    hm = prism("hammer", [(-0.04, 0.045), (-0.028, 0.045), (-0.036, 0.07), (-0.05, 0.068)][::-1], -0.004, 0.004); S.append(finish(hm, None))
    tg = sweep("guard", [Vector((0, y, -0.004 - 0.016 * math.sin((y + 0.012) / 0.05 * math.pi))) for y in np.linspace(-0.012, 0.038, 8)], lambda t: (0.0035, 0.003), 8)
    S.append(finish(tg, None))
    trig = prism("trigger", [(0.0, 0.0), (0.006, 0.0), (-0.002, -0.022), (-0.007, -0.02)][::-1], -0.0025, 0.0025)
    S.append(finish(trig, None))
    steel = join_all(S, "Revolver"); steel.data.materials.append(M["steel"])
    cyl = tube("Cylinder", 0.0, 0.045, 0.021, z=0.026, verts=12); finish(cyl, M["steel_dark"], bevel=0.003)
    grip_ = prism("grip", [(-0.035, 0.0), (0.002, 0.0), (-0.025, -0.1), (-0.062, -0.098), (-0.058, -0.02)][::-1], -0.014, 0.014)
    finish(grip_, M["gunwood"], bevel=0.005, uv=8.0)
    empty("Muzzle", (0, 0.203, 0.038)); empty("SightFront", (0, 0.192, 0.058)); empty("SightRear", (0, -0.03, 0.058))


# ------------------------------------------------------------------ ammo, parts, medical

def build_pistol_ammo(M):
    box = cube("box", (-0.04, -0.03, 0.0), (0.04, 0.03, 0.035)); finish(box, M["cardboard"], bevel=0.002)
    obs = [box]
    for i in range(4):
        for j in range(3):
            c = build_cartridge(M, (-0.03 + i * 0.02, -0.02 + j * 0.02, 0.03), (0, 0, 0))
            c.scale = (0.85, 0.85, 0.6); obs.append(c)
    return join_all(obs, "PistolAmmo")


def build_shells(M):
    obs = []
    for k, (x, y, rz) in enumerate(((-0.02, 0.0, 0.1), (0.0, 0.01, -0.2), (0.02, -0.005, 0.3), (0.0, -0.03, 1.4))):
        hull = tube("hull", 0.0, 0.055, 0.0105, verts=16); finish(hull, M["shell_red"])
        base = tube("base", -0.012, 0.0, 0.0115, verts=16); finish(base, M["brass"])
        s = join_all([hull, base], "shell")
        s.rotation_euler = (0 if k < 3 else math.pi / 2, 0, rz); s.location = (x, y, 0.012 if k < 3 else 0.0)
        obs.append(s)
    return join_all(obs, "Shells")


def build_weapon_parts(M):
    path = [Vector((0.012 * math.cos(t * 9 * math.tau), -0.05 + t * 0.1, 0.012 + 0.012 * math.sin(t * 9 * math.tau))) for t in np.linspace(0, 1, 160)]
    spring = sweep("spring", path, lambda t: (0.0018, 0.0018), 6); finish(spring, M["steel"])
    bolt = tube("bcg", -0.04, 0.05, 0.011, x=0.04, z=0.012, verts=14); finish(bolt, M["steel_dark"])
    lug = cube("lug", (0.03, 0.045, 0.004), (0.05, 0.06, 0.02)); finish(lug, M["steel"])
    plate = cube("plate", (-0.06, -0.035, 0.0), (-0.02, 0.03, 0.006)); finish(plate, M["steel_dark"], bevel=0.002)
    pin = tube("pin", -0.03, 0.03, 0.003, x=-0.04, z=0.012, verts=8); finish(pin, M["steel"])
    return join_all([spring, bolt, lug, plate, pin], "WeaponParts")


def build_small_medkit(M):
    box = cube("box", (-0.06, -0.04, 0.0), (0.06, 0.04, 0.05)); finish(box, M["white"], bevel=0.006)
    c = cross(0.045, (0, -0.0405, 0.025), (0, 0, 0), (M["white"], M["red"]))
    c2 = cross(0.055, (0, 0, 0.0505), (-math.pi / 2, 0, 0), (M["white"], M["red"]))
    clasp = cube("clasp", (-0.012, -0.044, 0.035), (0.012, -0.039, 0.05)); finish(clasp, M["steel"])
    return join_all([box, c, c2, clasp], "SmallMedkit")


def build_large_medkit(M):
    bag = cube("bag", (-0.11, -0.06, 0.0), (0.11, 0.06, 0.1)); finish(bag, M["canvas"], bevel=0.02, segs=3)
    c = cross(0.07, (0, -0.0605, 0.05), (0, 0, 0), (M["white"], M["red"]))
    c2 = cross(0.08, (0, 0, 0.1005), (-math.pi / 2, 0, 0), (M["white"], M["red"]))
    hd = sweep("handle", [Vector((x, 0, 0.1 + 0.03 * math.sin((x + 0.05) / 0.1 * math.pi))) for x in np.linspace(-0.05, 0.05, 8)], lambda t: (0.007, 0.004), 8)
    finish(hd, M["polymer"])
    zip_ = cube("zip", (-0.1, -0.003, 0.099), (0.1, 0.003, 0.103)); finish(zip_, M["polymer"])
    return join_all([bag, c, c2, hd, zip_], "LargeMedkit")


def build_painkillers(M):
    b = tube("bottle", 0.0, 0.07, 0.018, verts=20); b.rotation_euler.x = math.pi / 2; finish(b, M["orange"])
    cp = tube("cap", 0.07, 0.085, 0.02, verts=20); cp.rotation_euler.x = math.pi / 2; finish(cp, M["white"])
    lbl = tube("label", 0.015, 0.055, 0.0185, verts=20); lbl.rotation_euler.x = math.pi / 2; finish(lbl, M["white"])
    return join_all([b, cp, lbl], "Painkillers")


# ------------------------------------------------------------------ armour icons: recoloured clothing icons

def recolor_icon(src, dst, rgb, camo=False, seed=0):
    img = bpy.data.images.load(os.path.join(OUT_I, src + ".png"))
    w, h = img.size
    a = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    lum = (a[:, :, :3] @ np.array([0.3, 0.55, 0.15], dtype=np.float32))[:, :, None]
    col = np.array(rgb, dtype=np.float32)[None, None, :]
    out = np.clip(lum * col * 2.1, 0, 1)
    if camo:
        n1 = fbm(h, w, 3, 5, seed); n2 = fbm(h, w, 3, 7, seed + 3)
        dark = (n1 > 0.58)[:, :, None]; brown = (n2 > 0.62)[:, :, None]
        out = np.where(dark, out * 0.55, out)
        out = np.where(brown, out * np.array([1.15, 0.85, 0.6])[None, None, :], out)
    a[:, :, :3] = out
    new = bpy.data.images.new(dst, w, h, alpha=True)
    new.pixels.foreach_set(a.ravel())
    new.filepath_raw = os.path.join(OUT_I, dst + ".png"); new.file_format = 'PNG'; new.save()


# ------------------------------------------------------------------ run

PREVIEW = os.environ.get("DYS_PREVIEW")
ONLY = os.environ.get("DYS_ONLY", "")


def want(nm):
    return not ONLY or nm in ONLY.split(",")


for kind in ("weapon", "armor", "medical"):
    if want("crate_" + kind):
        build_crate(kind); export_scene(os.path.join(OUT_C, "mil_crate_%s.glb" % kind))

# m4.glb is built by tools/blender/m4_model.py (detailed, baked PBR); build_m4 here is the old primitive version
for nm, b in (("shotgun", build_shotgun), ("revolver", build_revolver)):
    if want(nm):
        M = fresh_mil(); b(M); export_scene(os.path.join(OUT_M, nm + ".glb"))
for nm, b in (("pistol_ammo", build_pistol_ammo), ("shotgun_shells", build_shells), ("weapon_parts", build_weapon_parts),
              ("small_medkit", build_small_medkit), ("large_medkit", build_large_medkit), ("painkillers", build_painkillers)):
    if want(nm):
        M = fresh_mil(); b(M); export_scene(os.path.join(OUT_M, nm + ".glb"))


def icon_mil(name, builder, rot=(0, 0, 0), elev=18, azim=-90, lens=60, pad=0.82):
    M = fresh_mil()
    builder(M)
    obs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    root_ = bpy.data.objects.new("root", None); bpy.context.scene.collection.objects.link(root_)
    for o in obs:
        if o.parent is None:
            o.parent = root_
    root_.rotation_euler = rot
    bpy.context.view_layer.update()
    studio(obs, name, elev=elev, azim=azim, lens=lens, pad=pad)


def import_m4(M):
    """The delivered detailed M4 (assets/models/items/m4.glb from m4_model.py), for its icon."""
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT_M, "m4.glb"))


if want("icons") or want("icon_m4"):
    icon_mil("m4", import_m4, rot=(0, 0, math.radians(-90)), elev=8, azim=-90, pad=0.95)
if want("icons"):
    icon_mil("shotgun", build_shotgun, rot=(0, 0, math.radians(-90)), elev=8, azim=-90, pad=0.95)
    icon_mil("revolver", build_revolver, rot=(0, 0, math.radians(-90)), elev=8, azim=-90, pad=0.9)
    icon_mil("pistol_ammo", build_pistol_ammo, elev=35, azim=-55, lens=55, pad=1.0)
    icon_mil("shotgun_shells", build_shells, elev=35, azim=-60, lens=55, pad=1.0)
    icon_mil("weapon_parts", build_weapon_parts, elev=40, azim=-60, lens=55, pad=1.0)
    icon_mil("small_medkit", build_small_medkit, elev=32, azim=-55, lens=55, pad=1.0)
    icon_mil("large_medkit", build_large_medkit, elev=30, azim=-55, lens=55, pad=1.0)
    icon_mil("painkillers", build_painkillers, elev=25, azim=-55, lens=55, pad=1.05)
    recolor_icon("leather_helmet", "military_helmet", (0.36, 0.4, 0.25))
    recolor_icon("hide_vest", "kevlar_vest", (0.25, 0.28, 0.2))
    recolor_icon("leather_gloves", "combat_gloves", (0.17, 0.17, 0.16))
    recolor_icon("boots", "combat_boots", (0.2, 0.18, 0.15))
    recolor_icon("pants", "camo_pants", (0.42, 0.44, 0.3), camo=True, seed=11)
    recolor_icon("jacket", "military_jacket", (0.38, 0.41, 0.27), camo=True, seed=21)
print("MILITARY ITEMS DONE")
