"""Hockey-mask-inspired survival face mask (Outfit_face_guard), fitted and skinned to the survivor's head.

    blender -b -P tools/blender/make_hockey_mask.py -- PROJECT REVIEW_DIR [--export] [--icon]

Design: one pressed, weathered ivory shell (forehead to under the chin) built as a membrane stretched over the
survivor's face, so it follows brow, nose and cheekbones without dipping into the eye sockets or lips. Cut-through
eye ports (flat, angled top edge = hard brow), vent clusters where air actually has to move (mouth, cheeks,
forehead), a riveted steel brow bar, steel strap anchors, and a 5-strap elastic harness meeting at a leather pad
behind the head. Everything is weighted 100% to the head bone, so it stays rigid on the skull in every animation.

Owns assets/models/character/hockey_mask.glb (Outfit.HOCKEY_PACK) and assets/icons/face_armor.png. The old face
guard in survivor_armor.glb (make_survivor_armor.py) is no longer listed by Outfit.
"""
import math
import sys
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

args = sys.argv[sys.argv.index("--") + 1:]
ROOT, OUT = Path(args[0]).resolve(), Path(args[1]).resolve()
OPTS = args[2:]
OUT.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets/models/character/survivor.glb"))
rig = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
head_meshes = [o for o in bpy.context.scene.objects if o.type == "MESH" and o.name.startswith("Survivor.")]
dg = bpy.context.evaluated_depsgraph_get()
verts, polys = [], []
for o in head_meshes:
    ev = o.evaluated_get(dg)
    m = ev.to_mesh()
    base = len(verts)
    verts += [o.matrix_world @ v.co for v in m.vertices]
    polys += [tuple(base + i for i in p.vertices) for p in m.polygons]
    ev.to_mesh_clear()
HEAD = BVHTree.FromPolygons(verts, polys)

AXIS = Vector((0.0, -0.035, 0.0))      # vertical axis through the skull, the mask's cylindrical frame
CLEAR = 0.0085                          # inner face of the shell to the skin / brows / nose
THICK = 0.0042                          # pressed composite thickness
DEG = math.pi / 180


def radial(t):
    return Vector((math.sin(t), -math.cos(t), 0.0))


def skin_r(t, z):
    """Distance of the head surface from the axis at angle t (0 = straight ahead, + = character's left)."""
    d = radial(t)
    o = Vector((AXIS.x, AXIS.y, z))
    hit = HEAD.ray_cast(o + d * 0.35, -d, 0.35)[0]
    return (hit - o).length if hit is not None else 0.0


# ---------------------------------------------------------------- shell surface: a membrane over the face
TS = np.radians(np.arange(-96, 96.1, 1.0))          # 1 deg columns
ZS = np.arange(1.530, 1.870, 0.002)                  # 2 mm rows
req = np.array([[skin_r(t, z) for t in TS] for z in ZS])
req = np.where(req > 0, req + CLEAR, 0.0)


def blur(a, sigma):
    p = int(3 * sigma)
    k = np.exp(-0.5 * (np.arange(-p, p + 1) / sigma) ** 2)
    k /= k.sum()
    a = np.pad(a, p, mode="edge")
    a = np.apply_along_axis(lambda r: np.convolve(r, k, "valid"), 1, a)
    return np.apply_along_axis(lambda c: np.convolve(c, k, "valid"), 0, a)


# max(required, blurred) converges to a smooth skin stretched over the high points (brow, nose, cheekbones,
# chin): it bridges the eye sockets, the philtrum and the lips like a pressed shell does.
env = req.copy()
env[env == 0] = req[req > 0].min()
for i in range(45):
    env = np.maximum(req, blur(env, 2.5))
env = np.maximum(req, blur(env, 1.5))
zz, tt = np.meshgrid(ZS, TS, indexing="ij")
# sculpted features on top of the fit: a hard brow ridge over the ports and a fuller muzzle (hockey masks stand
# off the mouth, it is what makes them read); the chin cup curls in under the jaw instead of hanging off it
env += 0.0026 * np.exp(-((zz - 1.748) / 0.0075) ** 2) * np.exp(-(tt / (38 * DEG)) ** 4)
env += 0.0030 * np.exp(-((zz - 1.630) / 0.026) ** 2) * np.exp(-(tt / (30 * DEG)) ** 2)
env -= 32.0 * np.maximum(0.0, 1.603 - zz) ** 2
# sides: pull the cheek wings in toward the face so the shell wraps instead of standing off like a shield
side = np.clip((np.abs(tt) - 40 * DEG) / (30 * DEG), 0, 1)
env -= 0.006 * side ** 1.5
env = np.maximum(req, env)
R_OUT = env + THICK                                  # outer surface radius


def shell_r(t, z, outer=True):
    i = np.clip((z - ZS[0]) / 0.002, 0, len(ZS) - 1.001)
    j = np.clip((t - TS[0]) / DEG, 0, len(TS) - 1.001)
    i0, j0 = int(i), int(j)
    fi, fj = i - i0, j - j0
    g = R_OUT if outer else env
    r = (g[i0, j0] * (1 - fi) * (1 - fj) + g[i0 + 1, j0] * fi * (1 - fj)
         + g[i0, j0 + 1] * (1 - fi) * fj + g[i0 + 1, j0 + 1] * fi * fj)
    return float(r)


def shell_pt(t, z, lift=0.0):
    r = shell_r(t, z) + lift
    return Vector((AXIS.x, AXIS.y, z)) + radial(t) * r


