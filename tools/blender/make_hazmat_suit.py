"""Blue hazmat suit for the player, built from the user's model and fitted to the survivor rig.

Source: source_assets/models/hazmat_blue/backrooms_hazmat.glb (static Sketchfab sculpt, yellow, no rig, no textures:
one ~210k-triangle coverall with hood, oval visor, gas mask inside the hood, back-pack bulge with two hoses, chest
buttons, black rubber gloves and orange rain boots).

Output: assets/models/character/hazmat_suit.glb - ONE complete suit, skinned to the survivor skeleton, one 2048 px
texture set (baked from the original sculpt, recoloured blue):
    Outfit_hazmat_suit    hood + visor (glass) + gas mask, body, sleeves, back pack, hoses, trousers, gloves, boots
It is worn and taken off as one item (hazmat_suit) that covers every clothing slot.

Fitting (all in the survivor's rest pose, metres, Blender axes: +X = character's left, -Y = forward):
  1. uniform scale / offset of the source (S, OFF),
  2. per-bone warp (linear blend of bone-to-bone affine maps, capsule-distance weights) from the suit's own measured
     joints (SRC_JOINTS) onto the survivor's joints: lifts and widens the shoulders, raises the arms to the A-pose,
     brings the forearms forward, lengthens the sleeves/legs to the survivor's limbs,
  3. the hood, visor and mask move forward / up round the survivor's head (HEAD_FIT),
  4. gloves: shaped on the survivor's hands (the supplied gloves are a 302-vertex flat hand that cannot follow
     the survivor's fingers; they keep its black rubber look), so they bend exactly with the finger bones,
  5. boots: rigid fit along each foot, shafts pushed outside the trouser legs,
  6. a clearance pass keeps every piece outside the body (suit 18 mm, hood 28 mm, boots 6 mm).
Pieces overlap where they meet (hood skirt over the jacket, jacket hem over the trousers, glove cuffs inside the
sleeves, trouser legs inside the boots); the inner copy of an overlap is drawn 4 mm inside, so nothing z-fights and
no gap opens when the joints bend. In game the skin under each worn piece is discarded (Outfit / fp_body shader).

Run:
  blender -b -P tools/blender/make_hazmat_suit.py -- --fit      (warp only + overlay renders, quick)
  blender -b -P tools/blender/make_hazmat_suit.py -- --build    (everything: bake, split, skin, export, review renders)
  blender -b -P tools/blender/make_hazmat_suit.py -- --review   (review renders of the exported glb on the survivor)
"""
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "source_assets/models/hazmat_blue/backrooms_hazmat.glb"
SURV = ROOT / "assets/models/character/survivor.glb"
OUT = ROOT / "assets/models/character/hazmat_suit.glb"
REVIEW = ROOT / "review/hazmat_blue"
TEX = 2048

S = 0.0873
OFF = np.array([-0.044, -0.02, 0.031])

# The suit's own joints (after S / OFF), measured by slicing the sculpt (see review/hazmat_blue/fit), and the
# survivor's (rest pose bone heads / tails). Left = +X.
SRC_JOINTS = {
    "shoulder_l": (0.215, 0.06, 1.43), "elbow_l": (0.395, 0.055, 1.235), "wrist_l": (0.422, 0.02, 1.045),
    "shoulder_r": (-0.215, 0.06, 1.43), "elbow_r": (-0.372, 0.02, 1.24), "wrist_r": (-0.42, 0.01, 1.045),
    "hip_l": (0.11, 0.0, 0.94), "knee_l": (0.167, -0.035, 0.52), "ankle_l": (0.155, 0.01, 0.10),
    "hip_r": (-0.11, 0.0, 0.94), "knee_r": (-0.19, -0.055, 0.52), "ankle_r": (-0.215, -0.04, 0.10),
    "neck_base": (0.0, 0.03, 1.47), "chest": (0.0, 0.03, 0.92),
}
DST_BONES = {   # joint -> (bone, "head"/"tail")
    "shoulder_l": ("upperarm_l", "head"), "elbow_l": ("lowerarm_l", "head"), "wrist_l": ("hand_l", "head"),
    "shoulder_r": ("upperarm_r", "head"), "elbow_r": ("lowerarm_r", "head"), "wrist_r": ("hand_r", "head"),
    "hip_l": ("thigh_l", "head"), "knee_l": ("calf_l", "head"), "ankle_l": ("foot_l", "head"),
    "hip_r": ("thigh_r", "head"), "knee_r": ("calf_r", "head"), "ankle_r": ("foot_r", "head"),
}
# hood / visor / mask: source centre and per-axis scale -> survivor head centre
HEAD_SRC_C = np.array([0.028, 0.022, 1.67])
HEAD_DST_C = np.array([0.0, -0.062, 1.70])
HEAD_SCALE = np.array([1.0, 1.08, 1.05])
# gas mask: fitted to the face on its own after the hood warp (the hood warp left it ~1.5x too big: 20 cm wide on a
# 13 cm face). Rigid scale about the midpoint of its eye lenses onto the survivor's eyes, then moved back until the
# face seal is MASK_SEAL from the skin (no floating, no cutting in).
MASK_LENS_MID = np.array([-0.0015, -0.135, 1.731])  # after the hood warp (front / side ortho renders on a 1 cm grid)
MASK_LENS_GAP = 0.077                              # lens centre to lens centre, after the hood warp
EYES_MID = np.array([0.0, -0.135, 1.724])          # survivor: between the eyes (y is re-solved by the seat)
EYE_GAP = 0.066                                    # lens spacing wanted: the survivor's eyes are 62 mm apart
MASK_SEAL = 0.006

CLEAR_SUIT = 0.018
CLEAR_HOOD = 0.028
CLEAR_BOOT = 0.006
INSET = 0.004             # inner copy of an overlap band
WAIST = (0.935, 1.045)    # jacket hem .. trouser top (overlap band)
HOOD_CUT = 1.475          # hood / jacket line at the neck; climbs 1.2 m per metre outwards from the neck

COL = {   # sRGB 0-255 -> linear in srgb()
    "fabric": (62, 94, 138), "hose": (40, 55, 78), "black": (22, 22, 24), "glove": (24, 24, 26),
    "boot": (30, 30, 33), "mask": (48, 48, 50), "lens": (14, 16, 18), "dust": (118, 106, 86), "mud": (74, 62, 48),
}


def srgb(c):
    return tuple(((v / 255.0 + 0.055) / 1.055) ** 2.4 if v / 255.0 > 0.04045 else v / 255.0 / 12.92 for v in c)


# ------------------------------------------------------------------------------------------------ basics

