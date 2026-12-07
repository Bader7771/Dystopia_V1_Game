"""Heavy jacket and balaclava from the user's models, fitted and skinned to the survivor rig.

Sources (copied from the user's files, untouched): source_assets/models/user_2026_12_05/
    black_jacket.glb  (= rust_jacket.glb, byte-identical) Sketchfab open-front padded jacket with a collar hood (10.6k tris, centimetres, no textures)
    face_mask.glb     (= balaclava.glb, byte-identical) Sketchfab knitted balaclava with eye and mouth holes (1k tris, no textures)

Output: assets/models/character/street_clothing.glb, two wearable pieces skinned to the survivor skeleton:
    Outfit_heavy_jacket   faded black, replaces the old green military jacket (item military_jacket, TORSO)
    Outfit_balaclava      dark olive knit, cheap craftable mask (item balaclava, HEAD); the cloth hood stays

Fitting (survivor rest pose, metres, Blender axes: +X = character's left, -Y = forward), helpers shared with the
hazmat suit (make_hazmat_suit.py):
    jacket     cm -> m, lifted / moved forward onto the survivor's torso, sleeves warped from the jacket's own
               measured arm line (sleeve centreline) onto the survivor's shoulder / elbow / wrist, then pushed
               outside the body AND the kevlar vest (so a vest can be worn under the open jacket), relaxed.
               Torso cloth does not follow the arms (sleeve weights only on the sleeves).
    balaclava  uniform scale about its eye holes onto the survivor's eyes, pushed outside the skin and brows.
In game the arm skin under the sleeves is discarded (fp_body hide_regions bit 8); the chest stays visible through the
open front.

Run:  blender -b -P tools/blender/make_user_clothing.py -- [--fit] [--build] [--review] [--icons]
"""
import importlib.util
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
_spec = importlib.util.spec_from_file_location("hz", ROOT / "tools/blender/make_hazmat_suit.py")
hz = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(hz)

SRC = ROOT / "source_assets/models/user_2026_12_05"
OUT = ROOT / "assets/models/character/street_clothing.glb"
REVIEW = ROOT / "review/street_clothing"
TEX = 1024

JACKET_SHIFT = np.array([0.0, -0.035, 0.045])
CLEAR_JACKET = 0.014
CLEAR_BALA = 0.005
BALA_SCALE = 0.86
EYES = np.array([0.0, -0.146, 1.724])      # survivor: between the eyes, just in front of the eyeballs

COL = {   # sRGB 0-255
    "jacket": (30, 30, 33), "jacket_wear": (43, 42, 41), "dust": (96, 88, 74),
    "bala": (66, 68, 50), "bala_wear": (88, 86, 66),
}


def srgb(c):
    return hz.srgb(c) + (1.0,)


# ------------------------------------------------------------------------------------------------ sources

def source(name):
    objs = hz.import_glb(SRC / name)
    meshes = [o for o in objs if o.type == 'MESH']
    bm = bmesh.new()
    for o in meshes:
        me = o.data.copy()
        me.transform(o.matrix_world)
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name.split(".")[0], me)
    bpy.context.scene.collection.objects.link(ob)
    for o in objs:
        bpy.data.objects.remove(o)
    return ob


def jacket_source():
    o = source("black_jacket.glb")
    o.data.transform(Matrix.Scale(0.01, 4))
    o.data.transform(Matrix.Translation(Vector(JACKET_SHIFT)))
    hz.weld(o, 0.0003)
    return o


def sleeve_joints(P):
    """The jacket's own shoulder / elbow / wrist per side, from the sleeve centreline."""
    J = {}
    for sgn, s in ((1, "l"), (-1, "r")):
        S = P[(P[:, 0] * sgn > 0.27) & (P[:, 2] > 0.85)]
        c = S.mean(0)
        u = np.linalg.svd(S - c, full_matrices=False)[2][0]
        if u[0] * sgn < 0:
            u = -u                                  # outward along the sleeve
        t = (S - c) @ u
        cents = []
        for a in np.arange(t.min(), t.max() - 0.015, 0.02):
            band = S[(t >= a) & (t < a + 0.03)]
            if len(band) > 8:
                cents.append(band.mean(0))
        cents = np.array(cents)
        cuff = cents[-1]
        wrist = cuff - u * 0.015
        # shoulder joint: 6 cm under the top of the shoulder at |x| 0.20, midway front / back
        band = P[(np.abs(P[:, 0] * sgn - 0.20) < 0.015) & (P[:, 2] > 1.3)]
        top = band[:, 2].max()
        ring = band[band[:, 2] > top - 0.1]
        shoulder = np.array([0.20 * sgn, (ring[:, 1].min() + ring[:, 1].max()) * 0.5, top - 0.06])
        mid = cents[np.argmin(np.abs(np.linalg.norm(cents - shoulder, axis=1) - 0.5 * np.linalg.norm(wrist - shoulder)))]
        J["shoulder_" + s], J["elbow_" + s], J["wrist_" + s] = shoulder, mid, wrist
    return J


