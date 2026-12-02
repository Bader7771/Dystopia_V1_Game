"""Detailed M4A1 carbine for the game: first-person and world model in one GLB (Godot generates the LODs).

    blender -b -P m4_model.py -- <out.glb> [--review <dir>]

Conventions (shared with make_weapons.py / make_military_items.py and the game's hold profiles):
Blender +Y forward, +Z up, +X = the rifle's right side (ejection port), origin at the trigger.
    bore axis              z 0.032                    muzzle               y 0.578
    pistol grip (R hand)   y -0.045, z -0.07          handguard underside  y 0.27, z 0.007  (L hand)
    magazine well          y 0.040 .. 0.108           charging handle      y -0.10, z 0.05
    sight line (carry handle aperture -> front post)  z 0.1045 (clear of the housing top at 0.1)
Nodes the game animates / reads: "M4" (body), "Magazine", "Bolt" (charging handle), empties "Muzzle", "Ejection",
"SightRear", "SightFront".

Parts are modelled at real M4A1 dimensions (14.5" barrel, A2 birdcage, A-frame front sight base, detachable
carry handle with A2 rear sight, ribbed M4 handguard with heat-shield vents, A2 grip, 6-position stock,
30-round STANAG magazine). Materials are authored procedurally per role (anodised aluminium, polymer, parkerised
steel, magazine) with edge wear from curvature and grime in the cavities, then baked into one 2048 texture set:
    T_M4_BC (sRGB), T_M4_ORM (R occlusion, G roughness, B metallic), T_M4_N (tangent, OpenGL)
"""
import bpy, bmesh, sys, os, math
from mathutils import Vector, Matrix

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = args[0] if args else None
REVIEW = args[args.index("--review") + 1] if "--review" in args else None
TEX_RES = 2048
BORE_Z = 0.032

# ================================================================================================ helpers

def _link(name, bm):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def extrude(name, pts, axis, a0, a1):
    """Polygon `pts` extruded between a0 and a1 along `axis`. axis 'X': pts are (y, z) (side profile);
    'Y': pts are (x, z) (cross-section, extruded forward); 'Z': pts are (x, y) (plan view)."""
    bm = bmesh.new()
    def P(u, v, w):
        return {'X': (w, u, v), 'Y': (u, w, v), 'Z': (u, v, w)}[axis]
    lo = [bm.verts.new(P(u, v, a0)) for u, v in pts]
    hi = [bm.verts.new(P(u, v, a1)) for u, v in pts]
    n = len(pts)
    bm.faces.new(lo[::-1]); bm.faces.new(hi)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return _link(name, bm)


def lathe(name, prof, seg=24, cz=BORE_Z, cx=0.0, axis='Y', phase=0.0):
    """Closed profile [(along, radius), ...] revolved about an axis through (cx, cz) (axis 'Y') or along X
    through (y=cx, z=cz) (axis 'X'). Points with radius 0 close the ends."""
    bm = bmesh.new()
    rings = []
    for k in range(seg):
        a = phase + 2 * math.pi * k / seg
        ring = []
        for (s, r) in prof:
            if axis == 'Y':
                ring.append(bm.verts.new((cx + r * math.sin(a), s, cz + r * math.cos(a))))
            else:
                ring.append(bm.verts.new((s, cx + r * math.sin(a), cz + r * math.cos(a))))
        rings.append(ring)
    n = len(prof)
    for k in range(seg):
        a, b = rings[k], rings[(k + 1) % seg]
        for i in range(n):
            j = (i + 1) % n
            try:
                bm.faces.new((a[i], a[j], b[j], b[i]))
            except ValueError:
                pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=1e-7)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return _link(name, bm)


def box(name, lo, hi):
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    return extrude(name, [(y0, z0), (y1, z0), (y1, z1), (y0, z1)], 'X', x0, x1)


def cyl(name, p0, p1, r, seg=16):
    """Cylinder from p0 to p1."""
    p0, p1 = Vector(p0), Vector(p1)
    L = (p1 - p0).length
    ob = lathe(name, [(0.0, 0.0), (0.0, r), (L, r), (L, 0.0)], seg, cz=0.0)
    q = Vector((0, 1, 0)).rotation_difference((p1 - p0).normalized())
    ob.matrix_world = Matrix.Translation(p0) @ q.to_matrix().to_4x4()
    apply_xform(ob)
    return ob


def apply_xform(ob):
    ob.data.transform(ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)


def _apply_mod(ob, m):
    with bpy.context.temp_override(object=ob, active_object=ob, selected_objects=[ob], selected_editable_objects=[ob]):
        r = bpy.ops.object.modifier_apply(modifier=m.name)
    assert r == {'FINISHED'}, (ob.name, m.name)


def cut(ob, cutters, op='DIFFERENCE'):
    """Boolean the cutters (joined first) out of ob, then delete them."""
    if not isinstance(cutters, (list, tuple)):
        cutters = [cutters]
    c = join(cutters, "_cut")
    m = ob.modifiers.new("b", 'BOOLEAN')
    m.object = c; m.operation = op; m.solver = 'EXACT'
    _apply_mod(ob, m)
    bpy.data.objects.remove(c)
    # the EXACT solver leaves an empty material slot behind; faces would point at it (no material -> no bake)
    if all(mt is None for mt in ob.data.materials):
        ob.data.materials.clear()
    return ob


