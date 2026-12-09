"""Build the player survivor with MPFB (MakeHuman for Blender, CC0 assets) and export a GLB for Godot.

The survivor is an adult man with medium-light brown skin, a shaved head, and worn linen shorts.
Every wearable piece is exported as its own skinned
mesh on the same skeleton so the game can show / hide it when the player equips it:

    Outfit_shorts  linen underwear shorts (made here from the body surface)
    Outfit_shirt   T-shirt            (upper part of MakeHuman male_casualsuit06)
    Outfit_jacket  field jacket       (upper part of MakeHuman male_casualsuit05)
    Outfit_pants   jeans              (lower part of MakeHuman male_casualsuit05)
    Outfit_boots   boots              (MakeHuman shoes03)
    Outfit_helmet  leather helmet     (grown from the scalp, made here)
    Outfit_vest    hide chest armour  (grown from the torso, made here)
    Outfit_gloves  leather gloves     (grown from the hands, made here)

The body includes vertex colour masks for removable clothing. The skin fully enclosed by
the permanent shorts is trimmed to avoid fabric intersections in motion.

Run: blender -b -P make_character.py -- <out.glb> <source_assets dir>     (needs the MPFB extension)
"""
import bpy
import math, bmesh, sys, os
from mathutils import Vector, kdtree

from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.exportservice import ExportService

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
src = args[1] if len(args) > 1 else os.path.join(os.path.dirname(out), "../../../source_assets")

bpy.ops.wm.read_factory_settings(use_empty=True)

info = HumanService._create_default_human_info_dict()
info["name"] = "Survivor"
# Look: the Rust Legacy survivor reference (source_assets/reference/CH_Survivor_ref_front34.png): lean, defined,
# broad-shouldered man in his late thirties, bald, warm medium-brown skin, narrow nose, deep-set eyes, strong
# cheekbones and jaw.
info["phenotype"].update({
    "gender": 1.0, "age": 0.6, "muscle": 1.0, "weight": 0.36,
    "proportions": 0.8, "height": 0.56,
    "race": {"asian": 0.08, "caucasian": 0.32, "african": 0.6},
})
# face / body detail targets (MPFB data/targets), measured against the reference portrait
FACE = {
    "nose-scale-horiz-decr": 0.35, "nose-flaring-decr": 0.4, "nose-point-width-decr": 0.3,
    "nose-nostrils-width-decr": 0.3, "nose-hump-incr": 0.2,
    "mouth-upperlip-volume-decr": 0.35, "mouth-lowerlip-volume-decr": 0.3, "mouth-scale-horiz-decr": 0.1,
    "mouth-angles-down": 0.15,
    "l-cheek-bones-incr": 0.45, "r-cheek-bones-incr": 0.45,
    "l-cheek-volume-decr": 0.35, "r-cheek-volume-decr": 0.35,
    "eyebrows-trans-forward": 0.45, "forehead-nubian-incr": 0.2,
    "l-eye-push1-in": 0.25, "r-eye-push1-in": 0.25, "l-eye-bag-incr": 0.25, "r-eye-bag-incr": 0.25,
    "chin-bones-incr": 0.3, "chin-width-incr": 0.15, "head-square": 0.25, "head-age-incr": 0.2,
    "measure-neck-circ-incr": 0.35, "measure-shoulder-dist-incr": 0.25,
    "stomach-tone-incr": 0.6, "breast-volume-vert-up": 0.4, "nipple-size-decr": 0.4,
}
info["targets"] = [{"target": k, "value": v} for k, v in FACE.items()]
info["rig"] = "game_engine"
info["eyes"] = "high-poly/high-poly.mhclo"
info["eyebrows"] = "eyebrow001/eyebrow001.mhclo"
info["eyelashes"] = "eyelashes02/eyelashes02.mhclo"
info["hair"] = ""          # shaved head
info["teeth"] = ""
info["tongue"] = ""
info["skin_mhmat"] = "middleage_african_male/middleage_african_male.mhmat"
info["skin_material_type"] = "MAKESKIN"
info["clothes_material_type"] = "MAKESKIN"
info["eyes_material_type"] = "MAKESKIN"
TEE, SUIT, SHOES = "male_casualsuit06", "male_casualsuit05", "shoes03"
info["clothes"] = [f"{TEE}/{TEE}.mhclo", f"{SUIT}/{SUIT}.mhclo", f"{SHOES}/{SHOES}.mhclo"]

