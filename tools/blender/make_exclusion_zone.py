"""Exclusion Zone kit: the abandoned radioactive industrial site on the west plateau (scripts/world/exclusion_zone.gd).
An original, generic late-Soviet-era industrial yard (not a copy of any real plant or tourist site): a damaged
processing hall with a collapsed roof bay, a banded ventilation stack, chemical storage tanks, overhead pipe racks,
a ground pipe run, a decontamination / admin block, a waste basin, yellow waste drums, radiation warning signs,
plus the two lootable containers (industrial crate, decontamination locker) and the three new crafting items.
Fences, containers, broken walls, rubble, rusty barrels and pallets are reused from the military kit.

    blender -b -P make_exclusion_zone.py -- <project root>          (DYS_ONLY=ez_hall,icons ... to rebuild some)

Built on the military kit helpers (make_monument.py -> make_military_items.py -> make_weapons.py): same Poly Haven
CC0 scans composited into worn paint, same conventions: Z up, -Y is the FRONT, origin at ground level, "COL*"
meshes are invisible collision helpers. Kept cheap for the M1 Air: boxes and low-segment cylinders, a handful of
1k textures shared by every piece, no lights.
"""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector

_here = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(_here, "make_monument.py")).read().split("# ------------------------------------------------------------------ Quonset hangar")[0]
exec(compile(_src, "make_monument_helpers", "exec"))

OUT_EZ = os.path.join(root, "assets/models/exclusion")
OUT_ITEMS = os.path.join(root, "assets/models/items")
OUT_ICONS = os.path.join(root, "assets/icons")
REVIEW = os.path.join(root, "review/exclusion_zone")
os.makedirs(OUT_EZ, exist_ok=True)
os.makedirs(REVIEW, exist_ok=True)
RZ = np.random.default_rng(1986)

T.update({
    "ez_blue": worn_paint("ez_blue", (0.2, 0.27, 0.32), 0.5, 41),        # faded blue-grey industrial paint
    "ez_green": worn_paint("ez_green", (0.27, 0.32, 0.26), 0.45, 42),    # locker green-grey
    "ez_drum": worn_paint("ez_drum", (0.62, 0.5, 0.1), 0.55, 43),        # yellow waste drum, rusting
    "ez_tank": worn_paint("ez_tank", (0.55, 0.56, 0.52), 0.6, 44),       # once-white tank, streaked rust
    "ez_pipe": worn_paint("ez_pipe", (0.28, 0.29, 0.27), 0.55, 45),      # grey steel, rust breaking through
})


def ez_materials():
    M = mon_materials()
    for k in ("ez_blue", "ez_green", "ez_drum", "ez_tank"):
        M[k] = mat_img(k, T[k], 0.75, 0.3, "rusty_metal")
    # the rusty_metal scan streaks like wood grain along long cylinders: pipes and steelwork get worn grey paint
    M["steel_r"] = mat_img("ez_pipe", T["ez_pipe"], 0.7, 0.45, "rusty_metal")
    M["sludge"] = flat("sludge", (0.12, 0.14, 0.05), 0.25, emit=(0.025, 0.04, 0.0))
    M["trefoil"] = flat("trefoil_black", (0.03, 0.03, 0.025), 0.8)
    M["glass_dirty"] = flat("glass_dirty", (0.16, 0.18, 0.17), 0.15, 0.2)
    return M


def fresh_ez():
    reset()
    return ez_materials()


# ------------------------------------------------------------------ helpers

def vtube(name, z0, z1, r, mat, x=0.0, y=0.0, verts=16, r1=None, uv=0.5):
    t = tube(name, z0, z1, r, verts=verts, r1=r1)
    t.rotation_euler.x = math.pi / 2
    apply_all(t)
    t.location = (x, y, 0)
    apply_all(t)
    return finish(t, mat, uv=uv)


def trefoil(name, c, r, mat, normal="-Y", off=0.0):
    """Radiation trefoil as flat geometry: three 60-degree blades and a centre disc, facing `normal`."""
    bm = bmesh.new()
    c = Vector(c)
    if normal == "-Y":
        ax, ay, n = Vector((1, 0, 0)), Vector((0, 0, 1)), Vector((0, -1, 0))
    elif normal == "+Z":
        ax, ay, n = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
    else:                                     # "+X"
        ax, ay, n = Vector((0, 1, 0)), Vector((0, 0, 1)), Vector((1, 0, 0))
    c = c + n * off
    for k in range(3):
        a0 = math.pi / 2 + k * math.tau / 3 - math.pi / 6
        inner, outer = [], []
        for i in range(7):
            a = a0 + math.pi / 3 * i / 6
            d = ax * math.cos(a) + ay * math.sin(a)
            inner.append(bm.verts.new(c + d * r * 0.3))
            outer.append(bm.verts.new(c + d * r))
        for i in range(6):
            bm.faces.new((inner[i], outer[i], outer[i + 1], inner[i + 1]))
    ring = []
    for i in range(12):
        a = i / 12 * math.tau
        ring.append(bm.verts.new(c + (ax * math.cos(a) + ay * math.sin(a)) * r * 0.18))
    bm.faces.new(ring)
    for f in bm.faces:
        if f.normal.dot(n) < 0:
            f.normal_flip()
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
    me.materials.append(mat)
    return ob