# ---------------------------------------------------------------- outline (theta deg, z) - original silhouette
# Tall dome forehead, widest at the cheekbones, sides tucked toward the jaw, a narrow squared-off chin cup.
OUTLINE = [(0, 1.813), (14, 1.810), (28, 1.799), (40, 1.783), (50, 1.762), (58, 1.737), (64, 1.710),
           (67.5, 1.684), (67, 1.660), (62, 1.637), (52, 1.616), (40, 1.599), (26, 1.587), (12, 1.581), (0, 1.580)]
OUTLINE = OUTLINE + [(-t, z) for t, z in reversed(OUTLINE[1:])]
CENTER = (0.0, 1.695)
S = 0.088 * DEG                                       # theta-deg -> metres on the design plane


def to_plane(t_deg, z):
    return (t_deg * S, z)


def polar_outline():
    pts = [to_plane(t, z) for t, z in OUTLINE]
    ang, rad = [], []
    for x, z in pts:
        ang.append(math.atan2(z - CENTER[1], x - CENTER[0]))
        rad.append(math.hypot(x - CENTER[0], z - CENTER[1]))
    order = np.argsort(ang)
    a, r = np.array(ang)[order], np.array(rad)[order]
    a = np.concatenate([a - math.tau, a, a + math.tau])
    r = np.concatenate([r, r, r])
    # smooth the polar radius a little (catmull-like) by sampling then blurring circularly
    fine = np.linspace(-math.pi, math.pi, 721)
    rf = np.interp(fine, a, r)
    k = np.exp(-0.5 * (np.arange(-9, 10) / 3.5) ** 2)
    k /= k.sum()
    rf = np.convolve(np.concatenate([rf[-9:], rf, rf[:9]]), k, "valid")
    return fine, rf


PA, PR = polar_outline()


def outline_r(phi):
    return float(np.interp(phi, PA, PR))


def plane_to_tz(x, z):
    return x / S * DEG, z


# ---------------------------------------------------------------- materials and textures
TEX = 1024
U_MIN, U_MAX = -80 * DEG, 80 * DEG
V_MIN, V_MAX = 1.550, 1.830


def uv_of(t, z):
    return ((t - U_MIN) / (U_MAX - U_MIN), (z - V_MIN) / (V_MAX - V_MIN))


def new_image(name, arr, non_color=False):
    h, w = arr.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=False)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    px = np.ones((h, w, 4), np.float32)
    px[:, :, :arr.shape[2]] = arr
    img.pixels.foreach_set(px.reshape(-1))
    img.update()
    img.pack()
    return img