settings = HumanService.get_default_deserialization_settings()
settings["subdiv_levels"] = 0
settings["scale"] = 0.1
body = HumanService.deserialize_from_dict(info, settings)
def find_obj(suffix):
    return next(ob for ob in bpy.data.objects if ob.name.endswith("." + suffix))


tee_ob, suit_ob, shoe_ob = find_obj(TEE), find_obj(SUIT), find_obj(SHOES)


def components(ob):
    """Connected vertex islands -> list of (vertex index list, min z)."""
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.verts.ensure_lookup_table()
    seen = set(); comps = []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack = [v]; seen.add(v.index); ids = []
        while stack:
            x = stack.pop(); ids.append(x.index)
            for e in x.link_edges:
                o = e.other_vert(x)
                if o.index not in seen:
                    seen.add(o.index); stack.append(o)
        comps.append((ids, min(ob.data.vertices[i].co.z for i in ids)))
    bm.free()
    return comps


def upper_lower(ob):
    upper, lower = set(), set()
    for ids, zmin in components(ob):
        (lower if zmin < 0.5 else upper).update(ids)
    return upper, lower


tee_up, tee_low = upper_lower(tee_ob)
suit_up, suit_low = upper_lower(suit_ob)


def kd_of(ob):
    kd = kdtree.KDTree(len(ob.data.vertices))
    for v in ob.data.vertices:
        kd.insert(v.co, v.index)
    kd.balance()
    return kd


# ---- body clothing mask (vertex colours) ------------------------------------------------------------------
kd_tee, kd_suit = kd_of(tee_ob), kd_of(suit_ob)
groups = {g.name: g.index for g in body.vertex_groups}
g_tee, g_suit, g_shoe = groups["Delete." + TEE], groups["Delete." + SUIT], groups["Delete." + SHOES]
attr = body.data.color_attributes.new("clothing_mask", 'FLOAT_COLOR', 'POINT')
counts = [0, 0, 0, 0]
for v in body.data.vertices:
    vg = {g.group for g in v.groups if g.weight > 0.5}
    r = g_ = b = a = 0.0
    if g_tee in vg:
        _, idx, _ = kd_tee.find(v.co)
        r = 1.0 if idx in tee_up else 0.0
    if g_suit in vg:
        _, idx, _ = kd_suit.find(v.co)
        if idx in suit_up:
            g_ = 1.0
        else:
            b = 1.0
    if g_shoe in vg:
        a = 1.0
    attr.data[v.index].color = (r, g_, b, a)
    for k, val in enumerate((r, g_, b, a)):
        counts[k] += val > 0.5
print("MASK verts shirt/jacket/pants/boots:", counts)
body.data.color_attributes.active_color = attr
body.data.color_attributes.render_color_index = body.data.color_attributes.find("clothing_mask")

# ---- keep all skin: drop the clothing delete masks, then remove helper geometry ----------------------------
for m in list(body.modifiers):
    if m.type == 'MASK' and m.vertex_group.startswith("Delete."):
        body.modifiers.remove(m)
ExportService.bake_modifiers_remove_helpers(body, bake_masks=False, bake_subdiv=False, remove_helpers=True)
for m in list(body.modifiers):
    if m.type == 'MASK':
        body.modifiers.remove(m)

# Remove shape keys (targets are baked into the mesh shape already) so the GLB is light.
for ob in bpy.data.objects:
    if ob.type == 'MESH' and ob.data.shape_keys:
        ob.active_shape_key_index = 0
        bpy.context.view_layer.objects.active = ob
        ob.shape_key_add(name="__mix", from_mix=True)
        for kb in list(ob.data.shape_keys.key_blocks):
            ob.shape_key_remove(kb)


# ---- muscle definition: geometric unsharp mask on the body -----------------------------------------------
# MPFB's maximum-muscle male is still soft next to the reference (pecs, clavicles, deltoids, abs). Each vertex is
# pushed along its normal by DEF_AMOUNT x its offset from a Laplacian-smoothed copy (scale ~ a muscle). Same
# topology and UVs, so the rig, outfit masks and textures stay valid. Hands, feet and the face are left alone.
import numpy as np
DEF_AMOUNT, DEF_ITERS = 1.0, 14
DEF_BONES = ("spine", "pelvis", "clavicle", "upperarm", "lowerarm", "thigh", "calf", "neck")


