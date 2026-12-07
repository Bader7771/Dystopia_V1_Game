"""Cloth bush: a small wild cotton shrub for gathering cloth (scripts/world/cloth_bush.gd).

A knee-high, dry, scraggly shrub - woody brown stems with sparse dusty-olive leaf clumps - carrying a dozen bright
white cotton bolls in dark split husks at the branch tips. The white bolls are what makes it read as a cloth bush
(and not ordinary vegetation) from a distance; once picked, only the empty husks remain.

Two mesh objects, exported to assets/models/survival/cloth_bush.glb:
  Bush    stems (reused bark texture), leaf clumps and husks  - always shown
  Cotton  the white bolls                                     - hidden while the bush is picked (regrows later)
Leaves and cotton carry a colour attribute for tone variation (Godot uses it as albedo).
Origin at the base on the ground, Z up in Blender (= Y up in Godot), about 0.75 m tall.

Run:   blender -b -P tools/blender/make_cloth_bush.py -- <project root> [--review]
--review renders front / side / back / three-quarter / picked views into review/cloth_bush/ for inspection.
"""
import bpy, bmesh, math, random, sys, os
from mathutils import Vector, Matrix, noise

argv = sys.argv[sys.argv.index("--") + 1:]
ROOT = argv[0]
REVIEW = "--review" in argv
OUT = os.path.join(ROOT, "assets/models/survival/cloth_bush.glb")
LEAF_TEX = os.path.join(ROOT, "assets/models/survival/cloth_bush_leaves.png")
BARK = os.path.join(ROOT, "assets/models/survival/wood_pickup_bark_brown_02_diffuse_1k.jpg")

random.seed(41)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# ---------------------------------------------------------------- leaf texture (authored here, rendered flat)

def make_leaf_texture(path, res=512):
    """A sprig of small, dusty olive leaves on a thin twig, rendered top-down as unlit colour with alpha."""
    sc = bpy.data.scenes.new("leaf_tex")
    rnd = random.Random(5)
    bm = bmesh.new()
    col = bm.loops.layers.float_color.new("Col")

    def leaf(c, ang, length, width, tone):
        d = Vector((math.cos(ang), math.sin(ang), 0))
        n = Vector((-d.y, d.x, 0))
        pts = [c]
        for i in range(1, 6):
            t = i / 6
            w = width * math.sin(math.pi * t) ** 0.8
            pts.append(c + d * length * t + n * w)
        pts.append(c + d * length)
        for i in range(5, 0, -1):
            t = i / 6
            w = width * math.sin(math.pi * t) ** 0.8
            pts.append(c + d * length * t - n * w)
        vs = [bm.verts.new(p) for p in pts]
        f = bm.faces.new(vs)
        for l in f.loops:
            # midrib slightly lighter, edges darker
            side = abs((l.vert.co - c).dot(n)) / max(width, 1e-6)
            k = 1.0 - 0.25 * side
            l[col] = (tone[0] * k, tone[1] * k, tone[2] * k, 1)

    def twig(a, b, w):
        d = (b - a).normalized()
        n = Vector((-d.y, d.x, 0)) * w
        f = bm.faces.new([bm.verts.new(a - n), bm.verts.new(a + n), bm.verts.new(b + n * 0.4), bm.verts.new(b - n * 0.4)])
        for l in f.loops:
            l[col] = (0.16, 0.11, 0.07, 1)

    # a main twig up the middle and two side twigs, small leaves alternating left / right along each
    def sprig(a, b, n, size, w):
        twig(a, b, w)
        d = (b - a).normalized()
        base_ang = math.atan2(d.y, d.x)
        for k in range(n):
            t = 0.1 + 0.88 * k / n
            p = a.lerp(b, t)
            side = 1 if k % 2 else -1
            ang = base_ang + side * math.radians(rnd.uniform(35, 70))
            L = rnd.uniform(0.7, 1.0) * size * (1.0 - 0.35 * t)
            dry = rnd.random() < 0.22
            tone = (Vector((0.36, 0.36, 0.17)) if not dry else Vector((0.47, 0.4, 0.2))) * rnd.uniform(0.75, 1.1)
            leaf(p, ang, L, L * 0.36, tone)
        leaf(b, base_ang + rnd.uniform(-0.2, 0.2), size * 0.6, size * 0.2, Vector((0.33, 0.34, 0.16)))

    sprig(Vector((0.0, -0.95, 0)), Vector((0.03, 0.62, 0)), 14, 0.42, 0.02)
    sprig(Vector((0.0, -0.35, 0)), Vector((-0.6, 0.35, 0)), 8, 0.34, 0.012)
    sprig(Vector((0.01, -0.1, 0)), Vector((0.62, 0.5, 0)), 8, 0.34, 0.012)
    me = bpy.data.meshes.new("leafsheet")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("leafsheet", me)
    sc.collection.objects.link(ob)
    m = bpy.data.materials.new("leafsheet")
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Col"
    nt.links.new(vc.outputs["Color"], em.inputs["Color"])
    nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    me.materials.append(m)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    cam.data.type = 'ORTHO'; cam.data.ortho_scale = 2.0
    cam.location = (0, 0, 3)
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 8
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = res
    sc.view_settings.view_transform = 'Standard'
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.render.filepath = path
    with bpy.context.temp_override(scene=sc):
        bpy.ops.render.render(write_still=True, scene=sc.name)
    print("LEAF_TEX", path)