def bevel(ob, w, seg=2, angle=35):
    m = ob.modifiers.new("bv", 'BEVEL')
    m.width = w; m.segments = seg; m.limit_method = 'ANGLE'; m.angle_limit = math.radians(angle)
    m.use_clamp_overlap = True; m.harden_normals = False
    _apply_mod(ob, m)
    return ob


def join(obs, name):
    obs = [o for o in obs if o is not None]
    base = obs[0]
    if len(obs) > 1:
        with bpy.context.temp_override(active_object=base, selected_editable_objects=obs, selected_objects=obs):
            bpy.ops.object.join()
    base.name = name; base.data.name = name
    return base


ROLE_IDX = {"anod": 0, "poly": 1, "steel": 2, "mag": 3, "rubber": 4, "brass": 5}
PARTS = []          # (object, role) of the static body


def part(ob, role):
    ob["role"] = role
    PARTS.append(ob)
    return ob


# ================================================================================================ geometry

def upper_receiver():
    # cross-section (x, z): flat sides, rounded shoulders, Picatinny rail base
    sec = [(-0.0135, 0.0), (0.0135, 0.0), (0.0135, 0.031), (0.0128, 0.038), (0.0112, 0.044), (0.0104, 0.0465),
           (-0.0104, 0.0465), (-0.0112, 0.044), (-0.0128, 0.038), (-0.0135, 0.031)]
    up = extrude("upper", sec, 'Y', -0.094, 0.136)
    # Picatinny rail with its dovetail and cross slots
    rail = [(-0.0102, 0.0462), (0.0102, 0.0462), (0.0108, 0.0505), (0.0086, 0.0525), (0.0107, 0.0548),
            (0.0107, 0.0578), (-0.0107, 0.0578), (-0.0107, 0.0548), (-0.0086, 0.0525), (-0.0108, 0.0505)]
    rl = extrude("rail", rail, 'Y', -0.09, 0.132)
    slots = [box("slot", (-0.02, -0.084 + i * 0.01, 0.0532), (0.02, -0.084 + i * 0.01 + 0.0052, 0.06)) for i in range(22)]
    cut(rl, slots)
    up = join([up, rl], "upper")
    # ejection port recess (right side) + forward-assist boss
    cut(up, box("port", (0.0118, 0.004, 0.017), (0.02, 0.074, 0.039)))
    bevel(up, 0.0011, 2, 40)
    part(up, "anod")
    dust = box("dustcover", (0.0122, 0.006, 0.019), (0.0134, 0.072, 0.037))      # closed dust cover, gap all round
    for i in range(4):
        rib = box("dc_rib", (0.0133, 0.012 + i * 0.012, 0.022), (0.0139, 0.016 + i * 0.012, 0.034)); dust = join([dust, rib], "dust")
    bevel(dust, 0.0004, 1, 40); part(dust, "steel")
    hinge = cyl("dc_hinge", (0.0132, 0.002, 0.0175), (0.0132, 0.076, 0.0175), 0.0016, 8); part(hinge, "steel")
    # brass deflector behind the port
    defl = extrude("deflector", [(-0.004, 0.026), (0.012, 0.026), (0.012, 0.03), (0.002, 0.047), (-0.008, 0.047), (-0.008, 0.031)],
                   'X', 0.0125, 0.0178)
    bevel(defl, 0.0015, 2); part(defl, "anod")
    # forward assist: housing + plunger, pointing back and up at the right rear
    fa_h = cyl("fa_house", (0.0115, -0.032, 0.026), (0.0215, -0.066, 0.033), 0.0062, 16)
    fa_b = cyl("fa_button", (0.0185, -0.057, 0.0315), (0.0235, -0.072, 0.035), 0.0068, 16)
    bevel(fa_b, 0.0015, 2, 30)
    part(fa_h, "anod"); part(fa_b, "steel")
    # barrel nut / delta ring area is part of the handguard assembly


def charging_handle():
    """The 'Bolt' node: T-handle at the rear of the upper (slides back on reload)."""
    shaft = box("ch_shaft", (-0.006, -0.104, 0.044), (0.006, -0.086, 0.051))
    bar = extrude("ch_bar", [(-0.024, -0.104), (0.024, -0.104), (0.02, -0.096), (-0.02, -0.096)], 'Z', 0.043, 0.052)
    latch = extrude("ch_latch", [(-0.03, -0.106), (-0.022, -0.106), (-0.02, -0.096), (-0.026, -0.094)], 'Z', 0.044, 0.051)
    ob = join([shaft, bar, latch], "Bolt")
    bevel(ob, 0.0012, 2)
    return ob