def material(name, albedo, rough, normal=None, metallic=0.0, rough_value=0.6):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = albedo
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough_value
    if rough is not None:
        rt = nt.nodes.new("ShaderNodeTexImage")
        rt.image = rough
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(rt.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    if normal is not None:
        nt_ = nt.nodes.new("ShaderNodeTexImage")
        nt_.image = normal
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nt_.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    mat.diffuse_color = (*albedo.pixels[:3], 1) if False else (0.8, 0.77, 0.68, 1)
    return mat


rng = np.random.default_rng(1980)


def fbm(n, octaves=5, base=6, seed=0):
    r = np.random.default_rng(seed)
    out = np.zeros((n, n))
    amp = 1.0
    for o in range(octaves):
        cells = base * 2 ** o
        g = r.normal(0, 1, (cells + 1, cells + 1))
        x = np.linspace(0, cells, n)
        xi = np.clip(x.astype(int), 0, cells - 1)
        f = x - xi
        f = f * f * (3 - 2 * f)
        a = g[xi][:, xi] * (1 - f)[None, :] + g[xi][:, xi + 1] * f[None, :]
        b = g[xi + 1][:, xi] * (1 - f)[None, :] + g[xi + 1][:, xi + 1] * f[None, :]
        out += amp * (a * (1 - f)[:, None] + b * f[:, None])
        amp *= 0.5
    return out / 1.9


def fft_blur(a, sigma):
    n = a.shape[0]
    f = np.fft.fftfreq(n)
    g = np.exp(-2 * (math.pi * sigma) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


# ---------------------------------------------------------------- openings (in theta-deg / z) with a purpose
def almond(cx, cz, hw, hh, side, n=30):
    """Eye port: flat top edge angled down toward the nose (hard brow), full rounded lower lid."""
    pts = []
    for i in range(n):
        a = i / n * math.tau
        x, y = math.cos(a), math.sin(a)
        if y > 0:
            y = y ** 0.35 * 0.62                        # flattened upper edge
        else:
            y = -(abs(y) ** 0.9)
        x = math.copysign(abs(x) ** 0.85, x)
        tilt = 0.6 * x * side                          # inner corner lower than the outer corner
        pts.append((cx + hw * x, cz + hh * y + hh * tilt * (1 if y > 0 else 0.4)))
    return pts


def circle(cx, cz, r_m, n=10):
    rt = r_m / S
    return [(cx + rt * math.cos(i / n * math.tau), cz + r_m * math.sin(i / n * math.tau)) for i in range(n)]


def slot(cx, cz, half_w_m, half_h_m, n=18):
    pts = []
    for i in range(n):
        a = i / n * math.tau
        x, y = math.cos(a), math.sin(a)
        pts.append((cx + half_w_m / S * math.copysign(abs(x) ** 0.6, x), cz + half_h_m * math.copysign(abs(y) ** 0.6, y)))
    return pts


HOLES = []        # (polygon in theta-deg/z, kind)
for side in (-1, 1):
    eye_t = math.degrees(math.atan2(0.0325, 0.12))       # eye centre x 0.0325 at ~0.12 m in front of the axis
    HOLES.append((almond(side * eye_t * 1.02, 1.7230, 11.6, 0.0118, side), "eye"))
    # cheek vents: a falling triangle of three under each cheekbone, sized down toward the edge
    for t, z, r in ((27, 1.690, .0042), (36, 1.674, .0039), (25, 1.664, .0036), (44, 1.691, .0034)):
        HOLES.append((circle(side * t, z, r), "cheek"))
    # forehead: two vents each side behind the brow bar, air leaves over the brow
    for t, z, r in ((13, 1.789, .0034), (27, 1.783, .0031)):
        HOLES.append((circle(side * t, z, r), "brow"))
    # mouth fan: two rows beside the mouth line
    for t, z, r in ((8.5, 1.642, .0037), (16.5, 1.636, .0035), (23.5, 1.626, .0032), (12, 1.620, .0034)):
        HOLES.append((circle(side * t, z, r), "mouth"))
HOLES.append((circle(0, 1.632, .0040), "mouth"))
HOLES.append((slot(0, 1.598, .0080, .0022), "chin"))     # drain / breath slot in the chin cup


def poly_inside(px, pz, poly):
    """Vectorised point-in-polygon (even-odd) on arrays."""
    inside = np.zeros(px.shape, bool)
    n = len(poly)
    for i in range(n):
        x1, z1 = poly[i]
        x2, z2 = poly[(i + 1) % n]
        cond = ((z1 > pz) != (z2 > pz))
        xi = (x2 - x1) * (pz - z1) / ((z2 - z1) + 1e-12) + x1
        inside ^= cond & (px < xi)
    return inside


def shell_textures():
    n = TEX
    v, u = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, n), indexing="ij")
    tdeg = (U_MIN + u * (U_MAX - U_MIN)) / DEG
    z = V_MIN + v * (V_MAX - V_MIN)
    px, pz = tdeg * S, z
    phi = np.arctan2(pz - CENTER[1], px - CENTER[0])
    rho = np.hypot(px - CENTER[0], pz - CENTER[1]) / np.interp(phi, PA, PR)
    inside = (rho < 1.0).astype(float)
    holes = np.zeros((n, n))
    mouthish = np.zeros((n, n))
    for poly, kind in HOLES:
        h = poly_inside(tdeg, z, poly).astype(float)
        holes = np.maximum(holes, h)
        if kind in ("mouth", "chin"):
            mouthish = np.maximum(mouthish, h)
    solid = inside * (1 - holes)
    # distance-ish fields from blurs (in pixels): 1 px ~ 0.27 mm
    edge_near = np.clip(1 - fft_blur(solid, 7) * 1.0, 0, 1) * solid            # thin grime line along every edge
    edge_wide = np.clip(1 - fft_blur(solid, 26), 0, 1) * solid
    hole_ring = np.clip(fft_blur(holes, 9) * 2.4, 0, 1) * solid
    # breath streaks: dirt dragged down from the mouth vents
    streak = mouthish.copy()
    for k in range(1, 60):
        streak[:-k] = np.maximum(streak[:-k], mouthish[k:] * (1 - k / 60) ** 1.6)
    streak = fft_blur(streak, 3) * solid

    big = fbm(n, 4, 3, 11)
    mid = fbm(n, 5, 10, 12)
    fine = fbm(n, 3, 60, 13)

    ivory = np.array([0.70, 0.655, 0.545])
    col = np.ones((n, n, 3)) * ivory
    col *= (1 + 0.045 * big + 0.03 * mid + 0.018 * fine)[:, :, None]
    yellow = np.clip(0.5 + 0.6 * big, 0, 1)[:, :, None]                         # uneven sun yellowing
    col = col * (1 - 0.18 * yellow) + np.array([0.66, 0.56, 0.38]) * 0.18 * yellow

    # faded oxide-red centre stripe: forehead to the bridge of the nose, worn through by the hand that pulls it on
    t_abs = np.abs(tdeg)
    stripe = np.clip((6.2 - t_abs) / 0.8, 0, 1) * np.clip((z - 1.756) / 0.003, 0, 1)
    stripe *= np.clip((fbm(n, 5, 22, 21) + 0.55) * 7, 0, 1)                      # chipped, hard-edged flakes
    stripe *= np.clip(0.55 + (z - 1.756) / 0.05, 0, 1)                         # fades toward the brow
    stripe *= np.clip(0.55 + 0.45 * fbm(n, 3, 5, 22), 0.25, 0.85)               # sun-faded, uneven
    stripe *= 0.8
    paint = np.array([0.34, 0.16, 0.12])
    col = col * (1 - stripe[:, :, None]) + paint * stripe[:, :, None]

    # scratches: thin, mostly diagonal; a few long gouges (blade / claw) across the left cheek
    scratch = np.zeros((n, n))
    gouge = np.zeros((n, n))
    rr = np.random.default_rng(77)
    for i in range(140):
        cx, cy = rr.uniform(0.1, 0.9, 2)
        ln = rr.uniform(0.006, 0.05)
        ang = rr.normal(0.6, 0.5) if rr.random() < 0.7 else rr.uniform(0, math.pi)
        along = (u - cx) * math.cos(ang) + (v - cy) * math.sin(ang)
        cross = (v - cy) * math.cos(ang) - (u - cx) * math.sin(ang)
        w = rr.uniform(0.0004, 0.0011)
        scratch = np.maximum(scratch, rr.uniform(0.3, 1) * np.exp(-(cross / w) ** 2) * np.clip(1 - np.abs(along) / ln, 0, 1) ** 0.6)
    for i in range(3):          # three parallel gouges, character's right cheek
        c0u, c0v = 0.32 + i * 0.018, 0.47 + i * 0.012
        ang = -0.95
        along = (u - c0u) * math.cos(ang) + (v - c0v) * math.sin(ang)
        cross = (v - c0v) * math.cos(ang) - (u - c0u) * math.sin(ang)
        gouge = np.maximum(gouge, np.exp(-(cross / 0.0016) ** 2) * np.clip(1 - np.abs(along) / (0.075 - i * 0.01), 0, 1) ** 0.5)
    # chipped paint near edges and holes reveals grey-brown composite
    chip_noise = fbm(n, 4, 40, 31)
    chips = np.clip((chip_noise + 0.9 * edge_wide + 0.7 * hole_ring - 1.15) * 6, 0, 1) * solid
    composite = np.array([0.40, 0.37, 0.32])
    col = col * (1 - chips[:, :, None]) + composite * chips[:, :, None]

    dirt = np.array([0.26, 0.22, 0.17])
    low = np.clip((1.70 - z) / 0.12, 0, 1)                                       # road dust settles low
    hands = np.exp(-((t_abs - 55) / 9) ** 2) * np.exp(-((z - 1.70) / 0.05) ** 2)   # where it is grabbed
    grime = np.clip(0.75 * edge_near + 0.42 * edge_wide + 0.65 * hole_ring + 0.55 * streak
                    + 0.22 * np.clip(mid + 0.35, 0, 1) * (0.5 + low) + 0.25 * hands * np.clip(fine + 0.6, 0, 1),
                    0, 0.88)
    grime *= np.clip(0.75 + 0.5 * fbm(n, 4, 25, 41), 0.3, 1.2)
    col = col * (1 - grime[:, :, None]) + dirt * grime[:, :, None]
    col = col * (1 - 0.55 * scratch[:, :, None]) + np.array([0.33, 0.30, 0.26]) * 0.55 * scratch[:, :, None]
    col = col * (1 - 0.8 * gouge[:, :, None]) + np.array([0.20, 0.17, 0.14]) * 0.8 * gouge[:, :, None]
    col = np.clip(col, 0, 1)

    rough = np.clip(0.46 + 0.28 * grime + 0.18 * chips + 0.12 * scratch + 0.1 * gouge + 0.04 * mid, 0, 1)
    height = (-0.9 * scratch - 2.2 * gouge - 0.8 * chips + 0.06 * fine + 0.12 * mid) * 1.0
    gy, gx = np.gradient(fft_blur(height, 0.7))
    strength = 2.2
    nx, ny = -gx * strength, -gy * strength
    nz = np.ones_like(nx)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    nrm = np.stack([nx / ln * 0.5 + 0.5, ny / ln * 0.5 + 0.5, nz / ln * 0.5 + 0.5], -1)
    alb = new_image("T_HockeyMask_BC", col.astype(np.float32))
    rgh = new_image("T_HockeyMask_R", np.stack([rough] * 3, -1).astype(np.float32), True)
    nmi = new_image("T_HockeyMask_N", nrm.astype(np.float32), True)
    return alb, rgh, nmi