def jacket_bones(sv, J):
    I3 = np.eye(3)
    z3 = np.zeros(3)
    bones = [(I3, z3, np.array([0.0, -0.01, 0.85]), np.array([0.0, -0.01, 1.42]), 0.2)]
    for s, sg in (("l", 1), ("r", -1)):
        D = {k: sv.joint(k + "_" + s) for k in ("shoulder", "elbow", "wrist")}
        nb = np.array([0.06 * sg, -0.01, 1.47])
        A, t = hz.seg_map(nb, J["shoulder_" + s], sv.head["clavicle_" + s] + np.array([0.04 * sg, 0, 0]), D["shoulder"])
        bones.append((A, t, nb, J["shoulder_" + s], 0.07))
        for a, b, r in (("shoulder", "elbow", 0.075), ("elbow", "wrist", 0.065)):
            A, t = hz.seg_map(J[a + "_" + s], J[b + "_" + s], D[a], D[b], 1.0)
            bones.append((A, t, J[a + "_" + s], J[b + "_" + s], r))
    return bones


EASE = 0.022          ## most the jacket may stand off the body (shoulders, chest, back, sleeves)
EASE_HEM = 0.034      ## at the waist / hips the jacket sits a little looser


def conform(Q, E, bvh):
    """Take the bagginess out: where the cloth stands further off the body than the ease, move it in along the
    direction to the body (90 % of the excess). The move is smoothed as a displacement field over the mesh, so folds,
    pockets and seams keep their shape. The collar / folded hood at the back of the neck keeps its volume."""
    D = np.zeros_like(Q)
    d_all = np.zeros(len(Q))
    for i, p in enumerate(Q):
        loc, nrm, _, _ = bvh.find_nearest(Vector(p))
        v = p - np.array(loc)
        d = float(np.linalg.norm(v))
        d_all[i] = d
        z = p[2]
        ease = EASE_HEM if z < 1.0 else EASE
        collar = hz.smoothstep(1.44, 1.5, z) * (1.0 - hz.smoothstep(0.12, 0.17, abs(p[0])))
        # below the hip line the skirt hangs straight like the source (no body under it to follow: the nearest
        # skin there is the crotch / inner thigh, which would pinch the hem and flare its corners)
        hang = hz.smoothstep(0.93, 1.05, z)
        excess = max(0.0, d - ease) * (1.0 - collar) * hang
        if d > 1e-5:
            D[i] = -v / d * excess * 0.9
    for _ in range(10):
        D = 0.5 * D + 0.5 * hz.neighbour_avg(D, E)
    Q += D
    print("CONFORM stand-off before: median %.3f, p90 %.3f m; moved median %.3f, max %.3f m" % (
        np.median(d_all), np.percentile(d_all, 90), np.median(np.linalg.norm(D, axis=1)), np.linalg.norm(D, axis=1).max()))


def hem_to_pelvis(obj):
    """Below the waist the jacket hangs from the hips: most of its thigh weight goes to the pelvis, so a stride does
    not tear the hem apart between the legs."""
    vg = {g.name: g.index for g in obj.vertex_groups}
    pel = obj.vertex_groups.get("pelvis") or obj.vertex_groups.new(name="pelvis")
    leg = [g for g in obj.vertex_groups if g.name.startswith(("thigh_", "calf_"))]
    moved = 0
    for v in obj.data.vertices:
        for g in v.groups:
            if obj.vertex_groups[g.group] in leg and g.weight > 0:
                w = g.weight
                obj.vertex_groups[g.group].add([v.index], w * 0.3, 'REPLACE')
                cur = 0.0
                for g2 in v.groups:
                    if g2.group == pel.index:
                        cur = g2.weight
                pel.add([v.index], cur + w * 0.7, 'REPLACE')
                moved += 1
    print("HEM %d thigh weights moved to the pelvis" % moved)