def ladder(x, y, z0, z1, mat, face="-Y", w=0.42):
    obs = []
    d = Vector((1, 0, 0)) if face in ("-Y", "+Y") else Vector((0, 1, 0))
    for s in (-1, 1):
        p = Vector((x, y, 0)) + d * s * w / 2
        obs.append(rod("rail", (p.x, p.y, z0), (p.x, p.y, z1), 0.022, mat, 6))
    z = z0 + 0.3
    while z < z1:
        a = Vector((x, y, z)) - d * w / 2
        b = Vector((x, y, z)) + d * w / 2
        obs.append(rod("rung", a, b, 0.015, mat, 5))
        z += 0.32
    return obs


def broken_panes(x0, x1, z0, z1, y, M, rng, frac=0.5):
    """Steel window grid along X at depth y, a few dirty panes left in."""
    obs = []
    n = max(2, int((x1 - x0) / 0.8))
    for k in range(n + 1):
        xx = x0 + (x1 - x0) * k / n
        obs.append(box("mull", (xx - 0.03, y - 0.04, z0), (xx + 0.03, y + 0.04, z1), M["steel_dark"], 2.0))
    for zz in (z0, (z0 + z1) / 2, z1):
        obs.append(box("tran", (x0, y - 0.04, zz - 0.03), (x1, y + 0.04, zz + 0.03), M["steel_dark"], 2.0))
    for k in range(n):
        for row in range(2):
            if rng.random() < frac:
                a, b = x0 + (x1 - x0) * k / n, x0 + (x1 - x0) * (k + 1) / n
                za, zb = (z0, (z0 + z1) / 2) if row == 0 else ((z0 + z1) / 2, z1)
                obs.append(box("pane", (a + 0.03, y - 0.008, za + 0.03), (b - 0.03, y + 0.008, zb - 0.03), M["glass_dirty"], 1.0))
    return obs


# ------------------------------------------------------------------ processing hall (contaminated, partly collapsed)