def define_muscles(ob):
    me = ob.data
    n = len(me.vertices)
    co = np.empty(n * 3, dtype=np.float64); me.vertices.foreach_get("co", co); co = co.reshape(n, 3)
    me.calc_normals_split() if hasattr(me, "calc_normals_split") else None
    nrm = np.empty(n * 3, dtype=np.float64); me.vertices.foreach_get("normal", nrm); nrm = nrm.reshape(n, 3)
    # weld UV-seam duplicates for the smoothing (MakeHuman splits verts at nipples, navel...)
    key = np.round(co / 0.0002).astype(np.int64)
    _, cid, inv_cnt = np.unique(key, axis=0, return_inverse=True, return_counts=True)
    cid = cid.ravel()
    m = cid.max() + 1
    cco = np.zeros((m, 3)); np.add.at(cco, cid, co); cco /= inv_cnt[:, None]
    cn = np.zeros((m, 3)); np.add.at(cn, cid, nrm); cn /= np.linalg.norm(cn, axis=1, keepdims=True) + 1e-9
    ed = np.empty(len(me.edges) * 2, dtype=np.int64); me.edges.foreach_get("vertices", ed); ed = cid[ed.reshape(-1, 2)]
    ed = ed[ed[:, 0] != ed[:, 1]]
    deg = np.bincount(ed.ravel(), minlength=m).astype(np.float64)
    sm = cco.copy()
    for _ in range(DEF_ITERS):
        acc = np.zeros_like(sm)
        np.add.at(acc, ed[:, 0], sm[ed[:, 1]]); np.add.at(acc, ed[:, 1], sm[ed[:, 0]])
        avg = acc / np.maximum(deg, 1)[:, None]
        sm = sm + 0.5 * (avg - sm)
    detail = np.einsum("ij,ij->i", cco - sm, cn)            # + bulge, - groove
    # band-pass: smoothing also shrinks every limb (a cylinder), so remove the local mean of the detail;
    # what is left is muscle-scale relief, not inflation
    base = detail.copy()
    for _ in range(DEF_ITERS * 2):
        acc = np.zeros(m); np.add.at(acc, ed[:, 0], base[ed[:, 1]]); np.add.at(acc, ed[:, 1], base[ed[:, 0]])
        base = 0.5 * base + 0.5 * acc / np.maximum(deg, 1)
    detail = detail - base
    for _ in range(2):                                      # drop mesh-scale noise (lumps under the specular)
        acc = np.zeros(m); np.add.at(acc, ed[:, 0], detail[ed[:, 1]]); np.add.at(acc, ed[:, 1], detail[ed[:, 0]])
        detail = 0.5 * detail + 0.5 * acc / np.maximum(deg, 1)
    # where: dominant bone weight among the muscular parts (no head / hands / feet)
    wgt = np.zeros(n)
    gi = {g.index: g.name for g in ob.vertex_groups}
    for v in me.vertices:
        best, bw = "", 0.0
        for g in v.groups:
            nm = gi[g.group]
            if nm in BONE_NAMES and g.weight > bw:
                best, bw = nm, g.weight
        wgt[v.index] = 1.0 if best.startswith(DEF_BONES) else 0.0
    cw = np.zeros(m); np.add.at(cw, cid, wgt); cw /= inv_cnt
    # feather the region over a few rings
    for _ in range(4):
        acc = np.zeros(m); np.add.at(acc, ed[:, 0], cw[ed[:, 1]]); np.add.at(acc, ed[:, 1], cw[ed[:, 0]])
        cw = 0.5 * cw + 0.5 * acc / np.maximum(deg, 1)
    push = np.clip(detail, -0.007, 0.007) * DEF_AMOUNT * cw
    co += (cn * push[:, None])[cid]
    me.vertices.foreach_set("co", co.ravel().astype(np.float32))
    me.update()
    print("DEFINE moved %d verts, max %.1f mm, mean |push| %.2f mm" % (int((np.abs(push) > 1e-5).sum()),
          float(np.abs(push).max()) * 1000, float(np.abs(push[cw > 0.5]).mean()) * 1000))


BONE_NAMES = {b.name for b in next(o for o in bpy.data.objects if o.type == 'ARMATURE').data.bones}
define_muscles(body)


def keep_verts(ob, keep):
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.index not in keep], context='VERTS')
    bm.to_mesh(ob.data); bm.free()


def duplicate(ob, name):
    c = ob.copy(); c.data = ob.data.copy(); c.name = name
    bpy.context.scene.collection.objects.link(c)
    return c