def relaxed_push(Q, E, bvh, clear, rounds=4):
    """Push out of the body, smoothing the PUSH (a displacement field) over the surrounding cloth rather than
    relaxing vertex positions. Relaxing positions collapses sparse parts: the source's 79-vertex inner lining spans
    hem to cuffs with long edges and was dragged up to 0.6 m, stretching the hem into wedges."""
    total = 0
    for _ in range(rounds):
        before = Q.copy()
        total += hz.push_out(Q, bvh, clear)
        D = Q - before
        moved = np.linalg.norm(D, axis=1) > 1e-5
        region = hz.dilate(moved, E, 4)
        for _ in range(6):
            avg = hz.neighbour_avg(D, E)
            D[region] = np.where(moved[region, None], D[region], 0.5 * D[region] + 0.5 * avg[region])
        Q[:] = before + D
    total += hz.push_out(Q, bvh, clear)
    return total


def union_bvh(objs):
    pts, polys, off = [], [], 0
    for o in objs:
        P = hz.verts_of(o)
        pts += [Vector(p) for p in P]
        polys += [[i + off for i in p.vertices] for p in o.data.polygons]
        off += len(P)
    return BVHTree.FromPolygons(pts, polys)


def refine_shoulders(o, max_len=0.028):
    """The source's shoulder caps are a few big triangles; warped over the round deltoid their flat faces cut into
    the skin between vertices. Split long edges over the shoulders and upper arms (UVs interpolate) first."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    total = 0
    for _ in range(3):
        long = [e for e in bm.edges if e.calc_length() > max_len
                and all(v.co.z > 1.34 and 0.12 < abs(v.co.x) < 0.30 for v in e.verts)]
        if not long:
            break
        bmesh.ops.subdivide_edges(bm, edges=long, cuts=1, use_grid_fill=True)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        total += len(long)
    bm.to_mesh(o.data)
    bm.free()
    print("SHOULDERS split %d long edges" % total)


def cover_skin(Q, E, o, bvh_body, body_pts, body_nrm, clear):
    """Last check: every skin vertex under the jacket must stay behind it. Where the skin still pokes out between
    jacket vertices, lift the nearby cloth (smooth falloff) until it covers the skin with the clearance."""
    from mathutils.kdtree import KDTree
    for it in range(4):
        hz.set_verts(o, Q)
        jb = BVHTree.FromPolygons([Vector(p) for p in Q], [list(p.vertices) for p in o.data.polygons])
        kd = KDTree(len(Q))
        for i, p in enumerate(Q):
            kd.insert(Vector(p), i)
        kd.balance()
        lift = np.zeros_like(Q)
        bad = 0
        for p, n in zip(body_pts, body_nrm):
            if not (1.2 < p[2] < 1.6):
                continue
            pv, nv = Vector(p), Vector(n)
            if jb.ray_cast(pv - nv * 0.003, nv, 0.2)[0] is None and jb.ray_cast(pv + nv * 0.001, -nv, 0.05)[0] is not None:
                bad += 1
                for co, i, d in kd.find_range(pv, 0.035):
                    w = (1.0 - d / 0.035) ** 2
                    lift[i] += n * (clear + 0.004) * w
        print("COVER pass %d: %d skin verts outside the jacket" % (it, bad))
        if it == 3 and bad:
            print("COVER left at", [tuple(np.round(p, 3)) for p, n in zip(body_pts, body_nrm) if 1.2 < p[2] < 1.6
                                   and jb.ray_cast(Vector(p) - Vector(n) * 0.003, Vector(n), 0.2)[0] is None
                                   and jb.ray_cast(Vector(p) + Vector(n) * 0.001, -Vector(n), 0.05)[0] is not None])
        if bad == 0:
            break
        L = np.linalg.norm(lift, axis=1, keepdims=True)
        lift = np.where(L > clear + 0.004, lift / np.maximum(L, 1e-9) * (clear + 0.004), lift)
        lift = 0.5 * lift + 0.5 * hz.neighbour_avg(lift, E)
        Q += lift


def fit_jacket(sv):
    o = jacket_source()
    refine_shoulders(o)
    P = hz.verts_of(o)
    J = sleeve_joints(P)
    for k, v in sorted(J.items()):
        print("JACKET joint %-11s %s -> %s" % (k, np.round(v, 3), np.round(sv.joint(k), 3)))
    Q = hz.lbs(P, jacket_bones(sv, J), 0.02)
    # fitted to the body itself (the kevlar vest is hidden under it in game) plus the shorts: the skin under the
    # shorts is deleted, so without them the hem would collide with a hole's rim and get thrown about
    shorts = next(x for x in sv.objs if x.name == "Outfit_shorts")
    bvh = union_bvh([sv.body, shorts])
    E = hz.edges_of(o)
    n = relaxed_push(Q, E, bvh, CLEAR_JACKET)
    conform(Q, E, bvh)
    n += relaxed_push(Q, E, bvh, CLEAR_JACKET)
    bm = sv.body.data
    M = sv.body.matrix_world
    bpts = np.array([list(M @ v.co) for v in bm.vertices])
    bnrm = np.array([list((M.to_3x3() @ v.normal).normalized()) for v in bm.vertices])
    cover_skin(Q, E, o, bvh, bpts, bnrm, CLEAR_JACKET)
    hz.set_verts(o, Q)
    orient_out(o, bvh)
    print("JACKET pushed out %d verts, tris %d" % (n, hz.tris(o)))
    o.name = "Outfit_heavy_jacket"
    return o


def fit_balaclava(sv):
    o = source("face_mask.glb")
    hz.weld(o, 0.00005)
    P = hz.verts_of(o)
    holes = np.array([0.006, -0.082, 1.029])      # between the eye holes (measured: boundary loops)
    Q = EYES + (P - holes) * BALA_SCALE
    brows = next(x for x in sv.objs if "eyebrow" in x.name)
    bvh = union_bvh([sv.body, brows])
    n = hz.smooth_push(Q, hz.edges_of(o), bvh, CLEAR_BALA)
    hz.set_verts(o, Q)
    orient_out(o, bvh)
    print("BALACLAVA pushed out %d verts, tris %d, bounds %s %s" % (n, hz.tris(o), Q.min(0).round(3), Q.max(0).round(3)))
    o.name = "Outfit_balaclava"
    return o


def orient_out(obj, bvh):
    """The sources are single-layer cloth with mixed face directions: face every face away from the body."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    n = 0
    for f in bm.faces:
        c = f.calc_center_median()
        loc, _, _, _ = bvh.find_nearest(c)
        if loc is not None and (c - loc).dot(f.normal) < 0:
            f.normal_flip()
            n += 1
    bm.to_mesh(obj.data)
    bm.free()
    print("NORMALS %s: flipped %d faces to face outward" % (obj.name, n))