def build_hall(M):
    """22 x 12 m concrete hall, 9 m eaves. Big door in the front (-Y), man door at the east end, a window band.
    The east bay's roof has fallen in: bent trusses and corrugated sheets hang into a rubble heap. Inside: two
    rusted process tanks, a pipe run and a catwalk on the west wall."""
    W, D, H, T = 11.0, 6.0, 9.0, 0.35
    C, P = M["concrete"], M["floor"]
    rng = np.random.default_rng(7)
    obs = [box("slab", (-W - 0.3, -D - 0.3, -0.8), (W + 0.3, D + 0.3, 0.12), P, 0.3)]
    # front wall: main door 5 m wide x 5.5 m (x -6.5..-1.5), window band 6..7.6 m
    wz0, wz1 = 6.0, 7.6
    d0, d1, dh = -6.5, -1.5, 5.5
    y0, y1 = -D, -D + T
    obs += [box("fw", (-W, y0, 0.12), (d0, y1, wz0), C), box("fw", (d1, y0, 0.12), (W, y1, wz0), C),
            box("fw", (d0, y0, dh), (d1, y1, wz0), C), box("fw", (-W, y0, wz1), (W, y1, H), C)]
    for a, b in ((-W, -7.0), (-1.0, 4.0), (5.0, W)):       # piers between the window runs
        obs.append(box("pier", (a, y0, wz0), (a + 0.5, y1, wz1), C)); obs.append(box("pier", (b - 0.5, y0, wz0), (b, y1, wz1), C))
    obs += broken_panes(-10.5, -7.0, wz0, wz1, y0 + T / 2, M, rng)
    obs += broken_panes(-0.5, 4.0, wz0, wz1, y0 + T / 2, M, rng, 0.35)
    obs += broken_panes(5.5, 10.5, wz0, wz1, y0 + T / 2, M, rng, 0.2)
    # back wall: solid, with a breach at the east end (blown out, rubble spills outside)
    obs += [box("bw", (-W, D - T, 0.12), (6.0, D, H), C), box("bw", (9.0, D - T, 0.12), (W, D, H), C),
            box("bw", (6.0, D - T, 3.2), (9.0, D, H), C)]
    # west end wall: solid; east end wall: man door
    obs.append(box("ww", (-W, -D, 0.12), (-W + T, D, H), C))
    md0, md1 = -2.6, -1.5
    obs += [box("ew", (W - T, -D, 0.12), (W, md0, H), C), box("ew", (W - T, md1, 0.12), (W, D, H), C),
            box("ew", (W - T, md0, 2.2), (W, md1, H), C)]
    # plinth band (darker floor texture) around the outside
    for (lo, hi) in (((-W - 0.04, -D - 0.04, 0.12), (d0, -D + 0.02, 0.9)), ((d1, -D - 0.04, 0.12), (W + 0.04, -D + 0.02, 0.9)),
                     ((-W - 0.04, D - 0.02, 0.12), (6.0, D + 0.04, 0.9)), ((-W - 0.04, -D, 0.12), (-W + 0.02, D, 0.9))):
        obs.append(box("plinth", lo, hi, P, 0.4))
    # roof: flat corrugated deck on steel trusses; east bay (x > 4) collapsed
    xs = [-W + 0.2, -6.6, -2.2, 2.2, 6.6, W - 0.2]
    for i, x in enumerate(xs):
        if x > 5.0:
            continue
        obs.append(rod("truss", (x, -D + T, H - 0.2), (x, D - T, H - 0.2), 0.11, M["steel_dark"], 6))
        obs.append(rod("truss", (x, -D + T, H - 1.0), (x, D - T, H - 1.0), 0.07, M["steel_dark"], 6))
        for k in range(7):
            y = -D + T + (2 * D - 2 * T) * k / 6
            y2 = -D + T + (2 * D - 2 * T) * (k + 1) / 6
            if k < 6:
                obs.append(rod("web", (x, y, H - 1.0), (x, y2, H - 0.2), 0.04, M["steel_dark"], 5))
    roof_holes = {(0, 3), (1, 3), (5, 1), (6, 1)}
    obs.append(grid_surface("roof", lambda u, v: Vector((-W + (4.6 + W) * u, -D + 2 * D * v, H + 0.02)), 8, 6,
                            lambda u, v: (u * 8.0, v * 6.0), skip=lambda i, j: (i, j) in roof_holes, mat=M["corr_dark"], thick=0.05))
    # collapsed bay: a fallen truss and three sheets slumped from the wall top to the rubble heap
    obs.append(rod("fallen", (6.6, -D + T, H - 0.3), (6.0, D - 1.5, 1.2), 0.11, M["steel_dark"], 6))
    obs.append(rod("fallen", (6.4, -D + 1.2, H - 1.2), (5.2, 2.0, 0.8), 0.07, M["steel_dark"], 6))
    for k, (ya, yb) in enumerate(((-D + 0.4, -2.0), (-1.6, 1.4), (1.8, D - 0.6))):
        sheet = grid_surface("sheet", (lambda ya, yb, k: lambda u, v: Vector((W - 0.4 - u * 4.6, ya + (yb - ya) * v,
                             (H - 0.3) * (1 - u) + (0.6 + 0.4 * k) * u + 1.2 * math.sin(u * math.pi) * (0.3 + 0.25 * k))))(ya, yb, k),
                             5, 3, lambda u, v: (u * 4.0, v * 3.0), mat=M["corr"], thick=0.04)
        obs.append(sheet)
    for k in range(14):                                   # rubble heap in the collapsed bay and out of the breach
        s = rng.uniform(0.25, 0.75)
        cx = rng.uniform(5.0, 10.0) if k < 10 else rng.uniform(6.2, 9.0)
        cy = rng.uniform(-3.5, 4.5) if k < 10 else rng.uniform(D + 0.2, D + 2.0)
        obs.append(chunk("rubble", (s, s * rng.uniform(0.6, 1.0), s * rng.uniform(0.35, 0.6)), (cx, cy, 0.12 + s * 0.15), C, 700 + k))
    # interior: two process tanks on plinths, connecting pipe, a catwalk along the west wall
    for (tx, ty) in ((-7.6, 2.4), (-3.2, 2.4)):
        obs.append(vtube("plinth", 0.12, 0.5, 1.4, P, tx, ty, 12, uv=0.6))
        obs.append(vtube("tank", 0.5, 5.4, 1.15, M["ez_tank"], tx, ty, 16, uv=0.4))
        obs.append(vtube("cap", 5.4, 5.8, 1.15, M["ez_tank"], tx, ty, 16, r1=0.35, uv=0.4))
        obs.append(ring_tube("band", (tx, ty, 1.6), 1.17, 0.03, M["steel_r"], 5, 20))
        obs.append(ring_tube("band", (tx, ty, 4.2), 1.17, 0.03, M["steel_r"], 5, 20))
        obs.append(trefoil("tref", (tx, ty - 1.17, 3.0), 0.42, M["trefoil"], "-Y", 0.012))
    obs.append(rod("pipe", (-7.6, 1.2, 4.6), (-3.2, 1.2, 4.6), 0.16, M["steel_r"], 10))
    obs.append(rod("pipe", (-3.2, 1.2, 4.6), (-3.2, 1.2, 7.6), 0.16, M["steel_r"], 10))
    obs.append(rod("pipe", (-3.2, 1.2, 7.6), (W - 0.3, 1.2, 7.6), 0.16, M["steel_r"], 10))
    obs.append(rod("pipe", (-7.6, 1.6, 0.5), (-7.6, 1.6, 0.12), 0.1, M["steel_r"], 8))
    # catwalk: deck at 3.2 m on the west wall, stair down along the back wall
    cw_z = 3.2
    obs.append(box("deck", (-W + T, -4.5, cw_z - 0.08), (-W + 1.6, 4.0, cw_z), M["plate"], 1.0))
    for y in (-4.4, -1.4, 1.6, 3.9):
        obs.append(rod("leg", (-W + 1.5, y, 0.12), (-W + 1.5, y, cw_z - 0.08), 0.05, M["steel_dark"], 6))
    obs += railing([(-W + 1.55, -4.5, cw_z), (-W + 1.55, 4.0, cw_z)], 1.0, M["steel_r"])
    st = []
    n = 11
    for k in range(n):                                    # stair: from the deck's north end down toward +x
        z = cw_z - (k + 1) * cw_z / (n + 1)
        x = -W + 1.6 + k * 0.28
        st.append(box("tread", (x, 4.0, z - 0.04), (x + 0.3, 5.4, z), M["plate"], 1.0))
    obs += st
    obs.append(rod("stringer", (-W + 1.6, 4.05, cw_z), (-W + 1.6 + n * 0.28, 4.05, 0.12), 0.04, M["steel_dark"], 5))
    obs.append(rod("stringer", (-W + 1.6, 5.35, cw_z), (-W + 1.6 + n * 0.28, 5.35, 0.12), 0.04, M["steel_dark"], 5))
    # warning stencils
    obs.append(trefoil("tref", (-4.0, -D - 0.02, 8.3), 0.5, M["trefoil"], "-Y"))
    obs.append(stencil("CORPS 2  -  PROCESS HALL", 0.32, (-4.0 + 3.4, -D - 0.02, 8.3), FRONT, M["black"]))
    join_all(obs, "EzHall")
    # stair ramp (collision only) and a flat floor under the rubble so it is walkable
    ramp = prism_xz("COLStairs", [(-W + 1.6, cw_z), (-W + 1.6 + n * 0.28 + 0.3, 0.12), (-W + 1.6 + n * 0.28 + 0.3, 0.0), (-W + 1.6, cw_z - 0.1)], 4.0, 5.4)
    ramp.data.materials.append(M["plate"])