# ---- split outfits into wearable pieces -------------------------------------------------------------------
pants_ob = duplicate(suit_ob, "Outfit_pants")
keep_verts(pants_ob, suit_low)
keep_verts(suit_ob, suit_up); suit_ob.name = "Outfit_jacket"
keep_verts(tee_ob, tee_up); tee_ob.name = "Outfit_shirt"
shoe_ob.name = "Outfit_boots"

# ---- linen underwear shorts, grown from the body surface ---------------------------------------------------
shorts = duplicate(body, "Outfit_shorts")
for ca in list(shorts.data.color_attributes):
    shorts.data.color_attributes.remove(ca)
bm = bmesh.new(); bm.from_mesh(shorts.data)
# Loose knee-length linen boxers (not skin-tight briefs): the front of the crotch is smoothed flat so no body
# shape shows through, and the fabric stands off the body, more toward the hems.
TOP, BOTTOM, HALF_W = 1.055, 0.60, 0.30


def in_shorts(p):
    # slightly higher cut at the back, legs cut a bit higher on the outside
    top = TOP + 0.01 * max(0.0, min(1.0, p.y / 0.12 + 0.5))
    bottom = BOTTOM + abs(p.x) * 0.05
    return bottom < p.z < top and abs(p.x) < HALF_W


bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(in_shorts(v.co) for v in f.verts)], context='FACES')
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
bm.normal_update()
CROTCH_Z = (0.78, 1.0)


def crotch_weight(p):
    """1 over the groin (front and between the legs), fading out toward the hips and thighs."""
    wx = max(0.0, 1.0 - abs(p.x) / 0.12)
    wz = max(0.0, 1.0 - max(CROTCH_Z[0] - p.z, p.z - CROTCH_Z[1], 0.0) / 0.05)
    wy = 1.0 if p.y < 0.02 else max(0.0, 1.0 - (p.y - 0.02) / 0.06)
    return min(1.0, wx * 1.6) * wz * wy


boundary = {v for v in bm.verts if v.is_boundary}
# even out the saw-tooth edges the face cut leaves at the waist and the leg hems (move along the hem only)
ring = {v: [e.other_vert(v) for e in v.link_edges if e.is_boundary] for v in boundary}
for _ in range(12):
    upd = {v: (ns[0].co + ns[1].co) * 0.5 for v, ns in ring.items() if len(ns) == 2}
    for v, co in upd.items():
        v.co = v.co.lerp(co, 0.5)
# Square up the waist opening into a narrow woven band, keeping the skin weights.
loops = []
remaining = set(boundary)
while remaining:
    first = remaining.pop()
    loop = {first}
    pending = [first]
    while pending:
        for neighbor in ring[pending.pop()]:
            if neighbor in remaining:
                remaining.remove(neighbor)
                loop.add(neighbor)
                pending.append(neighbor)
    loops.append(loop)
waist = max(loops, key=lambda vertices: sum(v.co.z for v in vertices) / len(vertices))
for vertex in waist:
    p = vertex.co
    p.z = 1.046 + 0.008 * max(0.0, min(1.0, (p.y + 0.12) / 0.24))
weights = {v: crotch_weight(v.co) for v in bm.verts}
# 1. iron out the groin: heavy Laplacian smoothing, weighted, hems fixed
for _ in range(60):
    new = {}
    for v, w in weights.items():
        if w <= 0.0 or v in boundary:
            continue
        avg = sum((e.other_vert(v).co for e in v.link_edges), v.co * 0.0) / len(v.link_edges)
        new[v] = v.co.lerp(avg, 0.6 * w)
    for v, co in new.items():
        v.co = co
bm.normal_update()
# 2. stand the fabric off the body: 1.2 cm at the waist, 2.6 cm at the leg hems, plus extra drape over the groin
for v in bm.verts:
    leg = max(0.0, min(1.0, (0.86 - v.co.z) / 0.24))
    off = 0.012 + 0.014 * leg + 0.018 * weights[v]
    v.co += v.normal * off
bm.normal_update()
for _ in range(3):   # relax the offset surface (no pinched folds)
    for v in bm.verts:
        if v in boundary:
            continue
        avg = sum((e.other_vert(v).co for e in v.link_edges), v.co * 0.0) / len(v.link_edges)
        v.co = v.co.lerp(avg, 0.35)