def add_lining(obj, bvh, inset):
    """Inner side of the cloth: a flipped copy moved `inset` toward the body, so the inside shows through the open
    front / eye holes instead of the back faces being culled."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    faces = list(bm.faces)
    dup = bmesh.ops.duplicate(bm, geom=faces + list({v for f in faces for v in f.verts}) +
                              list({e for f in faces for e in f.edges}))
    new_faces = [g for g in dup["geom"] if isinstance(g, bmesh.types.BMFace)]
    new_verts = [g for g in dup["geom"] if isinstance(g, bmesh.types.BMVert)]
    bmesh.ops.reverse_faces(bm, faces=new_faces)
    for v in new_verts:
        loc, _, _, d = bvh.find_nearest(v.co)
        if loc is not None and d > 1e-4:
            v.co += (loc - v.co).normalized() * min(inset, d * 0.5)
    bm.to_mesh(obj.data)
    bm.free()
    print("LINING %s: %d tris" % (obj.name, hz.tris(obj)))


# ------------------------------------------------------------------------------------------------ textures

def bake_look(obj, base, wear, dust_amt, name, knit=False):
    """Albedo: base colour, worn lighter on raised folds / edges (pointiness), darker in cavities (AO), dust toward
    the hem; baked through an emission shader into one TEX x TEX image on the model's own UVs."""
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 32
    sc.cycles.device = 'CPU'
    mat = bpy.data.materials.new(name + "_look")
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.inputs["Distance"].default_value = 0.06
    ao.samples = 16
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs[0])
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 18.0
    noise.inputs["Detail"].default_value = 8.0
    nt.links.new(geo.outputs["Position"], noise.inputs["Vector"])
    # wear: raised folds (pointiness) x noise
    wr = nt.nodes.new("ShaderNodeMapRange")
    wr.inputs["From Min"].default_value = 0.5
    wr.inputs["From Max"].default_value = 0.56
    nt.links.new(geo.outputs["Pointiness"], wr.inputs["Value"])
    wm = nt.nodes.new("ShaderNodeMath")
    wm.operation = 'MULTIPLY'
    nt.links.new(wr.outputs[0], wm.inputs[0])
    nt.links.new(noise.outputs["Fac"], wm.inputs[1])
    mix1 = nt.nodes.new("ShaderNodeMix")
    mix1.data_type = 'RGBA'
    mix1.inputs["A"].default_value = srgb(base)
    mix1.inputs["B"].default_value = srgb(wear)
    nt.links.new(wm.outputs[0], mix1.inputs["Factor"])
    # fabric grain
    if knit:
        wave = nt.nodes.new("ShaderNodeTexWave")
        wave.wave_type = 'BANDS'
        wave.bands_direction = 'Z'
        wave.inputs["Scale"].default_value = 90.0
        wave.inputs["Distortion"].default_value = 2.0
        nt.links.new(geo.outputs["Position"], wave.inputs["Vector"])
        grain = wave.outputs["Fac"]
    else:
        fine = nt.nodes.new("ShaderNodeTexNoise")
        fine.inputs["Scale"].default_value = 260.0
        fine.inputs["Detail"].default_value = 2.0
        nt.links.new(geo.outputs["Position"], fine.inputs["Vector"])
        grain = fine.outputs["Fac"]
    gr = nt.nodes.new("ShaderNodeMapRange")
    gr.inputs["To Min"].default_value = 0.85
    gr.inputs["To Max"].default_value = 1.12
    nt.links.new(grain, gr.inputs["Value"])
    # dust toward the bottom (hem / neck flap) and in noisy patches
    dz = nt.nodes.new("ShaderNodeMapRange")
    dz.inputs["From Min"].default_value = 1.05 if not knit else 1.66
    dz.inputs["From Max"].default_value = 0.78 if not knit else 1.56
    dz.inputs["To Max"].default_value = dust_amt
    nt.links.new(sep.outputs["Z"], dz.inputs["Value"])
    dn = nt.nodes.new("ShaderNodeMath")
    dn.operation = 'MULTIPLY'
    nt.links.new(dz.outputs[0], dn.inputs[0])
    nt.links.new(noise.outputs["Fac"], dn.inputs[1])
    mix2 = nt.nodes.new("ShaderNodeMix")
    mix2.data_type = 'RGBA'
    nt.links.new(mix1.outputs["Result"], mix2.inputs["A"])
    mix2.inputs["B"].default_value = srgb(COL["dust"])
    nt.links.new(dn.outputs[0], mix2.inputs["Factor"])
    # cavities darker
    aor = nt.nodes.new("ShaderNodeMapRange")
    aor.inputs["To Min"].default_value = 0.45
    nt.links.new(ao.outputs["AO"], aor.inputs["Value"])
    m1 = nt.nodes.new("ShaderNodeMix")
    m1.data_type = 'RGBA'
    m1.blend_type = 'MULTIPLY'
    m1.inputs["Factor"].default_value = 1.0
    nt.links.new(mix2.outputs["Result"], m1.inputs["A"])
    comb = nt.nodes.new("ShaderNodeCombineXYZ")
    mm = nt.nodes.new("ShaderNodeMath")
    mm.operation = 'MULTIPLY'
    nt.links.new(aor.outputs[0], mm.inputs[0])
    nt.links.new(gr.outputs[0], mm.inputs[1])
    for k in "XYZ":
        nt.links.new(mm.outputs[0], comb.inputs[k])
    nt.links.new(comb.outputs[0], m1.inputs["B"])
    nt.links.new(m1.outputs["Result"], em.inputs["Color"])
    img = bpy.data.images.new(name + "_BC", TEX, TEX, alpha=False)
    tgt = nt.nodes.new("ShaderNodeTexImage")
    tgt.image = img
    nt.nodes.active = tgt
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    sc.render.bake.margin = 8
    bpy.ops.object.bake(type='EMIT')
    print("BAKED", img.name)
    # final material: the baked albedo, rough cloth
    fm = bpy.data.materials.new(name)
    fm.use_nodes = True
    b = fm.node_tree.nodes["Principled BSDF"]
    t = fm.node_tree.nodes.new("ShaderNodeTexImage")
    t.image = img
    fm.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.92
    b.inputs["Metallic"].default_value = 0.0
    obj.data.materials.clear()
    obj.data.materials.append(fm)
    img.pack()