# ------------------------------------------------------------------ ventilation stack

def build_stack(M):
    obs = []
    H = 30.0
    obs.append(box("base", (-2.4, -2.4, -0.6), (2.4, 2.4, 0.6), M["floor"], 0.5, 0.04))
    obs.append(vtube("shaft", 0.6, H * 0.62, 1.55, M["concrete"], verts=16, r1=1.25, uv=0.35))
    # painted top third: faded red / white bands
    z = H * 0.62
    k = 0
    while z < H - 0.01:
        z1 = min(H, z + 2.3)
        r0 = 1.25 - (z - H * 0.62) / (H * 0.38) * 0.35
        r1 = 1.25 - (z1 - H * 0.62) / (H * 0.38) * 0.35
        obs.append(vtube("band", z, z1, r0, M["tw_red" if k % 2 == 0 else "tw_white"], verts=16, r1=r1, uv=0.5))
        z = z1
        k += 1
    obs.append(ring_tube("lip", (0, 0, H), 0.92, 0.07, M["steel_r"], 6, 20))
    for zz in (12.0, 22.0):                                # service platforms
        rr = 1.25 - (zz - 0.6) / (H - 0.6) * 0.45 + 0.9
        obs.append(ring_tube("ring", (0, 0, zz + 1.0), rr, 0.03, M["steel_r"], 5, 24))
        obs.append(ring_tube("ring", (0, 0, zz), rr - 0.6, 0.06, M["steel_dark"], 5, 24))
    obs += ladder(0.0, -1.62, 0.6, H - 0.3, M["steel_r"], "-Y")
    obs.append(trefoil("tref", (0, -1.6, 3.2), 0.55, M["trefoil"], "-Y", 0.01))
    join_all(obs, "EzStack")


# ------------------------------------------------------------------ decontamination / admin block (safe)