def lower_receiver():
    prof = [(-0.083, 0.0), (0.108, 0.0), (0.108, -0.006), (0.04, -0.006), (0.034, -0.028), (-0.03, -0.03),
            (-0.07, -0.03), (-0.083, -0.02)]
    lo = extrude("lower", prof, 'X', -0.0122, 0.0122)
    # magazine well with the flared mouth, its opening cut through
    mw = extrude("magwell", [(0.035, 0.0), (0.112, 0.0), (0.114, -0.052), (0.12, -0.066), (0.033, -0.066), (0.033, -0.03)],
                 'X', -0.0146, 0.0146)
    for v in mw.data.vertices:                     # the mouth flares out over its last 2 cm
        t = min(1.0, max(0.0, (-0.046 - v.co.z) / 0.02))
        v.co.x *= 1.0 + 0.09 * t
    cut(mw, box("mag_hole", (-0.0118, 0.0395, -0.08), (0.0118, 0.1085, -0.005)))
    lo = join([lo, mw], "lower")
    # buffer tower behind the grip
    tower = extrude("tower", [(-0.095, 0.0), (-0.076, 0.0), (-0.076, -0.024), (-0.095, -0.018)], 'X', -0.0135, 0.0135)
    lo = join([lo, tower], "lower")
    bevel(lo, 0.0012, 2, 40)
    part(lo, "anod")
    # trigger guard (flat bar loop) and trigger
    tg = extrude("tguard", [(0.037, -0.027), (0.037, -0.05), (-0.03, -0.05), (-0.03, -0.044), (0.031, -0.044), (0.031, -0.027)],
                 'X', -0.0045, 0.0045)
    bevel(tg, 0.0012, 2); part(tg, "anod")
    trig = extrude("trigger", [(0.0, -0.027), (0.005, -0.027), (0.004, -0.036), (0.0, -0.043), (-0.006, -0.045),
                               (-0.004, -0.04), (-0.001, -0.034)], 'X', -0.0026, 0.0026)
    bevel(trig, 0.0008, 1); part(trig, "steel")
    # selector (left), magazine release (right), bolt catch (left), takedown pins
    sel = extrude("selector", [(-0.032, -0.009), (-0.012, -0.012), (-0.012, -0.018), (-0.032, -0.015)], 'X', -0.0145, -0.0122)
    bevel(sel, 0.0008, 1); part(sel, "steel")
    sel_hub = cyl("sel_hub", (-0.0145, -0.012, -0.013), (-0.0122, -0.012, -0.013), 0.0055, 12); part(sel_hub, "steel")
    mrel = cyl("mag_release", (0.0122, 0.03, -0.017), (0.0158, 0.03, -0.017), 0.0042, 12)
    fence = extrude("mrel_fence", [(0.022, -0.008), (0.038, -0.008), (0.038, -0.026), (0.022, -0.026)], 'X', 0.0122, 0.0145)
    bevel(fence, 0.001, 1); part(mrel, "steel"); part(fence, "anod")
    bc = extrude("bolt_catch", [(0.012, 0.0), (0.03, 0.0), (0.032, -0.014), (0.02, -0.016)], 'X', -0.0142, -0.0122)
    bevel(bc, 0.0008, 1); part(bc, "steel")
    for y, z in ((0.1, -0.003), (-0.068, -0.008)):
        part(cyl("pin", (-0.0132, y, z), (0.0132, y, z), 0.0034, 12), "steel")


def pistol_grip():
    prof = [(-0.006, -0.03), (-0.01, -0.045), (-0.008, -0.052), (-0.016, -0.06), (-0.024, -0.072), (-0.027, -0.08),
            (-0.022, -0.086), (-0.03, -0.1), (-0.04, -0.116), (-0.07, -0.12), (-0.077, -0.112), (-0.064, -0.078),
            (-0.054, -0.048), (-0.05, -0.03)]
    g = extrude("grip", prof, 'X', -0.0145, 0.0145)
    bevel(g, 0.0055, 3, 30)
    part(g, "poly")