# ------------------------------------------------------------------------------------------------ build

def build():
    sv = hz.Survivor()
    jacket = fit_jacket(sv)
    bala = fit_balaclava(sv)
    bake_look(jacket, COL["jacket"], COL["jacket_wear"], 0.14, "HeavyJacket")
    bake_look(bala, COL["bala"], COL["bala_wear"], 0.12, "Balaclava", knit=True)
    # no lining needed: fp_body draws both sides (cull_disabled; Godot flips the normal on back faces)
    hz.transfer_weights(jacket, sv, sleeves=True)
    hem_to_pelvis(jacket)
    hz.transfer_weights(bala, sv, smooth=4, sleeves=False)
    pieces = {"Outfit_heavy_jacket": jacket, "Outfit_balaclava": bala}
    for o in pieces.values():
        for p in o.data.polygons:
            p.use_smooth = True
        o.parent = sv.rig
        o.matrix_parent_inverse = sv.rig.matrix_world.inverted()
        o.modifiers.new("Survivor rig", 'ARMATURE').object = sv.rig
    hz.OUT = OUT
    hz.export(sv, pieces)
    return sv, pieces


def fit_only():
    sv = hz.Survivor()
    parts = {"jacket": fit_jacket(sv), "bala": fit_balaclava(sv)}
    hz.REVIEW = REVIEW
    hz.overlay(sv, parts, "fit")