# Sew a double-thickness waistband over the top fabric opening.
bm.normal_update()
waist_edges = [edge for edge in bm.edges if edge.is_boundary and all(v in waist for v in edge.verts)]
band_top, band_bottom = {}, {}
deform = bm.verts.layers.deform.active
for vertex in waist:
    outward = vertex.normal.copy()
    outward.z = 0
    outward.normalize()
    center = vertex.co + outward * .007
    band_top[vertex] = bm.verts.new(center + Vector((0,0,.011)))
    band_bottom[vertex] = bm.verts.new(center - Vector((0,0,.020)))
    if deform is not None:
        for group, weight in vertex[deform].items():
            band_top[vertex][deform][group] = weight
            band_bottom[vertex][deform][group] = weight
for edge in waist_edges:
    a, b = edge.verts
    face = bm.faces.new((band_bottom[a], band_bottom[b], band_top[b], band_top[a]))
    face.material_index = 1
    face.normal_update()
    if face.normal.dot(a.normal+b.normal) < 0:
        face.normal_flip()
bm.to_mesh(shorts.data); bm.free()

for p in shorts.data.polygons:
    p.use_smooth = True
# own UVs + linen material (tinted in the game)
bpy.context.view_layer.objects.active = shorts
for o in bpy.context.scene.objects:
    o.select_set(o == shorts)
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.cube_project(cube_size=0.35)
bpy.ops.object.mode_set(mode='OBJECT')
mat = bpy.data.materials.new("Outfit_shorts")
mat.use_nodes = True
tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(os.path.join(src, "textures/rough_linen/rough_linen_diffuse_1k.jpg"))
mat.node_tree.links.new(tex.outputs["Color"], mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
shorts.data.materials.clear()
shorts.data.materials.append(mat)
waist_material = mat.copy()
waist_material.name = "Shorts waistband"
nodes = waist_material.node_tree.nodes
weave = next(node for node in nodes if node.type == "TEX_IMAGE")
shade = nodes.new("ShaderNodeMixRGB")
shade.blend_type = "MULTIPLY"
shade.inputs[0].default_value = 1.0
shade.inputs[2].default_value = (.65,.63,.57,1.0)
waist_material.node_tree.links.new(weave.outputs["Color"], shade.inputs[1])
waist_material.node_tree.links.new(shade.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
shorts.data.materials.append(waist_material)
print("SHORTS verts", len(shorts.data.vertices))

# ---- protective gear grown from the body surface (helmet, chest armour, gloves) ---------------------------
TEX = os.path.join(src, "textures")


def gear_material(name, tex_dir, tint, scale=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(os.path.join(TEX, tex_dir, f"{tex_dir}_diffuse_1k.jpg"))
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    try:
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(os.path.join(TEX, tex_dir, f"{tex_dir}_nor_gl_1k.jpg"))
        n.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(n.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    except Exception:
        pass
    bsdf.inputs["Roughness"].default_value = 0.75
    m["dys_tint"] = tint
    return m


ARM = next(ob for ob in bpy.data.objects if ob.type == 'ARMATURE')
BONES = {b.name for b in ARM.data.bones}


def dominant_group(v, names):
    """True if the bone with the strongest skin weight on v is one of `names` (helper groups ignored)."""
    best, bw = None, 0.0
    for g in v.groups:
        if body.vertex_groups[g.group].name in BONES and g.weight > bw:
            best, bw = body.vertex_groups[g.group].name, g.weight
    return best in names


def grow_piece(name, keep_vert, offset, thickness, mat, cube=0.3, smooth_iter=0, shape=None, rim=(0, 0.0)):
    """Copy the body faces where keep_vert(v), smooth away anatomy, push out along the normal by `offset`
    (+ shape(co) per vertex for relief), raise the `rim[0]` edge rings nearest the open border by `rim[1]`
    (helmet brim, glove cuffs), then give it thickness. Skinning comes along with the copied vertices."""
    ob = duplicate(body, name)
    for ca in list(ob.data.color_attributes):
        ob.data.color_attributes.remove(ca)
    keep = {v.index for v in ob.data.vertices if keep_vert(v)}
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(v.index in keep for v in f.verts)], context='FACES')
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    # MakeHuman skin has seams of duplicate vertices (nipples, navel...): weld, or they act as pinned borders
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0004)
    bm.normal_update()
    # the face-wise cut leaves a stair-stepped border: relax it along itself
    ring_nb = {v: [e.other_vert(v) for e in v.link_edges if e.is_boundary] for v in bm.verts if v.is_boundary}
    for _ in range(12):
        upd = {v: v.co.lerp((ns[0].co + ns[1].co) * 0.5, 0.5) for v, ns in ring_nb.items() if len(ns) == 2}
        for v, c in upd.items():
            v.co = c
    bm.normal_update()
    if smooth_iter:
        # Laplacian smoothing (open border pinned): wipes out anatomy (nipples, navel, knuckles) so the piece
        # reads as a separate shell instead of painted skin
        nb = {v: [e.other_vert(v) for e in v.link_edges] for v in bm.verts}
        skin = {v: (v.co.copy(), v.normal.copy()) for v in bm.verts}
        for _ in range(smooth_iter):
            new = {}
            for v, ns in nb.items():
                if ns and not v.is_boundary:
                    c = ns[0].co.copy()
                    for o in ns[1:]:
                        c += o.co
                    new[v] = v.co.lerp(c / len(ns), 0.6)
            for v, c in new.items():
                v.co = c
        # smoothing sinks the shell into the skin around bumps: measure how deep, spread that smoothly
        # (dilate, then blur) and lift the shell by it, so it clears the skin without copying its shape
        sink = {v: max(0.0, -(v.co - skin[v][0]).dot(skin[v][1])) for v in bm.verts}
        for _ in range(4):
            sink = {v: max([sink[v]] + [sink[o] for o in nb[v]]) for v in bm.verts}
        for _ in range(8):
            sink = {v: (sink[v] + sum(sink[o] for o in nb[v])) / (1 + len(nb[v])) for v in bm.verts}
        bm.normal_update()
        for v in bm.verts:
            v.co += v.normal * sink[v]
        bm.normal_update()
    ring = {}
    if rim[0] > 0:
        front = [v for v in bm.verts if v.is_boundary]
        for k in range(rim[0]):
            nxt = []
            for v in front:
                if v in ring:
                    continue
                ring[v] = k
                nxt += [e.other_vert(v) for e in v.link_edges]
            front = nxt
    for v in bm.verts:
        d = offset + (shape(v.co) if shape else 0.0)
        if v in ring:
            d += rim[1] * (1.0 - 0.35 * ring[v] / max(1, rim[0] - 1))
        v.co += v.normal * d
    if thickness > 0:
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thickness)
    bm.to_mesh(ob.data); bm.free()
    print("GEAR faces", name, len(ob.data.polygons))
    for p in ob.data.polygons:
        p.use_smooth = True
    bpy.context.view_layer.objects.active = ob
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    # the body's custom split normals came along with the copy: drop them, or the shading keeps the anatomy
    if ob.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=cube)
    bpy.ops.object.mode_set(mode='OBJECT')
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    print("GEAR", name, len(ob.data.vertices))
    return ob