def buffer_and_stock():
    tube = lathe("buffer", [(-0.083, 0.0), (-0.083, 0.0148), (-0.335, 0.0148), (-0.335, 0.0)], 20)
    nut = lathe("castle_nut", [(-0.096, 0.0), (-0.096, 0.0178), (-0.083, 0.0178), (-0.083, 0.0)], 20)
    notches = []
    for k in range(6):
        a = 2 * math.pi * k / 6 + 0.3
        c = box("notch", (-0.0025, -0.1, -0.003), (0.0025, -0.09, 0.003))
        c.matrix_world = Matrix.Translation((0, 0, BORE_Z)) @ Matrix.Rotation(a, 4, 'Y') @ Matrix.Translation((0, 0, 0.0178))
        apply_xform(c); notches.append(c)
    cut(nut, notches)
    endplate = lathe("endplate", [(-0.083, 0.0), (-0.083, 0.0165), (-0.08, 0.0165), (-0.08, 0.0)], 20)
    sling = extrude("endplate_loop", [(-0.083, 0.0), (-0.074, 0.0), (-0.074, 0.022), (-0.083, 0.022)], 'X', -0.019, -0.0135)
    part(tube, "anod"); part(nut, "steel"); part(endplate, "steel"); part(sling, "steel")
    # 6-position stock: slanted underside, sling slot, rubber butt pad, lock lever
    st = extrude("stock", [(-0.205, 0.052), (-0.205, 0.008), (-0.232, -0.004), (-0.362, -0.047), (-0.372, -0.047),
                           (-0.372, 0.061), (-0.215, 0.058)], 'X', -0.0215, 0.0215)
    cut(st, [box("lighten", (-0.03, -0.3, -0.018), (0.03, -0.25, -0.004)),
             box("sling_slot", (-0.03, -0.352, -0.034), (0.03, -0.338, -0.018))])
    for v in st.data.vertices:                     # narrower towards the top (comb), full width at the toe
        t = min(1.0, max(0.0, (v.co.z + 0.02) / 0.08))
        v.co.x *= 1.0 - 0.28 * t
    bevel(st, 0.004, 3, 30)
    part(st, "poly")
    pad = extrude("buttpad", [(-0.372, -0.049), (-0.384, -0.05), (-0.386, 0.0), (-0.384, 0.063), (-0.372, 0.063)],
                  'X', -0.022, 0.022)
    bevel(pad, 0.004, 3, 30); part(pad, "rubber")
    lever = extrude("stock_lever", [(-0.21, 0.012), (-0.26, -0.002), (-0.262, -0.01), (-0.21, 0.004)], 'X', -0.006, 0.006)
    bevel(lever, 0.0015, 2); part(lever, "poly")


def handguard_and_barrel():
    # delta ring + slip ring at the rear of the handguard
    dr = lathe("delta_ring", [(0.136, 0.0), (0.136, 0.031), (0.15, 0.031), (0.153, 0.0285), (0.153, 0.0)], 32)
    part(dr, "anod")
    # ribbed, oval M4 handguard: ridges round the circumference, a shell over the barrel
    prof = [(0.151, 0.0205)]
    n = 18
    for i in range(n + 1):
        y = 0.153 + (0.312 - 0.153) * i / n
        prof.append((y - 0.0028, 0.0262))
        prof.append((y, 0.0272))
    prof += [(0.314, 0.0262), (0.316, 0.0205)]
    hg = lathe("handguard", prof, 36)
    hg.scale = (1.06, 1.0, 1.0)                  # slightly wider than tall
    hg.location.x = 0.0
    apply_xform(hg)
    # heat-shield vent holes: two rows on top, two underneath (6 each)
    vents = []
    for row_a in (-0.62, 0.62, math.pi - 0.62, math.pi + 0.62):
        for i in range(6):
            y = 0.178 + i * 0.024
            c = cyl("vent", (0, y, 0.0), (0, y, 0.05), 0.0038, 10)
            c.matrix_world = Matrix.Translation((0, 0, BORE_Z)) @ Matrix.Rotation(row_a, 4, 'Y')
            apply_xform(c); vents.append(c)
    cut(hg, vents)
    part(hg, "poly")
    cap = lathe("hg_cap", [(0.312, 0.0), (0.312, 0.0262), (0.322, 0.0255), (0.325, 0.013), (0.325, 0.0)], 32)
    part(cap, "steel")
    # barrel: heavy under the handguard, M203 step after the front sight, then the birdcage
    bar = lathe("barrel", [(0.136, 0.0), (0.136, 0.0098), (0.335, 0.0098), (0.335, 0.0092), (0.438, 0.0092), (0.44, 0.0079),
                           (0.448, 0.0079), (0.45, 0.0086), (0.52, 0.0086), (0.52, 0.0)], 24)
    part(bar, "steel")
    # hollow cage: the bore opens up to 4.7 mm inside it (rifling end at y 0.528)
    fh_prof = [(0.519, 0.0), (0.519, 0.0088), (0.524, 0.0106), (0.569, 0.0106), (0.576, 0.0096), (0.576, 0.0047),
               (0.528, 0.0047), (0.528, 0.0)]
    fh = lathe("flash_hider", fh_prof, 24)
    slots = []
    for a in (0.0, 1.0, -1.0, 2.0, -2.0):            # open top / sides, closed bottom (A2 birdcage)
        c = box("fh_slot", (-0.0015, 0.531, 0.0062), (0.0015, 0.566, 0.02))     # through the wall only
        c.matrix_world = Matrix.Translation((0, 0, BORE_Z)) @ Matrix.Rotation(a, 4, 'Y')
        apply_xform(c); slots.append(c)
    cut(fh, slots)
    part(fh, "steel")
    # front sight base: barrel sleeve + A-frame tower with its window, protective ears and the post
    sleeve = lathe("fsb_sleeve", [(0.326, 0.0), (0.326, 0.0128), (0.364, 0.0128), (0.364, 0.0)], 24)
    tower = extrude("fsb_tower", [(0.324, 0.036), (0.366, 0.036), (0.354, 0.088), (0.354, 0.106), (0.338, 0.106), (0.338, 0.088)],
                    'X', -0.0078, 0.0078)
    cut(tower, [extrude("fsb_window", [(0.334, 0.046), (0.356, 0.046), (0.348, 0.072), (0.342, 0.072)], 'X', -0.02, 0.02),
                box("fsb_ears", (-0.0042, 0.33, 0.083), (0.0042, 0.36, 0.115))])
    lug = box("bayonet_lug", (-0.0042, 0.345, 0.012), (0.0042, 0.362, 0.022))
    fsb = join([sleeve, tower, lug], "fsb")
    bevel(fsb, 0.001, 2, 40)
    part(fsb, "steel")
    post = cyl("front_post", (0, 0.346, 0.082), (0, 0.346, 0.1045), 0.0013, 8); part(post, "steel")
    swivel = lathe("swivel", [(-0.0012, 0.0062), (0.0012, 0.0062), (0.0012, 0.0078), (-0.0012, 0.0078)], 16, cz=0.009, cx=0.352, axis='X')
    part(swivel, "steel")


