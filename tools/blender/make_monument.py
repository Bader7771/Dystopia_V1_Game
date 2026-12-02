"""Structures of the Abandoned Military Supply Station monument, modelled after the project's Rust-Legacy-era
reference shots (Quonset hangar, gable warehouse, brick chimney on a concrete platform with a ruined brick hut,
red/white lattice towers with a dish, shipping containers, broken concrete walls, chain-link fence, lamp posts,
warning signs, barrels, barriers, sandbags, pallets, rubble). All geometry is original and built from code.

    blender -b -P make_monument.py -- <project root>          (DYS_ONLY=hangar,tower ... to rebuild some)

Textures: Poly Haven CC0 scans in source_assets/textures (corrugated_iron, rusty_metal, rusty_metal_02,
rust_coarse_01, concrete_wall_008, concrete_floor_worn_001, red_brick_03, weathered_planks, hessian_230),
composited here into worn paint / rusted sheet metal.

Conventions: Blender Z up, -Y is the FRONT of every piece (Godot +Z), origin at ground level (centre of footprint).
Objects whose name starts with "COL" are invisible collision-only helpers (stair ramps); the game turns every
other mesh into trimesh collision.
"""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector, Matrix

_here = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(_here, "make_military_items.py")).read().split("# ------------------------------------------------------------------ military crates")[0]
exec(compile(_src, "make_military_helpers", "exec"))

OUT = os.path.join(root, "assets/models/monument")
FRONT = (math.pi / 2, 0, 0)
os.makedirs(OUT, exist_ok=True)
R = np.random.default_rng(42)


# ------------------------------------------------------------------ textures