def strap_textures():
    h, w = 512, 128
    y, x = np.meshgrid(np.linspace(0, 1, h), np.linspace(0, 1, w), indexing="ij")
    weave = 0.5 + 0.5 * np.sin(y * math.tau * 160) * np.sin(x * math.tau * 18)
    ribs = 0.5 + 0.5 * np.cos(x * math.tau * 9)
    edge = np.clip(1 - np.minimum(x, 1 - x) / 0.08, 0, 1)
    stitch = (np.abs(np.minimum(x, 1 - x) - 0.13) < 0.018) * ((y * 90) % 1 < 0.6)
    noise = fbm(512, 4, 8, 51)[:h, :w]
    base = np.array([0.045, 0.043, 0.038])
    col = base * (1 + 0.35 * weave[:, :, None] * 0.5 + 0.25 * ribs[:, :, None] * 0.4 + 0.25 * noise[:, :, None])
    col = col + np.array([0.07, 0.06, 0.045]) * np.clip(noise * 0.8 + 0.2, 0, 1)[:, :, None] * 0.5   # dust
    col = col * (1 - 0.3 * edge[:, :, None]) + np.array([0.20, 0.18, 0.14]) * 0.3 * edge[:, :, None]  # frayed, faded
    col = np.where(stitch[:, :, None], np.array([0.22, 0.20, 0.16]), col)
    rough = np.clip(0.82 + 0.1 * noise, 0, 1)
    return (new_image("T_HockeyStrap_BC", np.clip(col, 0, 1).astype(np.float32)),
            new_image("T_HockeyStrap_R", np.stack([rough] * 3, -1).astype(np.float32), True))


def steel_textures():
    n = 256
    a = fbm(n, 5, 6, 61)
    spots = np.clip(fbm(n, 4, 16, 62) * 1.6 - 0.5, 0, 1)
    col = np.array([0.42, 0.42, 0.40]) * (1 + 0.12 * a)[:, :, None]
    col = col * (1 - 0.65 * spots[:, :, None]) + np.array([0.24, 0.15, 0.09]) * 0.65 * spots[:, :, None]
    rough = np.clip(0.42 + 0.35 * spots + 0.08 * a, 0, 1)
    return (new_image("T_HockeyHardware_BC", np.clip(col, 0, 1).astype(np.float32)),
            new_image("T_HockeyHardware_R", np.stack([rough] * 3, -1).astype(np.float32), True))