def carry_handle():
    side = [(-0.088, 0.0578), (-0.088, 0.093), (-0.06, 0.094), (0.046, 0.091), (0.066, 0.075), (0.072, 0.0578)]
    ch = extrude("carry_handle", side, 'X', -0.0095, 0.0095)
    cut(ch, [extrude("ch_window", [(-0.046, 0.0606), (0.05, 0.0606), (0.048, 0.081), (-0.046, 0.0835)], 'X', -0.02, 0.02),
             box("ch_groove", (-0.0035, -0.06, 0.088), (0.0035, 0.04, 0.1))])
    # A2 rear sight: housing with protective ears and the flip aperture
    hs = box("rs_house", (-0.0095, -0.086, 0.09), (0.0095, -0.062, 0.1))
    ears = [box("rs_ear", (s * 0.0095 - (0.004 if s > 0 else 0), -0.082, 0.099), (s * 0.0095 + (0 if s > 0 else 0.004), -0.066, 0.114))
            for s in (-1, 1)]
    ch = join([ch, hs] + ears, "carry_handle")
    bevel(ch, 0.0014, 2, 40)
    part(ch, "anod")
    ap = extrude("aperture", [(-0.0045, 0.097), (0.0045, 0.097), (0.0045, 0.1115), (-0.0045, 0.1115)], 'Y', -0.076, -0.073)
    cut(ap, cyl("ap_hole", (0, -0.08, 0.1045), (0, -0.07, 0.1045), 0.0024, 16))      # A2 large (close-range) aperture
    part(ap, "steel")
    wind = cyl("windage", (0.0095, -0.074, 0.095), (0.0165, -0.074, 0.095), 0.0055, 18); part(wind, "steel")
    elev = cyl("elevation", (-0.0085, -0.074, 0.083), (0.0085, -0.074, 0.083), 0.0085, 24); part(elev, "steel")
    clamp = cyl("clamp_knob", (-0.0095, 0.045, 0.063), (-0.022, 0.045, 0.063), 0.009, 18)
    bevel(clamp, 0.0015, 2); part(clamp, "steel")


def magazine():
    prof = [(0.041, -0.004), (0.107, -0.004), (0.109, -0.06), (0.116, -0.12), (0.127, -0.186), (0.066, -0.194),
            (0.057, -0.13), (0.047, -0.066)]
    m = extrude("Magazine", prof, 'X', -0.0113, 0.0113)
    ribs = []
    for zz in (-0.03, -0.075):                     # reinforcing ribs pressed into the sides
        for s in (-1, 1):
            ribs.append(extrude("mag_rib", [(0.05, zz), (0.104, zz), (0.106, zz - 0.006), (0.052, zz - 0.006)], 'X',
                                s * 0.0113 - (0.0008 if s < 0 else 0), s * 0.0113 + (0.0008 if s > 0 else 0)))
    floor = extrude("mag_floor", [(0.062, -0.188), (0.131, -0.18), (0.133, -0.19), (0.065, -0.2)], 'X', -0.0128, 0.0128)
    m = join([m] + ribs + [floor], "Magazine")
    bevel(m, 0.0011, 2, 40)
    rnd = cyl("cartridge", (0, 0.05, -0.0035), (0, 0.098, -0.0035), 0.0047, 12)
    tip = lathe("bullet", [(0.098, 0.0), (0.098, 0.0047), (0.104, 0.0035), (0.108, 0.0)], 12, cz=-0.0035)
    m["roles"] = True
    return m, join([rnd, tip], "cartridge")


# ================================================================================================ materials