top_z = max(v.co.z for v in body.data.vertices)


def helmet_vert(v):
    p = v.co
    if not dominant_group(v, {"head"}):
        return False
    front = p.y < -0.02                     # the character faces -Y
    cut = top_z - (0.075 if front else 0.13 + min(0.03, max(0.0, p.y) * 0.4))
    return p.z > cut


SPINE = {"spine_01", "spine_02", "spine_03"}
# Godot tints these (scripts/player/outfit.gd TINTS); keep them clearly apart from the skin tone
grow_piece("Outfit_helmet", helmet_vert, 0.012, 0.009, gear_material("Outfit_helmet", "brown_leather", (0.38, 0.34, 0.3)),
           0.25, 40, shape=lambda c: 0.006 * math.exp(-(c.x / 0.012) ** 2), rim=(2, 0.007))  # crest + brim


def lamellar(z):
    """Overlapping bands of hardened hide down the chest, each thickest at its lower edge."""
    u = ((1.52 - z) / 0.078) % 1.0
    return 0.007 * u * u


def build_vest():
    """Chest armour as its own shell (not a copy of the skin, which would carry nipples / navel along): an
    elliptic grid tube around the torso shrink-wrapped onto the body, smoothed on its regular grid, kept outside
    the skin, banded, given thickness, then skinned by copying the body's weights."""
    z0, z1 = 1.0, top_z * 0.752                   # waist to just under the armpits
    band = [v.co for v in body.data.vertices if z0 < v.co.z < z1 and abs(v.co.x) < 0.24]
    cx = sum(c.x for c in band) / len(band)
    cy = sum(c.y for c in band) / len(band)
    rx = max(abs(c.x - cx) for c in band) * 1.25
    ry = max(abs(c.y - cy) for c in band) * 1.25
    nz, na = 26, 72
    bm = bmesh.new()
    rows = []
    for i in range(nz):
        z = z0 + (z1 - z0) * i / (nz - 1)
        rows.append([bm.verts.new((cx + rx * math.cos(2 * math.pi * j / na), cy + ry * math.sin(2 * math.pi * j / na), z))
                     for j in range(na)])
    for i in range(nz - 1):
        for j in range(na):
            bm.faces.new((rows[i][j], rows[i][(j + 1) % na], rows[i + 1][(j + 1) % na], rows[i + 1][j]))
    bm.normal_update()
    me = bpy.data.meshes.new("Outfit_vest")
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new("Outfit_vest", me)
    bpy.context.scene.collection.objects.link(ob)
    # same parenting and transform as the body, so both share one local space (shrinkwrap works in world space)
    ob.parent = body.parent
    ob.parent_type = body.parent_type
    ob.matrix_parent_inverse = body.matrix_parent_inverse.copy()
    ob.matrix_basis = body.matrix_basis.copy()
    bpy.context.view_layer.update()
    bpy.context.view_layer.objects.active = ob
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)

    # wrap target: the body without arms and hands (in T-pose the top rows would otherwise snap onto the arms)
    torso = duplicate(body, "_torso_tmp")
    limb = ("upperarm", "lowerarm", "hand", "thumb", "index", "middle", "ring", "pinky")
    arm_v = {v.index for v in torso.data.vertices
             if any(torso.vertex_groups[g.group].name.startswith(limb) and g.weight > 0.3 for g in v.groups)}
    tb = bmesh.new(); tb.from_mesh(torso.data)
    tb.verts.ensure_lookup_table()
    bmesh.ops.delete(tb, geom=[tb.verts[i] for i in arm_v], context='VERTS')
    tb.to_mesh(torso.data); tb.free()
    for m in list(torso.modifiers):
        torso.modifiers.remove(m)

    def wrap(mode, offset, target=None):
        m = ob.modifiers.new("wrap", 'SHRINKWRAP')
        m.target = target or torso
        m.wrap_method = 'NEAREST_SURFACEPOINT'
        m.wrap_mode = mode
        m.offset = offset
        bpy.ops.object.modifier_apply(modifier=m.name)

    def relax(n):   # smooth on the regular grid (the top and bottom rows stay put)
        bm = bmesh.new(); bm.from_mesh(me)
        nb = {v: [e.other_vert(v) for e in v.link_edges] for v in bm.verts}
        for _ in range(n):
            upd = {v: v.co.lerp(sum((o.co for o in ns), v.co * 0) / len(ns), 0.5) for v, ns in nb.items() if not v.is_boundary}
            for v, c in upd.items():
                v.co = c
        bm.to_mesh(me); bm.free()

    wrap('ON_SURFACE', 0.055)                     # clothes underneath are masked out in game (see below)
    relax(40)
    wrap('OUTSIDE_SURFACE', 0.04)                 # safety net: nothing may sink into the skin
    relax(6)
    bpy.data.objects.remove(torso)
    bm = bmesh.new(); bm.from_mesh(me)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * (lamellar(v.co.z) + (0.004 if v.is_boundary else 0.0))
    # single surface: the body shader draws both sides (no solidify, it blows up on any degenerate face)
    bm.to_mesh(me); bm.free()
    for p in me.polygons:
        p.use_smooth = True
    # skinning: same armature and parenting as the body; each vertex takes the bone weights of the nearest
    # body vertex (the shell sits a few cm off the skin, so the nearest one is the right one)
    from mathutils.kdtree import KDTree
    kd = KDTree(len(body.data.vertices))
    for v in body.data.vertices:
        kd.insert(v.co, v.index)
    kd.balance()
    groups = {}
    for v in me.vertices:
        _, idx, _ = kd.find(v.co)
        bw = [(body.vertex_groups[g.group].name, g.weight) for g in body.data.vertices[idx].groups
              if body.vertex_groups[g.group].name in BONES and g.weight > 0.0]
        tot = sum(w for _, w in bw) or 1.0
        for nm, w in bw:
            if nm not in groups:
                groups[nm] = ob.vertex_groups.new(name=nm)
            groups[nm].add([v.index], w / tot, 'REPLACE')
    arm = ob.modifiers.new("Armature", 'ARMATURE')
    arm.object = ARM
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.cube_project(cube_size=0.35)
    bpy.ops.object.mode_set(mode='OBJECT')
    me.materials.append(gear_material("Outfit_vest", "brown_leather", (0.62, 0.55, 0.45)))
    print("GEAR Outfit_vest", len(me.vertices))
    return ob