def import_glb(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    return [o for o in bpy.data.objects if o not in before]


def verts_of(obj):
    co = np.empty(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    m = np.array(obj.matrix_world)
    return co @ m[:3, :3].T + m[:3, 3]


def set_verts(obj, pts):
    """World positions -> mesh (object must have an identity world matrix)."""
    obj.data.vertices.foreach_set("co", np.ascontiguousarray(pts, dtype=np.float64).ravel())
    obj.data.update()


def baked_copy(src_objs, name, mat_name=None):
    """Join copies of the source objects with their world transform (and the uniform S / OFF) applied."""
    bm = bmesh.new()
    mats = []
    for o in src_objs:
        me = o.data.copy()
        U = Matrix.Translation(Vector(OFF)) @ Matrix.Scale(S, 4)
        me.transform(U @ o.matrix_world)
        if (U @ o.matrix_world).determinant() < 0:
            me.flip_normals()
        offset = len(mats)
        for m in me.materials:
            mats.append(m)
        tmp = bmesh.new()
        tmp.from_mesh(me)
        for f in tmp.faces:
            f.material_index += offset
        tmp_me = bpy.data.meshes.new("tmp")
        tmp.to_mesh(tmp_me)
        tmp.free()
        bm.from_mesh(tmp_me)
        bpy.data.meshes.remove(tmp_me)
        bpy.data.meshes.remove(me)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if mat_name:
        mats = [bpy.data.materials.get(mat_name) or bpy.data.materials.new(mat_name)]
        for p in me.polygons:
            p.material_index = 0
    for m in mats:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def weld(obj, dist=0.0004):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist)
    bm.to_mesh(obj.data)
    bm.free()


def decimate(obj, ratio):
    mod = obj.modifiers.new("dec", 'DECIMATE')
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    with bpy.context.temp_override(object=obj, active_object=obj):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# ------------------------------------------------------------------------------------------------ survivor

class Survivor:
    def __init__(self):
        objs = import_glb(SURV)
        self.rig = next(o for o in objs if o.type == 'ARMATURE')
        self.body = next(o for o in objs if o.type == 'MESH' and o.name.endswith(".body"))
        self.glove_ref = next(o for o in objs if o.name == "Outfit_gloves")
        self.objs = objs
        mw = self.rig.matrix_world
        self.head = {b.name: np.array(mw @ b.head_local) for b in self.rig.data.bones}
        self.tail = {b.name: np.array(mw @ b.tail_local) for b in self.rig.data.bones}
        self.body_pts = verts_of(self.body)
        self.body_bvh = self.bvh(self.body)

    def joint(self, j):
        bone, end = DST_BONES[j]
        return (self.head if end == "head" else self.tail)[bone]

    @staticmethod
    def bvh(obj, sel=None):
        pts = [Vector(p) for p in verts_of(obj)]
        polys = [list(p.vertices) for p in obj.data.polygons if sel is None or sel(p)]
        return BVHTree.FromPolygons(pts, polys)


# ------------------------------------------------------------------------------------------------ warp

def rot_between(u, v):
    u = u / np.linalg.norm(u)
    v = v / np.linalg.norm(v)
    c = float(np.dot(u, v))
    ax = np.cross(u, v)
    s = np.linalg.norm(ax)
    if s < 1e-8:
        return np.eye(3)
    ax /= s
    K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]])
    return np.eye(3) + K * s + K @ K * (1 - c)


def seg_map(sh, st, dh, dt, radial=1.0):
    """Affine map taking the segment sh->st onto dh->dt (shortest-arc rotation, stretched along the bone,
    `radial` scales the girth round the bone)."""
    u = st - sh
    ls = np.linalg.norm(u)
    u = u / ls
    ld = np.linalg.norm(dt - dh)
    uu = np.outer(u, u)
    A = rot_between(u, dt - dh) @ (radial * (np.eye(3) - uu) + (ld / ls) * uu)
    return A, dh - A @ sh


def seg_dist(P, a, b):
    ab = b - a
    t = np.clip(((P - a) @ ab) / (ab @ ab), 0.0, 1.0)
    return np.linalg.norm(P - (a + t[:, None] * ab), axis=1)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def hood_prior(P):
    """Everything above the collar and round the head axis follows the head map as one piece."""
    r = np.hypot(P[:, 0] - HEAD_SRC_C[0], P[:, 1] - HEAD_SRC_C[1])
    return smoothstep(1.46, 1.56, P[:, 2]) * (1.0 - smoothstep(0.19, 0.25, r))


def lbs(P, bones, tau, prior=None):
    """bones: [(A, t, seg_a, seg_b, radius)] in source space. Soft-min of capsule distances -> blend of affine maps.
    prior: (bone index, per-point weight) forced on top (the hood)."""
    d = np.stack([seg_dist(P, b[2], b[3]) - b[4] for b in bones], axis=1)
    w = np.exp(-(d - d.min(axis=1, keepdims=True)) / tau)
    w /= w.sum(axis=1, keepdims=True)
    if prior is not None:
        k, pw = prior
        w *= (1.0 - pw)[:, None]
        w[:, k] += pw
    out = np.zeros_like(P)
    for k, (A, t, _, _, _) in enumerate(bones):
        out += w[:, k:k + 1] * (P @ A.T + t)
    return out


def head_map():
    A = np.diag(HEAD_SCALE)
    return A, HEAD_DST_C - A @ HEAD_SRC_C


def body_bones(sv):
    J = {k: np.array(v) for k, v in SRC_JOINTS.items()}
    D = {k: sv.joint(k) for k in DST_BONES}
    I3, z3 = np.eye(3), np.zeros(3)
    # torso: kept as sculpted. A wide capsule, so the flanks the hanging source arms almost touch stay with it
    bones = [(I3, z3, J["chest"], J["neck_base"] - (0, 0, 0.07), 0.21)]
    Ah, th = head_map()
    bones.append((Ah, th, HEAD_SRC_C - (0, 0, 0.09), HEAD_SRC_C + (0, 0, 0.11), 0.11))
    for s in "lr":
        # clavicle: neck base -> shoulder; lifts / widens the shoulder line onto the survivor's
        A, t = seg_map(J["neck_base"] + ((0.03 if s == "l" else -0.03), 0, 0), J["shoulder_" + s],
                       sv.head["clavicle_" + s], D["shoulder_" + s])
        bones.append((A, t, J["neck_base"] + ((0.06 if s == "l" else -0.06), 0, 0), J["shoulder_" + s], 0.075))
        for a, b, r, girth in (("shoulder", "elbow", 0.07, 1.0), ("elbow", "wrist", 0.06, 1.0),
                               ("hip", "knee", 0.09, 1.05), ("knee", "ankle", 0.065, 1.16)):
            A, t = seg_map(J[a + "_" + s], J[b + "_" + s], D[a + "_" + s], D[b + "_" + s], girth)
            bones.append((A, t, J[a + "_" + s], J[b + "_" + s], r))
    return bones


def push_out(P, bvh, clearance, where=None):
    """Move points closer than `clearance` to the surface (or inside it) out along the surface normal."""
    moved = 0
    for i in range(len(P)):
        if where is not None and not where[i]:
            continue
        loc, n, _, _ = bvh.find_nearest(Vector(P[i]))
        if loc is None:
            continue
        s = float(np.dot(P[i] - np.array(loc), np.array(n)))
        c = clearance[i] if hasattr(clearance, "__len__") else clearance
        if s < c:
            P[i] += (c - s) * np.array(n)
            moved += 1
    return moved


# ------------------------------------------------------------------------------------------------ gloves / boots

HAND_GROUPS = ("hand_", "thumb_", "index_", "middle_", "ring_", "pinky_")


def make_gloves(sv):
    """Both gloves shaped on the survivor's own hands and wrists: the body surface offset 4.5 mm, flaring into a
    gauntlet cuff 12 cm up the forearm (tucked under the sleeve). Each glove vertex is a body vertex, so it gets
    that vertex's skin weights exactly: the fingers bend with the finger bones in every grip."""
    me = sv.body.data
    P = sv.body_pts
    N = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", N)
    N = N.reshape(-1, 3)
    keep = np.zeros(len(P), bool)
    off = np.zeros(len(P))
    for sgn, s in ((1, "l"), (-1, "r")):
        wrist = sv.head["hand_" + s]
        ax = sv.head["lowerarm_" + s] - wrist
        ax /= np.linalg.norm(ax)
        t = (P - wrist) @ ax
        k = (P[:, 0] * sgn > 0.30) & (t < 0.12) & (P[:, 2] < 1.30)
        keep |= k
        off[k] = 0.0045 + 0.008 * smoothstep(0.0, 0.10, t[k])
    idx = -np.ones(len(P), int)
    idx[keep] = np.arange(keep.sum())
    faces = [[idx[i] for i in poly.vertices] for poly in me.polygons if all(keep[i] for i in poly.vertices)]
    verts = P[keep] + N[keep] * off[keep, None]
    gm = bpy.data.meshes.new("Gloves")
    gm.from_pydata(verts.tolist(), [], faces)
    ob = bpy.data.objects.new("Gloves", gm)
    bpy.context.scene.collection.objects.link(ob)
    gm.materials.append(bpy.data.materials.get("HazmatGlove") or bpy.data.materials.new("HazmatGlove"))
    for p in gm.polygons:
        p.use_smooth = True
    names = {g.index: g.name for g in sv.body.vertex_groups}
    src_ids = np.nonzero(keep)[0]
    for new_i, old_i in enumerate(src_ids):
        for g in me.vertices[old_i].groups:
            grp = ob.vertex_groups.get(names[g.group]) or ob.vertex_groups.new(name=names[g.group])
            grp.add([new_i], g.weight, 'REPLACE')
    print("GLOVES %d verts, %d faces from the survivor's hands" % (len(verts), len(faces)))
    return ob


