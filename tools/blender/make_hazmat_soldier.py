"""Hazmat soldier: converts the downloaded Class B NBC hazmat suit (Sketchfab GLB, UE5-mannequin skeleton) into
assets/models/character/hazmat_soldier.glb for scripts/npc/soldier.gd.

What it fixes so the procedural CharacterAnimator can drive it like the old survivor body:
  * the Sketchfab rest pose is broken (bones collapsed at the origin) - the posed A-pose is baked into the meshes and
    made the new rest pose;
  * the 0.01 scale / Y-up rotation of the FBX wrapper empties is applied (metres, Z up, facing -Y = glTF +Z);
  * bone names lose the "_NN" export suffix (pelvis_00 -> pelvis, upperarm_l_010 -> upperarm_l, ...);
  * the stray 2 m icosphere is removed.

Run: blender -b -P tools/blender/make_hazmat_soldier.py -- <src.glb> <out.glb>
"""
import bpy, sys, re

a = sys.argv[sys.argv.index("--") + 1:]
src, out = a[0], a[1]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for o in list(bpy.data.objects):
    if o.type == 'MESH' and o.name.startswith("Icosphere"):
        bpy.data.objects.remove(o, do_unlink=True)
bpy.context.view_layer.update()

arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
meshes = [o for o in bpy.data.objects if o.type == 'MESH']

# 1. bake every mesh in its current (posed, world-space) shape, without parents
for m in meshes:
    mw = m.matrix_world.copy()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = m.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
    for md in list(m.modifiers):
        m.modifiers.remove(md)
    old = m.data
    m.data = me
    bpy.data.meshes.remove(old)
    m.parent = None
    m.matrix_world = mw
# 2. armature: un-parent keeping world transform, then apply object transform and current pose as rest
amw = arm.matrix_world.copy()
arm.parent = None
arm.matrix_world = amw
bpy.ops.object.select_all(action='DESELECT')
arm.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='POSE')
bpy.ops.pose.armature_apply(selected=False)      # pose -> rest while still in the original object space
bpy.ops.object.mode_set(mode='OBJECT')
for o in meshes:
    o.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for o in list(bpy.data.objects):
    if o.type == 'EMPTY':
        bpy.data.objects.remove(o, do_unlink=True)

# 3. rename bones and the matching vertex groups
ren = {}
for b in arm.data.bones:
    n = re.sub(r"_\d+$", "", b.name)
    if n != b.name:
        ren[b.name] = n
assert len(set(ren.values())) == len(ren), "bone name clash after stripping suffixes"
for old, new in ren.items():
    arm.data.bones[old].name = new          # Blender renames vertex groups of children by modifier, do it by hand below
for m in meshes:
    for vg in m.vertex_groups:
        if vg.name in ren:
            vg.name = ren[vg.name]
    m.parent = arm
    md = m.modifiers.new("Armature", 'ARMATURE')
    md.object = arm
arm.name = "HazmatRig"
arm.data.name = "HazmatRig"
names = {"M_GasMask01": "Hazmat_mask", "SCBASystem": "Hazmat_tank", "SCBABrace": "Hazmat_harness",
         "Hazmat": "Hazmat_suit", "Material": "Hazmat_boots_gloves"}
for m in meshes:
    mat = m.data.materials[0].name if m.data.materials else ""
    m.name = names.get(mat, m.name)

# 4. stray skin weights: the source has vertices at the left hip skinned 100 % to the right thumb tip. When the hand
#    moves they stretch into a long thin spike from the hip to the hand (it looked like a stick in his hands).
#    A left-glove vertex is skinned to the right hand as well. Any vertex weighted to a hand / finger bone it is far
#    away from (or anywhere on the torso) gives that weight to the nearest real deforming bone (torso / leg bones only
#    for torso vertices). Bone heads are used: the source's bone tails are garbage.
HAND = ("hand_", "thumb_", "index_", "middle_", "ring_", "pinky_")
BODY = [b.name for b in arm.data.bones if not b.name.startswith(("ik_", "interaction", "center_of_mass", "_root", "root"))
        and not b.name.endswith("_end")]


def seg_dist(p, bone):
    # distance to the bone's head (the Sketchfab source has garbage bone tails, some point across the body)
    return (arm.matrix_world @ bone.head_local - p).length


for m in meshes:
    fixed = 0
    for v in m.data.vertices:
        p = m.matrix_world @ v.co
        torso = abs(p.x) < 0.33 and p.z > 0.6     # the A-pose hands hang at |x| ~0.48: nothing here belongs to them
        bad = [g for g in v.groups if m.vertex_groups[g.group].name.startswith(HAND) and g.weight > 0.0
               and (torso or seg_dist(p, arm.data.bones[m.vertex_groups[g.group].name]) > 0.3)]
        if not bad:
            continue
        moved = sum(g.weight for g in bad)
        bad_names = [m.vertex_groups[g.group].name for g in bad]
        for n in bad_names:
            m.vertex_groups[n].remove([v.index])
        near = min(BODY, key=lambda n: seg_dist(p, arm.data.bones[n]))
        if torso or (near.startswith(HAND) and seg_dist(p, arm.data.bones[near]) > 0.2):
            near = min((n for n in BODY if not n.startswith(HAND + ("upperarm", "lowerarm", "clavicle"))),
                       key=lambda n: seg_dist(p, arm.data.bones[n]))
        vg = m.vertex_groups.get(near) or m.vertex_groups.new(name=near)
        vg.add([v.index], moved, 'ADD')
        if fixed < 3 or "--debug" in a:
            print("  fix", m.name, v.index, tuple(round(x, 2) for x in p), bad_names, "->", near)
        fixed += 1
    if fixed:
        print("REWEIGHTED", m.name, fixed, "stray hand-skinned vertices")

for b in ("pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "upperarm_l", "lowerarm_l",
          "hand_l", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "thigh_r",
          "calf_r", "foot_r"):
    bone = arm.data.bones[b]
    print("BONE", b, tuple(round(x, 3) for x in bone.head_local))

bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, export_animations=False,
                          export_skins=True, export_yup=True, export_apply=False)
print("WROTE", out)