make_leaf_texture(LEAF_TEX)


# ---------------------------------------------------------------- materials

def mat_vcol(name, rough, sheen=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    ca = nt.nodes.new("ShaderNodeVertexColor")
    ca.layer_name = "Col"
    nt.links.new(ca.outputs["Color"], bsdf.inputs["Base Color"])
    return m


def mat_bark():
    m = bpy.data.materials.new("Bark")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.92
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(BARK)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return m


M_BARK = mat_bark()
def mat_leaf_card():
    m = bpy.data.materials.new("LeafCard")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.85
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(LEAF_TEX)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    m.use_backface_culling = False
    try:
        m.surface_render_method = 'DITHERED'
    except Exception:
        pass
    return m


M_LEAF = mat_leaf_card()
M_HUSK = mat_vcol("Husk", 0.9)
M_COTTON = mat_vcol("Cotton", 0.97)


# ---------------------------------------------------------------- geometry helpers

class Builder:
    """Accumulates geometry for one object in a bmesh, with a per-corner colour layer."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Col")
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.mats = []

    def mat_index(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def finish(self, smooth):
        me = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        for p in me.polygons:
            p.use_smooth = smooth(p.material_index)
        ob = bpy.data.objects.new(self.name, me)
        scene.collection.objects.link(ob)
        me.color_attributes.active_color = me.color_attributes["Col"]
        return ob


def tube(b, pts, r0, r1, segs=6, mat=None):
    """A tapered tube along a polyline (stems / twigs): u around, v along (bark texture UVs)."""
    mi = b.mat_index(mat)
    rings = []
    n = len(pts)
    length = sum((pts[i + 1] - pts[i]).length for i in range(n - 1))
    acc = 0.0
    for i, p in enumerate(pts):
        d = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
        side = d.cross(Vector((0.31, 0.77, 0.55))).normalized()
        up = side.cross(d).normalized()
        r = r0 + (r1 - r0) * (i / (n - 1))
        ring = []
        for k in range(segs):
            a = k / segs * math.tau
            ring.append(b.bm.verts.new(p + (side * math.cos(a) + up * math.sin(a)) * r))
        rings.append((ring, acc / max(length, 1e-6)))
        if i < n - 1:
            acc += (pts[i + 1] - p).length
    for i in range(n - 1):
        ra, va = rings[i]
        rb, vb = rings[i + 1]
        for k in range(segs):
            k2 = (k + 1) % segs
            f = b.bm.faces.new((ra[k], ra[k2], rb[k2], rb[k]))
            f.material_index = mi
            uvs = [(k / segs, va * length * 3), ((k + 1) / segs, va * length * 3), ((k + 1) / segs, vb * length * 3), (k / segs, vb * length * 3)]
            for l, uv in zip(f.loops, uvs):
                l[b.uv].uv = uv
                l[b.col] = (1, 1, 1, 1)
    # cap the tip
    tip = b.bm.verts.new(pts[-1] + (pts[-1] - pts[-2]).normalized() * r1)
    ring = rings[-1][0]
    for k in range(segs):
        f = b.bm.faces.new((ring[k], ring[(k + 1) % segs], tip))
        f.material_index = mi
        for l in f.loops:
            l[b.col] = (1, 1, 1, 1)
            l[b.uv].uv = (0.5, 1.0)


def blob(b, center, radius, squash, subdiv, lump, freq, mat, color_fn, rot=None):
    """A lumpy icosphere (leaf clump / cotton boll), coloured per corner by color_fn(local_pos, normal)."""
    mi = b.mat_index(mat)
    tmp = bmesh.new()
    bmesh.ops.create_icosphere(tmp, subdivisions=subdiv, radius=1.0)
    rot = rot or Matrix.Rotation(random.uniform(0, math.tau), 3, 'Z')
    seed = Vector((random.uniform(-50, 50), random.uniform(-50, 50), random.uniform(-50, 50)))
    vmap = {}
    for v in tmp.verts:
        d = v.co.normalized()
        k = 1.0 + lump * noise.noise(d * freq + seed)
        p = Vector((d.x, d.y, d.z * squash)) * radius * k
        vmap[v] = b.bm.verts.new(center + rot @ p)
    for f in tmp.faces:
        nf = b.bm.faces.new([vmap[v] for v in f.verts])
        nf.material_index = mi
        for l, ol in zip(nf.loops, f.loops):
            local = ol.vert.co.normalized()
            l[b.col] = color_fn(local)
            l[b.uv].uv = (0.5 + local.x * 0.5, 0.5 + local.y * 0.5)
    tmp.free()


def husk(b, center, up, size):
    """Five dark pointed sepals cupping a boll from below (they stay when the cotton is picked)."""
    mi = b.mat_index(M_HUSK)
    up = up.normalized()
    side = up.cross(Vector((0.2, 0.9, 0.3))).normalized()
    fwd = up.cross(side)
    base = b.bm.verts.new(center - up * size * 0.55)
    for k in range(5):
        a = k / 5 * math.tau + random.uniform(-0.2, 0.2)
        out = side * math.cos(a) + fwd * math.sin(a)
        w = 0.42
        l1 = b.bm.verts.new(center - up * size * 0.3 + (side * math.cos(a - w) + fwd * math.sin(a - w)) * size * 0.45)
        l2 = b.bm.verts.new(center - up * size * 0.3 + (side * math.cos(a + w) + fwd * math.sin(a + w)) * size * 0.45)
        tip = b.bm.verts.new(center + out * size * 1.05 + up * size * 0.25)
        for tri in ((base, l1, tip), (base, tip, l2), (l1, l2, tip)):
            f = b.bm.faces.new(tri)
            f.material_index = mi
            t = random.uniform(0.0, 1.0)
            c = (0.13 + 0.05 * t, 0.095 + 0.035 * t, 0.06 + 0.015 * t, 1.0)
            for l in f.loops:
                l[b.col] = c
                l[b.uv].uv = (0.5, 0.5)


def leaf_cards(b, center, size, n=3):
    """A leafy sprig: `n` crossed alpha-textured quads (the leaf sheet), random yaw, tilted up and out."""
    mi = b.mat_index(M_LEAF)
    yaw0 = random.uniform(0, math.pi)
    for k in range(n):
        yaw = yaw0 + k * math.pi / n + random.uniform(-0.2, 0.2)
        tilt = random.uniform(-0.5, 0.5)
        rot = Matrix.Rotation(yaw, 3, 'Z') @ Matrix.Rotation(tilt, 3, 'X')
        h = size * random.uniform(0.85, 1.15)
        w = h * 0.5
        corners = [Vector((-w, 0, -h * 0.5)), Vector((w, 0, -h * 0.5)), Vector((w, 0, h * 0.5)), Vector((-w, 0, h * 0.5))]
        vs = [b.bm.verts.new(center + rot @ c) for c in corners]
        f = b.bm.faces.new(vs)
        f.material_index = mi
        for l, uv in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
            l[b.uv].uv = uv
            l[b.col] = (1, 1, 1, 1)


def leaf_color(local):
    # dusty olive to dry yellow-brown, darker underneath
    t = noise.noise(local * 2.7) * 0.5 + 0.5
    dry = random.random() < 0.25
    base = Vector((0.33, 0.33, 0.16)) if not dry else Vector((0.42, 0.36, 0.18))
    tip = Vector((0.24, 0.27, 0.12))
    c = base.lerp(tip, t)
    c *= 0.72 + 0.28 * (local.z * 0.5 + 0.5)
    return (c.x, c.y, c.z, 1.0)


def cotton_color(local):
    # off-white, a little cream, faint grey in the folds
    t = noise.noise(local * 4.3) * 0.5 + 0.5
    c = Vector((0.93, 0.91, 0.86)).lerp(Vector((0.8, 0.78, 0.73)), t * 0.55)
    c *= 0.85 + 0.15 * (local.z * 0.5 + 0.5)
    return (c.x, c.y, c.z, 1.0)


# ---------------------------------------------------------------- the shrub

bush = Builder("Bush")
cotton = Builder("Cotton")
tips = []        # (position, direction) where bolls grow

N_STEMS = 8
for s in range(N_STEMS):
    yaw = s / N_STEMS * math.tau + random.uniform(-0.3, 0.3)
    tilt = math.radians(random.uniform(18, 52))
    length = random.uniform(0.42, 0.66)
    start = Vector((math.cos(yaw) * 0.035, math.sin(yaw) * 0.035, 0.0))
    d = Vector((math.cos(yaw) * math.sin(tilt), math.sin(yaw) * math.sin(tilt), math.cos(tilt)))
    pts = [start]
    p = start.copy()
    seg = length / 6
    for i in range(6):
        d = (d + Vector((random.uniform(-0.18, 0.18), random.uniform(-0.18, 0.18), 0.08))).normalized()
        p = p + d * seg
        pts.append(p.copy())
    tube(bush, pts, 0.013, 0.004, 6, M_BARK)
    tips.append((pts[-1], d))
    # leaf clumps along the stem
    for t in (2, 4, 5):
        q = pts[t]
        leaf_cards(bush, q + Vector((random.uniform(-0.03, 0.03), random.uniform(-0.03, 0.03), 0.04)), random.uniform(0.2, 0.28))
    # one or two side twigs with a boll or a leaf clump
    for _ in range(random.choice((1, 1, 2))):
        i0 = random.randint(2, 4)
        q = pts[i0]
        side = d.cross(Vector((0, 0, 1))).normalized() * random.choice((-1, 1))
        td = (d * 0.5 + side * 0.7 + Vector((0, 0, 0.35))).normalized()
        tl = random.uniform(0.13, 0.22)
        tp = [q, q + td * tl * 0.5 + Vector((0, 0, 0.01)), q + td * tl + Vector((0, 0, 0.03))]
        tube(bush, tp, 0.006, 0.003, 5, M_BARK)
        if random.random() < 0.6:
            tips.append((tp[-1], td))
        else:
            leaf_cards(bush, tp[-1], random.uniform(0.17, 0.23), 2)

# a low skirt of leaf clumps round the base
for k in range(6):
    a = k / 6 * math.tau + random.uniform(-0.3, 0.3)
    r = random.uniform(0.1, 0.2)
    leaf_cards(bush, Vector((math.cos(a) * r, math.sin(a) * r, random.uniform(0.1, 0.15))), random.uniform(0.22, 0.3))

# cotton bolls in husks at the tips
for pos, d in tips:
    size = random.uniform(0.036, 0.05)
    c = pos + d.normalized() * size * 0.6 + Vector((0, 0, size * 0.3))
    blob(cotton, c, size, 0.85, 2, 0.22, 3.5, M_COTTON, cotton_color)
    husk(bush, c, d + Vector((0, 0, 0.6)), size * 1.35)

leafish = {M_LEAF, M_HUSK}
ob_bush = bush.finish(lambda mi: bush.mats[mi] is M_BARK)
ob_cotton = cotton.finish(lambda mi: True)
for ob in (ob_bush, ob_cotton):
    ob.data.validate()

tris = sum(len(p.vertices) - 2 for ob in (ob_bush, ob_cotton) for p in ob.data.polygons)
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for ob in (ob_bush, ob_cotton):
    for v in ob.data.vertices:
        lo = Vector(map(min, lo, v.co)); hi = Vector(map(max, hi, v.co))
print("CLOTH_BUSH tris %d, bolls %d, size %s" % (tris, len(tips), tuple(round(x, 2) for x in (hi - lo))))

bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', export_yup=True, export_animations=False,
                          export_vertex_color='ACTIVE')
print("WROTE", OUT)


# ---------------------------------------------------------------- review renders

if REVIEW:
    rdir = os.path.join(ROOT, "review/cloth_bush")
    os.makedirs(rdir, exist_ok=True)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.cycles.transparent_max_bounces = 64     # stacked leaf cards
    scene.render.resolution_x = 720
    scene.render.resolution_y = 600
    scene.view_settings.view_transform = 'AgX'
    w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.66, 0.7, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.7
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", 'SUN'))
    sun.data.energy = 3.2; sun.data.color = (1.0, 0.9, 0.75)
    sun.rotation_euler = (math.radians(50), 0, math.radians(35))
    scene.collection.objects.link(sun)
    gm = bpy.data.materials.new("ground"); gm.use_nodes = True
    gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.36, 0.31, 0.2, 1)
    bpy.ops.mesh.primitive_plane_add(size=6)
    bpy.context.active_object.data.materials.append(gm)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens = 50
    scene.collection.objects.link(cam)
    scene.camera = cam
    target = Vector((0, 0, 0.3))
    for name, az, el, hide in (("front", -90, 12, False), ("side", 0, 12, False), ("back", 90, 12, False),
                                ("three_quarter", -45, 28, False), ("picked", -45, 28, True), ("top", -90, 75, False)):
        ob_cotton.hide_render = hide
        d = Vector((math.cos(math.radians(el)) * math.cos(math.radians(az)), math.cos(math.radians(el)) * math.sin(math.radians(az)), math.sin(math.radians(el))))
        cam.location = target + d * 2.3
        cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(rdir, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("REVIEW", scene.render.filepath)
