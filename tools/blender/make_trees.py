"""Procedural conifer generator: bark trunk + curved branch cards (textures rendered from Poly Haven CC0 scans).
blender -b -P make_trees.py -- <project root>
Vertex colour R = wind weight (0 at trunk, 1 at branch tip), G = random per-branch phase.
"""
import bpy, bmesh, sys, math, os, random
from mathutils import Vector, Matrix

root = sys.argv[sys.argv.index("--") + 1]
OUT = os.path.join(root, "assets/models/trees")
os.makedirs(OUT, exist_ok=True)


def mat(name, tex, alpha):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    img = m.node_tree.nodes.new("ShaderNodeTexImage")
    img.image = bpy.data.images.load(tex)
    m.node_tree.links.new(img.outputs["Color"], bsdf.inputs["Base Color"])
    if alpha:
        m.node_tree.links.new(img.outputs["Alpha"], bsdf.inputs["Alpha"])
        m.blend_method = 'CLIP' if hasattr(m, "blend_method") else None
    return m


class Builder:
    def __init__(self):
        self.verts, self.faces, self.uvs, self.cols, self.nrm, self.mats = [], [], [], [], [], []

    def add_face(self, idx, uv, m):
        self.faces.append(idx); self.uvs.append(uv); self.mats.append(m)

    def v(self, p, n, col):
        self.verts.append(Vector(p)); self.nrm.append(Vector(n).normalized()); self.cols.append(col)
        return len(self.verts) - 1

    def build(self, name, materials):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        for m in materials:
            me.materials.append(m)
        uvl = me.uv_layers.new(name="UVMap")
        col = me.color_attributes.new("Col", 'FLOAT_COLOR', 'POINT')
        me.color_attributes.active_color = col
        me.color_attributes.render_color_index = 0
        for i, c in enumerate(self.cols):
            col.data[i].color = c
        for p, poly in enumerate(me.polygons):
            poly.material_index = self.mats[p]
            poly.use_smooth = True
            for k, li in enumerate(poly.loop_indices):
                uvl.data[li].uv = self.uvs[p][k]
        me.update()
        me.normals_split_custom_set_from_vertices([tuple(n) for n in self.nrm])
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def trunk(b, height, r0, rng, sides=10, bend=0.25, flare=1.7):
    rings = max(8, int(height / 0.8))
    lean = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * bend
    centers = []
    for i in range(rings + 1):
        t = i / rings
        z = t * height
        c = Vector((lean.x * t * t, lean.y * t * t, z))
        r = r0 * (1 - t) ** 0.85 + 0.015
        if t < 0.06:
            r *= 1 + (flare - 1) * (1 - t / 0.06) ** 2
        centers.append((c, r))
        for s in range(sides + 1):
            a = s / sides * math.tau
            # slight lumpy noise for root buttresses
            rr = r * (1 + (0.12 * math.sin(a * 5 + rng.random()) if t < 0.06 else 0.03 * math.sin(a * 3 + i)))
            n = Vector((math.cos(a), math.sin(a), 0.15))
            b.v(c + Vector((math.cos(a) * rr, math.sin(a) * rr, 0)), n, (0, 0, 0, 1))
    circ = 2 * math.pi * r0
    for i in range(rings):
        for s in range(sides):
            a = i * (sides + 1) + s
            c = a + sides + 1
            u0, u1 = s / sides * 2, (s + 1) / sides * 2
            v0, v1 = centers[i][0].z / 1.6, centers[i + 1][0].z / 1.6
            b.add_face([a, a + 1, c + 1, c], [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], 0)
    return centers


def trunk_point(centers, z):
    for i in range(len(centers) - 1):
        if centers[i + 1][0].z >= z:
            c0, r0 = centers[i]; c1, r1 = centers[i + 1]
            t = (z - c0.z) / max(1e-5, c1.z - c0.z)
            return c0.lerp(c1, t), r0 + (r1 - r0) * t
    return centers[-1]


def branch_card(b, base, direction, length, width, droop, roll, axis_center, phase, segs=4, uv_rect=(0, 0, 1, 1)):
    """Curved strip along direction, drooping toward the tip. UV u along length (base u=0 -> texture left)."""
    d = direction.normalized()
    side = d.cross(Vector((0, 0, 1))).normalized()
    side = Matrix.Rotation(roll, 3, d) @ side
    up = side.cross(d).normalized()
    if up.z < 0:
        up = -up
    u0, v0, u1, v1 = uv_rect
    idx = []
    for i in range(segs + 1):
        t = i / segs
        p = base + d * (length * t) + Vector((0, 0, -droop * t * t))
        w = width * (0.35 + 0.65 * math.sin(min(1, t * 1.25) * math.pi * 0.5))
        row = []
        for s, sv in ((-1, v0), (1, v1)):
            q = p + side * (w * 0.5 * s)
            # spherical-ish normal: blend card up with outward direction from the tree axis
            out = (q - axis_center)
            out.z *= 0.6
            n = (up * 0.45 + out.normalized() * 0.55)
            row.append(b.v(q, n, (min(1.0, 0.15 + t), phase, 0, 1)))
        idx.append((row, u0 + (u1 - u0) * t))
    for i in range(segs):
        (a0, a1), ua = idx[i]
        (b0, b1), ub = idx[i + 1]
        b.add_face([a0, b0, b1, a1], [(ua, v0), (ub, v0), (ub, v1), (ua, v1)], 1)