def build_admin(M):
    """10 x 7 m single-storey block, flat roof. Front door (-Y) into a decon corridor, lockers inside."""
    W, D, H, T = 5.0, 3.5, 3.6, 0.3
    C, P = M["concrete"], M["floor"]
    rng = np.random.default_rng(11)
    obs = [box("slab", (-W - 0.2, -D - 0.2, -0.6), (W + 0.2, D + 0.2, 0.12), P, 0.3)]
    d0, d1 = -0.7, 0.7
    obs += [box("fw", (-W, -D, 0.12), (d0, -D + T, 1.0), C), box("fw", (d1, -D, 0.12), (W, -D + T, 1.0), C),
            box("fw", (-W, -D, 2.3), (W, -D + T, H), C)]
    for (a, b) in ((-W, -3.6), (-2.0, d0), (d1, 2.0), (3.6, W)):
        obs.append(box("fw", (a, -D, 1.0), (b, -D + T, 2.3), C))
    obs += broken_panes(-3.6, -2.0, 1.0, 2.3, -D + T / 2, M, rng, 0.4)
    obs += broken_panes(2.0, 3.6, 1.0, 2.3, -D + T / 2, M, rng, 0.3)
    obs.append(box("bw", (-W, D - T, 0.12), (W, D, H), C))
    obs.append(box("ww", (-W, -D, 0.12), (-W + T, D, H), C))
    obs.append(box("ew", (W - T, -D, 0.12), (W, D, H), C))
    obs.append(box("roof", (-W - 0.15, -D - 0.15, H), (W + 0.15, D + 0.15, H + 0.25), P, 0.3))
    obs.append(box("parapet", (-W - 0.15, -D - 0.15, H + 0.25), (W + 0.15, -D + 0.05, H + 0.55), C))
    # partition with a doorway: corridor (front) / locker room (back)
    obs += [box("part", (-W + T, 0.4, 0.12), (-0.6, 0.55, H), C), box("part", (0.6, 0.4, 0.12), (W - T, 0.55, H), C),
            box("part", (-0.6, 0.4, 2.2), (0.6, 0.55, H), C)]
    obs.append(box("bench", (-4.4, 2.2, 0.45), (-1.2, 2.6, 0.5), M["planks"], 1.0))
    for x in (-4.2, -1.4):
        obs.append(box("leg", (x - 0.04, 2.25, 0.12), (x + 0.04, 2.55, 0.45), M["steel_dark"], 2.0))
    obs.append(box("door", (d1 + 0.02, -D - 0.6, 0.15), (d1 + 0.07, -D + 0.1, 2.25), M["ez_blue"], 0.5))   # hanging open
    obs.append(box("canopy", (-1.4, -D - 1.2, 2.5), (1.4, -D, 2.6), M["steel_r"], 1.0))
    obs.append(stencil("SANITARY CHECKPOINT", 0.22, (0, -D - 0.015, 2.95), FRONT, M["black"]))
    obs.append(stencil("DECONTAMINATION", 0.16, (0, -D - 0.015, 3.3), FRONT, M["black"]))
    join_all(obs, "EzAdmin")


# ------------------------------------------------------------------ storage tank

def build_tank(M):
    obs = []
    R0, H = 3.0, 6.5
    obs.append(vtube("ring", -0.4, 0.4, R0 + 0.35, M["floor"], verts=24, uv=0.5))
    obs.append(vtube("shell", 0.4, H, R0, M["ez_tank"], verts=24, uv=0.3))
    obs.append(vtube("roof", H, H + 0.9, R0, M["ez_tank"], verts=24, r1=0.5, uv=0.4))
    for z in (2.0, 4.2):
        obs.append(ring_tube("seam", (0, 0, z), R0 + 0.02, 0.035, M["steel_r"], 5, 32))
    obs += ladder(0.0, -R0 - 0.25, 0.4, H + 0.3, M["steel_r"], "-Y")
    obs += railing([(-1.0, -R0 + 0.2, H + 0.5), (1.0, -R0 + 0.2, H + 0.5)], 0.9, M["steel_r"])
    obs.append(rod("nozzle", (R0 - 0.1, 0, 1.2), (R0 + 1.2, 0, 1.2), 0.2, M["steel_r"], 10))
    obs.append(box("flange", (R0 + 1.15, -0.32, 0.88), (R0 + 1.3, 0.32, 1.52), M["steel_dark"], 2.0))
    obs.append(trefoil("tref", (0.0, -R0 - 0.01, 3.1), 0.8, M["trefoil"], "-Y"))
    obs.append(stencil("T-3", 0.6, (-1.6, -R0 + 0.35, 4.9), FRONT, M["black"]))
    join_all(obs, "EzTank")


# ------------------------------------------------------------------ pipes

def build_piperack(M):
    """8 m run (along X) of three pipes on two steel portals, 4.2 m clear underneath (walk under it)."""
    obs = []
    L, Hc = 4.0, 4.2
    for x in (-L + 0.4, L - 0.4):
        for y in (-0.9, 0.9):
            obs.append(box("col", (x - 0.12, y - 0.12, -0.3), (x + 0.12, y + 0.12, Hc + 0.6), M["steel_r"], 1.0))
        obs.append(box("beam", (x - 0.12, -1.1, Hc), (x + 0.12, 1.1, Hc + 0.22), M["steel_r"], 1.0))
        obs.append(rod("brace", (x, -0.9, Hc - 1.2), (x, 0.9, Hc), 0.04, M["steel_dark"], 5))
    for y, r in ((-0.6, 0.22), (0.0, 0.16), (0.55, 0.26)):
        obs.append(rod("pipe", (-L, y, Hc + 0.22 + r), (L, y, Hc + 0.22 + r), r, M["steel_r"], 10))
        for x in (-L + 0.05, L - 0.05):
            obs.append(rod("flange", (x - 0.05, y, Hc + 0.22 + r), (x + 0.05, y, Hc + 0.22 + r), r + 0.05, M["steel_dark"], 10))
    obs.append(rod("lag", (-1.2, -0.6, Hc + 0.44), (1.6, -0.6, Hc + 0.44), 0.25, M["sandbag"], 10))      # torn lagging
    join_all(obs, "EzPipeRack")