def proc_material(role):
    """Procedural PBR for a role. Returns the material; its node group exposes Color / Roughness / Metallic /
    Normal through named reroute nodes so the bake can route each channel to an emission."""
    m = bpy.data.materials.new("M4_" + role)
    nt = m.node_tree
    for nd in list(nt.nodes):
        nt.nodes.remove(nd)
    N = nt.nodes.new
    L = nt.links.new
    out = N("ShaderNodeOutputMaterial"); bsdf = N("ShaderNodeBsdfPrincipled")
    L(bsdf.outputs[0], out.inputs["Surface"])
    geo = N("ShaderNodeNewGeometry")
    tc = N("ShaderNodeTexCoord")
    # edges: how far a small-radius bevel normal turns away from the true normal (independent of mesh density)
    bv = N("ShaderNodeBevel"); bv.inputs["Radius"].default_value = 0.0012; bv.samples = 8
    dif = N("ShaderNodeVectorMath"); dif.operation = 'DISTANCE'
    L(bv.outputs["Normal"], dif.inputs[0]); L(geo.outputs["Normal"], dif.inputs[1])
    edge = N("ShaderNodeMapRange"); edge.inputs["From Min"].default_value = 0.08; edge.inputs["From Max"].default_value = 0.35
    L(dif.outputs["Value"], edge.inputs["Value"])
    # break the wear up with noise
    nz = N("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 90.0; nz.inputs["Detail"].default_value = 8.0
    L(tc.outputs["Object"], nz.inputs["Vector"])
    wear = N("ShaderNodeMath"); wear.operation = 'MULTIPLY'
    nzr = N("ShaderNodeMapRange"); nzr.inputs["From Min"].default_value = 0.45; nzr.inputs["From Max"].default_value = 0.62
    L(nz.outputs["Fac"], nzr.inputs["Value"])
    L(edge.outputs["Result"], wear.inputs[0]); L(nzr.outputs["Result"], wear.inputs[1])
    # grime in the cavities: AO node
    ao = N("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = 0.012; ao.samples = 16
    grime = N("ShaderNodeMapRange"); grime.inputs["From Min"].default_value = 0.35; grime.inputs["From Max"].default_value = 0.95
    grime.inputs["To Min"].default_value = 1.0; grime.inputs["To Max"].default_value = 0.0
    L(ao.outputs["AO"], grime.inputs["Value"])
    # large blotchy variation (handling marks, uneven finish)
    big = N("ShaderNodeTexNoise"); big.inputs["Scale"].default_value = 14.0; big.inputs["Detail"].default_value = 3.0
    L(tc.outputs["Object"], big.inputs["Vector"])

    spec = {  # base, worn colour, metal (base, worn), rough (base, worn, grime add), wear amount, bump
        # satin black anodising, matte polymer, grey parkerised steel, grey-green anodised magazine
        "anod":  ((0.058, 0.058, 0.061), (0.52, 0.52, 0.54), (0.3, 1.0), (0.58, 0.34, 0.2), 0.75, ("noise", 900.0, 0.06)),
        "poly":  ((0.036, 0.036, 0.035), (0.1, 0.097, 0.092), (0.0, 0.0), (0.7, 0.82, 0.12), 0.45, ("noise", 1400.0, 0.15)),
        "steel": ((0.085, 0.085, 0.082), (0.45, 0.45, 0.45), (0.55, 1.0), (0.62, 0.3, 0.2), 0.85, ("noise", 700.0, 0.1)),
        "mag":   ((0.09, 0.093, 0.084), (0.5, 0.5, 0.5), (0.45, 1.0), (0.56, 0.34, 0.18), 0.8, ("noise", 800.0, 0.06)),
        "rubber": ((0.025, 0.025, 0.025), (0.06, 0.06, 0.06), (0.0, 0.0), (0.85, 0.9, 0.05), 0.3, ("noise", 1600.0, 0.3)),
        "brass": ((0.78, 0.56, 0.26), (0.85, 0.7, 0.4), (1.0, 1.0), (0.35, 0.25, 0.2), 0.3, ("noise", 600.0, 0.02)),
    }[role]
    base, worn, (mb, mw), (rb, rw, rg), wamt, (_, bscale, bstr) = spec
    wsc = N("ShaderNodeMath"); wsc.operation = 'MULTIPLY'; wsc.inputs[1].default_value = wamt; wsc.use_clamp = True
    L(wear.outputs[0], wsc.inputs[0])
    c0 = N("ShaderNodeMix"); c0.data_type = 'RGBA'
    c0.inputs["A"].default_value = (*base, 1); c0.inputs["B"].default_value = (*worn, 1)
    L(wsc.outputs[0], c0.inputs["Factor"])
    # finish variation and grime darken the colour
    var = N("ShaderNodeMapRange"); var.inputs["To Min"].default_value = 0.85; var.inputs["To Max"].default_value = 1.12
    L(big.outputs["Fac"], var.inputs["Value"])
    gd = N("ShaderNodeMapRange"); gd.inputs["To Min"].default_value = 1.0; gd.inputs["To Max"].default_value = 0.55
    L(grime.outputs["Result"], gd.inputs["Value"])
    k = N("ShaderNodeMath"); k.operation = 'MULTIPLY'
    L(var.outputs["Result"], k.inputs[0]); L(gd.outputs["Result"], k.inputs[1])
    col = N("ShaderNodeVectorMath"); col.operation = 'SCALE'
    L(c0.outputs["Result"], col.inputs[0]); L(k.outputs[0], col.inputs["Scale"])
    met = N("ShaderNodeMapRange"); met.inputs["To Min"].default_value = mb; met.inputs["To Max"].default_value = mw
    L(wsc.outputs[0], met.inputs["Value"])
    rr = N("ShaderNodeMapRange"); rr.inputs["To Min"].default_value = rb; rr.inputs["To Max"].default_value = rw
    L(wsc.outputs[0], rr.inputs["Value"])
    radd = N("ShaderNodeMath"); radd.operation = 'MULTIPLY_ADD'; radd.use_clamp = True
    L(grime.outputs["Result"], radd.inputs[0]); radd.inputs[1].default_value = rg; L(rr.outputs["Result"], radd.inputs[2])
    rv = N("ShaderNodeMath"); rv.operation = 'MULTIPLY_ADD'; rv.use_clamp = True
    L(big.outputs["Fac"], rv.inputs[0]); rv.inputs[1].default_value = 0.12; L(radd.outputs[0], rv.inputs[2])
    rfin = N("ShaderNodeMath"); rfin.operation = 'SUBTRACT'; rfin.use_clamp = True
    L(rv.outputs[0], rfin.inputs[0]); rfin.inputs[1].default_value = 0.06
    # micro surface: stipple on polymer, fine finish on metal
    bn = N("ShaderNodeTexNoise"); bn.inputs["Scale"].default_value = bscale; bn.inputs["Detail"].default_value = 2.0
    L(tc.outputs["Object"], bn.inputs["Vector"])
    bump = N("ShaderNodeBump"); bump.inputs["Strength"].default_value = bstr; bump.inputs["Distance"].default_value = 0.0004
    L(bn.outputs["Fac"], bump.inputs["Height"])
    L(col.outputs[0], bsdf.inputs["Base Color"]); L(met.outputs["Result"], bsdf.inputs["Metallic"])
    L(rfin.outputs[0], bsdf.inputs["Roughness"]); L(bump.outputs["Normal"], bsdf.inputs["Normal"])
    # taps for the bake
    for nm, sock in (("TAP_color", col.outputs[0]), ("TAP_rough", rfin.outputs[0]), ("TAP_metal", met.outputs["Result"])):
        rt = N("NodeReroute"); rt.name = nm; L(sock, rt.inputs[0])
    m["bsdf"] = bsdf.name; m["out"] = out.name
    return m


# ================================================================================================ build

def build():
    upper_receiver()
    lower_receiver()
    pistol_grip()
    buffer_and_stock()
    handguard_and_barrel()
    carry_handle()
    bolt = charging_handle()
    mag, cart = magazine()
    mats = {r: proc_material(r) for r in ROLE_IDX}
    for ob in PARTS:
        ob.data.materials.append(mats[ob["role"]])
    body = join(PARTS, "M4")
    bolt.data.materials.append(mats["steel"])
    mag.data.materials.append(mats["mag"])
    cart.data.materials.append(mats["brass"])
    mag = join([mag, cart], "Magazine")
    for ob in (body, bolt, mag):
        for p in ob.data.polygons:
            p.use_smooth = True
        wn = ob.modifiers.new("wn", 'WEIGHTED_NORMAL'); wn.keep_sharp = True; wn.weight = 50
        _apply_mod(ob, wn)
        with bpy.context.temp_override(object=ob, active_object=ob, selected_objects=[ob], selected_editable_objects=[ob]):
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40), keep_sharp_edges=True)
    return body, bolt, mag, mats