def crossed_cards(b, center, height, width, n, phase, rot0):
    for k in range(n):
        a = rot0 + k * math.pi / n
        dx = Vector((math.cos(a), math.sin(a), 0)) * width * 0.5
        nrm = Vector((-math.sin(a), math.cos(a), 0))
        ids = []
        for (p, uv, wgt) in ((center - dx, (0, 0), 0.3), (center + dx, (1, 0), 0.3),
                             (center + dx + Vector((0, 0, height)), (1, 1), 1.0), (center - dx + Vector((0, 0, height)), (0, 1), 1.0)):
            out = (p - center); out.z = 0.3
            ids.append((b.v(p, (nrm * 0.3 + out.normalized()), (wgt, phase, 0, 1)), uv))
        b.add_face([i for i, _ in ids], [uv for _, uv in ids], 2)


def make_fir(name, seed):
    rng = random.Random(seed)
    b = Builder()
    H = rng.uniform(11, 16)
    centers = trunk(b, H, rng.uniform(0.24, 0.34), rng, bend=0.2)
    z = rng.uniform(2.3, 3.0)
    Lmax = rng.uniform(2.9, 3.6)
    axis = Vector((0, 0, 0))
    while z < H - 1.4:
        t = (z) / H
        c, r = trunk_point(centers, z)
        n = rng.randint(5, 7)
        a0 = rng.uniform(0, math.tau)
        L = Lmax * (1 - t) ** 0.95 + 0.5
        for k in range(n):
            a = a0 + k * math.tau / n + rng.uniform(-0.3, 0.3)
            pitch = math.radians(rng.uniform(-6, 6) - 14 * (1 - t))
            d = Vector((math.cos(a) * math.cos(pitch), math.sin(a) * math.cos(pitch), math.sin(pitch)))
            Lk = L * rng.uniform(0.8, 1.1)
            axis_c = Vector((c.x, c.y, z + 0.5))
            branch_card(b, c + d * r * 0.6, d, Lk, Lk * 0.55, droop=Lk * rng.uniform(0.18, 0.3), roll=rng.uniform(-0.45, 0.45),
                        axis_center=axis_c, phase=rng.random())
        z += rng.uniform(0.34, 0.5) * (1.0 - 0.35 * t)
    # tip
    c, r = trunk_point(centers, H - 2.2)
    crossed_cards(b, c, 2.6, 1.5, 2, rng.random(), rng.uniform(0, 3))
    return b


def make_pine(name, seed):
    rng = random.Random(seed)
    b = Builder()
    H = rng.uniform(14, 19)
    centers = trunk(b, H, rng.uniform(0.26, 0.36), rng, bend=0.45, flare=1.5)
    z = H * rng.uniform(0.5, 0.6)
    while z < H - 1.0:
        t = (z - H * 0.5) / (H * 0.5)
        c, r = trunk_point(centers, z)
        n = rng.randint(5, 7)
        a0 = rng.uniform(0, math.tau)
        # rounded crown: longest in the middle
        L = 2.6 * math.sin(min(1, max(0.12, 1 - t)) * math.pi * 0.85) + 0.9
        for k in range(n):
            a = a0 + k * math.tau / n + rng.uniform(-0.5, 0.5)
            pitch = math.radians(rng.uniform(5, 30) + 20 * t)
            d = Vector((math.cos(a) * math.cos(pitch), math.sin(a) * math.cos(pitch), math.sin(pitch)))
            Lk = L * rng.uniform(0.75, 1.15)
            axis_c = Vector((c.x, c.y, z))
            branch_card(b, c + d * r * 0.5, d, Lk, Lk * 0.62, droop=Lk * rng.uniform(0.05, 0.18), roll=rng.uniform(-0.6, 0.6),
                        axis_center=axis_c, phase=rng.random())
            # a second, rolled card for volume
            branch_card(b, c + d * (r * 0.5 + Lk * 0.25), d, Lk * 0.8, Lk * 0.5, droop=Lk * 0.1,
                        roll=rng.uniform(1.0, 1.4) * rng.choice((-1, 1)), axis_center=axis_c, phase=rng.random())
        z += rng.uniform(0.42, 0.62)
    c, r = trunk_point(centers, H - 1.6)
    crossed_cards(b, c, 2.2, 1.8, 2, rng.random(), rng.uniform(0, 3))
    return b


def export(ob, path):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_vertex_color='ACTIVE' if bpy.app.version >= (4, 2, 0) else 'MATERIAL',
                              export_all_vertex_colors=True if bpy.app.version >= (4, 2, 0) else False,
                              export_image_format='NONE')


bpy.ops.wm.read_factory_settings(use_empty=True)
T = os.path.join(root, "assets/textures")
bark = mat("bark", os.path.join(root, "source_assets/textures/knotted_pine_bark/knotted_pine_bark_diffuse_2k.jpg"), False)
fir_leaf = mat("fir_leaves", os.path.join(T, "foliage/fir_branch_albedo.png"), True)
fir_top = mat("fir_top", os.path.join(T, "foliage/fir_side_albedo.png"), True)
pine_leaf = mat("pine_leaves", os.path.join(T, "foliage/pine_branch_albedo.png"), True)
pine_top = mat("pine_top", os.path.join(T, "foliage/pine_side_albedo.png"), True)

for i in range(4):
    b = make_fir("fir_%02d" % (i + 1), 100 + i * 17)
    ob = b.build("fir_%02d" % (i + 1), [bark, fir_leaf, fir_top])
    export(ob, os.path.join(OUT, "fir_%02d.glb" % (i + 1)))
    print("TREE", ob.name, len(ob.data.polygons))
    bpy.data.objects.remove(ob)
for i in range(3):
    b = make_pine("pine_%02d" % (i + 1), 300 + i * 29)
    ob = b.build("pine_%02d" % (i + 1), [bark, pine_leaf, pine_top])
    export(ob, os.path.join(OUT, "pine_%02d.glb" % (i + 1)))
    print("TREE", ob.name, len(ob.data.polygons))
    bpy.data.objects.remove(ob)
print("TREES DONE")