def build_pipe_low(M):
    """Ground pipe run (6 m along X) on concrete sleepers, one joint split open: low cover."""
    obs = []
    for x in (-2.6, -0.2, 2.4):
        obs.append(box("sleeper", (x - 0.25, -0.7, -0.2), (x + 0.25, 0.7, 0.35), M["concrete"], 1.0, 0.02))
    obs.append(rod("pipe", (-3.0, -0.35, 0.72), (0.9, -0.35, 0.72), 0.36, M["steel_r"], 12))
    obs.append(rod("pipe", (1.1, -0.35, 0.72), (3.0, -0.35, 0.95), 0.36, M["steel_r"], 12))
    obs.append(rod("pipe", (-3.0, 0.38, 0.6), (3.0, 0.38, 0.6), 0.24, M["steel_r"], 10))
    for x in (-1.5, 1.0):
        obs.append(rod("flange", (x - 0.06, -0.35, 0.72), (x + 0.06, -0.35, 0.72), 0.42, M["steel_dark"], 12))
    join_all(obs, "EzPipeLow")


# ------------------------------------------------------------------ waste basin, drums, signs

def build_waste_pit(M):
    """8 x 6 m concrete basin: 0.7 m kerb, sludge 0.35 m below the rim, ramp in at the south end."""
    obs = []
    W, D, K = 4.0, 3.0, 0.35
    obs.append(box("floor", (-W, -D, -0.6), (W, D, -0.35), M["floor"], 0.4))
    for (lo, hi) in (((-W - K, -D - K, -0.6), (W + K, -D, 0.7)), ((-W - K, D, -0.6), (-1.0, D + K, 0.7)),
                     ((1.0, D, -0.6), (W + K, D + K, 0.7)), ((-W - K, -D, -0.6), (-W, D, 0.7)), ((W, -D, -0.6), (W + K, D, 0.7))):
        obs.append(box("kerb", lo, hi, M["concrete"], 0.6, 0.02))
    obs.append(box("sludge", (-W, -D, -0.36), (W, D, -0.3), M["sludge"], 0.5))
    rng = np.random.default_rng(3)
    for k in range(7):                                      # drums half sunk in the sludge
        x, y = rng.uniform(-W + 0.6, W - 0.6), rng.uniform(-D + 0.6, D - 0.6)
        d = vtube("drum", 0.0, 0.88, 0.29, M["ez_drum"], verts=14, uv=1.5)
        d.rotation_euler = (rng.uniform(0.4, 1.4), 0, rng.uniform(0, math.tau))
        d.location = (x, y, -0.45)
        obs.append(d)
    join_all(obs, "EzWastePit")
    ramp = prism_xz("COLRamp", [(-1.0, 0.7), (1.0, 0.7), (1.0, -0.33), (-1.0, -0.33)], D - 2.0, D + K)
    ramp.data.materials.append(M["concrete"])


def build_drum(M):
    obs = []
    obs.append(vtube("drum", 0.0, 0.88, 0.29, M["ez_drum"], verts=20, uv=1.5))
    for z in (0.02, 0.29, 0.59, 0.86):
        obs.append(ring_tube("hoop", (0, 0, z), 0.295, 0.012, M["ez_drum"], 5, 20))
    obs.append(trefoil("tref", (0, -0.292, 0.45), 0.17, M["trefoil"], "-Y"))
    obs.append(box("bung", (0.12, -0.03, 0.88), (0.18, 0.03, 0.9), M["steel_dark"], 2.0))
    join_all(obs, "EzDrum")


def build_sign_rad(M):
    obs = []
    Wd, Hh, z0 = 1.3, 1.1, 1.0
    for x in (-0.5, 0.5):
        obs.append(rod("post", (x, 0.04, -0.5), (x, 0.04, z0 + Hh), 0.04, M["steel_r"], 8))
    obs.append(box("plate", (-Wd / 2, -0.012, z0), (Wd / 2, 0.0, z0 + Hh), M["yellow"], 0.6))
    obs.append(trefoil("tref", (0, -0.014, z0 + Hh - 0.36), 0.27, M["trefoil"], "-Y"))
    obs.append(stencil("DANGER", 0.2, (0, -0.016, z0 + 0.4), FRONT, M["black"]))
    obs.append(stencil("RADIATION  -  NO ENTRY", 0.075, (0, -0.016, z0 + 0.18), FRONT, M["black"]))
    join_all(obs, "EzSignRad")