def mask_under(piece, cover, reach):
    """Vertex colour R = 1 on the parts of `piece` that `cover` hides (within `reach` of it, sleeves excluded):
    the game discards them while `cover` is worn, so nothing pokes through (scripts/player/outfit.gd)."""
    from mathutils.kdtree import KDTree
    kd = KDTree(len(cover.data.vertices))
    for v in cover.data.vertices:
        kd.insert(v.co, v.index)
    kd.balance()
    zmin = min(v.co.z for v in cover.data.vertices)
    zmax = max(v.co.z for v in cover.data.vertices)
    limb = ("upperarm", "lowerarm", "hand")
    a = piece.data.color_attributes.new("clothing_mask", 'FLOAT_COLOR', 'POINT')
    n = 0
    for v in piece.data.vertices:
        arm = any(piece.vertex_groups[g.group].name.startswith(limb) and g.weight > 0.5 for g in v.groups)
        hit = (not arm and zmin - 0.01 < v.co.z < zmax - 0.005 and kd.find(v.co)[2] < reach)
        a.data[v.index].color = (1.0 if hit else 0.0, 0.0, 0.0, 1.0)
        n += hit
    piece.data.color_attributes.active_color = a
    piece.data.color_attributes.render_color_index = piece.data.color_attributes.find("clothing_mask")
    print("MASK", piece.name, "under", cover.name, n, "of", len(piece.data.vertices))


