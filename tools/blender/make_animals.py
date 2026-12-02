"""Model and rig the island wildlife (grey wolf, brown bear) for DYSTOPIA.
    blender -b -P make_animals.py -- <project root>            -> assets/models/animals/{wolf,bear}.glb
    DYS_PREVIEW=<dir> blender -b -P make_animals.py -- <root>   -> preview renders only

Everything is built from code (original work):
  * anatomy from blended metaball ellipsoids (skull, muzzle, chest, ribcage, belly, haunches, leg segments) plus
    mesh ears and nose, merged with a voxel remesh, smoothed and decimated to a game budget
  * coat colouring baked into vertex colours (darker saddle, pale underside, legs and muzzle, dark nose and eyes)
  * an armature with named bones (spine, neck, head, tail, three bones per leg), automatic skin weights
Animation is procedural in Godot (scripts/wildlife/quadruped_rig.gd), so no clips are exported.
Conventions: Z up, facing +Y (becomes Godot -Z), origin on the ground under the body centre.
"""
import bpy, bmesh, sys, os, math
from mathutils import Vector, Matrix, noise

root = sys.argv[sys.argv.index("--") + 1]
OUT = os.path.join(root, "assets", "models", "animals")
os.makedirs(OUT, exist_ok=True)
PREVIEW = os.environ.get("DYS_PREVIEW")


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def sel(ob):
    for o in bpy.context.scene.objects:
        o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob


# ------------------------------------------------------------------ anatomy specs
# Each blob: (centre, radii (x lateral, y length, z height), rotation about X in degrees (pitch), stiffness)
# Legs are given as joint chains; capsules of ellipsoids are laid along each segment.

WOLF = {
    "name": "wolf",
    "voxel": 0.0085, "faces": 9000,
    "blobs": [
        # torso
        ((0, 0.19, 0.63), (0.13, 0.21, 0.185), -8, 2.0),     # chest / ribcage (deep)
        ((0, 0.30, 0.57), (0.1, 0.11, 0.13), 0, 2.0),        # brisket
        ((0, -0.05, 0.68), (0.11, 0.22, 0.12), 4, 2.0),      # loin (narrower waist)
        ((0, -0.05, 0.62), (0.075, 0.18, 0.06), 10, 2.0),    # tucked belly
        ((0, -0.34, 0.67), (0.12, 0.15, 0.13), 6, 2.0),      # croup / haunches
        ((0, 0.26, 0.76), (0.09, 0.12, 0.07), -15, 2.0),     # withers
        # neck & head
        ((0, 0.40, 0.77), (0.1, 0.13, 0.115), -40, 2.0),     # neck (thick ruff)
        ((0, 0.46, 0.72), (0.105, 0.09, 0.11), -40, 2.0),    # throat ruff
        ((0, 0.56, 0.87), (0.082, 0.09, 0.075), 0, 2.0),     # skull
        ((0, 0.52, 0.855), (0.098, 0.055, 0.075), 0, 2.0),   # cheeks
        ((0, 0.665, 0.845), (0.042, 0.09, 0.04), 8, 2.0),    # muzzle
        ((0, 0.70, 0.825), (0.032, 0.06, 0.022), 10, 2.0),   # lower jaw
        # tail (bushy, hanging)
        ((0, -0.50, 0.66), (0.045, 0.09, 0.05), 35, 2.0),
        ((0, -0.60, 0.55), (0.055, 0.09, 0.06), 55, 2.0),
        ((0, -0.66, 0.43), (0.05, 0.08, 0.055), 70, 2.0),
        ((0, -0.69, 0.34), (0.032, 0.05, 0.04), 80, 2.0),
    ],
    # legs: joint chain (shoulder/hip -> elbow/knee -> wrist/hock -> paw toe), radius at each joint
    "legs": {
        "fl": ([(0.09, 0.24, 0.58), (0.085, 0.19, 0.37), (0.075, 0.22, 0.12), (0.075, 0.27, 0.027)], [0.07, 0.045, 0.03, 0.031]),
        "hl": ([(0.09, -0.33, 0.60), (0.1, -0.21, 0.41), (0.082, -0.40, 0.17), (0.08, -0.34, 0.027)], [0.095, 0.06, 0.03, 0.031]),
    },
    "ears": [((0.048, 0.54, 0.925), 0.085, 0.055)],      # base centre, height, width
    "nose": (0, 0.755, 0.86, 0.017),
    "eyes": [(0.035, 0.625, 0.895, 0.01)],
    "coat": {
        "base": (0.47, 0.44, 0.40), "saddle": (0.24, 0.22, 0.2), "pale": (0.78, 0.72, 0.62),
        "leg": (0.62, 0.53, 0.42), "nose": (0.08, 0.07, 0.07), "tail_tip": (0.15, 0.14, 0.13),
    },
    "bones": {
        "spine_0": ((0, -0.36, 0.67), (0, -0.05, 0.69)), "spine_1": ((0, -0.05, 0.69), (0, 0.24, 0.70)),
        "neck_0": ((0, 0.24, 0.70), (0, 0.42, 0.80)), "head": ((0, 0.42, 0.80), (0, 0.56, 0.87)),
        "snout": ((0, 0.56, 0.87), (0, 0.76, 0.85)),
        "tail_0": ((0, -0.42, 0.68), (0, -0.56, 0.60)), "tail_1": ((0, -0.56, 0.60), (0, -0.65, 0.46)),
        "tail_2": ((0, -0.65, 0.46), (0, -0.70, 0.32)),
    },
}

