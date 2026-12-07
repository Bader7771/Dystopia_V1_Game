"""Bow and revolver from the user's models, rebuilt into the game's held-item layout.

Sources (copied from the user's files, untouched): source_assets/models/user_2026_12_05/
    bow.glb       Sketchfab recurve bow: riser with two dark wraps, two limbs, tip nocks, a baked straight string
    revolver.glb  Sketchfab "revolver from Rust": rusty steel, cloth-wrapped grip, one 13.7k-tri mesh

Outputs (replace the old procedural models from make_weapons.py / make_military_items.py):
    assets/models/items/bow.glb       Riser, LimbUpper, LimbLower (pivots at the wraps), TipUpper / TipLower (string
                                      ends, children of the limbs), Nock (string at rest), ArrowRest
    assets/models/items/revolver.glb  Revolver (frame, barrel, grip), Cylinder (swings out / spins), Muzzle,
                                      SightFront, SightRear, CylinderAxis, CylinderHinge
    assets/icons/bow.png, revolver.png

Item space (Blender axes; Godot: x, z, -y): see scripts/weapons/hold_profiles.gd.
    bow       grip at the origin, limbs along Z (upper +Z), belly toward +Y, string behind it at -Y.
              The baked string is removed: the viewmodel draws its own (StringA / StringB) so it can be drawn back.
    revolver  trigger at the origin, bore along +Y.

Run:  blender -b -P tools/blender/make_user_weapons.py -- [--bow] [--revolver] [--m4] [--icons] [--review]
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "source_assets/models/user_2026_12_05"
ITEMS = ROOT / "assets/models/items"
ICONS = ROOT / "assets/icons"
REVIEW = ROOT / "review/user_weapons"

BOW_LENGTH = 1.2          # tip to tip (m); the old bow was 1.29
REVOLVER_LENGTH = 0.265   # grip heel to muzzle (m), as the old revolver
M4_SRC = ROOT / "source_assets/models/user_2026_12_05b/m4_carbine_rifle.glb"
M4_LENGTH = 0.84          # butt to flash hider (m): M4 carbine, stock extended
M4_DROP = ("Object_13", "Object_16", "Object_17", "Object_18")   # engraved rail numbers: thousands of 1 mm islands
M4_DECIMATE = 0.12        # the source is ~545k tris after the lettering: far too heavy for a held weapon
# landmarks measured on the source (orthographic grid renders; source units, +Y muzzle, +Z up, +X right side)
M4_TRIGGER = (0.0, -0.30, -0.24)   # middle of the trigger blade
M4_BORE_Z = 0.201                  # flash hider axis
M4_MUZZLE_Y = 2.573
M4_SIGHT_Z = 0.615                 # reflex window centre = front post tip (co-witness)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_mesh(path):
    bpy.ops.import_scene.gltf(filepath=str(path))
    o = next(o for o in bpy.data.objects if o.type == 'MESH')
    # bake the Sketchfab node transforms into the mesh, drop the empties
    o.data.transform(o.matrix_world)
    o.parent = None
    o.matrix_world = Matrix.Identity(4)
    for e in [x for x in bpy.data.objects if x.type == 'EMPTY']:
        bpy.data.objects.remove(e)
    return o


def loose_parts(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    seen, parts = set(), []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, comp = [v], []
        seen.add(v.index)
        while stack:
            x = stack.pop()
            comp.append(x.index)
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen:
                    seen.add(y.index)
                    stack.append(y)
        parts.append(np.array(comp))
    bm.free()
    return parts


def verts(obj):
    co = np.empty(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


def split_parts(obj, groups):
    """groups: {name: vertex indices of the ORIGINAL mesh}. Each group becomes its own object; obj keeps the rest.
    Returns {name: object}."""
    src = obj.data.copy()
    n = len(src.vertices)
    out = {}
    taken = np.zeros(n, bool)
    for name, idx in list(groups.items()) + [(None, None)]:
        keep = np.zeros(n, bool)
        if name is None:
            keep = ~taken
            target = obj
        else:
            keep[idx] = True
            taken |= keep
            target = obj.copy()
            target.data = src.copy()
            target.name = name
            target.data.name = name
            bpy.context.scene.collection.objects.link(target)
            out[name] = target
        target.data = src.copy() if name is None else target.data
        bm = bmesh.new()
        bm.from_mesh(target.data)
        bm.verts.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not keep[v.index]], context='VERTS')
        bm.to_mesh(target.data)
        bm.free()
    bpy.data.meshes.remove(src)
    return out


def transform_all(objs, M):
    for o in objs:
        o.data.transform(M)
        if M.determinant() < 0:
            o.data.flip_normals()


def set_pivot(obj, p):
    obj.data.transform(Matrix.Translation(-Vector(p)))
    obj.location = Vector(p)


def empty(name, loc, parent=None):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.01
    bpy.context.scene.collection.objects.link(e)
    if parent is not None:
        e.parent = parent
        e.location = Vector(loc) - parent.location
    else:
        e.location = Vector(loc)
    return e


def shrink_images(size):
    for img in bpy.data.images:
        if img.size[0] > size:
            img.scale(size, size)


def export(path, objs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=str(path), export_format='GLB', use_selection=True, export_animations=False,
                              export_image_format='JPEG', export_image_quality=92)
    print("EXPORTED", path)


# ------------------------------------------------------------------------------------------------ bow

def build_bow():
    reset()
    o = import_mesh(SRC / "bow.glb")
    o.name = "Riser"
    P = verts(o)
    parts = loose_parts(o)
    # tip nocks: the parts at both ends of the bow's long (first principal) axis
    C = P - P.mean(0)
    axis = np.linalg.svd(C, full_matrices=False)[2][0]
    t_all = C @ axis
    ends = sorted(parts, key=lambda c: t_all[c].mean())
    A, B = P[ends[0]].mean(0), P[ends[-1]].mean(0)
    if A[2] < B[2]:                       # A = the upper tip (the source stands it with A higher)
        A, B = B, A
    d = (B - A) / np.linalg.norm(B - A)
    L = np.linalg.norm(B - A)

    def t_of(c):
        return (P[c] - A) @ d / L

    def off_line(c):
        q = P[c] - A
        return np.linalg.norm(q - np.outer(q @ d, d), axis=1)

    # the baked string: thin straight parts that run along the tip-to-tip line, between the nocks
    string = [c for c in parts if off_line(c).max() < 0.032 and off_line(c).max() - off_line(c).min() < 0.02
              and t_of(c).max() - t_of(c).min() > 0.1]
    s_idx = np.concatenate(string)
    print("BOW string parts", [len(c) for c in string], "verts", len(s_idx))
    s_t = t_of(s_idx)
    s_top, s_bot = P[s_idx[np.argmin(s_t)]], P[s_idx[np.argmax(s_t)]]
    rest = [c for c in parts if not any(c is s for s in string)]
    # the two dark wraps are short parts near 30 % and 62 % of the length: the limbs hinge there
    big = max(rest, key=len)                               # riser body
    riser_t = t_of(big)
    t_up, t_lo = riser_t.min(), riser_t.max()
    wraps = [c for c in rest if c is not big and t_of(c).min() > t_up - 0.02 and t_of(c).max() < t_lo + 0.02
             and t_of(c).max() - t_of(c).min() < 0.08]
    t_grip = (t_up + t_lo) * 0.5
    upper = [c for c in rest if c is not big and not any(c is w for w in wraps) and t_of(c).mean() < t_grip]
    lower = [c for c in rest if c is not big and not any(c is w for w in wraps) and t_of(c).mean() > t_grip]
    print("BOW riser t %.3f..%.3f, wraps %d, upper parts %d, lower parts %d" % (t_up, t_lo, len(wraps), len(upper), len(lower)))

    # frame: Z up the bow (toward the upper tip), Y from the string toward the riser (the belly faces forward)
    grip_pt = A + d * L * t_grip
    near = P[big][np.abs(riser_t - t_grip) < 0.03]
    riser_c = near.mean(0)
    s_line = s_top + (s_bot - s_top) * (((riser_c - s_top) @ (s_bot - s_top)) / np.sum((s_bot - s_top) ** 2))
    y = riser_c - s_line
    y -= (y @ d) * d
    y /= np.linalg.norm(y)
    z = -d
    x = np.cross(y, z)
    R = np.array([x, y, z])                                # rows: new axes in source coordinates
    k = BOW_LENGTH / L
    origin = riser_c

    def to_item(p):
        return k * (R @ (np.asarray(p) - origin))

    M = Matrix.Scale(k, 4) @ Matrix(np.vstack([np.hstack([R, np.zeros((3, 1))]), [0, 0, 0, 1]]).tolist()) \
        @ Matrix.Translation(Vector(-origin))
    # separate: string (deleted), limbs
    sp = split_parts(o, {"LimbUpper": np.concatenate(upper), "LimbLower": np.concatenate(lower), "String": s_idx})
    up_obj, lo_obj = sp["LimbUpper"], sp["LimbLower"]
    bpy.data.objects.remove(sp["String"])
    transform_all([o, up_obj, lo_obj], M)
    piv_up = to_item(A + d * L * (t_up + 0.022))
    piv_lo = to_item(A + d * L * (t_lo - 0.022))
    piv_up[0] = piv_lo[0] = 0.0
    set_pivot(up_obj, piv_up)
    set_pivot(lo_obj, piv_lo)
    tip_u, tip_l = to_item(s_top), to_item(s_bot)
    empty("TipUpper", tip_u, up_obj)
    empty("TipLower", tip_l, lo_obj)
    # string at rest, at arrow height (7 cm above the grip, as before)
    nz = 0.07
    f = (nz - tip_l[2]) / (tip_u[2] - tip_l[2])
    nock = tip_l + (tip_u - tip_l) * f
    empty("Nock", nock)
    # arrow rest: on the riser's left flank (the arrow side for a right-handed draw) at nock height
    RP = verts(o)
    band = RP[np.abs(RP[:, 2] - nz) < 0.012]
    rest_p = (band[:, 0].min() - 0.002, band[:, 1].mean(), nz) if len(band) else (-0.02, 0.0, nz)
    empty("ArrowRest", rest_p)
    shrink_images(1024)
    for ob in (o, up_obj, lo_obj):
        for p in ob.data.polygons:
            p.use_smooth = True
    print("BOW tip-to-tip %.3f m, brace (grip to string) %.3f m, nock %s, arrow rest %s, pivots %s %s" % (
        np.linalg.norm(tip_u - tip_l), -nock[1], np.round(nock, 3), np.round(rest_p, 3), np.round(piv_up, 3),
        np.round(piv_lo, 3)))
    for ob in (o, up_obj, lo_obj):
        print("  %-10s tris %d" % (ob.name, sum(len(p.vertices) - 2 for p in ob.data.polygons)))
    export(ITEMS / "bow.glb", [o, up_obj, lo_obj] + [e for e in bpy.data.objects if e.type == 'EMPTY'])


# ------------------------------------------------------------------------------------------------ revolver

def build_revolver():
    reset()
    o = import_mesh(SRC / "revolver.glb")
    o.name = "Revolver"
    P = verts(o)
    parts = loose_parts(o)
    # source: barrel along +X, up +Z. The cylinder = the parts inside the frame window round its axis.
    lo_b, hi_b = np.array([-0.34, -0.27, 0.87]), np.array([0.21, 0.27, 1.45])
    cyl = [c for c in parts if (P[c] >= lo_b).all() and (P[c] <= hi_b).all()]
    c_idx = np.concatenate(cyl)
    cp = P[c_idx]
    axis_z = (cp[:, 2].min() + cp[:, 2].max()) * 0.5
    cyl_x = (cp[:, 0].min(), cp[:, 0].max())
    radius = (cp[:, 1].max() - cp[:, 1].min()) * 0.5
    print("REVOLVER cylinder parts %d (%d verts), axis z %.3f, x %.3f..%.3f, radius %.3f" % (
        len(cyl), len(c_idx), axis_z, cyl_x[0], cyl_x[1], radius))
    # trigger: the thin blade under the frame, in front of the grip
    trig = [c for c in parts if (P[c][:, 0] > -0.56).all() and (P[c][:, 0] < -0.28).all()
            and (P[c][:, 2] > 0.4).all() and (P[c][:, 2] < 0.85).all() and np.ptp(P[c][:, 1]) < 0.06]
    tp = P[np.concatenate(trig)] if trig else np.array([[-0.42, 0, 0.6]])
    trigger = np.array([tp[:, 0].mean(), 0.0, tp[:, 2].mean()])
    print("REVOLVER trigger parts %d at %s" % (len(trig), np.round(trigger, 3)))
    k = REVOLVER_LENGTH / (P[:, 0].max() - P[:, 0].min())
    # item = k * Rz(+90) * (p - trigger): +X -> +Y (bore forward)
    Rz = Matrix.Rotation(math.radians(90), 4, 'Z')
    M = Matrix.Scale(k, 4) @ Rz @ Matrix.Translation(Vector(-trigger))

    def to_item(p):
        return np.array(M @ Vector(p))

    cyl_obj = split_parts(o, {"Cylinder": c_idx})["Cylinder"]
    transform_all([o, cyl_obj], M)
    Q = verts(o)
    muzzle = to_item((P[:, 0].max(), 0.0, axis_z))
    # sights: top of the frame near the muzzle / at the back strap (highest points in those stretches)
    front = Q[Q[:, 1] > muzzle[1] - 0.03]
    rear = Q[(Q[:, 1] < to_item((cyl_x[0], 0, 0))[1]) & (Q[:, 1] > to_item((cyl_x[0], 0, 0))[1] - 0.05)]
    sight_front = (0.0, float(front[np.argmax(front[:, 2]), 1]), float(front[:, 2].max()))
    sight_rear = (0.0, float(rear[np.argmax(rear[:, 2]), 1]), float(rear[:, 2].max()))
    axis_p = to_item(((cyl_x[0] + cyl_x[1]) * 0.5, 0.0, axis_z))
    r_item = radius * k
    front_y = to_item((cyl_x[1], 0, 0))[1]
    # crane hinge: left of and below the cylinder, at its front face (it swings out to the left)
    hinge = (-0.55 * r_item, front_y - 0.004, axis_p[2] - 0.8 * r_item)
    empty("Muzzle", muzzle)
    empty("SightFront", sight_front)
    empty("SightRear", sight_rear)
    empty("CylinderAxis", axis_p)
    empty("CylinderHinge", hinge)
    for ob in (o, cyl_obj):
        for p in ob.data.polygons:
            p.use_smooth = True
    print("REVOLVER scale %.4f, length %.3f, muzzle %s, sights %s / %s, cylinder axis %s, hinge %s" % (
        k, k * (P[:, 0].max() - P[:, 0].min()), np.round(muzzle, 3), np.round(sight_front, 3), np.round(sight_rear, 3),
        np.round(axis_p, 3), np.round(hinge, 3)))
    allq = np.vstack([Q, verts(cyl_obj)])
    print("REVOLVER bounds", allq.min(0).round(3), allq.max(0).round(3))
    export(ITEMS / "revolver.glb", [o, cyl_obj] + [e for e in bpy.data.objects if e.type == 'EMPTY'])


# ------------------------------------------------------------------------------------------------ M4

def _islands(bm):
    seen, out = set(), []
    for f in bm.faces:
        if f.index in seen:
            continue
        st, comp = [f], []
        seen.add(f.index)
        while st:
            x = st.pop()
            comp.append(x)
            for e in x.edges:
                for g in e.link_faces:
                    if g.index not in seen:
                        seen.add(g.index)
                        st.append(g)
        out.append(comp)
    return out


def _blacken(src, name):
    """Black anodised / polymer finish from the source albedo: keep its value detail, drop its hue."""
    w, h = src.size
    px = np.array(src.pixels[:], dtype=np.float32).reshape(-1, 4)
    lum = px[:, 0] * 0.2126 + px[:, 1] * 0.7152 + px[:, 2] * 0.0722
    v = np.clip(0.045 + lum * 0.3, 0, 1)
    out = np.empty_like(px)
    out[:, 0], out[:, 1], out[:, 2], out[:, 3] = v * 0.97, v * 0.985, v, 1.0
    img = bpy.data.images.new(name, w, h, alpha=False)
    img.pixels = out.ravel()
    img.pack()
    return img


def _dull(src, name):
    """Anodised / polymer: the source map marks the receiver and magazine as smooth bare metal, which mirrors the sky
    and reads silver. Keep its detail, but rougher (0.45..0.9) and only a little metallic."""
    w, h = src.size
    px = np.array(src.pixels[:], dtype=np.float32).reshape(-1, 4).copy()
    px[:, 1] = 0.45 + px[:, 1] * 0.45
    px[:, 2] = px[:, 2] * 0.3
    px[:, 3] = 1.0
    img = bpy.data.images.new(name, w, h, alpha=False, is_data=True)
    img.pixels = px.ravel()
    img.pack()
    return img


def build_m4():
    reset()
    bpy.ops.import_scene.gltf(filepath=str(M4_SRC))
    for o in [o for o in bpy.data.objects if o.type == 'MESH']:
        if o.name in M4_DROP:
            bpy.data.objects.remove(o)
            continue
        o.data.transform(o.matrix_world)
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
    for e in [x for x in bpy.data.objects if x.type == 'EMPTY']:
        bpy.data.objects.remove(e)
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    body.name = "M4"
    mat = body.data.materials[0]
    img_bc = next(n.image for n in mat.node_tree.nodes if n.type == 'TEX_IMAGE' and n.image.name == "Image_0")
    img_orm = bpy.data.images["Image_1"]
    img_tr = bpy.data.images["Image_3"]

    # ---- the reflex sight's glass (transmission map): removed, the frame stays (the viewmodel shader is opaque)
    tw, th = img_tr.size
    trp = np.array(img_tr.pixels[:], dtype=np.float32).reshape(th, tw, 4)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    uv = bm.loops.layers.uv.active
    glass = []
    for f in bm.faces:
        c = f.calc_center_median()
        if not (-0.5 < c.y < 0.05 and c.z > 0.45):
            continue
        u = sum(l[uv].uv.x for l in f.loops) / len(f.loops)
        v = sum(l[uv].uv.y for l in f.loops) / len(f.loops)
        if trp[int((v % 1) * (th - 1)), int((u % 1) * (tw - 1)), 0] > 0.5:
            glass.append(f)
    bmesh.ops.delete(bm, geom=glass, context='FACES')
    # ---- parts the viewmodel animates: the magazine (drops on reload) and the charging handle (pulled)
    bm.faces.ensure_lookup_table()
    mag, bolt = [], []
    for comp in _islands(bm):
        P = np.array([list(v.co) for f in comp for v in f.verts])
        lo, hi = P.min(0), P.max(0)
        if lo[1] > -0.1 and hi[1] < 0.45 and lo[2] > -1.0 and hi[2] < -0.11 and np.abs(P[:, 0]).max() < 0.11:
            mag += comp
        elif lo[1] > -0.62 and hi[1] < -0.45 and lo[2] > 0.30 and hi[2] < 0.37 and np.abs(P[:, 0]).max() < 0.16:
            bolt += comp
    bm.to_mesh(body.data)
    print("M4 glass faces removed %d, magazine faces %d, charging handle faces %d" % (len(glass), len(mag), len(bolt)))
    mag_v = sorted({v.index for f in mag for v in f.verts})
    bolt_v = sorted({v.index for f in bolt for v in f.verts})
    bm.free()
    groups = {}
    if mag_v:
        groups["Magazine"] = np.array(mag_v)
    if bolt_v:
        groups["Bolt"] = np.array(bolt_v)
    parts = split_parts(body, groups)
    objs = [body] + list(parts.values())

    # ---- weight: collapse-decimate every part
    for o in objs:
        before = sum(len(p.vertices) - 2 for p in o.data.polygons)
        md = o.modifiers.new("dec", 'DECIMATE')
        md.ratio = M4_DECIMATE
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier=md.name)
        print("M4 %-9s %7d -> %6d tris" % (o.name, before, sum(len(p.vertices) - 2 for p in o.data.polygons)))

    # ---- item space: trigger at the origin, real length, +Y muzzle, +Z up, +X right (as m4_model.py)
    allp = np.vstack([verts(o) for o in objs])
    k = M4_LENGTH / (allp[:, 1].max() - allp[:, 1].min())
    M = Matrix.Scale(k, 4) @ Matrix.Translation(-Vector(M4_TRIGGER))
    transform_all(objs, M)

    def it(p):
        return np.array(M @ Vector(p))

    Q = verts(body)
    post = Q[(Q[:, 1] > it((0, 1.8, 0))[1]) & (Q[:, 1] < it((0, 2.15, 0))[1]) & (np.abs(Q[:, 0]) < 0.006)]
    front_tip = post[np.argmax(post[:, 2])]
    sight_z = float(it((0, 0, M4_SIGHT_Z))[2])
    muzzle = it((0, M4_MUZZLE_Y, M4_BORE_Z))
    empty("Muzzle", (0.0, float(muzzle[1]), float(muzzle[2])))
    empty("SightFront", (0.0, float(front_tip[1]), sight_z))
    empty("SightRear", (0.0, float(it((0, -0.25, 0))[1]), sight_z))
    empty("Ejection", (float(it((0.13, 0, 0))[0]), float(it((0, 0.12, 0))[1]), float(it((0, 0, 0.3))[2])))
    for nm, o in parts.items():
        P = verts(o)
        c = (P.min(0) + P.max(0)) * 0.5
        set_pivot(o, (0.0, float(c[1]), float(P[:, 2].max())) if nm == "Magazine" else tuple(c))
    for o in objs:
        for p in o.data.polygons:
            p.use_smooth = True

    # ---- material: black finish; roughness / metal from the source map; no emission / transmission
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    tbc = nt.nodes.new("ShaderNodeTexImage")
    tbc.image = _blacken(img_bc, "T_M4U_BC")
    torm = nt.nodes.new("ShaderNodeTexImage")
    img_orm.colorspace_settings.name = 'Non-Color'
    torm.image = _dull(img_orm, "T_M4U_ORM")
    torm.image.colorspace_settings.name = 'Non-Color'
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tbc.outputs[0], bsdf.inputs["Base Color"])
    nt.links.new(torm.outputs[0], sep.inputs[0])
    nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs[2], bsdf.inputs["Metallic"])
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    mat.name = "M4U"
    for im in list(bpy.data.images):
        if im.name in ("Image_0", "Image_1", "Image_2", "Image_3", "Image_4"):
            bpy.data.images.remove(im)
    shrink_images(2048)
    tot = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    allq = np.vstack([verts(o) + np.array(o.location) for o in objs])
    print("M4 scale %.4f, tris %d, bounds %s %s, muzzle %s, sight z %.4f, front post %s" % (
        k, tot, allq.min(0).round(3), allq.max(0).round(3), np.round(muzzle, 3), sight_z, np.round(front_tip, 3)))
    export(ITEMS / "m4.glb", objs + [e for e in bpy.data.objects if e.type == 'EMPTY'])


# ------------------------------------------------------------------------------------------------ icons / review

def studio(sc, ctr, rad):
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 64
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.view_settings.view_transform = 'AgX'
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.47, 0.5, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
    for (e, a_, energy, col, size) in ((55, -120, 60, (1.0, 0.93, 0.82), 1.2), (20, 70, 25, (0.75, 0.85, 1.0), 2.0),
                                       (-10, 180, 18, (1, 1, 1), 1.0)):
        ld = bpy.data.lights.new("l", 'AREA')
        ld.energy = energy * (rad / 0.3) ** 2
        ld.color = col
        ld.size = size * rad
        lo_ = bpy.data.objects.new("l", ld)
        sc.collection.objects.link(lo_)
        d = Vector((math.cos(math.radians(e)) * math.cos(math.radians(a_)),
                    math.cos(math.radians(e)) * math.sin(math.radians(a_)), math.sin(math.radians(e))))
        lo_.location = ctr + d * rad * 4
        lo_.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()


def render_item(glb, out, rot, elev, azim, res=256, fill=1.05, samples=64):
    reset()
    bpy.ops.import_scene.gltf(filepath=str(glb))
    sc = bpy.context.scene
    piv = bpy.data.objects.new("piv", None)
    sc.collection.objects.link(piv)
    for o in bpy.data.objects:
        if o.parent is None and o is not piv:
            o.parent = piv
    piv.rotation_euler = rot
    bpy.context.view_layer.update()
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    ctr, rad = (lo + hi) / 2, (hi - lo).length / 2
    studio(sc, ctr, rad)
    sc.cycles.samples = samples
    sc.render.resolution_x = sc.render.resolution_y = res
    cd = bpy.data.cameras.new("c")
    cd.lens = 50
    co = bpy.data.objects.new("c", cd)
    sc.collection.objects.link(co)
    d = Vector((math.cos(math.radians(elev)) * math.cos(math.radians(azim)),
                math.cos(math.radians(elev)) * math.sin(math.radians(azim)), math.sin(math.radians(elev))))
    co.location = ctr + d * (rad * fill / math.sin(math.atan(18 / 50)))
    co.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = co
    sc.render.filepath = str(out)
    bpy.ops.render.render(write_still=True)
    print("RENDER", out)


def icons():
    render_item(ITEMS / "bow.glb", ICONS / "bow.png", (math.radians(-40), 0, math.radians(-90)), 10, -90, fill=0.82)
    render_item(ITEMS / "revolver.glb", ICONS / "revolver.png", (0, 0, math.radians(-90)), 8, -90, fill=0.9)
    render_item(ITEMS / "m4.glb", ICONS / "m4.png", (0, 0, math.radians(-90)), 8, -90, fill=0.92)


def review():
    REVIEW.mkdir(parents=True, exist_ok=True)
    for nm in ("bow", "revolver"):
        for tag, rot, el, az in (("front", (0, 0, 0), 5, -90), ("side", (0, 0, 0), 5, 0), ("back", (0, 0, 0), 5, 90),
                                 ("q", (0, 0, 0), 30, -50)):
            render_item(ITEMS / (nm + ".glb"), REVIEW / ("%s_%s.png" % (nm, tag)), rot, el, az, res=600, fill=1.1,
                        samples=24)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--bow" in args:
        build_bow()
    if "--revolver" in args:
        build_revolver()
    if "--m4" in args:
        build_m4()
    if "--icons" in args:
        icons()
    if "--review" in args:
        review()