alb, rgh, nmi = shell_textures()
M_SHELL = material("M_HockeyMask_Shell", alb, rgh, nmi, 0.0, 0.5)
salb, srgh = strap_textures()
M_STRAP = material("M_HockeyMask_Strap", salb, srgh, None, 0.0, 0.85)
halb, hrgh = steel_textures()
M_STEEL = material("M_HockeyMask_Hardware", halb, hrgh, None, 0.75, 0.45)


# ---------------------------------------------------------------- mesh helpers
def new_obj(name, coords, faces, mat, uvs=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(c) for c in coords], [], faces)
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    me.materials.append(mat)
    if uvs is not None:
        lay = me.uv_layers.new(name="UVMap")
        for poly in me.polygons:
            for li in poly.loop_indices:
                lay.data[li].uv = uvs[me.loops[li].vertex_index]
    for p in me.polygons:
        p.use_smooth = True
    return ob


def apply_mod(ob, mod):
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=mod.name)


def outward_normals(ob, ref_inside):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for f in bm.faces:
        if (f.calc_center_median() - Vector((AXIS.x, AXIS.y, f.calc_center_median().z))).dot(f.normal) < 0:
            f.normal_flip()
    bm.to_mesh(ob.data)
    bm.free()


# ---------------------------------------------------------------- shell
N = 36
coords, uvs, faces = [], [], []
for i in range(N + 1):
    for j in range(N + 1):
        a, b = j / N * 2 - 1, i / N * 2 - 1
        dx, dz = a * math.sqrt(1 - b * b / 2), b * math.sqrt(1 - a * a / 2)       # square -> disc
        rho = math.hypot(dx, dz)
        phi = math.atan2(dz, dx)
        R = outline_r(phi)
        x, z = CENTER[0] + rho * R * math.cos(phi), CENTER[1] + rho * R * math.sin(phi)
        t = x / S * DEG
        coords.append(shell_pt(t, z))
        uvs.append(uv_of(t, z))
for i in range(N):
    for j in range(N):
        q = i * (N + 1) + j
        faces.append((q, q + 1, q + N + 2, q + N + 1))
shell = new_obj("Outfit_face_guard", coords, faces, M_SHELL, uvs)
outward_normals(shell, None)
shell.data.materials.append(M_STRAP)                      # slot 1: inner foam / liner side
sol = shell.modifiers.new("Composite thickness", "SOLIDIFY")
sol.thickness, sol.offset = THICK, -1.0
sol.material_offset = 1
sol.use_even_offset = True
apply_mod(shell, sol)

# cut every opening with one radial cutter object (walls perpendicular to the shell)
cut_coords, cut_faces = [], []
for poly, kind in HOLES:
    base = len(cut_coords)
    n = len(poly)
    for t, z in poly:
        tr = t * DEG
        r = shell_r(tr, z)
        o = Vector((AXIS.x, AXIS.y, z))
        cut_coords.append(o + radial(tr) * (r - 0.03))
    for t, z in poly:
        tr = t * DEG
        r = shell_r(tr, z)
        o = Vector((AXIS.x, AXIS.y, z))
        cut_coords.append(o + radial(tr) * (r + 0.03))
    cut_faces.append(tuple(base + k for k in range(n)))
    cut_faces.append(tuple(base + n + k for k in range(n)))
    cut_faces += [(base + k, base + (k + 1) % n, base + n + (k + 1) % n, base + n + k) for k in range(n)]
cutter = new_obj("cutter", cut_coords, cut_faces, M_SHELL)
bm = bmesh.new()
bm.from_mesh(cutter.data)
bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
bm.to_mesh(cutter.data)
bm.free()
boo = shell.modifiers.new("Openings", "BOOLEAN")
boo.operation, boo.object, boo.solver = "DIFFERENCE", cutter, "EXACT"
boo.material_mode = "TRANSFER"
apply_mod(shell, boo)
bpy.data.objects.remove(cutter, do_unlink=True)

# tidy materials (exact booleans may add an empty slot) and re-project the UVs on every face, walls included
me = shell.data
while len(me.materials) > 2:
    me.materials.pop()
for p in me.polygons:
    if p.material_index > 1:
        p.material_index = 0
bm = bmesh.new()
bm.from_mesh(me)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-7)
bm.to_mesh(me)
bm.free()
bev = shell.modifiers.new("Rolled edges", "BEVEL")
bev.width, bev.segments, bev.limit_method, bev.angle_limit = 0.0011, 1, "ANGLE", 50 * DEG
bev.harden_normals = False
apply_mod(shell, bev)


def reproject(ob, inner_scale=1.0):
    lay = ob.data.uv_layers[0]
    for poly in ob.data.polygons:
        for li in poly.loop_indices:
            co = ob.data.vertices[ob.data.loops[li].vertex_index].co
            t = math.atan2(co.x - AXIS.x, -(co.y - AXIS.y))
            lay.data[li].uv = uv_of(t, co.z)


reproject(shell)
for p in shell.data.polygons:
    p.use_smooth = True
bpy.context.view_layer.objects.active = shell
shell.select_set(True)
bpy.ops.object.shade_smooth_by_angle(angle=42 * DEG)
parts = [shell]


