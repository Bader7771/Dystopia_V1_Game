"""Build the player survivor with MPFB (MakeHuman for Blender, CC0 assets) and export a GLB for Godot.

The survivor wears only simple linen shorts. Every wearable piece of clothing is exported as its own skinned
mesh on the same skeleton so the game can show / hide it when the player equips it:

    Outfit_shorts  linen underwear shorts (made here from the body surface)
    Outfit_shirt   T-shirt            (upper part of MakeHuman male_casualsuit06)
    Outfit_jacket  field jacket       (upper part of MakeHuman male_casualsuit05)
    Outfit_pants   jeans              (lower part of MakeHuman male_casualsuit05)
    Outfit_boots   boots              (MakeHuman shoes03)

The skin hidden under each piece is NOT deleted. Instead the body gets a vertex colour mask
(R shirt, G jacket, B pants, A boots) that the game shader uses to discard skin under equipped clothes.

Run: blender -b -P make_character.py -- <out.glb> <source_assets dir>     (needs the MPFB extension)
"""
import bpy, bmesh, sys, os
from mathutils import kdtree

from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.exportservice import ExportService

args = sys.argv[sys.argv.index("--") + 1:]
out = args[0]
src = args[1] if len(args) > 1 else os.path.join(os.path.dirname(out), "../../../source_assets")

bpy.ops.wm.read_factory_settings(use_empty=True)

info = HumanService._create_default_human_info_dict()
info["name"] = "Survivor"
info["phenotype"].update({
    "gender": 1.0, "age": 0.5, "muscle": 0.62, "weight": 0.52,
    "proportions": 0.75, "height": 0.55,
    "race": {"asian": 0.1, "caucasian": 0.8, "african": 0.1},
})
info["rig"] = "game_engine"
info["eyes"] = "low-poly/low-poly.mhclo"
info["eyebrows"] = "eyebrow001/eyebrow001.mhclo"
info["eyelashes"] = ""
info["hair"] = "short02/short02.mhclo"
info["teeth"] = ""
info["tongue"] = ""
info["skin_mhmat"] = "young_caucasian_male/young_caucasian_male.mhmat"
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
TOP, BOTTOM, HALF_W = 1.0, 0.76, 0.235


def in_shorts(p):
    # slightly higher cut at the back, legs cut a bit higher on the outside
    top = TOP + (0.01 if p.y > 0 else 0.0)
    bottom = BOTTOM + abs(p.x) * 0.12
    return bottom < p.z < top and abs(p.x) < HALF_W


bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(in_shorts(v.co) for v in f.verts)], context='FACES')
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
bm.normal_update()
for v in bm.verts:
    v.co += v.normal * 0.0065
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
print("SHORTS verts", len(shorts.data.vertices))

for ob in bpy.data.objects:
    print("OBJ", ob.name, ob.type, len(ob.data.vertices) if ob.type == 'MESH' else "")

kw = dict(filepath=out, export_format='GLB', export_apply=True, export_animations=False, export_skins=True,
          export_yup=True)
try:
    bpy.ops.export_scene.gltf(**kw, export_vertex_color='ACTIVE')
except TypeError:
    bpy.ops.export_scene.gltf(**kw, export_colors=True)
print("EXPORTED", out)