BEAR = {
    "name": "bear",
    "voxel": 0.012, "faces": 9000,
    "blobs": [
        ((0, 0.28, 0.74), (0.25, 0.32, 0.3), -6, 2.0),      # chest / forequarters
        ((0, 0.26, 0.98), (0.19, 0.22, 0.13), -10, 2.0),    # shoulder hump
        ((0, -0.1, 0.74), (0.27, 0.34, 0.29), 0, 2.0),      # barrel belly
        ((0, -0.1, 0.58), (0.22, 0.3, 0.15), 0, 2.0),       # sagging belly
        ((0, -0.44, 0.76), (0.24, 0.22, 0.26), 6, 2.0),     # rump
        # neck & head
        ((0, 0.56, 0.84), (0.18, 0.17, 0.19), -25, 2.0),    # thick neck
        ((0, 0.76, 0.83), (0.15, 0.14, 0.135), 0, 2.0),     # broad skull
        ((0, 0.72, 0.82), (0.175, 0.07, 0.115), 0, 2.0),    # cheeks
        ((0, 0.92, 0.77), (0.075, 0.11, 0.068), 12, 2.0),   # muzzle
        ((0, 0.94, 0.735), (0.055, 0.075, 0.035), 12, 2.0), # lower jaw
        ((0.115, 0.70, 0.955), (0.05, 0.03, 0.05), 0, 2.0), # round ears
        ((-0.115, 0.70, 0.955), (0.05, 0.03, 0.05), 0, 2.0),
        ((0, -0.66, 0.74), (0.06, 0.06, 0.06), 20, 2.0),    # stub tail
    ],
    "legs": {
        "fl": ([(0.17, 0.36, 0.62), (0.17, 0.32, 0.38), (0.16, 0.36, 0.12), (0.165, 0.45, 0.045)], [0.15, 0.115, 0.095, 0.085]),
        "hl": ([(0.17, -0.46, 0.64), (0.18, -0.32, 0.40), (0.165, -0.44, 0.15), (0.165, -0.32, 0.045)], [0.165, 0.12, 0.09, 0.085]),
    },
    "ears": [],
    "nose": (0, 1.02, 0.785, 0.032),
    "eyes": [(0.075, 0.87, 0.86, 0.014)],
    "coat": {
        "base": (0.36, 0.24, 0.14), "saddle": (0.26, 0.17, 0.1), "pale": (0.5, 0.36, 0.22),
        "leg": (0.17, 0.11, 0.07), "nose": (0.06, 0.05, 0.05), "tail_tip": (0.3, 0.2, 0.12),
    },
    "bones": {
        "spine_0": ((0, -0.46, 0.76), (0, -0.1, 0.78)), "spine_1": ((0, -0.1, 0.78), (0, 0.32, 0.82)),
        "neck_0": ((0, 0.32, 0.82), (0, 0.64, 0.84)), "head": ((0, 0.64, 0.84), (0, 0.78, 0.84)),
        "snout": ((0, 0.78, 0.84), (0, 1.03, 0.78)),
        "tail_0": ((0, -0.6, 0.76), (0, -0.67, 0.74)), "tail_1": ((0, -0.67, 0.74), (0, -0.71, 0.71)),
        "tail_2": ((0, -0.71, 0.71), (0, -0.73, 0.68)),
    },
}