def unwrap(obs):
    for ob in obs:            # triangulate first: the delivery mesh, the bake and the engine all see the same triangles
        tm = ob.modifiers.new("tri", 'TRIANGULATE'); tm.quad_method = 'BEAUTY'; tm.ngon_method = 'BEAUTY'
        _apply_mod(ob, tm)
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(55), island_margin=0.004, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.004, rotate=True)
    bpy.ops.object.mode_set(mode='OBJECT')


def bake_set(obs, mats, out_dir):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'
    sc.render.bake.margin = 8
    def img(name, nc):
        im = bpy.data.images.new(name, TEX_RES, TEX_RES, alpha=False, float_buffer=False)
        im.generated_color = (1, 0, 1, 1)         # magenta = never written (diagnostics)
        if nc:
            im.colorspace_settings.name = 'Non-Color'
        return im
    targets = {}
    for o in bpy.context.scene.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]

    def route(tap):
        """Every material: its TAP socket -> emission -> output (or restore the BSDF for tap None)."""
        for m in mats.values():
            nt = m.node_tree
            out = nt.nodes[m["out"]]
            for l in list(out.inputs["Surface"].links):
                nt.links.remove(l)
            if tap is None:
                nt.links.new(nt.nodes[m["bsdf"]].outputs[0], out.inputs["Surface"])
            else:
                em = nt.nodes.get("_em") or nt.nodes.new("ShaderNodeEmission")
                em.name = "_em"
                nt.links.new(nt.nodes[tap].outputs[0], em.inputs["Color"])
                nt.links.new(em.outputs[0], out.inputs["Surface"])

    def set_target(im):
        for m in mats.values():
            nt = m.node_tree
            t = nt.nodes.get("_bake") or nt.nodes.new("ShaderNodeTexImage")
            t.name = "_bake"; t.image = im
            nt.nodes.active = t

    def run(kind, name, nc, tap=None, samples=8, **kw):
        im = img(name, nc)
        set_target(im)
        route(tap)
        sc.cycles.samples = samples
        r = bpy.ops.object.bake(type=kind, margin=8, use_clear=False, **kw)
        assert r == {'FINISHED'}
        import numpy as _np
        _a = _np.empty(TEX_RES * TEX_RES * 4, dtype=_np.float32); im.pixels.foreach_get(_a); _a = _a.reshape(-1, 4)
        print("BAKE %-8s nan %d  unwritten(magenta) %d  zero %d" % (name, int(_np.isnan(_a[:, :3]).any(1).sum()),
              int(((_a[:, 0] > 0.99) & (_a[:, 1] < 0.01) & (_a[:, 2] > 0.99)).sum()), int((_a[:, :3].max(1) < 1e-4).sum())))
        # texels no face covered (sub-texel slivers) keep the marker colour: give them a neutral value
        fb = {"T_M4_BC": (0.16, 0.16, 0.165), "T_M4_R": (0.6,) * 3, "T_M4_M": (0.0,) * 3, "T_M4_AO": (1.0,) * 3,
              "T_M4_N": (0.5, 0.5, 1.0)}[name]
        _mk = (_a[:, 0] > 0.99) & (_a[:, 1] < 0.01) & (_a[:, 2] > 0.99)
        _a[_mk, :3] = fb; im.pixels.foreach_set(_a.ravel())
        targets[name] = im
        return im

    bc = run('EMIT', "T_M4_BC", False, "TAP_color", 16)
    ro = run('EMIT', "T_M4_R", True, "TAP_rough", 16)
    me = run('EMIT', "T_M4_M", True, "TAP_metal", 16)
    sc.world = sc.world or bpy.data.worlds.new("w")
    sc.world.light_settings.distance = 0.02
    ao = run('AO', "T_M4_AO", True, None, 64)
    nm = run('NORMAL', "T_M4_N", True, None, 16, normal_space='TANGENT')
    route(None)
    import numpy as np
    def arr(im):
        a = np.empty(TEX_RES * TEX_RES * 4, dtype=np.float32); im.pixels.foreach_get(a); return a.reshape(-1, 4)
    orm = np.ones((TEX_RES * TEX_RES, 4), dtype=np.float32)
    A, R, M = arr(ao), arr(ro), arr(me)
    orm[:, 0] = A[:, 0]; orm[:, 1] = R[:, 0]; orm[:, 2] = M[:, 0]
    ormi = img("T_M4_ORM", True); ormi.pixels.foreach_set(orm.ravel())
    # AO also darkens the base colour a little (engines without AO maps)
    B = arr(bc); B[:, :3] *= (0.55 + 0.45 * A[:, :1]); bc.pixels.foreach_set(B.ravel())
    os.makedirs(out_dir, exist_ok=True)
    for im in (bc, ormi, nm):
        im.filepath_raw = os.path.join(out_dir, im.name + ".png"); im.file_format = 'PNG'; im.save()
    return bc, ormi, nm