# ---------------------------------------------------------------- steel brow bar + rivets
def band_on_shell(name, t0, t1, zc_fn, half_w, lift, thick, mat, n=40, uv_len=1.0):
    co, uv, fa = [], [], []
    for i in range(n + 1):
        t = (t0 + (t1 - t0) * i / n) * DEG
        zc = zc_fn(t / DEG)
        for k, s in enumerate((-1, 1)):
            z = zc + s * half_w
            co.append(shell_pt(t, z, lift))
            uv.append((k, i / n * uv_len))
        if i:
            b = 2 * i
            fa.append((b - 2, b - 1, b + 1, b))
    ob = new_obj(name, co, fa, mat, uv)
    outward_normals(ob, None)
    s = ob.modifiers.new("t", "SOLIDIFY")
    s.thickness, s.offset = thick, -1
    apply_mod(ob, s)
    bv = ob.modifiers.new("b", "BEVEL")
    bv.width, bv.segments = thick * 0.4, 2
    apply_mod(ob, bv)
    return ob


def brow_z(tdeg):
    return 1.7490 - 0.0040 * (tdeg / 42) ** 2 + 0.0018 * math.exp(-(tdeg / 8) ** 2)


parts.append(band_on_shell("Steel brow bar", -42, 42, brow_z, 0.0038, 0.0022, 0.0018, M_STEEL, 44))