# ------------------------------------------------------------------ build

def add_ball(mb, c, r, pitch_deg=0.0, stiff=2.0):
    el = mb.elements.new(type='ELLIPSOID')
    el.co = c
    # a metaball's surface sits at ~57% of its influence radius (stiffness 2, threshold 0.6): scale so the given
    # radii are the visible surface and neighbouring parts blend into each other
    k = 1.0 / 0.575
    el.size_x, el.size_y, el.size_z = r[0] * k, r[1] * k, r[2] * k
    el.radius = 1.0
    el.stiffness = stiff
    el.rotation = Matrix.Rotation(math.radians(pitch_deg), 4, 'X').to_quaternion()
    return el


def build_body(S):
    mbd = bpy.data.metaballs.new(S["name"] + "_mb")
    mbd.resolution = 0.012
    mbd.render_resolution = 0.012
    mbd.threshold = 0.6
    mbo = bpy.data.objects.new(S["name"] + "_mb", mbd)
    bpy.context.scene.collection.objects.link(mbo)
    for (c, r, p, st) in S["blobs"]:
        add_ball(mbd, c, r, p, st)
    for key, (chain, radii) in S["legs"].items():
        for sx in (1, -1):
            pts = [Vector((p[0] * sx, p[1], p[2])) for p in chain]
            for i in range(len(pts) - 1):
                a, b = pts[i], pts[i + 1]
                seg = b - a
                n = max(2, int(seg.length / 0.035))
                for k in range(n + 1):
                    t = k / n
                    pos = a.lerp(b, t)
                    rr = radii[i] + (radii[i + 1] - radii[i]) * t
                    # long (local z) axis along the segment: rotation about X maps z to (0, -sin a, cos a)
                    pitch = math.degrees(math.atan2(-seg.y, seg.z))
                    add_ball(mbd, pos, (rr * 0.92, rr, rr * 1.15), pitch, 2.0)
            # paw: wide oval foot
            toe = pts[-1]
            add_ball(mbd, toe + Vector((0, -0.01, 0.0)), (radii[-1] * 1.05, radii[-1] * 1.5, radii[-1] * 0.75), 0, 2.0)
    bpy.context.view_layer.update()
    sel(mbo)
    bpy.ops.object.convert(target='MESH')
    body = bpy.context.active_object
    body.name = S["name"]
    parts = [body]
    # ears: flattened pointed pyramids, tilted back and outward
    for (c, h, w) in S["ears"]:
        for sx in (1, -1):
            bm = bmesh.new()
            base = [bm.verts.new((sx * c[0] + dx, c[1] + dy, c[2])) for (dx, dy) in ((-w / 2, -0.02), (w / 2, -0.02), (w / 2, 0.016), (-w / 2, 0.016))]
            tip = bm.verts.new((sx * (c[0] + 0.012), c[1] - 0.012, c[2] + h))
            bm.faces.new(base[::-1])
            for i in range(4):
                bm.faces.new((base[i], base[(i + 1) % 4], tip))
            me = bpy.data.meshes.new("ear"); bm.to_mesh(me); bm.free()
            ear = bpy.data.objects.new("ear", me); bpy.context.scene.collection.objects.link(ear)
            sub = ear.modifiers.new("s", 'SUBSURF'); sub.levels = 1
            parts.append(ear)
    nx, ny, nz, nr = S["nose"]
    bpy.ops.mesh.primitive_uv_sphere_add(radius=nr, location=(nx, ny, nz), segments=12, ring_count=8)
    nose = bpy.context.active_object
    nose.scale = (1.15, 0.9, 0.8)
    parts.append(nose)
    for o in parts[1:]:
        sel(o)
        for m in list(o.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    for o in bpy.context.scene.objects:
        o.select_set(o in parts)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    body = bpy.context.active_object
    # merge everything into one clean surface, relax it, bring it to budget
    rm = body.modifiers.new("remesh", 'REMESH')
    rm.mode = 'VOXEL'; rm.voxel_size = S["voxel"]; rm.adaptivity = 0.0
    sm = body.modifiers.new("smooth", 'SMOOTH')
    sm.factor = 0.5; sm.iterations = 4
    dc = body.modifiers.new("decimate", 'DECIMATE')
    sel(body)
    bpy.ops.object.modifier_apply(modifier="remesh")
    bpy.ops.object.modifier_apply(modifier="smooth")
    dc.ratio = min(1.0, S["faces"] / max(1, len(body.data.polygons)))
    bpy.ops.object.modifier_apply(modifier="decimate")
    # coat surface noise: a few mm of tufting so the silhouette is not too clean
    bm = bmesh.new(); bm.from_mesh(body.data)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * noise.noise(v.co * 30.0) * S["voxel"] * 0.35
    bm.to_mesh(body.data); bm.free()
    for p in body.data.polygons:
        p.use_smooth = True
    return body


def paint_coat(S, body):
    """Vertex colours: base coat, darker saddle on the back, pale underside / chest / muzzle, leg colour, dark nose,
    tail tip and eyes. The alpha channel carries fur length (0 on nose / eyes / paws pads, 1 on the body)."""
    C = {k: tuple(c ** 2.2 for c in v) for k, v in S["coat"].items()}
    me = body.data
    if not me.color_attributes:
        me.color_attributes.new("Col", 'FLOAT_COLOR', 'POINT')
    col = me.color_attributes[0]
    nose = Vector(S["nose"][:3])
    eyes = [Vector((e[0] * sx, e[1], e[2])) for e in S["eyes"] for sx in (1, -1)]
    leg_top = max(c[0][1][2] for c in S["legs"].values()) * 0.85
    hip_y = S["legs"]["hl"][0][0][1]
    me.calc_loop_triangles()
    for v in me.vertices:
        p = v.co; n = v.normal
        base = Vector(C["base"])
        f = 0.5 + 0.5 * noise.noise(p * 9.0)
        c = base * (0.85 + 0.3 * f)
        up = max(0.0, n.z)
        saddle = up ** 1.5 * (1.0 if p.z > leg_top * 0.95 else 0.0)
        c = c.lerp(Vector(C["saddle"]), min(1.0, saddle * 0.85))
        under = max(0.0, -n.z) ** 0.8
        throat = 0.0
        if p.y > S["bones"]["neck_0"][0][1] + 0.05 and n.z < 0.1 and abs(n.x) < 0.55 and n.y > 0.0:
            throat = min(1.0, (n.y - 0.0) * 1.5)       # front of the chest and throat only
        c = c.lerp(Vector(C["pale"]), min(1.0, under * 0.9 + throat * 0.5))
        if p.z < leg_top:
            t = min(1.0, (leg_top - p.z) / (leg_top * 0.6))
            c = c.lerp(Vector(C["leg"]), t * 0.85)
        # muzzle: pale sides, dark top line
        snout0 = Vector(S["bones"]["snout"][0])
        if p.y > snout0.y + 0.03:
            c = c.lerp(Vector(C["pale"]), 0.55 if n.z < 0.6 else 0.2)
        if p.y < S["bones"]["tail_1"][1][1]:
            c = c.lerp(Vector(C["tail_tip"]), 0.8)
        fur = 1.0
        dn = (p - nose).length
        if dn < S["nose"][3] * 2.2:
            c = Vector(C["nose"]); fur = 0.0
        for e in eyes:
            de = (p - e).length
            if de < e.z * 0 + S["eyes"][0][3] * 1.6:
                c = Vector((0.05, 0.035, 0.01)) if de < S["eyes"][0][3] else c * 0.35
                fur = 0.0 if de < S["eyes"][0][3] * 1.2 else fur * 0.3
        if p.z < 0.03:
            fur = 0.3
        col.data[v.index].color = (c.x, c.y, c.z, fur)


def rig(S, body):
    arm = bpy.data.armatures.new(S["name"] + "_rig")
    ao = bpy.data.objects.new(S["name"] + "_rig", arm)
    bpy.context.scene.collection.objects.link(ao)
    sel(ao)
    bpy.ops.object.mode_set(mode='EDIT')
    eb = arm.edit_bones
    root_b = eb.new("root")
    hip = Vector(S["bones"]["spine_0"][0])
    root_b.head = Vector((0, hip.y + 0.1, hip.z)); root_b.tail = root_b.head + Vector((0, 0, 0.12))
    made = {}
    order = ["spine_0", "spine_1", "neck_0", "head", "snout", "tail_0", "tail_1", "tail_2"]
    parents = {"spine_0": "root", "spine_1": "spine_0", "neck_0": "spine_1", "head": "neck_0", "snout": "head",
               "tail_0": "spine_0", "tail_1": "tail_0", "tail_2": "tail_1"}
    made["root"] = root_b
    for nm in order:
        h, t = S["bones"][nm]
        b = eb.new(nm); b.head = h; b.tail = t
        b.parent = made[parents[nm]]
        b.use_connect = False
        made[nm] = b
    for key, (chain, radii) in S["legs"].items():
        for sx, side in ((1, "l"), (-1, "r")):
            pts = [Vector((p[0] * sx, p[1], p[2])) for p in chain]
            par = made["spine_1"] if key == "fl" else made["spine_0"]
            for i in range(3):
                b = eb.new("%s%s_%d" % (key[0], side, i))       # f/h + l/r + segment
                b.head = pts[i]; b.tail = pts[i + 1]
                b.parent = par
                b.use_connect = i > 0
                par = b
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in bpy.context.scene.objects:
        o.select_set(o in (body, ao))
    bpy.context.view_layer.objects.active = ao
    bpy.ops.object.parent_set(type='ARMATURE_AUTO')
    return ao


def uv(body):
    sel(body)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.004)
    bpy.ops.object.mode_set(mode='OBJECT')