def fit_boot(boot_pts, sv):
    """Rigid fit (yaw, uniform scale, translation) of the left boot along the survivor's left foot."""
    P = boot_pts
    foot = sv.body_pts[(sv.body_pts[:, 0] > 0.08) & (sv.body_pts[:, 2] < 0.13)]
    heel_y, toe_y = foot[:, 1].max(), foot[:, 1].min()
    sole_z = foot[:, 2].min()
    fx = foot[:, 0].mean()
    # boot: long axis in the XY plane from its sole outline
    sole = P[P[:, 2] < P[:, 2].min() + 0.03]
    c = sole[:, :2].mean(axis=0)
    u, s_, vt = np.linalg.svd(sole[:, :2] - c)
    ax = vt[0] if vt[0][1] < 0 else -vt[0]          # pointing to the toe (-Y)
    foot_ax = sv.head["ball_l"][:2] - sv.head["foot_l"][:2]
    foot_ax = foot_ax / np.linalg.norm(foot_ax)
    a = math.atan2(foot_ax[1], foot_ax[0]) - math.atan2(ax[1], ax[0])
    R = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]])
    proj = (sole[:, :2] - c) @ ax
    boot_len = proj.max() - proj.min()
    k = (heel_y - toe_y + 0.028) / boot_len
    Q = (P - np.array([c[0], c[1], P[:, 2].min()])) @ (R * k).T
    # heel 1.2 cm behind the survivor's heel, centred on the foot, sole 1.5 cm under the skin
    Q[:, 0] += fx - Q[(Q[:, 2] < 0.04), 0].mean()
    Q[:, 1] += heel_y + 0.012 - Q[:, 1].max()
    Q[:, 2] += sole_z - 0.015
    return Q


# ------------------------------------------------------------------------------------------------ fit stage

def source_parts():
    objs = import_glb(SRC)
    meshes = [o for o in objs if o.type == 'MESH']
    by = lambda pre: [o for o in meshes if o.name.startswith(pre)]
    parts = {
        "suit": baked_copy(by("FinalBaseMesh"), "SuitHigh", "HazmatFabric"),
        "hose": baked_copy(by("BezierCurve"), "Hoses", "HazmatHose"),
        "buttons": baked_copy(by("Cylinder") + by("Cube"), "Buttons", "HazmatBlack"),
        "visor": baked_copy(by("Sphere.004"), "Visor", "HazmatVisor"),
        "mask": baked_copy(by("geo1"), "GasMask", "HazmatMask"),
        "boot": baked_copy([o for o in by("10148_RubberRainBoot") if verts_of(o)[:, 0].mean() > 0], "BootL", "HazmatBoot"),
    }
    weld(parts["suit"])
    for o in objs:
        bpy.data.objects.remove(o, do_unlink=True)
    return parts


def fit(sv, parts):
    bones = body_bones(sv)
    for k in ("suit", "hose", "buttons"):
        P = verts_of(parts[k])
        set_verts(parts[k], lbs(P, bones, 0.02, (1, hood_prior(P))))
    for k in ("visor", "mask"):       # same blend as the hood they sit in, so the visor rim stays on the hood
        P = verts_of(parts[k])
        Q = lbs(P, bones, 0.02, (1, np.maximum(hood_prior(P), 0.0)))
        if k == "visor":               # a touch larger, so its rim laps over the hood's ragged opening
            c = Q.mean(axis=0)
            Q = c + (Q - c) * np.array([1.05, 1.0, 1.07])
        set_verts(parts[k], Q)
    refit_mask(sv, parts["mask"])
    parts["glove"] = make_gloves(sv)
    set_verts(parts["boot"], fit_boot(verts_of(parts["boot"]), sv))
    print("FIT suit / hood / gloves / boots warped")


def signed_min(P, bvh):
    best = 1e9
    for p in P:
        loc, n, _, _ = bvh.find_nearest(Vector(p))
        if loc is not None:
            best = min(best, float(np.dot(p - np.array(loc), np.array(n))))
    return best


def _dists(P, bvh):
    return np.array([float(np.dot(p - np.array(loc), np.array(n))) for p in P
                     for loc, n, _, _ in [bvh.find_nearest(Vector(p))]])


def _seat(Q, bvh):
    """Slide the mask along Y until the rear 15 % of its plate is MASK_SEAL off the skin. A few brow-edge vertices
    may dip under the skin there: under the hood the head skin, eyes and brows are not drawn (Outfit hide_regions),
    so what shows is the mask's depth in the hood, not its contact with the brow."""
    sub = Q[::3]
    lo, hi = -0.10, 0.08                      # + = toward the back of the head
    for _ in range(18):
        mid = (lo + hi) * 0.5
        if np.percentile(_dists(sub + (0, mid, 0), bvh), 15) > MASK_SEAL:
            lo = mid
        else:
            hi = mid
    return lo


def refit_mask(sv, mask):
    """Scale onto the eyes, then pitch and seat it so the face plate lies on the face (not just touching the brow)."""
    P = verts_of(mask)
    k = EYE_GAP / MASK_LENS_GAP
    Q0 = (P - MASK_LENS_MID) * k              # about the lens midpoint
    best = None
    for deg in range(0, 31, 3):
        a = math.radians(deg)
        R = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
        Q = Q0 @ R.T
        Q += EYES_MID
        Q[:, 1] += _seat(Q, sv.body_bvh)
        sample = Q[::4]
        d = np.array([float(np.dot(p - np.array(loc), np.array(n))) for p in sample
                      for loc, n, _, _ in [sv.body_bvh.find_nearest(Vector(p))]])
        score = np.percentile(d, 25)          # the back of the plate (its quarter nearest the skin) hugs the face
        print("MASK pitch %2d deg: closest quarter %.4f, median %.4f" % (deg, score, np.median(d)))
        if best is None or score < best[0]:
            best = (score, deg, Q)
    _, deg, Q = best
    # below the face (jaw / neck skin stays drawn under the hood's collar): nothing may cut in there
    push_out(Q, sv.body_bvh, MASK_SEAL, where=Q[:, 2] < 1.62)
    set_verts(mask, Q)
    print("MASK refit: scale %.3f, pitch %d deg, bounds %s .. %s" % (k, deg, Q.min(0).round(3), Q.max(0).round(3)))


def edges_of(obj):
    e = np.empty(len(obj.data.edges) * 2, dtype=np.int64)
    obj.data.edges.foreach_get("vertices", e)
    return e.reshape(-1, 2)