def rivet(t_deg, z, radius=0.0026, lift=0.0032):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=6, radius=radius)
    ob = bpy.context.object
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -1e-5], context="VERTS")
    for v in bm.verts:
        v.co.z *= 0.55
    bm.to_mesh(ob.data)
    bm.free()
    t = t_deg * DEG
    p = shell_pt(t, z, lift - 0.0012)
    d = radial(t)
    ob.matrix_world = (d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    ob.location = p
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    ob.data.materials.append(M_STEEL)
    ob.data.uv_layers.new(name="UVMap")
    ob.name = "Rivet"
    for f in ob.data.polygons:
        f.use_smooth = True
    parts.append(ob)


for t in (-37, -12, 12, 37):
    rivet(t, brow_z(t))


# ---------------------------------------------------------------- strap anchors (steel tabs) + harness
ANCHORS = {"upper": (56.5, 1.742), "lower": (61.0, 1.652)}


def tab(t_deg, z, side):
    """Steel strap tab: a small rounded plate riveted to the shell edge, slot toward the back."""
    def zc(td):
        return z
    t0, t1 = side * (t_deg - 6.5), side * (t_deg + 5.5)
    ob = band_on_shell("Strap tab", min(t0, t1), max(t0, t1), zc, 0.0082, 0.0018, 0.0016, M_STEEL, 10)
    parts.append(ob)
    rivet(side * (t_deg - 3.5), z, 0.0024, 0.0030)


def head_pt(t, z, lift):
    r = max(skin_r(t, z), 0.04) + lift
    return Vector((AXIS.x, AXIS.y, z)) + radial(t) * r


def edge_theta(z):
    """Outline half-width (theta deg) of the shell at height z."""
    lo, hi = 0.0, 90.0
    for _ in range(30):
        mid = (lo + hi) / 2
        x, zz = to_plane(mid, z)
        phi = math.atan2(zz - CENTER[1], x - CENTER[0])
        if math.hypot(x - CENTER[0], zz - CENTER[1]) < outline_r(phi):
            lo = mid
        else:
            hi = mid
    return lo


def strap_path(t_from, z_from, keys, side, n=48):
    """Strap centreline: on the mask over the tab, then on the head following (theta, z) keys to the back pad."""
    ts = np.array([k[0] for k in keys])
    zs = np.array([k[1] for k in keys])
    pts = []
    for i in range(n + 1):
        td = t_from + (ts[-1] - t_from) * i / n
        z = float(np.interp(td, ts, zs))
        t = side * td * DEG
        on_head = head_pt(t, z, 0.0032)
        if td < edge_theta(z) + 1.0:
            on_mask = shell_pt(t, z, 0.0040)
            p = on_mask if (on_mask - Vector((AXIS.x, AXIS.y, z))).length > (on_head - Vector((AXIS.x, AXIS.y, z))).length else on_head
        else:
            p = on_head
        pts.append(p)
    # relax so the step from the mask edge onto the head is a gentle ramp, never cutting through either
    for _ in range(6):
        new = pts[:]
        for i in range(1, len(pts) - 1):
            m = (pts[i - 1] + pts[i + 1]) * 0.5
            c = Vector((AXIS.x, AXIS.y, m.z))
            floor = (pts[i] - c).length
            if (m - c).length >= floor - 0.0005:
                new[i] = m
        pts = new
    return pts


def ribbon(name, pts, width, thick, mat, across_fn):
    co, uv, fa = [], [], []
    acc = 0.0
    for i, p in enumerate(pts):
        if i:
            acc += (p - pts[i - 1]).length
        a = across_fn(i, p)
        for e in (p - a * width * 0.5, p + a * width * 0.5):
            c = Vector((AXIS.x, AXIS.y, e.z))
            d = Vector((e.x - c.x, e.y - c.y, 0))
            t = math.atan2(d.x, -d.y)
            need = skin_r(t, e.z) + 0.0034
            if d.length < need:
                e = c + d.normalized() * need
            co.append(e)
        uv += [(0, acc * 6), (1, acc * 6)]
        if i:
            b = 2 * i
            fa.append((b - 2, b - 1, b + 1, b))
    ob = new_obj(name, co, fa, mat, uv)
    outward_normals(ob, None)
    s = ob.modifiers.new("t", "SOLIDIFY")
    s.thickness, s.offset = thick, -1
    apply_mod(ob, s)
    return ob


def side_across(pts):
    def f(i, p):
        tan = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        out = Vector((p.x - AXIS.x, p.y - AXIS.y, 0)).normalized()
        return out.cross(tan).normalized()
    return f


PAD = (180.0, 1.736)          # back pad centre (theta deg, z)
straps = []
for side in (-1, 1):
    t, z = ANCHORS["upper"]
    tab(t, z, side)
    up = strap_path(t - 2, z, [(t - 2, z), (92, 1.776), (130, 1.774), (178, 1.748)], side)
    straps.append(ribbon("Upper strap", up, 0.017, 0.0022, M_STRAP, side_across(up)))
    t, z = ANCHORS["lower"]
    tab(t, z, side)
    lo = strap_path(t - 2, z, [(t - 2, z), (90, 1.648), (114, 1.656), (148, 1.686), (178, 1.724)], side)
    straps.append(ribbon("Lower strap", lo, 0.016, 0.0022, M_STRAP, side_across(lo)))
    # buckle on the upper strap, behind the ear: a steel frame the strap passes through
    k = int(len(up) * 0.45)
    p, q = up[k], up[k + 1]
    tan = (q - p).normalized()
    out = Vector((p.x - AXIS.x, p.y - AXIS.y, 0)).normalized()
    bpy.ops.mesh.primitive_cube_add(size=1)
    bk = bpy.context.object
    bk.scale = (0.0215, 0.0045, 0.012)
    bpy.ops.object.transform_apply(scale=True)
    inner = bmesh.new()
    inner.from_mesh(bk.data)
    bmesh.ops.inset_region(inner, faces=[f for f in inner.faces if abs(f.normal.y) > 0.9], thickness=0.0028, depth=0)
    bmesh.ops.delete(inner, geom=[f for f in inner.faces if abs(f.normal.y) > 0.9 and f.calc_area() < 0.0002 and
                                  all(abs(v.co.x) < 0.0105 and abs(v.co.z) < 0.0055 for v in f.verts)], context="FACES")
    bmesh.ops.bridge_loops(inner, edges=[e for e in inner.edges if e.is_boundary])
    inner.to_mesh(bk.data)
    inner.free()
    bk.matrix_world = tan.to_track_quat("X", "Z").to_matrix().to_4x4()
    # orient: x along the strap, y outward
    m = np.array([list(tan), list(out), list(tan.cross(out))]).T
    from mathutils import Matrix
    bk.matrix_world = Matrix(((m[0][0], m[0][1], m[0][2], 0), (m[1][0], m[1][1], m[1][2], 0),
                              (m[2][0], m[2][1], m[2][2], 0), (0, 0, 0, 1)))
    bk.location = p + out * 0.0014
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bk.data.materials.append(M_STEEL)
    bk.data.uv_layers.new(name="UVMap")
    bv = bk.modifiers.new("b", "BEVEL")
    bv.width, bv.segments = 0.0007, 2
    apply_mod(bk, bv)
    bk.name = "Strap buckle"
    parts.append(bk)

# top strap: forehead edge, over the crown, down to the pad (sagittal plane)
top = []
c = Vector((0, AXIS.y, 1.705))
for i in range(41):
    a = (-8 + (180 - 8 + 48) * i / 40) * DEG          # elevation sweep from the forehead over the top to the back
    a = (12 + (152 - 12) * i / 40) * DEG
    d = Vector((0, -math.cos(a), math.sin(a)))
    hit = HEAD.ray_cast(c + d * 0.3, -d, 0.3)[0]
    if hit is None:
        continue
    p = hit + d * 0.0032
    if i == 0 or (p - c).dot(d) > 0:
        top.append(p)
parts.append(band_on_shell("Crown tab", -4.2, 4.2, lambda td: 1.8045, 0.0085, 0.0018, 0.0016, M_STEEL, 6))
rivet(0, 1.7985, 0.0024, 0.0030)
mask_top = shell_pt(0, 1.806, 0.0040)
top = [mask_top] + [p for p in top if p.z > 1.79 or p.y > 0]
top = [p for p in top if not (p.y < mask_top.y + 0.004 and p.z < mask_top.z)]
pad_c = head_pt(PAD[0] * DEG, PAD[1], 0.004)
top = [p for p in top if p.z > pad_c.z + 0.012] + [pad_c + Vector((0, 0, 0.012))]
straps.append(ribbon("Crown strap", top, 0.016, 0.0022, M_STRAP, lambda i, p: Vector((1, 0, 0))))
parts += straps

# back pad: a rounded leather diamond where the five straps meet
co, uv, fa = [], [], []
ring = 20
center_p = head_pt(PAD[0] * DEG, PAD[1], 0.0052)
co.append(center_p)
uv.append((0.5, 0.5))
for i in range(ring):
    a = i / ring * math.tau
    dt, dz = 15.0 * math.cos(a), 0.024 * math.sin(a) * (1.0 if math.sin(a) > 0 else 0.85)
    co.append(head_pt((PAD[0] + dt) * DEG, PAD[1] + dz, 0.0052))
    uv.append((0.5 + 0.5 * math.cos(a), 0.5 + 0.5 * math.sin(a)))
fa = [(0, 1 + i, 1 + (i + 1) % ring) for i in range(ring)]
pad = new_obj("Back pad", co, fa, M_STRAP, uv)
outward_normals(pad, None)
s = pad.modifiers.new("t", "SOLIDIFY")
s.thickness, s.offset = 0.0035, -1
apply_mod(pad, s)
bv = pad.modifiers.new("b", "BEVEL")
bv.width, bv.segments = 0.0012, 2
apply_mod(pad, bv)
parts.append(pad)
rivet_back = []

# ---------------------------------------------------------------- join, weight, bind
for ob in parts:
    inside = 0
    for v in ob.data.vertices:
        loc, nrm, idx, dist = HEAD.find_nearest(v.co)
        if loc is not None and (v.co - loc).dot(nrm) < -0.0005:
            inside += 1
    print("PART %-22s tris %6d inside-head verts %d" % (ob.name, sum(len(p.vertices) - 2 for p in ob.data.polygons), inside))
for ob in parts:
    for mat in (M_SHELL, M_STRAP, M_STEEL):
        if mat.name not in [m.name for m in ob.data.materials if m]:
            ob.data.materials.append(mat)
bpy.ops.object.select_all(action="DESELECT")
for ob in parts:
    # make material indices refer to a shared order before joining
    order = {m.name: i for i, m in enumerate(ob.data.materials)}
    ob.select_set(True)
bpy.context.view_layer.objects.active = shell
bpy.ops.object.join()
mask = bpy.context.object
mask.name = "Outfit_face_guard"
mask.data.name = "Outfit_face_guard"
# keep only the three real materials
used = {}
for p in mask.data.polygons:
    used.setdefault(mask.data.materials[p.material_index].name, True)
bm = bmesh.new()
bm.from_mesh(mask.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-7)
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
bm.to_mesh(mask.data)
bm.free()
mask.data.validate()
g = mask.vertex_groups.new(name="head")
g.add(list(range(len(mask.data.vertices))), 1.0, "REPLACE")
mask.parent = rig
arm = mask.modifiers.new("Survivor skin", "ARMATURE")
arm.object = rig
tris = sum(len(p.vertices) - 2 for p in mask.data.polygons)
print("MASK tris %d verts %d materials %s" % (tris, len(mask.data.vertices), [m.name for m in mask.data.materials]))

# ---------------------------------------------------------------- QA numbers: clearance to the skin
min_gap, worst = 1.0, None
inner_hits = 0
for v in mask.data.vertices:
    loc, nrm, idx, dist = HEAD.find_nearest(v.co)
    if loc is not None and dist < min_gap:
        min_gap, worst = dist, v.co.copy()
    if loc is not None and (v.co - loc).dot(nrm) < 0:
        inner_hits += 1
print("MASK min distance to head %.4f at %s, verts inside the head %d" % (min_gap, tuple(round(c, 3) for c in worst), inner_hits))

# ---------------------------------------------------------------- review renders
scene = bpy.context.scene
for o in scene.objects:
    if o.type == "MESH" and o not in head_meshes and o is not mask:
        o.hide_render = True
scene.render.engine = "BLENDER_EEVEE"
scene.render.resolution_x = scene.render.resolution_y = 900
scene.view_settings.view_transform = "AgX"
world = bpy.data.worlds.new("w")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.42, 0.44, 0.46, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.35
for loc, energy, size in (((-1.2, -1.6, 2.6), 210, 1.2), ((1.6, -0.6, 1.9), 70, 1.5), ((0.4, 1.8, 2.2), 160, 1.0)):
    bpy.ops.object.light_add(type="AREA", location=loc)
    L = bpy.context.object
    L.data.energy, L.data.size = energy, size
    L.rotation_euler = (Vector((0, -0.05, 1.70)) - L.location).to_track_quat("-Z", "Y").to_euler()
bpy.ops.object.camera_add()
cam = bpy.context.object
scene.camera = cam
cam.data.lens = 85


def shot(name, direction, dist=0.62, target=(0, -0.05, 1.695), res=900):
    scene.render.resolution_x = scene.render.resolution_y = res
    tgt = Vector(target)
    cam.location = tgt + Vector(direction).normalized() * dist
    cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = str(OUT / (name + ".png"))
    bpy.ops.render.render(write_still=True)


VIEWS = {"front": (0, -1, 0.02), "three_quarter": (0.75, -1, 0.12), "side": (1, -0.02, 0.03),
         "three_quarter_left": (-0.8, -1, -0.05), "back": (0.35, 1, 0.25), "top": (0.2, -0.6, 1.0)}
if "--icon" not in OPTS or "--review" in OPTS:
    for k, d in VIEWS.items():
        shot("mask_" + k, d)
    shot("mask_closeup", (0.35, -1, 0.05), 0.36)

if "--icon" in OPTS:
    for o in head_meshes:
        o.hide_render = True
    scene.render.film_transparent = True
    shot("face_armor", (0.62, -1, 0.16), 0.50, (0.0, -0.08, 1.695), 192)
    scene.render.film_transparent = False
    for o in head_meshes:
        o.hide_render = False

bpy.ops.wm.save_as_mainfile(filepath=str(OUT / "hockey_mask.blend"))
if "--export" in OPTS:
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    mask.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(ROOT / "assets/models/character/hockey_mask.glb"), export_format="GLB",
                              export_animations=False, export_skins=True, use_selection=True,
                              export_image_format="AUTO")
    print("EXPORTED hockey_mask.glb")