# ------------------------------------------------------------------------------------------------ review / icons

def review():
    """The jacket over the bare survivor (its front is open), in rest and the gameplay poses, front and back."""
    REVIEW.mkdir(parents=True, exist_ok=True)
    hz.import_glb(hz.SURV)
    srig = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
    objs = hz.import_glb(OUT)
    crig = next(o for o in objs if o.type == 'ARMATURE')
    pieces = [o for o in objs if o.type == 'MESH']
    for o in bpy.data.objects:
        if o.type == 'MESH' and o not in pieces and not (o.name.endswith(".body") or o.name == "Outfit_shorts"
                                                          or "eye" in o.name or "high-poly" in o.name):
            o.hide_render = True
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.world = bpy.data.worlds.new("sky")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.6, 0.66, 1)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", 'SUN'))
    sun.data.energy = 3.2
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    sc.collection.objects.link(sun)
    sc.view_settings.view_transform = 'AgX'
    cam = bpy.data.objects.new("rc", bpy.data.cameras.new("rc"))
    sc.collection.objects.link(cam)
    sc.camera = cam

    def shot(fname, d, target, dist, res=(600, 800)):
        cam.location = Vector(target) + Vector(d).normalized() * dist
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.resolution_x, sc.render.resolution_y = res
        sc.render.filepath = str(REVIEW / (fname + ".png"))
        bpy.ops.render.render(write_still=True)

    for nm, d in (("front", (0, -1, 0.05)), ("side", (1, 0, 0.05)), ("back", (0, 1, 0.08)), ("q", (-0.8, -0.9, 0.2))):
        shot("jk_" + nm, d, (0, 0, 1.2), 2.6)
    shot("jk_head", (0.45, -1, 0.1), (0, -0.06, 1.66), 0.9, (600, 600))
    for nm in ("walk", "crouch", "aim", "jump"):
        hz.pose(crig, nm)
        hz.pose(srig, nm)
        z = 0.95 if nm == "crouch" else 1.15
        shot("jk_pose_" + nm, (-0.75, -1, 0.15), (0, -0.05, z), 2.9)
        shot("jk_pose_%s_b" % nm, (0.9, 0.8, 0.25), (0, -0.05, z), 2.9)


def icons():
    hz.OUT = OUT
    hz.ICONS.clear()
    hz.ICONS.update({"Outfit_heavy_jacket": ("jacket", 8, -90), "Outfit_balaclava": ("balaclava", 8, -62)})
    hz.icons()
    # both jacket items (Heavy Jacket, Military Jacket) wear this model
    import shutil
    icons_dir = ROOT / "assets" / "icons"
    shutil.copyfile(icons_dir / "jacket.png", icons_dir / "military_jacket.png")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    (REVIEW / "fit").mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if "--fit" in args:
        fit_only()
    if "--build" in args:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        build()
    if "--review" in args:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        review()
    if "--icons" in args:
        icons()