def neighbour_avg(P, E):
    acc = np.zeros_like(P)
    cnt = np.zeros(len(P))
    np.add.at(acc, E[:, 0], P[E[:, 1]])
    np.add.at(acc, E[:, 1], P[E[:, 0]])
    np.add.at(cnt, E[:, 0], 1)
    np.add.at(cnt, E[:, 1], 1)
    return acc / np.maximum(cnt, 1)[:, None]


def dilate(mask, E, rings):
    m = mask.copy()
    for _ in range(rings):
        n = m.copy()
        n[E[m[E[:, 0]], 1]] = True
        n[E[m[E[:, 1]], 0]] = True
        m = n
    return m


def smooth_push(P, E, bvh, clear, rounds=3):
    """Push out, then relax the pushed patches (and a few rings round them) so they stay smooth cloth, repeat."""
    total = 0
    for _ in range(rounds):
        before = P.copy()
        total += push_out(P, bvh, clear)
        moved = np.linalg.norm(P - before, axis=1) > 1e-5
        region = dilate(moved, E, 4)
        for _ in range(6):
            avg = neighbour_avg(P, E)
            P[region] = P[region] * 0.5 + avg[region] * 0.5
    total += push_out(P, bvh, clear)
    return total


def clearance(sv, parts):
    P = verts_of(parts["suit"])
    head_zone = (P[:, 2] > 1.52) & (np.hypot(P[:, 0], P[:, 1] + 0.04) < 0.2)
    c = np.where(head_zone, CLEAR_HOOD, CLEAR_SUIT)
    n = smooth_push(P, edges_of(parts["suit"]), sv.body_bvh, c)
    set_verts(parts["suit"], P)
    for k in ("hose", "buttons"):
        Q = verts_of(parts[k])
        push_out(Q, sv.body_bvh, CLEAR_SUIT + 0.01)
        set_verts(parts[k], Q)
    print("CLEARANCE suit verts pushed out:", n)