# ------------------------------------------------------------------ loot containers

def build_crate(M):
    """Industrial supply crate (lootable): faded blue steel, yellow hazard stripe, stencilled."""
    w, d, h = 1.05, 0.6, 0.58
    obs = []
    obs.append(box("body", (-w / 2, -d / 2, 0.06), (w / 2, d / 2, h), M["ez_blue"], 1.2, 0.008))
    obs.append(box("lid", (-w / 2 - 0.01, -d / 2 - 0.01, h), (w / 2 + 0.01, d / 2 + 0.01, h + 0.05), M["ez_blue"], 1.2, 0.008))
    obs.append(box("stripe", (-w / 2 - 0.004, -d / 2 - 0.004, h - 0.16), (w / 2 + 0.004, d / 2 + 0.004, h - 0.1), M["yellow"], 2.0))
    for sx in (-w * 0.33, w * 0.33):
        obs.append(box("skid", (sx - 0.04, -d / 2, 0.0), (sx + 0.04, d / 2, 0.065), M["steel_dark"], 2.0))
        obs.append(box("latch", (sx - 0.03, -d / 2 - 0.016, h - 0.06), (sx + 0.03, -d / 2, h + 0.03), M["steel"], 2.0))
    for sx in (-1, 1):
        obs.append(rod("handle", (sx * (w / 2 + 0.03), -0.1, h * 0.6), (sx * (w / 2 + 0.03), 0.1, h * 0.6), 0.012, M["steel"], 6))
    obs.append(stencil("ZIP PARTS  /  CHEM", 0.065, (0, -d / 2 - 0.004, h * 0.45), FRONT, M["stencil_white"]))
    obs.append(stencil("No 4471", 0.05, (0, -d / 2 - 0.004, h * 0.3), FRONT, M["stencil_white"]))
    join_all(obs, "EzCrate")


def build_locker(M):
    """Double steel locker of the decontamination room (lootable)."""
    w, d, h = 0.9, 0.5, 1.9
    obs = []
    obs.append(box("body", (-w / 2, -d / 2, 0.08), (w / 2, d / 2, h), M["ez_green"], 0.9, 0.006))
    obs.append(box("plinth", (-w / 2 + 0.02, -d / 2 + 0.02, 0.0), (w / 2 - 0.02, d / 2 - 0.02, 0.08), M["steel_dark"], 2.0))
    obs.append(box("split", (-0.008, -d / 2 - 0.006, 0.12), (0.008, -d / 2, h - 0.04), M["steel_dark"], 2.0))
    for sx in (-1, 1):
        for k in range(4):
            z = h - 0.18 - k * 0.04
            obs.append(box("vent", (sx * 0.22 - 0.12, -d / 2 - 0.004, z), (sx * 0.22 + 0.12, -d / 2, z + 0.015), M["steel_dark"], 2.0))
        obs.append(box("handle", (sx * 0.06 - 0.012, -d / 2 - 0.03, 0.95), (sx * 0.06 + 0.012, -d / 2, 1.15), M["steel"], 2.0))
    obs.append(box("label", (-0.3, -d / 2 - 0.003, 1.35), (0.3, -d / 2, 1.5), M["yellow"], 2.0))
    obs.append(stencil("SUITS", 0.08, (0, -d / 2 - 0.005, 1.425), FRONT, M["black"]))
    join_all(obs, "EzLocker")


# ------------------------------------------------------------------ crafting items (held / pickup models + icons)

def build_gunpowder(M):
    """A small sack of black powder tied at the neck (origin at its base)."""
    obs = []
    sack = rock_blob((0.09, 0.07, 0.1), False, 77, M["sandbag"], "sack")
    sack.location = (0, 0, 0.09)
    obs.append(sack)
    obs.append(vtube("neck", 0.17, 0.21, 0.03, M["sandbag"], verts=10, r1=0.045, uv=4.0))
    obs.append(ring_tube("tie", (0, 0, 0.18), 0.032, 0.006, M["canvas"], 5, 12))
    pile = rock_blob((0.05, 0.04, 0.012), False, 78, M["black"], "pile")
    pile.location = (0.1, -0.05, 0.004)
    obs.append(pile)
    join_all(obs, "Gunpowder")


def build_metal_pipe(M):
    obs = []
    p = tube("pipe", -0.22, 0.22, 0.024, verts=14)
    finish(p, M["steel_r"], uv=6.0)
    inner = tube("bore", -0.221, 0.221, 0.016, verts=14)
    finish(inner, M["black"], uv=6.0)
    for y in (-0.2, 0.2):
        c = tube("collar", y - 0.02, y + 0.02, 0.029, verts=14)
        obs.append(finish(c, M["steel_dark"], uv=6.0))
    obs += [p, inner]
    ob = join_all(obs, "MetalPipe")
    ob.location.z = 0.03
    apply_all(ob)