def material(body, S):
    m = bpy.data.materials.new(S["name"] + "_coat")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = body.data.color_attributes[0].name
    nt.links.new(vc.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.95
    body.data.materials.append(m)


def build(S):
    reset()
    body = build_body(S)
    uv(body)
    paint_coat(S, body)
    material(body, S)
    ao = rig(S, body)
    print("ANIMAL", S["name"], "faces", len(body.data.polygons), "verts", len(body.data.vertices),
          "groups", len(body.vertex_groups))
    return body, ao


def preview(S, out_dir):
    body, ao = build(S)
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE' if 'BLENDER_EEVEE' in [e.identifier for e in sc.render.bl_rna.properties['engine'].enum_items] else 'CYCLES'
    sc.render.resolution_x = 1200; sc.render.resolution_y = 800
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.55, 0.58, 0.62, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.8
    ld = bpy.data.lights.new("sun", 'SUN'); ld.energy = 3.5
    lo = bpy.data.objects.new("sun", ld); sc.collection.objects.link(lo); lo.rotation_euler = (0.8, 0.2, 0.6)
    cd = bpy.data.cameras.new("c"); cd.lens = 50
    co = bpy.data.objects.new("c", cd); sc.collection.objects.link(co); sc.camera = co
    size = max(body.dimensions)
    ctr = Vector((0, 0, body.dimensions.z * 0.5))
    for nm, d in (("side", Vector((1, 0.0, 0.08))), ("q", Vector((0.8, 0.9, 0.35))), ("front", Vector((0.15, 1, 0.12)))):
        co.location = ctr + d.normalized() * size * 2.1
        co.rotation_euler = (ctr - co.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(out_dir, "%s_%s.png" % (S["name"], nm))
        bpy.ops.render.render(write_still=True)


def export(S):
    body, ao = build(S)
    for o in bpy.context.scene.objects:
        o.select_set(o in (body, ao))
    path = os.path.join(OUT, S["name"] + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_skins=True, export_animations=False, export_attributes=True,
                              export_vertex_color='ACTIVE')
    print("EXPORT", path)


targets = [WOLF, BEAR]
only = os.environ.get("DYS_ONLY")
if only:
    targets = [t for t in targets if t["name"] == only]
for S in targets:
    if PREVIEW:
        preview(S, PREVIEW)
    else:
        export(S)
print("ANIMALS DONE")