def overlay(sv, parts, tag):
    """Workbench overlay: survivor body (red) inside the fitted pieces (blue, translucent), front / side / back."""
    sc = bpy.context.scene
    for o in sv.objs:
        if o.type == 'MESH':
            o.hide_render = o is not sv.body
    mb = bpy.data.materials.new("ov_body")
    mb.diffuse_color = (1.0, 0.25, 0.2, 1)
    mt = bpy.data.materials.new("ov_suit")
    mt.diffuse_color = (0.2, 0.45, 1.0, 0.45)
    keep = {}
    for o in [sv.body] + list(parts.values()):
        keep[o] = list(o.data.materials)
        o.data.materials.clear()
        o.data.materials.append(mb if o is sv.body else mt)
    sc.render.engine = 'BLENDER_WORKBENCH'
    sc.display.shading.color_type = 'MATERIAL'
    sc.display.shading.light = 'STUDIO'
    cam = bpy.data.objects.new("ovcam", bpy.data.cameras.new("ovcam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = 'ORTHO'
    sc.render.resolution_x, sc.render.resolution_y = 640, 1000
    shots = [("front", (0, -1, 0), (0, 0, 0.93), 2.0), ("side", (1, 0, 0), (0, 0, 0.93), 2.0),
             ("back", (0, 1, 0), (0, 0, 0.93), 2.0), ("head", (0.6, -1, 0.1), (0, -0.05, 1.62), 0.6),
             ("handL", (0.7, -0.5, 0.2), (0.53, -0.25, 1.1), 0.4), ("feet", (0.5, -1, 0.3), (0, -0.1, 0.15), 0.8)]
    files = []
    for nm, d, t, scale in shots:
        cam.data.ortho_scale = scale
        cam.location = Vector(t) + Vector(d).normalized() * 4
        cam.rotation_euler = (Vector(t) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.resolution_x, sc.render.resolution_y = (640, 1000) if scale > 1 else (640, 640)
        sc.render.filepath = str(REVIEW / "fit" / f"{tag}_{nm}.png")
        bpy.ops.render.render(write_still=True)
        files.append(sc.render.filepath)
    for o, ms in keep.items():
        o.data.materials.clear()
        for m in ms:
            o.data.materials.append(m)
    bpy.data.objects.remove(cam)
    return files


def body_through(sv, parts):
    """Rest-pose check: body vertices outside the suit (ray from the body vertex along its normal hits nothing)."""
    me = sv.body.data
    pts = sv.body_pts
    nrm = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("normal", nrm)
    nrm = nrm.reshape(-1, 3)
    suit = Survivor.bvh(parts["suit"])
    out = 0
    tested = 0
    for i in range(0, len(pts), 3):
        p = pts[i]
        if p[2] < 0.12 or (abs(p[0]) > 0.47 and p[2] < 1.2):   # feet (boots) and hands (gloves) checked apart
            continue
        tested += 1
        hit = suit.ray_cast(Vector(p) + Vector(nrm[i]) * 0.001, Vector(nrm[i]), 0.5)
        if hit[0] is None:
            out += 1
    print("BODY vertices not covered by the suit (rest pose): %d of %d sampled" % (out, tested))
    return out


# ------------------------------------------------------------------------------------------------ build stage

PART_IDS = {"suit": 0, "hose": 1, "buttons": 2, "mask": 3, "boot": 4, "glove": 5}


def mirror_boot(parts):
    """Right boot = the fitted left boot mirrored (the survivor is symmetric); both in one object."""
    L = parts["boot"]
    R = L.copy()
    R.data = L.data.copy()
    bpy.context.scene.collection.objects.link(R)
    P = verts_of(R)
    P[:, 0] *= -1
    set_verts(R, P)
    bm = bmesh.new()
    bm.from_mesh(R.data)
    bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    bm.to_mesh(R.data)
    bm.free()
    join_into(L, [R])
    L.name = "Boots"


def boot_clearance(sv, parts):
    """Both boots stay as modelled (only pushed off the feet); the trouser legs are tucked radially inside each
    shaft instead, 12 mm under its outer wall (out of sight while the boots are worn, a tapered ankle without)."""
    B = verts_of(parts["boot"])
    # shaft: widened round its own axis, evenly per height, until the calf fits (no dents in the rubber)
    body = sv.body_pts
    for sgn in (1, -1):
        on = B[:, 0] * sgn > 0
        ax = B[on & (B[:, 2] > 0.15)][:, :2].mean(axis=0)
        zs = np.arange(0.14, B[on, 2].max() + 0.02, 0.02)
        need = np.ones(len(zs))
        for k, z in enumerate(zs):
            band_b = B[on & (np.abs(B[:, 2] - z) < 0.012)]
            band_s = body[(body[:, 0] * sgn > 0.04) & (np.abs(body[:, 2] - z) < 0.012)]
            band_s = band_s[np.linalg.norm(band_s[:, :2] - ax, axis=1) < 0.16]
            if len(band_b) < 6 or len(band_s) == 0:
                continue
            rel_b = band_b[:, :2] - ax
            ang_b = np.arctan2(rel_b[:, 1], rel_b[:, 0])
            for q in band_s[:, :2] - ax:
                a = math.atan2(q[1], q[0])
                d = np.abs((ang_b - a + math.pi) % math.tau - math.pi)
                rb = np.linalg.norm(rel_b[d < 0.35], axis=1).max() if (d < 0.35).any() else 1.0
                need[k] = max(need[k], (np.linalg.norm(q) + CLEAR_BOOT) / rb)
        for _ in range(3):
            need = np.maximum(need, (np.roll(need, 1) + np.roll(need, -1)) * 0.5 * 0.995)
        need = np.minimum(need, 1.22)
        f = 1.0 + (np.interp(B[on, 2], zs, need) - 1.0) * smoothstep(0.10, 0.16, B[on, 2])
        B[on, :2] = ax + (B[on, :2] - ax) * f[:, None]
    smooth_push(B, edges_of(parts["boot"]), sv.body_bvh, CLEAR_BOOT, rounds=1)
    set_verts(parts["boot"], B)
    P = verts_of(parts["suit"])
    E = edges_of(parts["suit"])
    NZ, NA, DZ = 24, 32, 0.02
    moved = np.zeros(len(P), bool)
    for sgn in (1, -1):
        bb = B[B[:, 0] * sgn > 0]
        top = bb[:, 2].max()
        ax = bb[bb[:, 2] > 0.15][:, :2].mean(axis=0)
        rb = np.zeros((NZ, NA))
        rel = bb[:, :2] - ax
        zi = np.clip((bb[:, 2] / DZ).astype(int), 0, NZ - 1)
        ai = ((np.arctan2(rel[:, 1], rel[:, 0]) + math.pi) / math.tau * NA).astype(int) % NA
        np.maximum.at(rb, (zi, ai), np.linalg.norm(rel, axis=1))
        for _ in range(2):                         # fill empty bins from their neighbours
            rb = np.maximum(rb, np.maximum(np.roll(rb, 1, 1), np.roll(rb, -1, 1)) * 0.98)
        relp = P[:, :2] - ax
        rp = np.linalg.norm(relp, axis=1)
        sel = (P[:, 0] * sgn > 0) & (P[:, 2] < top - 0.004) & (rp < 0.2)
        zi = np.clip((P[:, 2] / DZ).astype(int), 0, NZ - 1)
        ai = ((np.arctan2(relp[:, 1], relp[:, 0]) + math.pi) / math.tau * NA).astype(int) % NA
        lim = rb[zi, ai] - 0.012
        fix = sel & (rp > lim) & (lim > 0.02)
        P[fix, :2] = ax + relp[fix] / rp[fix, None] * lim[fix, None]
        moved |= fix
    region = dilate(moved, E, 3) & (P[:, 2] < 0.36)
    for _ in range(4):
        avg = neighbour_avg(P, E)
        P[region] = P[region] * 0.5 + avg[region] * 0.5
    set_verts(parts["suit"], P)
    print("BOOTS trouser verts tucked into the shafts:", int(moved.sum()))


def join_into(target, others):
    with bpy.context.temp_override(active_object=target, selected_editable_objects=[target] + others,
                                   object=target, selected_objects=[target] + others):
        bpy.ops.object.join()


def duplicate(obj, name):
    c = obj.copy()
    c.data = obj.data.copy()
    c.name = name
    bpy.context.scene.collection.objects.link(c)
    return c


def tag_part(obj, pid):
    a = obj.data.attributes.get("part") or obj.data.attributes.new("part", 'INT', 'FACE')
    a.data.foreach_set("value", [pid] * len(obj.data.polygons))


def low_versions(parts):
    """Game meshes. The high versions stay for the normal bake (the suit's sculpted folds, the boot treads)."""
    high = {}
    for k, ratio in (("suit", 13500 / max(tris(parts["suit"]), 1)), ("mask", 0.2), ("boot", 0.12), ("glove", 0.55)):
        high[k] = parts[k]
        lo = duplicate(parts[k], parts[k].name + "_low")
        decimate(lo, ratio)
        parts[k] = lo
    vis = parts["visor"]
    decimate(vis, 0.08)
    for k, o in parts.items():
        print("LOW %-8s %6d tris" % (k, tris(o)))
    return high


def unwrap(obj):
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(58), island_margin=0.0025, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.0025, rotate=True)
    bpy.ops.object.mode_set(mode='OBJECT')


def image(name, size, data=False, color=(0.5, 0.5, 1.0, 1.0)):
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=False)
    img.generated_color = color
    if data:
        img.colorspace_settings.name = 'Non-Color'
    return img


def bake(obj, kind, img, selected=(), **kw):
    sc = bpy.context.scene
    for m in obj.data.materials:
        nt = m.node_tree
        node = nt.nodes.get("BakeTarget") or nt.nodes.new("ShaderNodeTexImage")
        node.name = "BakeTarget"
        node.image = img
        nt.nodes.active = node
    bpy.ops.object.select_all(action='DESELECT')
    for o in selected:
        o.select_set(True)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    sc.render.bake.margin = 6
    bpy.ops.object.bake(type=kind, use_selected_to_active=bool(selected), **kw)
    print("BAKED", kind, img.name)


def look_material(mat, kind, ao_img):
    """Emission shader describing the final look of one part (baked into the atlas albedo / roughness)."""
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        if n.name != "BakeTarget":
            nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    ao = nt.nodes.new("ShaderNodeTexImage")
    ao.image = ao_img
    tc = nt.nodes.new("ShaderNodeTexCoord")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs[0])
    nsep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Normal"], nsep.inputs[0])

    def noise(scale, detail=4.0):
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        nt.links.new(tc.outputs["Object"], n.inputs["Vector"])
        return n.outputs["Fac"]

    def math_node(op, a, b=None, clamp=True):
        m = nt.nodes.new("ShaderNodeMath")
        m.operation = op
        m.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                m.inputs[i].default_value = v
            else:
                nt.links.new(v, m.inputs[i])
        return m.outputs[0]

    def ramp(src, lo, hi):          # 0 below lo .. 1 above hi
        mr = nt.nodes.new("ShaderNodeMapRange")
        mr.inputs["From Min"].default_value = lo
        mr.inputs["From Max"].default_value = hi
        nt.links.new(src, mr.inputs["Value"])
        return mr.outputs["Result"]

    def mix(fac, a, b):
        m = nt.nodes.new("ShaderNodeMix")
        m.data_type = 'RGBA'
        m.blend_type = 'MIX'
        for sock, v in ((m.inputs[6], a), (m.inputs[7], b)):
            if isinstance(v, tuple):
                sock.default_value = v + (1.0,)
            else:
                nt.links.new(v, sock)
        if isinstance(fac, (int, float)):
            m.inputs[0].default_value = fac
        else:
            nt.links.new(fac, m.inputs[0])
        return m.outputs[2]

    if kind == "rough":
        val = {"HazmatFabric": 0.78, "HazmatHose": 0.62, "HazmatBlack": 0.5, "HazmatMask": 0.58,
               "HazmatBoot": 0.6, "HazmatGlove": 0.45}.get(mat.name, 0.8)
        r = math_node('ADD', noise(18.0), val - 0.5)
        rr = math_node('MULTIPLY', r, 1.0)
        nt.links.new(math_node('ADD', math_node('MULTIPLY', rr, 0.12), val - 0.06), em.inputs["Color"])
        return
    base = {"HazmatFabric": COL["fabric"], "HazmatHose": COL["hose"], "HazmatBlack": COL["black"],
            "HazmatMask": COL["mask"], "HazmatBoot": COL["boot"], "HazmatGlove": COL["glove"]}[mat.name]
    base = srgb(base)
    occl = math_node('POWER', ao.outputs["Color"], 0.9)
    # faded / sun-bleached fabric: lighter on top-facing surfaces and in broad blotches
    blotch = ramp(noise(2.2, 3.0), 0.45, 0.75)
    faded = mix(math_node('MULTIPLY', ramp(nsep.outputs[2], 0.2, 1.0), 0.22), base, tuple(min(1.0, c * 1.55 + 0.02) for c in base))
    faded = mix(math_node('MULTIPLY', blotch, 0.18), faded, tuple(min(1.0, c * 1.3 + 0.015) for c in base))
    # dust in the folds (dark AO) and grime / mud rising from the ground
    crease = math_node('MULTIPLY', ramp(ao.outputs["Color"], 0.75, 0.35), 0.5)
    low = ramp(sep.outputs[2], 0.62, 0.05)
    mud_amt = {"HazmatBoot": 0.75, "HazmatFabric": 0.42}.get(mat.name, 0.25)
    mud = math_node('MULTIPLY', math_node('MULTIPLY', low, ramp(noise(7.0), 0.35, 0.62)), mud_amt)
    speck = math_node('MULTIPLY', ramp(noise(24.0, 6.0), 0.58, 0.72), 0.25)
    dust = math_node('ADD', math_node('ADD', crease, speck), 0.0)
    c = mix(dust, faded, srgb(COL["dust"]))
    c = mix(mud, c, srgb(COL["mud"]))
    shade = nt.nodes.new("ShaderNodeMix")
    shade.data_type = 'RGBA'
    shade.blend_type = 'MULTIPLY'
    shade.inputs[0].default_value = 1.0
    nt.links.new(c, shade.inputs[6])
    nt.links.new(math_node('ADD', math_node('MULTIPLY', occl, 0.7), 0.3), shade.inputs[7])
    nt.links.new(shade.outputs[2], em.inputs["Color"])