def build_gun_spring(M):
    pts = []
    turns, L, r = 9, 0.12, 0.014
    for i in range(turns * 16 + 1):
        t = i / (turns * 16)
        a = t * turns * math.tau
        pts.append(Vector((math.cos(a) * r, -L / 2 + L * t, 0.016 + math.sin(a) * r)))
    sp = sweep("spring", pts, lambda t: (0.0022, 0.0022), 6)
    finish(sp, M["steel"])
    sp.name = "GunSpring"


def icon_item(name, builder, elev=30, azim=-60):
    M = fresh_ez()
    builder(M)
    obs = [o for o in bpy.context.scene.objects if o.type == 'MESH' and not o.name.startswith("COL")]
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'; sc.cycles.samples = 64; sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = 256
    sc.view_settings.view_transform = 'AgX'
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.47, 0.5, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in obs for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    ctr, rad = (lo + hi) / 2, (hi - lo).length / 2
    for (e, a_, energy, col, size) in ((55, -120, 60, (1.0, 0.93, 0.82), 1.2), (20, 70, 25, (0.75, 0.85, 1.0), 2.0), (-10, 180, 18, (1, 1, 1), 1.0)):
        ld = bpy.data.lights.new("l", 'AREA'); ld.energy = energy * (rad / 0.3) ** 2; ld.color = col; ld.size = size * rad
        lo_ = bpy.data.objects.new("l", ld); sc.collection.objects.link(lo_)
        d = Vector((math.cos(math.radians(e)) * math.cos(math.radians(a_)), math.cos(math.radians(e)) * math.sin(math.radians(a_)), math.sin(math.radians(e))))
        lo_.location = ctr + d * rad * 4
        lo_.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
    cd = bpy.data.cameras.new("c"); cd.lens = 50
    co = bpy.data.objects.new("c", cd); sc.collection.objects.link(co)
    d = Vector((math.cos(math.radians(elev)) * math.cos(math.radians(azim)), math.cos(math.radians(elev)) * math.sin(math.radians(azim)), math.sin(math.radians(elev))))
    co.location = ctr + d * (rad * 1.05 / math.sin(math.atan(18 / 50)))
    co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = co
    sc.render.filepath = os.path.join(OUT_ICONS, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("ICON", name)


# ------------------------------------------------------------------ review renders (front / side / back)

def review_render(name):
    sc = bpy.context.scene
    obs = [o for o in sc.objects if o.type == 'MESH']
    for o in obs:
        o.hide_render = o.name.startswith("COL")
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.film_transparent = False
    w = bpy.data.worlds.new("rw"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.58, 0.62, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", 'SUN')); sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(50), 0, math.radians(35)); sc.collection.objects.link(sun)
    sc.view_settings.view_transform = 'AgX'
    pts = [o.matrix_world @ Vector(c) for o in obs if not o.name.startswith("COL") for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    ctr, rad = (lo + hi) / 2, (hi - lo).length / 2
    cd = bpy.data.cameras.new("rc"); cd.lens = 40
    cam = bpy.data.objects.new("rc", cd); sc.collection.objects.link(cam); sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = 640, 480
    for tag, d in (("front", (-0.35, -1, 0.35)), ("side", (1, -0.2, 0.3)), ("back", (0.4, 1, 0.45))):
        d = Vector(d).normalized()
        cam.location = ctr + d * rad * 2.3
        cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(REVIEW, "%s_%s.png" % (name, tag))
        bpy.ops.render.render(write_still=True)


# ------------------------------------------------------------------ run

ONLY = os.environ.get("DYS_ONLY", "")


def want(nm):
    return not ONLY or nm in ONLY.split(",")


JOBS = [
    ("ez_hall", build_hall),
    ("ez_stack", build_stack),
    ("ez_admin", build_admin),
    ("ez_tank", build_tank),
    ("ez_piperack", build_piperack),
    ("ez_pipe_low", build_pipe_low),
    ("ez_waste_pit", build_waste_pit),
    ("ez_drum", build_drum),
    ("ez_sign_rad", build_sign_rad),
    ("ez_crate", build_crate),
    ("ez_locker", build_locker),
]
for nm, fn in JOBS:
    if want(nm):
        M = fresh_ez()
        fn(M)
        export_glb(os.path.join(OUT_EZ, nm + ".glb"))
        if want("review") or ONLY:
            review_render(nm)
ITEMS = [("gunpowder", build_gunpowder, 35, -60), ("metal_pipe", build_metal_pipe, 40, -35), ("gun_spring", build_gun_spring, 35, -50)]
for nm, fn, el, az in ITEMS:
    if want(nm):
        M = fresh_ez()
        fn(M)
        export_glb(os.path.join(OUT_ITEMS, nm + ".glb"))
    if want(nm) or want("icons"):
        icon_item(nm, fn, el, az)
print("EXCLUSION ZONE DONE")