vest = build_vest()
mask_under(bpy.data.objects["Outfit_jacket"], vest, 0.09)
mask_under(bpy.data.objects["Outfit_shirt"], vest, 0.09)
HANDS = {g.name for g in body.vertex_groups if g.name.startswith(("hand_", "thumb_", "index_", "middle_", "ring_", "pinky_"))}
grow_piece("Outfit_gloves", lambda v: dominant_group(v, HANDS), 0.0045, 0.0,
           gear_material("Outfit_gloves", "brown_leather", (0.28, 0.25, 0.22)), 0.12, 3, rim=(3, 0.006))  # cuff

# The base shorts or a longer garment always cover this interior patch.
bm = bmesh.new()
bm.from_mesh(body.data)
inner = [f for f in bm.faces if all(
    (BOTTOM + 0.05 + abs(v.co.x) * 0.08) < v.co.z < TOP - 0.035 and abs(v.co.x) < HALF_W for v in f.verts)]
bmesh.ops.delete(bm, geom=inner, context='FACES_ONLY')
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
bm.to_mesh(body.data)
bm.free()

# ---- skin texture set (bald scalp, warm grade, stubble, AO, roughness, normal) ------------------------------
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import skin_textures
eyes_ob = find_obj("high-poly")
# brows and lashes: MakeHuman's eyebrow texture is blue-grey; the reference has thin near-black brown brows
import numpy as _np
for _ob in bpy.data.objects:
    if _ob.type == 'MESH' and ("eyebrow" in _ob.name or "eyelashes" in _ob.name):
        for _m in _ob.data.materials:
            for _n in _m.node_tree.nodes:
                if _n.type == 'TEX_IMAGE' and _n.image and _n.image.colorspace_settings.name != 'Non-Color':
                    _im = _n.image
                    _px = _np.empty(len(_im.pixels), dtype=_np.float32); _im.pixels.foreach_get(_px)
                    _px = _px.reshape(-1, 4)
                    _px[:, :3] = _np.array([0.045, 0.03, 0.022], dtype=_np.float32) * (0.6 + 0.8 * _px[:, :3].mean(1, keepdims=True))
                    _im.pixels.foreach_set(_px.ravel()); _im.pack()
                    print("BROWS recoloured", _im.name)
            for _n in _m.node_tree.nodes:
                if _n.type == 'BSDF_PRINCIPLED':
                    _n.inputs["Roughness"].default_value = 0.9      # hair is matte (was mirroring the sky)
                    _n.inputs["Specular IOR Level"].default_value = 0.2
skin_textures.build(body, ARM, eyes_ob, os.path.join(src, "mpfb/sysassets/skins/middleage_african_male/middleage_darkskinned_male_diffuse.png"),
                    os.path.join(src, "generated/character_skin"))

for ob in bpy.data.objects:
    print("OBJ", ob.name, ob.type, len(ob.data.vertices) if ob.type == 'MESH' else "")

kw = dict(filepath=out, export_format='GLB', export_apply=True, export_animations=False, export_skins=True,
          export_yup=True)
try:
    bpy.ops.export_scene.gltf(**kw, export_vertex_color='ACTIVE')
except TypeError:
    bpy.ops.export_scene.gltf(**kw, export_colors=True)
print("EXPORTED", out)