def final_material(albedo, normal, rough):
    m = bpy.data.materials.new("HazmatSuit")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeTexImage")
    a.image = albedo
    nt.links.new(a.outputs["Color"], b.inputs["Base Color"])
    n = nt.nodes.new("ShaderNodeTexImage")
    n.image = normal
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    r = nt.nodes.new("ShaderNodeTexImage")
    r.image = rough
    sp = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(r.outputs["Color"], sp.inputs["Color"])
    nt.links.new(sp.outputs["Green"], b.inputs["Roughness"])
    b.inputs["Metallic"].default_value = 0.0
    return m


def visor_material():
    m = bpy.data.materials.new("HazmatVisor")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = srgb((40, 52, 58)) + (1.0,)
    b.inputs["Roughness"].default_value = 0.06
    b.inputs["Alpha"].default_value = 0.55
    m.surface_render_method = 'BLENDED'
    return m


def texture_atlas(parts, high):
    """Join every atlas part, unwrap once, bake normal (from the sculpt) / AO / look into one texture set."""
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    for k, pid in PART_IDS.items():
        tag_part(parts[k], pid)
    atlas = duplicate(parts["suit"], "Atlas")
    join_into(atlas, [duplicate(parts[k], k + "_tmp") for k in PART_IDS if k != "suit"])
    unwrap(atlas)
    for o in sc.objects:
        o.hide_render = o.type != 'MESH' or o is not atlas
    # normal: sculpted folds of the suit, mask and boot details (the hoses, buttons and gloves bake onto themselves)
    srcs = [high["suit"], high["mask"], parts["hose"], parts["buttons"], high["glove"]]
    hb = duplicate(high["boot"], "boot_high_all")
    sc.cycles.samples = 4
    nimg = image("hazmat_suit_N", TEX, True)
    for o in srcs:
        o.hide_render = False
    bake(atlas, 'NORMAL', nimg, srcs, cage_extrusion=0.012, max_ray_distance=0.035, normal_space='TANGENT')
    for o in srcs:
        o.hide_render = True
    # boots apart: their rays would hit the trouser legs tucked inside the shafts
    bimg = image("boot_N", TEX, True)
    hb.hide_render = False
    bake(atlas, 'NORMAL', bimg, [hb], cage_extrusion=0.012, max_ray_distance=0.035, normal_space='TANGENT')
    hb.hide_render = True
    mimg = image("boot_mask", TEX, True, (0, 0, 0, 1))
    for m in atlas.data.materials:
        nt = m.node_tree
        for n in list(nt.nodes):
            if n.name != "BakeTarget":
                nt.nodes.remove(n)
        em = nt.nodes.new("ShaderNodeEmission")
        em.inputs["Color"].default_value = (1, 1, 1, 1) if m.name.startswith("HazmatBoot") else (0, 0, 0, 1)
        nt.links.new(em.outputs[0], nt.nodes.new("ShaderNodeOutputMaterial").inputs["Surface"])
    sc.cycles.samples = 1
    bake(atlas, 'EMIT', mimg)
    a = np.array(nimg.pixels[:]).reshape(-1, 4)
    b = np.array(bimg.pixels[:]).reshape(-1, 4)
    k = np.array(mimg.pixels[:]).reshape(-1, 4)[:, :1]
    nimg.pixels.foreach_set((a * (1 - k) + b * k).ravel().astype(np.float32))
    # ambient occlusion of the game mesh itself
    sc.world = sc.world or bpy.data.worlds.new("w")
    sc.world.light_settings.distance = 0.18
    aoimg = image("hazmat_ao", TEX // 2, True, (1, 1, 1, 1))
    sc.cycles.samples = 48
    bake(atlas, 'AO', aoimg)
    # look: albedo and roughness
    for m in atlas.data.materials:
        look_material(m, "albedo", aoimg)
    cimg = image("hazmat_suit_BC", TEX, False, (0, 0, 0, 1))
    sc.cycles.samples = 1
    bake(atlas, 'EMIT', cimg)
    for m in atlas.data.materials:
        look_material(m, "rough", aoimg)
    rimg = image("hazmat_suit_ORM", TEX // 2, True, (1, 1, 1, 1))
    bake(atlas, 'EMIT', rimg)
    # pack the roughness into G of an ORM image (R = 1 occlusion, B = 0 metal)
    px = np.array(rimg.pixels[:]).reshape(-1, 4)
    orm = np.stack([np.ones(len(px)), px[:, 0], np.zeros(len(px)), np.ones(len(px))], axis=1)
    rimg.pixels.foreach_set(orm.ravel().astype(np.float32))
    for img in (nimg, cimg, rimg):
        img.pack()
    return atlas, final_material(cimg, nimg, rimg)


def faces_where(obj, keep):
    """Keep only the faces whose index passes keep(face) - in place."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.faces.ensure_lookup_table()
    gone = [f for f in bm.faces if not keep(f)]
    bmesh.ops.delete(bm, geom=gone, context='FACES')
    bm.to_mesh(obj.data)
    bm.free()


def hood_line(c):
    rho = math.hypot(c.x, c.y + 0.02)
    return HOOD_CUT + 1.2 * max(0.0, rho - 0.10)


def split(atlas):
    """Atlas -> the five wearables. Overlap bands (hood skirt / jacket collar, jacket hem / trouser top) are kept in
    both pieces; the inner copy is pulled INSET metres inwards."""
    part = lambda f, ids: atlas.data.attributes["part"].data[f.index].value in ids
    pieces = {}

    def piece(name, keep):
        o = duplicate(atlas, name)
        attr = o.data.attributes["part"]
        bm = bmesh.new()
        bm.from_mesh(o.data)
        layer = bm.faces.layers.int.get("part")
        gone = [f for f in bm.faces if not keep(f, f[layer], f.calc_center_median())]
        bmesh.ops.delete(bm, geom=gone, context='FACES')
        bm.to_mesh(o.data)
        bm.free()
        pieces[name] = o
        return o

    S_, H_, B_, M_, BO_, G_ = range(6)
    # ONE complete suit (hood, gas mask, body, hoses, buttons, boots); the gloves are joined into it after skinning
    # (they carry the hand's own weights). Every face once: no overlap bands, nothing to come apart.
    piece(SUIT, lambda f, p, c: p != G_)
    piece("Gloves", lambda f, p, c: p == G_)
    for name, o in pieces.items():
        print("PIECE %-22s %6d tris" % (name, tris(o)))
    return pieces


SUIT = "Outfit_hazmat_suit"
ARM_GROUPS = ("upperarm_", "lowerarm_", "hand_", "thumb_", "index_", "middle_", "ring_", "pinky_")


def sleeve_factor(P, sv):
    """1 on the sleeves, 0 on the torso / back pack / hoses (they must not ride along when an arm is raised)."""
    f = np.zeros(len(P))
    for sgn, s in ((1, "l"), (-1, "r")):
        sh, el, wr = sv.head["upperarm_" + s], sv.head["lowerarm_" + s], sv.head["hand_" + s]
        d = np.minimum(seg_dist(P, sh, el), seg_dist(P, el, wr))
        out = P[:, 0] * sgn
        f = np.maximum(f, smoothstep(0.20, 0.27, out) * (1.0 - smoothstep(0.10, 0.135, d)))
    return f


def transfer_weights(obj, sv, smooth=6, sleeves=True):
    """Skin weights from the body surface under each vertex (barycentric on the nearest body face), relaxed
    over the garment so loose cloth does not tear between bones, top 4, normalised."""
    names = [g.name for g in sv.body.vertex_groups]
    G = len(names)
    bw = np.zeros((len(sv.body.data.vertices), G))
    for v in sv.body.data.vertices:
        for g in v.groups:
            bw[v.index, g.group] = g.weight
    P = verts_of(obj)
    W = np.zeros((len(P), G))
    polys = sv.body.data.polygons
    for i, p in enumerate(P):
        loc, n, fi, d = sv.body_bvh.find_nearest(Vector(p))
        vids = list(polys[fi].vertices)
        q = np.array(loc)
        d2 = np.linalg.norm(sv.body_pts[vids] - q, axis=1)
        wv = 1.0 / (d2 + 1e-5)
        W[i] = (bw[vids] * wv[:, None]).sum(0) / wv.sum()
    # torso cloth never follows the arms: their weight goes to the clavicle / upper spine instead
    arm = np.array([n.startswith(ARM_GROUPS) for n in names])
    keep = sleeve_factor(P, sv) if sleeves else np.zeros(len(P))
    for s in "lr":
        cols = np.array([arm[j] and n.endswith("_" + s) for j, n in enumerate(names)])
        moved = W[:, cols].sum(axis=1) * (1.0 - keep)
        W[:, cols] *= keep[:, None]
        W[:, names.index("clavicle_" + s)] += moved * 0.6
        W[:, names.index("spine_03")] += moved * 0.4
    E = edges_of(obj)
    for _ in range(smooth):
        W = 0.5 * W + 0.5 * neighbour_avg(W, E)
    apply_weights(obj, W, names)


def apply_weights(obj, W, names, top=4):
    obj.vertex_groups.clear()
    idx = np.argsort(-W, axis=1)[:, :top]
    groups = {}
    for i in range(len(W)):
        ws = W[i, idx[i]]
        s_ = ws.sum()
        if s_ <= 0:
            continue
        for j, w in zip(idx[i], ws / s_):
            if w < 0.01:
                continue
            nm = names[j]
            g = groups.get(nm) or obj.vertex_groups.new(name=nm)
            groups[nm] = g
            g.add([i], float(w), 'REPLACE')


def rigid_weight(obj, bone):
    obj.vertex_groups.clear()
    obj.vertex_groups.new(name=bone).add(list(range(len(obj.data.vertices))), 1.0, 'REPLACE')


def skin(pieces, sv, visor, suit_mat):
    suit = pieces[SUIT]
    transfer_weights(suit, sv, sleeves=True)  # sleeves follow the arms, torso / back pack / hoses do not
    rigid_weight(visor, "head")               # the visor rides on the head with the hood crown
    join_into(suit, [visor, pieces.pop("Gloves")])   # the gloves keep the hand's own weights
    for o in pieces.values():
        visor_faces = [p.material_index < len(o.data.materials) and o.data.materials[p.material_index].name.startswith("HazmatVisor")
                       for p in o.data.polygons]
        vm = next((m for m in o.data.materials if m.name.startswith("HazmatVisor")), None)
        o.data.materials.clear()
        o.data.materials.append(suit_mat)
        if vm is not None:
            o.data.materials.append(vm)
        for p, is_v in zip(o.data.polygons, visor_faces):
            p.material_index = 1 if is_v else 0
            p.use_smooth = True
        if "part" in o.data.attributes:
            o.data.attributes.remove(o.data.attributes["part"])
        o.parent = sv.rig
        o.matrix_parent_inverse = sv.rig.matrix_world.inverted()
        for m in list(o.modifiers):
            o.modifiers.remove(m)
        o.modifiers.new("Survivor rig", 'ARMATURE').object = sv.rig


def build():
    sv = Survivor()
    parts = source_parts()
    fit(sv, parts)
    clearance(sv, parts)
    mirror_boot(parts)
    boot_clearance(sv, parts)
    high = low_versions(parts)
    atlas, suit_mat = texture_atlas(parts, high)
    pieces = split(atlas)
    vis = parts["visor"]
    vis.data.materials.clear()
    vis.data.materials.append(visor_material())
    skin(pieces, sv, vis, suit_mat)
    return sv, pieces


def fill_unweighted(obj):
    """Vertices with no bone weight would be bound to glTF's 'neutral_bone' and stay behind in the rest pose:
    give each the weights of its nearest weighted vertex."""
    from mathutils.kdtree import KDTree
    vs = obj.data.vertices
    ok = [v.index for v in vs if any(g.weight > 1e-4 for g in v.groups)]
    bad = [v.index for v in vs if not any(g.weight > 1e-4 for g in v.groups)]
    if not bad:
        return 0
    kd = KDTree(len(ok))
    for i in ok:
        kd.insert(vs[i].co, i)
    kd.balance()
    for i in bad:
        _, j, _ = kd.find(vs[i].co)
        for g in vs[j].groups:
            obj.vertex_groups[g.group].add([i], g.weight, 'REPLACE')
    return len(bad)


def export(sv, pieces):
    for o in pieces.values():
        n = fill_unweighted(o)
        if n:
            print("WEIGHTS filled %d unweighted vertices on %s" % (n, o.name))
    bpy.ops.object.select_all(action='DESELECT')
    for o in pieces.values():
        o.select_set(True)
    sv.rig.select_set(True)
    bpy.context.view_layer.objects.active = sv.rig
    bpy.ops.export_scene.gltf(filepath=str(OUT), export_format='GLB', use_selection=True, export_animations=False,
                              export_image_format='AUTO')
    print("EXPORTED", OUT)


# ------------------------------------------------------------------------------------------------ review

POSES = {   # bone -> wanted world direction (head -> tail), applied root to tip
    "rest": {},
    "idle": {"upperarm_l": (0.16, 0.03, -1), "lowerarm_l": (0.05, -0.2, -1), "upperarm_r": (-0.16, 0.03, -1),
             "lowerarm_r": (-0.05, -0.2, -1)},
    "walk": {"thigh_l": (0.04, -0.55, -0.84), "calf_l": (0.03, -0.2, -1), "thigh_r": (-0.04, 0.4, -0.92),
             "calf_r": (-0.02, 0.75, -0.66), "upperarm_l": (0.14, 0.35, -0.93), "lowerarm_l": (0.08, 0.1, -1),
             "upperarm_r": (-0.12, -0.4, -0.9), "lowerarm_r": (-0.05, -0.75, -0.65)},
    "crouch": {"spine_02": (0, -0.35, 0.94), "thigh_l": (0.22, -0.95, -0.2), "calf_l": (0.05, 0.4, -0.92),
               "thigh_r": (-0.22, -0.95, -0.2), "calf_r": (-0.05, 0.4, -0.92), "upperarm_l": (0.25, -0.5, -0.82),
               "lowerarm_l": (-0.15, -0.95, 0.25), "upperarm_r": (-0.25, -0.5, -0.82), "lowerarm_r": (0.15, -0.95, 0.25)},
    "aim": {"upperarm_r": (-0.55, -0.35, -0.75), "lowerarm_r": (0.45, -0.85, 0.27), "upperarm_l": (0.35, -0.85, -0.4),
            "lowerarm_l": (-0.35, -0.9, 0.25), "head": (0, -0.1, 1)},
    "jump": {"thigh_l": (0.12, -0.8, -0.58), "calf_l": (0.02, 0.55, -0.83), "thigh_r": (-0.12, -0.8, -0.58),
             "calf_r": (-0.02, 0.55, -0.83), "upperarm_l": (0.75, -0.25, 0.6), "lowerarm_l": (0.5, -0.4, 0.75),
             "upperarm_r": (-0.75, -0.25, 0.6), "lowerarm_r": (-0.5, -0.4, 0.75)},
}
ORDER = ["spine_02", "head", "upperarm_l", "lowerarm_l", "upperarm_r", "lowerarm_r", "thigh_l", "calf_l", "thigh_r", "calf_r"]


def pose(rig, name):
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    want = POSES[name]
    for bn in ORDER:
        if bn not in want or bn not in rig.pose.bones:
            continue
        pb = rig.pose.bones[bn]
        m = pb.matrix.copy()
        cur = (pb.tail - pb.head).normalized()
        R = np.array(cur.rotation_difference(Vector(want[bn]).normalized()).to_matrix())
        R4 = Matrix(R.tolist()).to_4x4()
        h = m.translation.copy()
        pb.matrix = Matrix.Translation(h) @ R4 @ Matrix.Translation(-h) @ m
        bpy.context.view_layer.update()


def review():
    import_glb(SURV)
    srig = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
    objs = import_glb(OUT)
    hrig = next(o for o in objs if o.type == 'ARMATURE')
    pieces = [o for o in objs if o.type == 'MESH']
    sc = bpy.context.scene
    for o in bpy.data.objects:
        if o.type == 'MESH' and o not in pieces and not o.name.endswith(".body"):
            o.hide_render = True
    body = next(o for o in bpy.data.objects if o.name.endswith(".body"))
    for m in bpy.data.materials:
        if m.node_tree:
            for n in m.node_tree.nodes:
                if n.type == 'TEX_IMAGE' and n.image and n.image.name.startswith("hazmat_suit"):
                    n.image.filepath_raw = str(REVIEW / ("tex_" + n.image.name + ".png"))
                    n.image.file_format = 'PNG'
                    n.image.save()
    sc.render.engine = 'BLENDER_EEVEE'
    sc.world = bpy.data.worlds.new("sky")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.6, 0.66, 1)
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", 'SUN'))
    sun.data.energy = 3.2
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    sc.collection.objects.link(sun)
    sc.view_settings.view_transform = 'AgX'
    cam = bpy.data.objects.new("rc", bpy.data.cameras.new("rc"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    sc.render.film_transparent = False

    def shot(fname, d, target, dist, res=(700, 1000)):
        cam.location = Vector(target) + Vector(d).normalized() * dist
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.resolution_x, sc.render.resolution_y = res
        sc.render.filepath = str(REVIEW / (fname + ".png"))
        bpy.ops.render.render(write_still=True)

    body.hide_render = True                    # in game the skin under the worn pieces is discarded
    for nm, d in (("front", (0, -1, 0.05)), ("side", (1, 0, 0.05)), ("back", (0, 1, 0.08)), ("q", (-0.8, -0.9, 0.2))):
        shot("suit_" + nm, d, (0, 0, 0.92), 4.6)
    shot("suit_head", (0.45, -1, 0.1), (0, -0.06, 1.66), 1.3, (700, 700))
    shot("suit_glove", (0.9, -0.8, 0.3), (0.52, -0.25, 1.12), 0.9, (700, 700))
    shot("suit_boots", (0.6, -1, 0.35), (0, -0.08, 0.15), 1.6, (900, 600))
    for nm in ("idle", "walk", "crouch", "aim", "jump"):
        pose(hrig, nm)
        pose(srig, nm)
        shot("pose_" + nm, (-0.75, -1, 0.15), (0, -0.05, 0.75 if nm == "crouch" else 0.95), 4.4, (700, 900))
        shot("pose_%s_b" % nm, (0.9, 0.8, 0.25), (0, -0.05, 0.75 if nm == "crouch" else 0.95), 4.4, (700, 900))
    # gas mask on the face: hood crown hidden by a clipping camera, body (face) shown for the fit
    pose(hrig, "rest")
    pose(srig, "rest")
    body.hide_render = False
    cam.data.clip_start = 0.38
    for nm, d in (("mask_front", (0, -1, 0.02)), ("mask_side", (1, -0.05, 0.02)), ("mask_q", (0.7, -1, 0.15))):
        shot(nm, d, (0, -0.1, 1.69), 0.62, (600, 600))
    cam.data.clip_start = 0.05


# ------------------------------------------------------------------------------------------------ icons

ICONS = {"Outfit_hazmat_suit": ("hazmat_suit", 6, -70)}


def icons():
    """Inventory icons: each worn piece alone, in the studio light of the other clothing icons (make_survival_assets)."""
    out = ROOT / "assets" / "icons"
    only = [a for a in sys.argv if a.startswith("--only=")]
    for piece, (icon, elev, azim) in ICONS.items():
        if only and icon not in only[0]:
            continue
        bpy.ops.wm.read_factory_settings(use_empty=True)
        objs = import_glb(OUT)
        target = [o for o in objs if o.type == 'MESH' and o.name.startswith(piece)]
        for o in objs:
            if o.type == 'MESH' and o not in target:
                o.hide_render = True
        if piece == "Outfit_hazmat_gloves":     # one glove, upright: a pair spread in A-pose is tiny at 64 px
            for o in target:
                o.parent = None
                for m in list(o.modifiers):
                    o.modifiers.remove(m)
                bm = bmesh.new(); bm.from_mesh(o.data)
                bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x < 0], context='VERTS')
                bm.to_mesh(o.data); bm.free()
                o.rotation_euler = (0, math.radians(-52), 0)
        sc = bpy.context.scene
        sc.render.engine = 'CYCLES'
        sc.cycles.samples = 64
        sc.cycles.use_denoising = True
        sc.render.film_transparent = True
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.view_settings.view_transform = 'AgX'
        w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
        w.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.47, 0.5, 1)
        w.node_tree.nodes["Background"].inputs[1].default_value = 0.6
        bpy.context.view_layer.update()
        pts = [o.matrix_world @ Vector(c) for o in target for c in o.bound_box]
        lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        ctr, rad = (lo + hi) / 2, (hi - lo).length / 2
        for (e, a_, energy, col, size) in ((55, -120, 60, (1.0, 0.93, 0.82), 1.2), (20, 70, 25, (0.75, 0.85, 1.0), 2.0),
                                           (-10, 180, 18, (1, 1, 1), 1.0)):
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
        sc.render.filepath = str(out / (icon + ".png"))
        bpy.ops.render.render(write_still=True)
        print("ICON", icon)


# ------------------------------------------------------------------------------------------------ main

if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    (REVIEW / "fit").mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if "--fit" in args:
        sv = Survivor()
        parts = source_parts()
        overlay(sv, parts, "a_raw")
        fit(sv, parts)
        clearance(sv, parts)
        body_through(sv, parts)
        overlay(sv, parts, "b_fitted")
        bpy.ops.wm.save_as_mainfile(filepath=str(REVIEW / "fit" / "fit.blend"))
    if "--build" in args:
        sv, pieces = build()
        bpy.ops.wm.save_as_mainfile(filepath=str(REVIEW / "hazmat_suit_build.blend"))
        export(sv, pieces)
    if "--review" in args:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        review()
    if "--icons" in args:
        icons()