def delivery_material(bc, orm, nm):
    m = bpy.data.materials.new("M4")
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    t1 = nt.nodes.new("ShaderNodeTexImage"); t1.image = bc
    t2 = nt.nodes.new("ShaderNodeTexImage"); t2.image = orm
    t3 = nt.nodes.new("ShaderNodeTexImage"); t3.image = nm
    sep = nt.nodes.new("ShaderNodeSeparateColor"); nmap = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(t1.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(t2.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    nt.links.new(t3.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def empties():
    for nm, loc in (("Muzzle", (0, 0.578, BORE_Z)), ("Ejection", (0.015, 0.04, 0.03)),
                    ("SightRear", (0, -0.0745, 0.1045)), ("SightFront", (0, 0.346, 0.1045))):
        e = bpy.data.objects.new(nm, None); e.location = loc
        bpy.context.scene.collection.objects.link(e)


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    body, bolt, mag, mats = build()
    obs = [body, bolt, mag]
    unwrap(obs)
    tex_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../source_assets/generated/m4")
    bc, orm, nm = bake_set(obs, mats, tex_dir)
    dm = delivery_material(bc, orm, nm)
    for ob in obs:
        ob.data.materials.clear(); ob.data.materials.append(dm)
    empties()
    for ob in obs:
        print("M4 PART %-10s tris %6d  dims %s" % (ob.name, tri_count(ob), tuple(round(d, 3) for d in ob.dimensions)))
    print("M4 TOTAL tris", sum(tri_count(o) for o in obs))
    if OUT:
        bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=False, export_yup=True,
                                  export_image_format='AUTO', export_apply=True)
        print("EXPORTED", OUT)
    if REVIEW:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(REVIEW, "m4_master.blend"))


if __name__ == "__main__":
    main()