def worn_on(name, base, rust=0.5, seed=1, n=1024):
    """Like worn_paint, but over an existing texture (array) instead of a flat colour."""
    spots = resize(load_rgb(os.path.join(SRC_T, "rusty_metal_02/rusty_metal_02_diffuse_1k.jpg")), n)
    rustc = resize(load_rgb(os.path.join(SRC_T, "rust_coarse_01/rust_coarse_01_diffuse_1k.jpg")), n)
    lum = spots.mean(axis=2)
    m = np.clip((0.72 - lum) * 3.0, 0, 1) * rust * 1.4
    m += np.clip((fbm(n, n, 5, 3, seed) - (0.72 - rust * 0.45)) * 3.5, 0, 1) * rust
    streak = np.repeat(fbm(n, 16, 3, 3, seed + 2), n // 16, axis=1)[:, :n]
    m += np.clip((streak - 0.55) * 3.0, 0, 1) * rust * 0.8
    m = np.clip(m, 0, 1)[:, :, None]
    out = base * (1 - m) + rustc * m * (0.85 + 0.3 * fbm(n, n, 3, 12, seed + 4))[:, :, None]
    return save_img(name, out)


def chainlink_tex():
    n = 256
    u = np.linspace(0, 1, n, endpoint=False)[None, :]
    v = np.linspace(0, 1, n, endpoint=False)[:, None]
    k = 8.0
    a = np.abs(((u + v) * k) % 1.0 - 0.5)
    b = np.abs(((u - v) * k) % 1.0 - 0.5)
    wire = np.clip((np.maximum(a, b) - 0.43) * 30.0, 0, 1)
    rgba = np.zeros((n, n, 4), dtype=np.float32)
    tone = 0.3 + 0.25 * fbm(n, n, 3, 6, 9)
    rgba[:, :, 0] = tone * 1.25; rgba[:, :, 1] = tone * 0.95; rgba[:, :, 2] = tone * 0.75
    rgba[:, :, 3] = wire
    img = bpy.data.images.new("chainlink", n, n, alpha=True)
    img.pixels.foreach_set(rgba.ravel())
    path = os.path.join(GEN, "chainlink.png")
    img.filepath_raw = path; img.file_format = 'PNG'; img.save()
    return path


corr = resize(load_rgb(os.path.join(SRC_T, "corrugated_iron/corrugated_iron_diffuse_1k.jpg")), 1024)
T = {
    "corr_rust": worn_on("corr_rust", corr * 0.9, 0.62, 21),
    "corr_dark": worn_on("corr_dark", corr * 0.55, 0.75, 22),
    "ctr_red": worn_paint("ctr_red", (0.5, 0.15, 0.1), 0.35, 31),
    "ctr_white": worn_paint("ctr_white", (0.66, 0.66, 0.62), 0.4, 32),
    "ctr_olive": worn_paint("ctr_olive", (0.3, 0.33, 0.21), 0.35, 33),
    "tw_red": worn_paint("tw_red", (0.55, 0.12, 0.1), 0.3, 34),
    "tw_white": worn_paint("tw_white", (0.75, 0.75, 0.72), 0.3, 35),
    "yellow": worn_paint("yellow_paint", (0.8, 0.6, 0.08), 0.3, 36),
    "chain": chainlink_tex(),
}


def mon_materials():
    M = mil_materials()
    M["corr"] = mat_img("corr", T["corr_rust"], 0.7, 0.45, "corrugated_iron")
    M["corr_dark"] = mat_img("corr_dark", T["corr_dark"], 0.75, 0.4, "corrugated_iron")
    M["concrete"] = pbr("concrete", "concrete_wall_008", (0.8, 0.8, 0.78, 1), scale=1.0)
    M["floor"] = pbr("floor", "concrete_floor_worn_001", (0.75, 0.74, 0.7, 1), scale=1.0)
    M["brick"] = pbr("brick", "red_brick_03", (0.82, 0.78, 0.74, 1), scale=1.0)
    M["steel_r"] = pbr("steel_r", "rusty_metal", (0.8, 0.75, 0.7, 1), scale=1.0, metallic=0.45)
    M["planks"] = pbr("planks", "weathered_planks", (0.8, 0.78, 0.74, 1), scale=1.0)
    M["plate"] = pbr("plate", "rusty_metal_02", (0.95, 0.95, 0.92, 1), scale=1.0, metallic=0.2)
    M["sandbag"] = pbr("sandbag", "hessian_230", (0.62, 0.58, 0.45, 1), scale=2.0)
    for k in ("ctr_red", "ctr_white", "ctr_olive", "tw_red", "tw_white", "yellow"):
        M[k] = mat_img(k, T[k], 0.72, 0.35, "rusty_metal")
    ch = img_mat("chain", T["chain"], rough=0.6, metallic=0.6)
    nt = ch.node_tree
    tex = [n for n in nt.nodes if n.type == 'TEX_IMAGE'][0]
    rnd = nt.nodes.new("ShaderNodeMath"); rnd.operation = 'ROUND'      # glTF exporter -> alphaMode MASK
    nt.links.new(tex.outputs["Alpha"], rnd.inputs[0])
    nt.links.new(rnd.outputs[0], nt.nodes["Principled BSDF"].inputs["Alpha"])
    ch.use_backface_culling = False
    M["chain"] = ch
    M["black"] = flat("black_paint", (0.03, 0.03, 0.03), 0.8)
    M["sign_red"] = flat("sign_red", (0.5, 0.05, 0.04), 0.7)
    M["glass"] = flat("LampGlass", (0.75, 0.72, 0.6), 0.2, emit=(0.0, 0.0, 0.0))
    return M


def fresh_mon():
    reset()
    return mon_materials()


# ------------------------------------------------------------------ geometry helpers

def apply_all(ob):
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def box(name, lo, hi, mat, uv=0.45, bevel=0.0):
    return finish(cube(name, lo, hi), mat, bevel=bevel, uv=uv)


def prism_xz(name, pts_xz, y0, y1):
    """Extrude an (x, z) outline between y0 and y1."""
    bm = bmesh.new()
    a = [bm.verts.new((x, y0, z)) for (x, z) in pts_xz]
    b = [bm.verts.new((x, y1, z)) for (x, z) in pts_xz]
    bm.faces.new(a); bm.faces.new(list(reversed(b)))
    n = len(pts_xz)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((a[i], b[i], b[j], a[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    return ob


def rod(name, p0, p1, r, mat, verts=6):
    """Cylinder between two points (any direction)."""
    p0 = Vector(p0); p1 = Vector(p1)
    d = p1 - p0
    L = d.length
    z = d.normalized()
    x = z.cross(Vector((0, 0, 1)) if abs(z.z) < 0.95 else Vector((1, 0, 0))).normalized()
    y = z.cross(x)
    bm = bmesh.new()
    ra, rb = [], []
    for i in range(verts):
        a = i / verts * math.tau
        o = x * math.cos(a) * r + y * math.sin(a) * r
        ra.append(bm.verts.new(p0 + o)); rb.append(bm.verts.new(p1 + o))
    bm.faces.new(list(reversed(ra))); bm.faces.new(rb)
    for i in range(verts):
        j = (i + 1) % verts
        bm.faces.new((ra[i], ra[j], rb[j], rb[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    if not me.uv_layers:
        me.uv_layers.new()
    uv = me.uv_layers.active.data
    for p in me.polygons:
        for li in p.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            uv[li].uv = ((co - p0).dot(z) * 0.5, (co - p0).dot(x) * 2.0 + (co - p0).dot(y) * 2.0)
    me.materials.append(mat)
    return ob


def grid_surface(name, fn, nu, nv, uvfn, skip=None, mat=None, thick=0.0):
    """Surface from fn(i/nu, j/nv) -> Vector, optional holes (skip(i, j) -> True), custom UVs, solidified."""
    bm = bmesh.new()
    vs = [[bm.verts.new(fn(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
    bm.verts.ensure_lookup_table()
    uvl = bm.loops.layers.uv.new()
    for i in range(nu):
        for j in range(nv):
            if skip and skip(i, j):
                continue
            f = bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
            for lp, (a, b) in zip(f.loops, ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))):
                lp[uvl].uv = uvfn(a / nu, b / nv)
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    if thick > 0:
        md = ob.modifiers.new("solid", 'SOLIDIFY'); md.thickness = thick; md.offset = 0.0
        for o in bpy.context.scene.objects:
            o.select_set(o == ob)
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier="solid")
    if mat:
        me.materials.append(mat)
    return ob


def solidify(ob, t):
    md = ob.modifiers.new("solid", 'SOLIDIFY'); md.thickness = t; md.offset = 0.0
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier="solid")
    return ob


def ring_tube(name, center, radius, r, mat, verts=8, segs=40):
    pts = [Vector(center) + Vector((math.cos(a) * radius, math.sin(a) * radius, 0)) for a in np.linspace(0, math.tau, segs + 1)]
    out = []
    for k in range(segs):
        out.append(rod(name, pts[k], pts[k + 1], r, mat, verts))
    return join_all(out, name)


def railing(pts, h, mat, post_step=1.6, r=0.028):
    obs = []
    for a, b in zip(pts[:-1], pts[1:]):
        a = Vector(a); b = Vector(b)
        n = max(1, int((b - a).length / post_step))
        for k in range(n + 1):
            p = a.lerp(b, k / n)
            obs.append(rod("post", p, p + Vector((0, 0, h)), r, mat))
        obs.append(rod("rail", a + Vector((0, 0, h)), b + Vector((0, 0, h)), r, mat))
        obs.append(rod("rail", a + Vector((0, 0, h * 0.5)), b + Vector((0, 0, h * 0.5)), r * 0.8, mat))
    return obs


def chunk(name, size, loc, mat, seed):
    ob = rock_blob(size, False, seed, mat, name)
    ob.location = loc
    ob.rotation_euler = tuple(R.uniform(0, math.tau, 3))
    return ob


def export_glb(path, alpha=False):
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=False, export_yup=True,
                              export_image_format='AUTO' if alpha else 'JPEG', export_jpeg_quality=86, export_apply=True)
    print("EXPORT", path)


# ------------------------------------------------------------------ Quonset hangar (ref: ClosedHangar)

def build_hangar(M):
    RAD, L = 6.0, 18.0
    def arch(u, v, rad=RAD):
        a = u * math.pi
        return Vector((math.cos(a) * rad, -L / 2 + v * L, 0.42 + math.sin(a) * rad))
    holes = {(17, 7), (18, 7), (17, 8), (18, 8), (19, 8), (9, 3), (10, 3), (22, 10)}
    shell = grid_surface("shell", arch, 28, 12, lambda u, v: (v * L * 0.5, u * math.pi * RAD * 0.5),
                         skip=lambda i, j: (i, j) in holes, mat=M["corr"], thick=0.06)
    obs = [shell]
    for y in (-L / 2, -L / 4, 0.0, L / 4, L / 2):   # arch ribs
        pts = [Vector((math.cos(a) * (RAD + 0.07), y, 0.42 + math.sin(a) * (RAD + 0.07))) for a in np.linspace(0, math.pi, 25)]
        heavy = abs(y) > L / 2 - 0.01
        for k in range(24):
            obs.append(rod("rib", pts[k], pts[k + 1], 0.16 if heavy else 0.07, M["steel_r"], 6 if heavy else 5))
        if heavy:                                     # lattice lacing on the end frames (ref: trussed front arch)
            inner = [Vector((math.cos(a) * (RAD - 0.32), y, 0.42 + math.sin(a) * (RAD - 0.32))) for a in np.linspace(0, math.pi, 25)]
            for k in range(24):
                obs.append(rod("lace", inner[k], inner[k + 1], 0.06, M["steel_r"], 5))
                obs.append(rod("lace", pts[k], inner[k + 1], 0.035, M["steel_r"], 4))
    # end walls from vertical strips: the front (-Y) has the big door opening, the back a man door
    for y, door in ((-L / 2 + 0.05, (-2.7, 2.7, 4.3)), (L / 2 - 0.05, (2.0, 3.1, 2.3))):
        strips = []
        xs = np.linspace(-RAD, RAD, 25)
        for x0, x1 in zip(xs[:-1], xs[1:]):
            xm = (x0 + x1) / 2
            top0 = 0.42 + math.sqrt(max(0.0, RAD ** 2 - x0 ** 2)); top1 = 0.42 + math.sqrt(max(0.0, RAD ** 2 - x1 ** 2))
            z0 = door[2] if door[0] <= xm <= door[1] else 0.12
            bm = bmesh.new()
            vv = [bm.verts.new(p) for p in ((x0, y, z0), (x1, y, z0), (x1, y, top1), (x0, y, top0))]
            bm.faces.new(vv)
            me = bpy.data.meshes.new("strip"); bm.to_mesh(me); bm.free()
            ob = bpy.data.objects.new("strip", me); bpy.context.scene.collection.objects.link(ob)
            strips.append(ob)
        wall = join_all(strips, "endwall")
        solidify(wall, 0.05)
        finish(wall, M["corr"], uv=0.5)
        obs.append(wall)
        # door frame
        obs.append(box("jamb", (door[0] - 0.12, y - 0.1, 0.12), (door[0], y + 0.1, door[2]), M["steel_r"], 1.0))
        obs.append(box("jamb", (door[1], y - 0.1, 0.12), (door[1] + 0.12, y + 0.1, door[2]), M["steel_r"], 1.0))
        obs.append(box("head", (door[0] - 0.12, y - 0.1, door[2]), (door[1] + 0.12, y + 0.1, door[2] + 0.16), M["steel_r"], 1.0))
    obs.append(box("slab", (-RAD - 0.35, -L / 2 - 0.45, -0.6), (RAD + 0.35, L / 2 + 0.3, 0.12), M["floor"], 0.3))
    for s in (-1, 1):                                  # concrete curbs at the arch feet
        obs.append(box("curb", (min(s * (RAD - 0.25), s * (RAD + 0.3)), -L / 2, 0.12), (max(s * (RAD - 0.25), s * (RAD + 0.3)), L / 2, 0.5), M["concrete"], 0.5, 0.03))
    # shelving racks along the left side (ref: storage hangar)
    for y0 in (-5.5, 1.5):
        for x in (-4.9, -4.0):
            for y in (y0, y0 + 3.6):
                obs.append(box("upright", (x - 0.04, y - 0.04, 0.12), (x + 0.04, y + 0.04, 2.6), M["steel_r"], 1.0))
        for z in (0.5, 1.4, 2.3):
            obs.append(box("shelf", (-5.0, y0 - 0.05, z), (-3.9, y0 + 3.65, z + 0.05), M["planks"], 0.6))
    # a torn roof panel lying by the door
    sheet = grid_surface("loose", lambda u, v: Vector((3.6 + u * 1.2, -L / 2 - 2.6 + v * 2.8, 0.05 + 0.25 * math.sin(v * 2.4) * u)), 4, 6,
                         lambda u, v: (u * 0.6, v * 1.4), mat=M["corr"], thick=0.03)
    obs.append(sheet)
    join_all(obs, "Hangar")


# ------------------------------------------------------------------ gable warehouse (ref: WareHouse)

def build_warehouse(M):
    W, L, H, RIDGE, T = 6.0, 8.0, 5.0, 7.6, 0.3     # half width (x), half length (y), eave, ridge, wall thickness
    obs = []
    C, P = M["concrete"], M["floor"]
    obs.append(box("slab", (-W - 0.2, -L - 0.2, -0.7), (W + 0.2, L + 0.2, 0.12), P, 0.3))
    # front gable (-Y): off-centre loading door like the reference
    d0, d1, dh = -1.6, 3.4, 4.2
    y0, y1 = -L, -L + T
    obs += [box("fw", (-W, y0, 0.12), (d0, y1, H), C), box("fw", (d1, y0, 0.12), (W, y1, H), C), box("fw", (d0, y0, dh), (d1, y1, H), C)]
    obs += [box("plinth", (-W - 0.04, y0 - 0.04, 0.12), (d0, y0 + 0.02, 0.8), P), box("plinth", (d1, y0 - 0.04, 0.12), (W + 0.04, y0 + 0.02, 0.8), P)]
    # back gable: solid
    obs.append(box("bw", (-W, L - T, 0.12), (W, L, H), C))
    obs.append(box("plinth", (-W - 0.04, L - 0.02, 0.12), (W + 0.04, L + 0.04, 0.8), P))
    for y in (y0, L - T):
        g = prism_xz("gable", [(-W, H), (W, H), (0, RIDGE)], y, y + T); obs.append(finish(g, C, uv=0.45))
    # left side (-X): clerestory window band; right side (+X) plain with a man door
    wz0, wz1 = 3.0, 4.2
    win = [(-6.6, -4.2), (-3.0, -0.6), (0.6, 3.0), (4.2, 6.6)]
    obs.append(box("lw", (-W, -L + T, 0.12), (-W + T, L - T, wz0), C))
    obs.append(box("lw", (-W, -L + T, wz1), (-W + T, L - T, H), C))
    edges = [-L + T] + [v for w in win for v in w] + [L - T]
    for a, b in zip(edges[0::2], edges[1::2]):
        obs.append(box("pier", (-W, a, wz0), (-W + T, b, wz1), C))
    for a, b in win:                                   # steel window frames, some panes broken out
        for k in range(7):
            yy = a + (b - a) * k / 6
            obs.append(box("mull", (-W + 0.05, yy - 0.025, wz0), (-W + 0.11, yy + 0.025, wz1), M["steel_dark"], 2.0))
        obs.append(box("tran", (-W + 0.05, a, (wz0 + wz1) / 2 - 0.025), (-W + 0.11, b, (wz0 + wz1) / 2 + 0.025), M["steel_dark"], 2.0))
    obs.append(box("plinth", (-W - 0.04, -L, 0.12), (-W + 0.02, L, 0.8), P))
    md0, md1 = -2.0, -0.9
    obs += [box("rw", (W - T, -L + T, 0.12), (W, md0, H), C), box("rw", (W - T, md1, 0.12), (W, L - T, H), C), box("rw", (W - T, md0, 2.2), (W, md1, H), C)]
    obs += [box("plinth", (W - 0.02, -L, 0.12), (W + 0.04, md0, 0.8), P), box("plinth", (W - 0.02, md1, 0.12), (W + 0.04, L, 0.8), P)]
    # roof: corrugation running down the slope, a few panels rusted through
    def slope(side):
        def f(u, v):
            x = side * (W + 0.4) * (1 - u)
            return Vector((x, -L - 0.35 + v * (2 * L + 0.7), H + (RIDGE - H) * u + 0.02 - 0.4 * (1 - u) * 0.15))
        return f
    holes = {(1, 9), (2, 9), (1, 10), (2, 10), (3, 10)}
    for side in (-1, 1):
        obs.append(grid_surface("roof", slope(side), 4, 16, lambda u, v: (v * (2 * L) * 0.5, u * W * 0.6),
                                skip=(lambda i, j: (i, j) in holes) if side > 0 else None, mat=M["corr_dark"], thick=0.05))
    obs.append(rod("ridgecap", (0, -L - 0.35, RIDGE + 0.06), (0, L + 0.35, RIDGE + 0.06), 0.09, M["steel_r"], 6))
    for side in (-1, 1):                               # gutters
        obs.append(rod("gutter", (side * (W + 0.45), -L - 0.3, H - 0.1), (side * (W + 0.45), L + 0.3, H - 0.1), 0.07, M["steel_r"], 8))
    obs.append(rod("downpipe", (-W - 0.45, -L - 0.25, H - 0.1), (-W - 0.45, -L - 0.25, 0.3), 0.06, M["steel_r"], 8))
    # roof trusses inside
    for y in (-L / 2, 0.0, L / 2):
        obs.append(rod("tie", (-W + T, y, H - 0.05), (W - T, y, H - 0.05), 0.07, M["steel_dark"], 5))
        obs.append(rod("raft", (-W + T, y, H - 0.05), (0, y, RIDGE - 0.15), 0.07, M["steel_dark"], 5))
        obs.append(rod("raft", (W - T, y, H - 0.05), (0, y, RIDGE - 0.15), 0.07, M["steel_dark"], 5))
        obs.append(rod("king", (0, y, H - 0.05), (0, y, RIDGE - 0.15), 0.05, M["steel_dark"], 5))
    # sliding door, half open, on its rail (ref)
    obs.append(box("rail", (-5.0, y0 - 0.22, dh + 0.15), (d1 + 0.4, y0 - 0.1, dh + 0.3), M["steel_r"], 1.0))
    door = box("door", (-4.0, y0 - 0.2, 0.15), (-0.6, y0 - 0.14, dh + 0.12), M["plate"], 0.35)
    obs.append(door)
    for z in (0.9, 2.2, 3.5):
        obs.append(box("doorrib", (-4.0, y0 - 0.24, z), (-0.6, y0 - 0.2, z + 0.08), M["steel_r"], 1.0))
    join_all(obs, "Warehouse")


# ------------------------------------------------------------------ chimney platform + ruined hut (ref: Komin)

def build_chimney(M):
    obs = []
    PX, PY, PH = 7.0, 4.5, 1.4
    obs.append(box("platform", (-PX, -PY, -1.6), (PX, PY, PH - 0.12), M["concrete"], 0.4, 0.04))
    obs.append(box("deck", (-PX - 0.05, -PY - 0.05, PH - 0.12), (PX + 0.05, PY + 0.05, PH), M["floor"], 0.35))
    cx, cy = -3.0, 0.4
    H0, H1, R0, R1 = PH, 26.0, 2.05, 1.25
    N = 32
    def stack(u, v, inner=False):
        a = u * math.tau
        r = R0 + (R1 - R0) * v
        if inner:
            r -= 0.35
        return Vector((cx + math.cos(a) * r, cy + math.sin(a) * r, H0 + (H1 - H0) * v))
    obs.append(grid_surface("stack", stack, N, 12, lambda u, v: (u * math.tau * R0 * 0.5, v * (H1 - H0) * 0.5), mat=M["brick"]))
    inner = grid_surface("stack_in", lambda u, v: stack(1 - u, v, True), N, 3, lambda u, v: (u * 8.0, v * 6.0), mat=M["black"])
    obs.append(inner)
    top = grid_surface("lip", lambda u, v: Vector((cx + math.cos(u * math.tau) * (R1 - 0.35 * v), cy + math.sin(u * math.tau) * (R1 - 0.35 * v), H1)), N, 1,
                       lambda u, v: (u * 6, v), mat=M["brick"])
    obs.append(top)
    for z in (H0 + 1.2, H0 + 2.4, H0 + 4.5, H0 + 7.5, H0 + 11.0, H0 + 15.0, H0 + 19.5, H1 - 0.6):   # steel bands
        r = R0 + (R1 - R0) * (z - H0) / (H1 - H0) + 0.04
        obs.append(ring_tube("band", (cx, cy, z), r, 0.06, M["steel_dark"], 5, 36))
    # gallery ring at 11 m with railing
    gz = H0 + 9.6
    rg = R0 + (R1 - R0) * (gz - H0) / (H1 - H0)
    deck = grid_surface("gallery", lambda u, v: Vector((cx + math.cos(u * math.tau) * (rg + v * 0.9), cy + math.sin(u * math.tau) * (rg + v * 0.9), gz)), 32, 1,
                        lambda u, v: (u * 12, v), mat=M["steel_r"], thick=0.05)
    obs.append(deck)
    obs.append(ring_tube("grail", (cx, cy, gz + 1.0), rg + 0.88, 0.03, M["steel_r"], 5, 36))
    obs.append(ring_tube("grail", (cx, cy, gz + 0.5), rg + 0.88, 0.025, M["steel_r"], 5, 36))
    for k in range(16):
        a = k / 16 * math.tau
        p = Vector((cx + math.cos(a) * (rg + 0.88), cy + math.sin(a) * (rg + 0.88), gz))
        obs.append(rod("gpost", p, p + Vector((0, 0, 1.0)), 0.025, M["steel_r"]))
    for k in range(8):                                  # gallery brackets
        a = (k + 0.5) / 8 * math.tau
        p0 = Vector((cx + math.cos(a) * (rg + 0.05), cy + math.sin(a) * (rg + 0.05), gz - 1.2))
        p1 = Vector((cx + math.cos(a) * (rg + 0.85), cy + math.sin(a) * (rg + 0.85), gz))
        obs.append(rod("brk", p0, p1, 0.04, M["steel_r"]))
    for k in range(4):                                  # raking struts from the deck (ref)
        a = math.radians(45 + 90 * k)
        p0 = Vector((cx + math.cos(a) * 3.9, cy + math.sin(a) * 3.6, PH))
        r6 = R0 + (R1 - R0) * 5.5 / (H1 - H0)
        p1 = Vector((cx + math.cos(a) * r6, cy + math.sin(a) * r6, H0 + 5.5))
        obs.append(rod("strut", p0, p1, 0.09, M["planks"], 6))
    for k in range(int(gz - H0 - 0.3) * 3):            # ladder up to the gallery
        z = H0 + 0.3 + k / 3
        p = Vector((cx + R0 + 0.12 - (R0 - R1) * (z - H0) / (H1 - H0), cy, z))
        obs.append(rod("rung", p + Vector((0, -0.25, 0)), p + Vector((0, 0.25, 0)), 0.018, M["steel_r"], 4))
    for s in (-1, 1):
        a = Vector((cx + R0 + 0.12, cy + s * 0.25, H0)); b = Vector((cx + rg + 0.05, cy + s * 0.25, gz + 1.0))
        obs.append(rod("lrail", a, b, 0.025, M["steel_r"]))
    # ruined brick hut
    hx0, hx1, hy0, hy1, hh = 0.6, 6.6, -3.6, 3.2, PH + 3.2
    t = 0.3
    B = M["brick"]
    obs += [box("hw", (hx0, hy1 - t, PH), (hx1, hy1, hh), B, 0.5), box("hw", (hx0, hy0, PH), (hx0 + t, hy1, hh), B, 0.5)]
    obs += [box("hw", (hx1 - t, hy0, PH), (hx1, -0.2, hh), B, 0.5), box("hw", (hx1 - t, 1.0, PH), (hx1, hy1, hh), B, 0.5),
            box("hw", (hx1 - t, -0.2, PH), (hx1, 1.0, PH + 1.0), B, 0.5), box("hw", (hx1 - t, -0.2, PH + 2.2), (hx1, 1.0, hh), B, 0.5)]
    # front wall: door + window
    obs += [box("hf", (hx0, hy0, PH), (2.2, hy0 + t, hh), B, 0.5), box("hf", (3.4, hy0, PH), (4.5, hy0 + t, hh), B, 0.5),
            box("hf", (5.7, hy0, PH), (hx1, hy0 + t, hh), B, 0.5), box("hf", (2.2, hy0, PH + 2.2), (3.4, hy0 + t, hh), B, 0.5),
            box("hf", (4.5, hy0, PH), (5.7, hy0 + t, PH + 1.0), B, 0.5), box("hf", (4.5, hy0, PH + 2.2), (5.7, hy0 + t, hh), B, 0.5)]
    # broken wall top (ragged bricks) on the right
    for k in range(6):
        obs.append(box("rag", (hx1 - t, hy0 + 0.6 * k, hh), (hx1, hy0 + 0.6 * k + 0.35, hh + 0.15 + 0.1 * (k % 3)), B, 0.5))
    # collapsed roof: beams, a few corrugated sheets, one fallen in
    for k, y in enumerate((-2.8, -1.2, 0.4, 2.0)):
        if k == 2:
            obs.append(rod("beam", (hx0 + 0.2, y, hh + 0.05), (hx1 - 1.0, y + 0.8, PH + 0.15), 0.08, M["steel_r"], 6))
        else:
            obs.append(rod("beam", (hx0, y, hh + 0.05), (hx1, y + 0.1, hh + 0.35), 0.08, M["steel_r"], 6))
    for (ya, yb, tilt) in ((-3.5, -1.6, 0.06), (0.9, 3.1, -0.04)):
        obs.append(grid_surface("hroof", lambda u, v, ya=ya, yb=yb, tilt=tilt: Vector((hx0 - 0.1 + u * (hx1 - hx0 + 0.2), ya + v * (yb - ya), hh + 0.12 + u * 0.3 + v * tilt)), 3, 2,
                                lambda u, v: (u * 3.0, v * 1.0), mat=M["corr"], thick=0.03))
    obs.append(grid_surface("fallen", lambda u, v: Vector((2.0 + u * 2.4, -1.0 + v * 1.6, PH + 0.1 + u * 1.6)), 3, 2, lambda u, v: (u * 1.2, v * 0.8), mat=M["corr"], thick=0.03))
    # pipe from the chimney to the hut, small concrete block (ref)
    obs.append(rod("pipe", (cx + R0 - 0.1, cy - 1.0, PH + 0.7), (hx0, cy - 1.0, PH + 0.7), 0.24, M["steel_r"], 12))
    obs.append(box("block", (-0.4, -3.2, PH), (0.4, -2.4, PH + 0.6), M["concrete"], 0.8))
    # stairs to the deck on the front (-Y) and railing around the open edges
    sx0, sx1 = -1.5, -0.3
    steps = 7
    for k in range(steps):
        y = -PY - 2.2 + k * 2.2 / steps
        z = PH * (k + 1) / steps
        obs.append(box("tread", (sx0, y, z - 0.05), (sx1, y + 2.2 / steps + 0.03, z), M["steel_r"], 1.0))
    for x in (sx0 - 0.04, sx1 + 0.04):
        obs.append(rod("stringer", (x, -PY - 2.3, 0.0), (x, -PY, PH), 0.05, M["steel_r"], 5))
        obs.append(rod("handrail", (x, -PY - 2.3, 0.95), (x, -PY, PH + 0.95), 0.025, M["steel_r"], 5))
        obs.append(rod("hpost", (x, -PY - 2.2, 0.0), (x, -PY - 2.2, 0.95), 0.025, M["steel_r"], 5))
    ramp = prism("COLStairs", [(-PY - 2.25, 0.0), (-PY + 0.05, 0.0), (-PY + 0.05, PH + 0.02)], sx0 - 0.05, sx1 + 0.05)
    obs_ramp = ramp
    edge = [(-PX + 0.05, -PY + 0.05, PH), (sx0 - 0.1, -PY + 0.05, PH)]
    obs += railing(edge, 1.0, M["steel_r"])
    obs += railing([(sx1 + 0.1, -PY + 0.05, PH), (hx0 - 0.1, -PY + 0.05, PH)], 1.0, M["steel_r"])
    obs += railing([(-PX + 0.05, -PY + 0.05, PH), (-PX + 0.05, PY - 0.05, PH), (hx0 - 0.1, PY - 0.05, PH)], 1.0, M["steel_r"])
    join_all(obs, "Chimney")


# ------------------------------------------------------------------ lattice towers (ref: Poles)

def lattice(M, h, b0, b1, seg=2.0):
    obs = []
    levels = int(h / seg)
    def corner(sx, sy, z):
        b = b0 + (b1 - b0) * z / h
        return Vector((sx * b, sy * b, z))
    cs = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    for k in range(levels):
        z0, z1 = k * seg, (k + 1) * seg
        mat = M["tw_red"] if k % 2 == 0 else M["tw_white"]
        for (sx, sy) in cs:
            obs.append(rod("leg", corner(sx, sy, z0), corner(sx, sy, z1), 0.07, mat, 6))
        for i in range(4):
            a, b = cs[i], cs[(i + 1) % 4]
            obs.append(rod("hb", corner(*a, z1), corner(*b, z1), 0.035, M["tw_white"] if k % 2 else M["tw_red"], 5))
            obs.append(rod("xb", corner(*a, z0), corner(*b, z1), 0.022, M["tw_white"], 4))
            obs.append(rod("xb", corner(*b, z0), corner(*a, z1), 0.022, M["tw_white"], 4))
    for (sx, sy) in cs:                                  # footings
        p = corner(sx, sy, 0)
        obs.append(box("foot", (p.x - 0.25, p.y - 0.25, -0.5), (p.x + 0.25, p.y + 0.25, 0.25), M["concrete"], 1.0))
    return obs


def build_tower_dish(M):
    h = 14.0
    obs = lattice(M, h, 1.3, 0.55)
    obs.append(box("cap", (-0.75, -0.75, h), (0.75, 0.75, h + 0.08), M["steel_r"], 1.0))
    obs += railing([(-0.75, -0.75, h), (0.75, -0.75, h), (0.75, 0.75, h), (-0.75, 0.75, h), (-0.75, -0.75, h)], 0.9, M["steel_r"], 0.75, 0.02)
    # parabolic dish facing -Y, tilted up a little
    dr, depth = 1.35, 0.42
    def dish(u, v):
        r = u * dr
        a = v * math.tau
        x, z = math.cos(a) * r, math.sin(a) * r
        return Vector((x, -depth * (r / dr) ** 2, z))
    d = grid_surface("dish", dish, 6, 24, lambda u, v: (u * 2, v * 6), mat=M["tw_white"], thick=0.04)
    feed = rod("feed", (0, 0, 0), (0, -0.95, 0), 0.03, M["steel_r"]); horn = rod("horn", (0, -0.95, 0), (0, -1.05, 0), 0.08, M["steel_r"])
    mount = rod("mount", (0, 0.05, 0), (0, 0.5, 0), 0.08, M["steel_r"])
    dob = join_all([d, feed, horn, mount], "dishasm")
    dob.rotation_euler = (math.radians(12), 0, math.radians(20)); dob.location = (0.3, -0.9, h - 1.6)
    apply_all(dob)
    obs.append(dob)
    obs.append(rod("mast", (0.4, 0.4, h), (0.4, 0.4, h + 3.0), 0.035, M["steel_r"], 5))
    join_all(obs, "TowerDish")


def build_pylon(M):
    h = 18.0
    obs = lattice(M, h, 1.4, 0.5)
    for z, span in ((h - 3.2, 2.4), (h - 1.6, 2.0), (h, 1.6)):
        obs.append(rod("arm", (-span, 0, z), (span, 0, z), 0.05, M["steel_r"], 5))
        for s in (-1, 1):
            obs.append(rod("armbrace", (s * 0.55, 0, z - 0.8), (s * span, 0, z), 0.03, M["steel_r"], 4))
            obs.append(rod("insul", (s * span, 0, z), (s * span, 0, z - 0.45), 0.05, M["glass"], 6))
    obs.append(rod("top", (0, 0, h), (0, 0, h + 1.8), 0.05, M["tw_white"], 5))
    join_all(obs, "Pylon")


# ------------------------------------------------------------------ shipping container (ref: FactoryArea)

def build_container(M, paint, open_door=False):
    L, W, H = 6.06, 2.44, 2.59
    P = M[paint]
    obs = []
    hl, hw = L / 2, W / 2
    for sx in (-1, 1):                                   # corner posts
        for sy in (-1, 1):
            x0, x1 = sorted((sx * hw, sx * (hw - 0.16))); y0, y1 = sorted((sy * hl, sy * (hl - 0.16)))
            obs.append(box("post", (x0, y0, 0), (x1, y1, H), P, 0.8))
    for z0, z1 in ((0.0, 0.16), (H - 0.13, H)):          # rails
        for sx in (-1, 1):
            x0, x1 = sorted((sx * hw, sx * (hw - 0.16)))
            obs.append(box("rail", (x0, -hl, z0), (x1, hl, z1), P, 0.8))
        for sy in (-1, 1):
            y0, y1 = sorted((sy * hl, sy * (hl - 0.16)))
            obs.append(box("rail", (-hw, y0, z0), (hw, y1, z1), P, 0.8))
    def corrugated(name, axis_len, along, fixed, inward, z0, z1, pitch=0.28):
        n = int(axis_len / pitch)
        pp = axis_len / n
        pts = []
        for i in range(n):
            t = -axis_len / 2 + i * pp
            pts += [(t, 0.0), (t + pp * 0.25, inward * 0.035), (t + pp * 0.75, inward * 0.035)]
        pts.append((axis_len / 2, 0.0))
        bm = bmesh.new()
        col = []
        for (t, off) in pts:
            if along == "y":
                a = bm.verts.new((fixed + off, t, z0)); b = bm.verts.new((fixed + off, t, z1))
            else:
                a = bm.verts.new((t, fixed + off, z0)); b = bm.verts.new((t, fixed + off, z1))
            col.append((a, b))
        for (a0, b0), (a1, b1) in zip(col[:-1], col[1:]):
            bm.faces.new((a0, a1, b1, b0))
        me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
        ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
        solidify(ob, 0.02)
        return finish(ob, P, uv=0.8)
    for sx in (-1, 1):
        obs.append(corrugated("side", L - 0.32, "y", sx * (hw - 0.06), -sx, 0.16, H - 0.13))
    obs.append(corrugated("end", W - 0.32, "x", hl - 0.06, -1, 0.16, H - 0.13))
    obs.append(box("roof", (-hw + 0.1, -hl + 0.1, H - 0.06), (hw - 0.1, hl - 0.1, H - 0.02), P, 0.8))
    obs.append(box("floor", (-hw + 0.1, -hl + 0.1, 0.1), (hw - 0.1, hl - 0.1, 0.17), M["planks"], 0.6))
    # doors (front, -Y)
    doors = []
    for s in (-1, 1):
        parts = []
        dw = W / 2 - 0.16
        parts.append(box("leaf", (0, -0.04, 0.16), (dw, 0.0, H - 0.13), P, 0.8))
        for z in (0.6, 1.3, 2.0):
            parts.append(box("press", (0.08, -0.07, z - 0.12), (dw - 0.08, -0.04, z + 0.12), P, 0.8))
        for xr in (dw * 0.3, dw * 0.7):
            parts.append(rod("lockrod", (xr, -0.11, 0.2), (xr, -0.11, H - 0.17), 0.022, M["steel_r"], 6))
            parts.append(box("handle", (xr - 0.02, -0.16, 1.0), (xr + 0.02, -0.09, 1.3), M["steel_r"], 2.0))
        d = join_all(parts, "door")
        apply_all(d)                  # origin back on the hinge line (join keeps the first part's centre as origin)
        if s > 0:                     # right leaf: mirrored, hinged on the right post
            d.scale.x = -1
        d.rotation_euler.z = (math.radians(-105) if s < 0 else math.radians(32)) if open_door else 0.0
        d.location = ((hw - 0.16) * s, -hl + 0.02, 0)
        apply_all(d)
        doors.append(d)
    obs += doors
    obs.append(stencil("MSKU 204 7731", 0.14, (-0.6, -hl - 0.12, 2.25), FRONT, M["stencil_white"]))
    join_all(obs, "Container")


# ------------------------------------------------------------------ broken concrete walls (ref: DestroyedWall)

def wall_piece(M, outline, x_cap0, x_cap1, cap_z, rebar_pts, name):
    obs = []
    w = prism_xz("wall", outline, -0.2, 0.2); obs.append(finish(w, M["concrete"], uv=0.4, bevel=0.02))
    cap = prism_xz("cap", [(x_cap0, cap_z), (x_cap1, cap_z), (x_cap1, cap_z + 0.26), (x_cap0, cap_z + 0.26)], -0.34, 0.34)
    obs.append(finish(cap, M["concrete"], uv=0.4, bevel=0.03))
    cham = prism_xz("cham", [(x_cap0, cap_z - 0.25), (x_cap1, cap_z - 0.25), (x_cap1, cap_z), (x_cap0, cap_z)], 0.2, 0.34)
    obs.append(finish(cham, M["concrete"], uv=0.4))
    for (x, z) in rebar_pts:
        obs.append(rod("rebar", (x, R.uniform(-0.12, 0.12), z), (x + R.uniform(0.15, 0.45), R.uniform(-0.25, 0.25), z + R.uniform(-0.2, 0.25)), 0.012, M["steel_r"], 5))
    for k in range(4):
        obs.append(chunk("rubble", (R.uniform(0.12, 0.3), R.uniform(0.1, 0.25), R.uniform(0.08, 0.18)),
                         (outline[1][0] + R.uniform(-0.2, 0.9), R.uniform(-0.8, 0.8), 0.05), M["concrete"], 100 + k))
    join_all(obs, name)


def build_wall_a(M):
    wall_piece(M, [(-4.0, -0.3), (1.2, -0.3), (1.6, 0.4), (1.1, 1.1), (1.7, 1.7), (1.2, 2.3), (1.45, 2.65), (-4.0, 2.65)],
               -4.0, 1.4, 2.65, [(1.4, 0.6), (1.3, 1.3), (1.5, 2.0), (1.3, 2.5)], "WallA")


def build_wall_b(M):
    wall_piece(M, [(-0.9, -0.3), (2.2, -0.3), (2.2, 2.65), (-0.5, 2.65), (-0.2, 2.1), (-0.75, 1.5), (-0.45, 0.85), (-1.0, 0.35)],
               -0.55, 2.2, 2.65, [(-0.7, 0.6), (-0.4, 1.2), (-0.5, 2.3)], "WallB")


# ------------------------------------------------------------------ fence, lamp, signs, props

def build_fence(M):
    obs = []
    Wd, Hh = 3.0, 2.2
    obs.append(rod("post", (0, 0, -0.4), (0, 0, Hh + 0.1), 0.035, M["steel_r"], 8))
    obs.append(rod("top", (0, 0, Hh), (Wd, 0, Hh), 0.022, M["steel_r"], 6))
    obs.append(rod("bottom", (0, 0, 0.08), (Wd, 0, 0.08), 0.012, M["steel_r"], 5))
    arm_top = Vector((0, 0.38, Hh + 0.42))
    obs.append(rod("arm", (0, 0, Hh + 0.1), arm_top, 0.02, M["steel_r"], 5))
    for k in range(3):                                   # barbed wire
        z = Hh + 0.16 + k * 0.13; y = 0.12 + k * 0.12
        obs.append(rod("barb", (0, y, z), (Wd, y, z - 0.03), 0.004, M["steel_dark"], 4))
        for b in range(12):
            x = 0.12 + b * 0.24
            obs.append(rod("spike", (x - 0.03, y - 0.03, z), (x + 0.03, y + 0.03, z), 0.003, M["steel_dark"], 3))
    mesh = grid_surface("chainlink", lambda u, v: Vector((u * Wd, 0, 0.05 + v * (Hh - 0.07))), 1, 1,
                        lambda u, v: (u * Wd / 0.6, v * (Hh - 0.07) / 0.6), mat=M["chain"])
    obs.append(mesh)
    join_all(obs, "Fence")


def build_lamp(M):
    obs = []
    obs.append(box("base", (-0.3, -0.3, -0.5), (0.3, 0.3, 0.35), M["concrete"], 1.0, 0.03))
    obs.append(rod("pole", (0, 0, 0.35), (0, 0, 7.0), 0.085, M["steel_r"], 10))
    path = [Vector((0, -1.6 * (1 - math.cos(t * math.pi / 2)), 7.0 + 0.6 * math.sin(t * math.pi / 2))) for t in np.linspace(0, 1, 7)]
    for a, b in zip(path[:-1], path[1:]):
        obs.append(rod("arm", a, b, 0.05, M["steel_r"], 8))
    hd = box("head", (-0.22, -2.05, 7.42), (0.22, -1.35, 7.66), M["steel_dark"], 2.0, 0.03)
    obs.append(hd)
    join_all(obs, "Lamp")
    g = box("LampGlass", (-0.17, -1.98, 7.38), (0.17, -1.42, 7.43), M["glass"], 2.0)
    empty("LightPoint", (0, -1.7, 7.3))


def sign(M, kind):
    obs = []
    Wd, Hh, z0 = 1.5, 1.0, 1.15
    for x in (-0.6, 0.6):
        obs.append(rod("post", (x, 0.04, -0.5), (x, 0.04, z0 + Hh), 0.04, M["steel_r"], 8))
    plate_mat = M["plate"] if kind == "restricted" else M["yellow"]
    obs.append(box("plate", (-Wd / 2, -0.012, z0), (Wd / 2, 0.0, z0 + Hh), plate_mat, 0.6))
    if kind == "restricted":
        obs.append(box("band", (-Wd / 2 + 0.04, -0.015, z0 + Hh - 0.3), (Wd / 2 - 0.04, -0.012, z0 + Hh - 0.05), M["sign_red"], 1.0))
        obs.append(stencil("RESTRICTED AREA", 0.15, (0, -0.017, z0 + Hh - 0.175), FRONT, M["white"]))
        obs.append(stencil("MILITARY PROPERTY", 0.12, (0, -0.014, z0 + 0.52), FRONT, M["black"]))
        obs.append(stencil("NO TRESPASSING", 0.1, (0, -0.014, z0 + 0.33), FRONT, M["black"]))
        obs.append(stencil("USE OF DEADLY FORCE AUTHORIZED", 0.06, (0, -0.014, z0 + 0.15), FRONT, M["sign_red"]))
    else:
        obs.append(box("band", (-Wd / 2 + 0.04, -0.015, z0 + 0.52), (Wd / 2 - 0.04, -0.012, z0 + Hh - 0.06), M["black"], 1.0))
        obs.append(stencil("DANGER", 0.3, (0, -0.017, z0 + 0.72), FRONT, M["yellow"]))
        obs.append(stencil("UNEXPLODED ORDNANCE", 0.09, (0, -0.014, z0 + 0.36), FRONT, M["black"]))
        obs.append(stencil("KEEP OUT", 0.13, (0, -0.014, z0 + 0.17), FRONT, M["black"]))
    join_all(obs, "Sign")


def build_barrel(M, paint):
    obs = []
    b = tube("drum", 0.0, 0.88, 0.29, verts=24); b.rotation_euler.x = math.pi / 2; apply_all(b)
    obs.append(finish(b, M[paint], uv=1.5))
    for z in (0.02, 0.29, 0.59, 0.86):
        obs.append(ring_tube("hoop", (0, 0, z), 0.295, 0.012, M[paint], 5, 24))
    obs.append(box("bung", (0.12, -0.03, 0.88), (0.18, 0.03, 0.9), M["steel_dark"], 2.0))
    join_all(obs, "Barrel")


def build_jersey(M):
    prof = [(-0.3, 0.0), (0.3, 0.0), (0.3, 0.08), (0.16, 0.32), (0.1, 0.81), (-0.1, 0.81), (-0.16, 0.32), (-0.3, 0.08)]
    j = prism("jersey", [(x, z) for (x, z) in prof], -1.5, 1.5)
    j.rotation_euler.z = math.pi / 2; apply_all(j)
    finish(j, M["concrete"], uv=0.6, bevel=0.015)
    j.name = "Jersey"


def build_sandbags(M):
    obs = []
    for layer in range(3):
        n = 5 - (layer % 2)
        for k in range(n):
            x = -1.0 + (k + (0.5 if layer % 2 else 0.0)) * 0.48
            bag = rock_blob((0.26, 0.17, 0.09), False, 300 + layer * 10 + k, M["sandbag"], "bag")
            bag.location = (x, R.uniform(-0.02, 0.02), 0.09 + layer * 0.16)
            bag.rotation_euler = (0, 0, R.uniform(-0.12, 0.12))
            obs.append(bag)
    join_all(obs, "Sandbags")


def build_pallet(M):
    obs = []
    for x in (-0.5, 0.0, 0.5):
        obs.append(box("block", (x - 0.05, -0.6, 0.0), (x + 0.05, 0.6, 0.1), M["planks"], 1.0))
    for k in range(7):
        y = -0.55 + k * 0.183
        obs.append(box("board", (-0.6, y - 0.05, 0.1), (0.6, y + 0.05, 0.125), M["planks"], 1.0))
    join_all(obs, "Pallet")


def build_rubble(M):
    obs = []
    for k in range(9):
        s = R.uniform(0.15, 0.5)
        obs.append(chunk("rubble", (s, s * R.uniform(0.6, 1.0), s * R.uniform(0.4, 0.7)), (R.uniform(-1.2, 1.2), R.uniform(-1.0, 1.0), s * 0.2), M["concrete"], 500 + k))
    for k in range(4):
        x, y = R.uniform(-1, 1, 2)
        obs.append(rod("rebar", (x, y, 0.05), (x + R.uniform(-0.6, 0.6), y + R.uniform(-0.6, 0.6), R.uniform(0.2, 0.7)), 0.012, M["steel_r"], 5))
    join_all(obs, "Rubble")


# ------------------------------------------------------------------ run

ONLY = os.environ.get("DYS_ONLY", "")


def want(nm):
    return not ONLY or nm in ONLY.split(",")


JOBS = [
    ("hangar", lambda M: build_hangar(M), False),
    ("warehouse", lambda M: build_warehouse(M), False),
    ("chimney", lambda M: build_chimney(M), False),
    ("tower_dish", lambda M: build_tower_dish(M), False),
    ("pylon", lambda M: build_pylon(M), False),
    ("container_red", lambda M: build_container(M, "ctr_red"), False),
    ("container_white", lambda M: build_container(M, "ctr_white"), False),
    ("container_olive", lambda M: build_container(M, "ctr_olive"), False),
    ("container_open", lambda M: build_container(M, "ctr_red", True), False),
    ("wall_a", lambda M: build_wall_a(M), False),
    ("wall_b", lambda M: build_wall_b(M), False),
    ("fence", lambda M: build_fence(M), True),
    ("lamp", lambda M: build_lamp(M), False),
    ("sign_restricted", lambda M: sign(M, "restricted"), False),
    ("sign_danger", lambda M: sign(M, "danger"), False),
    ("barrel_olive", lambda M: build_barrel(M, "olive_paint"), False),
    ("barrel_rust", lambda M: build_barrel(M, "corr"), False),
    ("jersey", lambda M: build_jersey(M), False),
    ("sandbags", lambda M: build_sandbags(M), False),
    ("pallet", lambda M: build_pallet(M), False),
    ("rubble", lambda M: build_rubble(M), False),
]
for nm, fn, alpha in JOBS:
    if want(nm):
        M = fresh_mon()
        fn(M)
        export_glb(os.path.join(OUT, nm + ".glb"), alpha)
print("MONUMENT DONE")
