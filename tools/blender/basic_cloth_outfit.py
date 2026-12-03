"""Make and review the cream field clothes on the game's existing survivor rig.

blender -b -P tools/blender/basic_cloth_outfit.py -- --review survivor.glb review_folder
blender -b review_folder/basic_cloth_outfit.blend -P tools/blender/basic_cloth_outfit.py -- --export basic_cloth_outfit.glb
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector, noise
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

GARMENTS = {
    "cloth_facewrap": "Outfit_facewrap",
    "canvas_shirt": "Outfit_canvas_shirt",
    "canvas_pants": "Outfit_canvas_pants",
    "canvas_boots": "Outfit_canvas_boots",
}


def textile(name, tint, seed, stripes=None, grime=.0):
    size = 512
    rng = np.random.default_rng(seed)
    u, v = np.meshgrid(np.arange(size) / size, np.arange(size) / size)
    fibre = np.cos(u * 2 * math.pi * 48) * np.cos(v * 2 * math.pi * 52)
    wear = .54 * np.sin(13 * u + np.sin(v * 25)) + .46 * np.cos(13 * v - u * 11)
    # Coarse weave: uneven threads in both directions, slubs and thin spots.
    warp = rng.normal(0, 1, size)[None, :] * .035 + rng.normal(0, 1, size)[:, None] * .03
    blot = np.zeros((size, size))
    for k in range(6):
        a, b, c = rng.uniform(0, math.tau, 3)
        blot += np.sin(u * math.tau * (k + 1) + a) * np.sin(v * math.tau * (k + 2) + b + np.sin(u * 6 + c))
    blot = np.clip(blot / 3, -1, 1)
    variation = .9 + .1 * wear + .06 * fibre + warp + .08 * rng.random((size, size)) - grime * np.clip(blot, 0, 1)
    rgb = variation[..., None] * np.array(tint)
    if stripes:
        # Dark woven bands running diagonally around the scarf.
        dark, count = stripes
        phase = (u * count + v * 3.2) % 1
        band = ((phase < .13) | ((phase > .22) & (phase < .27))).astype(float)
        rgb = rgb * (1 - band[..., None]) + variation[..., None] * np.array(dark) * band[..., None]
    tex = bpy.data.images.new(name, width=size, height=size)
    rgb = np.clip(rgb, 0, 1)
    tex.pixels.foreach_set(np.concatenate((rgb, np.ones((size, size, 1))), axis=2).astype('float32').ravel())
    tex.pack()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    node = mat.node_tree.nodes.new('ShaderNodeTexImage')
    node.image = tex
    shader = mat.node_tree.nodes["Principled BSDF"]
    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .9
    return mat


def clone(source, name, mat):
    original = bpy.data.objects[source]
    copy = original.copy()
    copy.data = original.data.copy()
    bpy.context.collection.objects.link(copy)
    copy.name = name
    copy.data.name = name
    copy.data.materials.clear()
    copy.data.materials.append(mat)
    for polygon in copy.data.polygons:
        polygon.material_index = 0
    return copy


def world_points(obj):
    return [obj.matrix_world @ v.co for v in obj.data.vertices]


def body_tree(zmin):
    body = next(o for o in bpy.context.scene.objects if o.name.endswith(".body"))
    pts = world_points(body)
    polys = [list(p.vertices) for p in body.data.polygons if min(pts[i].z for i in p.vertices) > zmin]
    return BVHTree.FromPolygons(pts, polys)


def new_object(name, verts, faces, mats, rig):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for m in mats:
        mesh.materials.append(m)
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj.parent = rig
    obj.matrix_parent_inverse = rig.matrix_world.inverted()
    obj.modifiers.new("Survivor rig", "ARMATURE").object = rig
    return obj


def grid_faces(rows, segs, closed=True):
    faces = []
    for r in range(rows - 1):
        for i in range(segs if closed else segs - 1):
            n = (i + 1) % segs
            faces.append((r * segs + i, r * segs + n, (r + 1) * segs + n, (r + 1) * segs + i))
    return faces


def grid_uv(obj, rows, segs, u_scale=1.0, v_scale=1.0):
    mesh = obj.data
    uv = mesh.uv_layers.new()
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            vi = mesh.loops[li].vertex_index
            r, i = divmod(vi, segs) if vi < rows * segs else (0, 0)
            if i == 0 and poly.index % segs == segs - 1:
                i = segs
            uv.data[li].uv = (i / segs * u_scale, r / max(rows - 1, 1) * v_scale)


def copy_weights(source, target, max_dist=1.0):
    """Skin target to the rig the way the nearest vertices of source are skinned."""
    pts = world_points(source)
    tree = KDTree(len(pts))
    for i, p in enumerate(pts):
        tree.insert(p, i)
    tree.balance()
    names = {g.index: g.name for g in source.vertex_groups}
    for vertex in target.data.vertices:
        hits = tree.find_n(target.matrix_world @ vertex.co, 4)
        total = {}
        wsum = 0
        for co, idx, dist in hits:
            w = 1 / (dist + 1e-4)
            wsum += w
            for g in source.data.vertices[idx].groups:
                total[names[g.group]] = total.get(names[g.group], 0) + g.weight * w
        for name, weight in total.items():
            group = target.vertex_groups.get(name) or target.vertex_groups.new(name=name)
            group.add([vertex.index], weight / wsum, 'REPLACE')


def join(target, extra):
    copy_weights(target, extra)
    for m in extra.data.materials:
        if m.name not in target.data.materials:
            target.data.materials.append(m)
    with bpy.context.temp_override(active_object=target, selected_editable_objects=[target, extra],
                                   object=target, selected_objects=[target, extra]):
        bpy.ops.object.join()


def ring_band(name, center_fn, z_rows, segs, radius_fn, mats, rig):
    verts = []
    for r, z in enumerate(z_rows):
        cx, cy = center_fn(z)
        for i in range(segs):
            a = math.tau * i / segs
            rad = radius_fn(r, a, z)
            verts.append((cx + rad[0] * math.sin(a), cy - rad[1] * math.cos(a), z))
    obj = new_object(name, verts, grid_faces(len(z_rows), segs), mats, rig)
    grid_uv(obj, len(z_rows), segs, 4, 1)
    return obj


def skin_distance(tree, origin, d, fallback=.09):
    """Distance from origin along d to the outermost skin, ignoring mouth and eye interiors."""
    hit = tree.ray_cast(origin + d * .4, -d, .4)
    return .4 - hit[3] if hit[0] else fallback


def shell_radii(tree, origins, dirs, rows, segs, offset, bridge=3):
    """Distance from each origin to the skin along its ray, pushed out and with hollows bridged."""
    r = np.zeros((rows, segs))
    for k in range(rows * segs):
        r[k // segs, k % segs] = skin_distance(tree, origins[k], dirs[k]) + offset
    for _ in range(bridge):
        blur = (np.roll(r, 1, 1) + np.roll(r, -1, 1) + np.vstack([r[:1], r[:-1]]) + np.vstack([r[1:], r[-1:]])) / 4
        r = np.maximum(r, blur)
    for _ in range(2):
        r = .5 * r + .125 * (np.roll(r, 1, 1) + np.roll(r, -1, 1) + np.vstack([r[:1], r[:-1]]) + np.vstack([r[1:], r[-1:]]))
    return r


def grain(p, scale, seed=0):
    return noise.noise(Vector(p) * scale + Vector((seed * 7.31, seed * 3.17, seed * 5.71)))


def subdivide(obj, times=1):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for _ in range(times):
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def wrinkle(obj, strength, seed, where=lambda p: 1.0):
    """Push folds outwards only (never into the body): long horizontal bunching plus small creases."""
    obj.data.update()
    normals = [v.normal.copy() for v in obj.data.vertices]
    for v, n in zip(obj.data.vertices, normals):
        p = obj.matrix_world @ v.co
        fold = abs(grain(Vector((p.x * 9, p.y * 9, p.z * 38)), 1, seed))
        fine = abs(grain(p, 70, seed + 1))
        v.co += n * strength * where(p) * (.25 + .6 * fold + .25 * fine)


def fray(obj, max_len, seed, keep=lambda p: True):
    """Tear the open edges: every border vertex is pulled out of the cloth by a random amount."""
    rng = np.random.default_rng(seed)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    moves = []
    for v in bm.verts:
        if not any(e.is_boundary for e in v.link_edges):
            continue
        p = obj.matrix_world @ v.co
        if not keep(p):
            continue
        inner = [e.other_vert(v).co for e in v.link_edges if not e.is_boundary]
        if not inner:
            continue
        d = v.co - sum(inner, Vector()) / len(inner)
        if d.length < 1e-6:
            continue
        ragged = .12 + .55 * rng.random() ** 2 + .45 * max(0, grain(p, 25, seed))
        moves.append((v, d.normalized() * max_len * ragged))
    for v, m in moves:
        v.co += m
    bm.to_mesh(obj.data)
    bm.free()


def tear_holes(obj, spots, seed):
    """Cut ragged holes through the cloth. spots: (centre, radius, facing direction)."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.normal_update()
    rot = obj.matrix_world.to_3x3()
    gone = []
    for f in bm.faces:
        c = obj.matrix_world @ f.calc_center_median()
        n = (rot @ f.normal).normalized()
        for centre, radius, facing in spots:
            if n.dot(facing) > .35 and (c - centre).length < radius * (.75 + .5 * grain(c, 55, seed)):
                gone.append(f)
                break
    bmesh.ops.delete(bm, geom=gone, context='FACES')
    bm.to_mesh(obj.data)
    bm.free()


def stitched_patch(name, tint, thread, seed):
    """A square of reused cloth with a frayed border and big uneven hand stitches."""
    size = 256
    rng = np.random.default_rng(seed)
    u, v = np.meshgrid(np.arange(size) / size, np.arange(size) / size)
    edge = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v))
    base = .88 + .08 * np.cos(u * math.tau * 40) * np.cos(v * math.tau * 44) + .1 * rng.random((size, size))
    base -= .25 * np.clip(.06 - edge, 0, 1) / .06  # darker, dirtier frayed edge
    rgb = base[..., None] * np.array(tint)
    # Running stitch along the border, a little off-line like hand sewing.
    along = np.where(np.minimum(u, 1 - u) < np.minimum(v, 1 - v), v, u)
    wobble = .012 * np.sin(along * 23 + seed)
    band = np.abs(edge - (.085 + wobble)) < .012
    dash = (along * 11 + .3 * np.sin(along * 7)) % 1 < .55
    rgb[band & dash] = np.array(thread)
    tex = bpy.data.images.new(name, width=size, height=size)
    tex.pixels.foreach_set(np.concatenate((np.clip(rgb, 0, 1), np.ones((size, size, 1))), axis=2).astype('float32').ravel())
    tex.pack()
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    node = mat.node_tree.nodes.new('ShaderNodeTexImage')
    node.image = tex
    shader = mat.node_tree.nodes["Principled BSDF"]
    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .93
    return mat


def patch(target, centre, facing, w, h, tilt, mat, rig, seed):
    """Sew a patch onto target: a grid projected onto the garment's surface along facing."""
    pts = world_points(target)
    tree = BVHTree.FromPolygons(pts, [list(p.vertices) for p in target.data.polygons])
    rng = np.random.default_rng(seed)
    d = facing.normalized()
    side = Vector((0, 0, 1)).cross(d)
    side = side.normalized() if side.length > .1 else Vector((1, 0, 0))
    up = d.cross(side).normalized()
    c, s_ = math.cos(tilt), math.sin(tilt)
    side, up = side * c + up * s_, up * c - side * s_
    n = 8
    verts, uvs = [], []
    for j in range(n):
        for i in range(n):
            a, b = i / (n - 1), j / (n - 1)
            q = centre + side * (a - .5) * w + up * (b - .5) * h
            if i in (0, n - 1) or j in (0, n - 1):
                q += (side * (a - .5) + up * (b - .5)) * w * .12 * rng.random()
            hit = tree.ray_cast(q + d * .25, -d, .5)
            verts.append(hit[0] + hit[1].normalized() * .0035 if hit[0] else q)
            uvs.append((a, b))
    faces = [(j * n + i, j * n + i + 1, (j + 1) * n + i + 1, (j + 1) * n + i) for j in range(n - 1) for i in range(n - 1)]
    obj = new_object("patch", verts, faces, [mat], rig)
    uv = obj.data.uv_layers.new()
    for poly in obj.data.polygons:
        for li in poly.loop_indices:
            uv.data[li].uv = uvs[obj.data.loops[li].vertex_index]
    return obj


def bake_wear(obj, fabric, tile, wear, size=1024):
    """Bake fabric x dirt x sun-fade into one texture over the garment's own UVs and use it as the material.

    wear(p, n) -> (dirt, fade, alt): dirt darkens and browns, fade bleaches, alt swaps in a resewn greyer cloth.
    """
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 1
    mesh = obj.data
    attr = mesh.color_attributes.new("wear", 'FLOAT_COLOR', 'POINT')
    for v in mesh.vertices:
        d, f, a = wear(obj.matrix_world @ v.co, (obj.matrix_world.to_3x3() @ v.normal).normalized())
        attr.data[v.index].color = (max(0, min(1, d)), max(0, min(1, f)), max(0, min(1, a)), 1)
    image = bpy.data.images.new(obj.name + "_worn", size, size)
    mat = bpy.data.materials.new(obj.name + "_worn")
    mat.use_nodes = True
    nt = mat.node_tree
    nodes, link = nt.nodes, nt.links.new
    for node in list(nodes):
        nodes.remove(node)
    uvn = nodes.new('ShaderNodeUVMap')
    uvn.uv_map = mesh.uv_layers.active.name
    scale = nodes.new('ShaderNodeVectorMath')
    scale.operation = 'MULTIPLY'
    scale.inputs[1].default_value = (tile, tile, 1)
    link(uvn.outputs[0], scale.inputs[0])
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = fabric.node_tree.nodes["Image Texture"].image
    link(scale.outputs[0], tex.inputs[0])
    att = nodes.new('ShaderNodeAttribute')
    att.attribute_name = "wear"
    sep = nodes.new('ShaderNodeSeparateColor')
    link(att.outputs["Color"], sep.inputs[0])

    def mix(fac, a, b, blend='MIX', amount=1.0):
        m = nodes.new('ShaderNodeMix')
        m.data_type = 'RGBA'
        m.blend_type = blend
        if amount != 1.0:
            k = nodes.new('ShaderNodeMath')
            k.operation = 'MULTIPLY'
            k.inputs[1].default_value = amount
            link(fac, k.inputs[0])
            fac = k.outputs[0]
        link(fac, m.inputs[0])
        for socket, value in ((m.inputs[6], a), (m.inputs[7], b)):
            if isinstance(value, tuple):
                socket.default_value = value
            else:
                link(value, socket)
        return m.outputs[2]

    col = mix(sep.outputs[2], tex.outputs["Color"], (.80, .82, .70, 1), 'MULTIPLY', 1.0)
    col = mix(sep.outputs[1], col, (.86, .84, .76, 1), 'MIX', .45)
    col = mix(sep.outputs[0], col, (.62, .50, .34, 1), 'MULTIPLY', .8)
    col = mix(sep.outputs[0], col, (.40, .32, .22, 1), 'MIX', .25)
    emit = nodes.new('ShaderNodeEmission')
    link(col, emit.inputs[0])
    out = nodes.new('ShaderNodeOutputMaterial')
    link(emit.outputs[0], out.inputs[0])
    target = nodes.new('ShaderNodeTexImage')
    target.image = image
    nodes.active = target
    mesh.materials.clear()
    mesh.materials.append(mat)
    for o in bpy.context.view_layer.objects:
        o.select_set(o == obj)
    bpy.context.view_layer.objects.active = obj
    sc.render.bake.margin = 6
    bpy.ops.object.bake(type='EMIT')
    image.pack()
    # Swap the bake graph for the real material.
    for node in list(nodes):
        nodes.remove(node)
    shader = nodes.new('ShaderNodeBsdfPrincipled')
    shader.inputs["Roughness"].default_value = .94
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = image
    link(tex.outputs["Color"], shader.inputs["Base Color"])
    out = nodes.new('ShaderNodeOutputMaterial')
    link(shader.outputs[0], out.inputs[0])
    mesh.color_attributes.remove(mesh.color_attributes["wear"])
    if mesh.color_attributes:
        mesh.color_attributes.active_color = mesh.color_attributes[0]


def smooth01(x):
    return max(0.0, min(1.0, x))


def hood(rig, mat, tree):
    # Full cloth hood over the skull and face with an eye slit, gathered to a soft point on the crown.
    segs = 48
    cap = [math.radians(a) for a in np.linspace(6, 90, 14)]
    low = list(np.linspace(1.685, 1.565, 9))
    center = Vector((0, -.052, 1.70))
    origins, dirs = [], []
    for phi in cap:
        for i in range(segs):
            a = math.tau * i / segs
            origins.append(center)
            dirs.append(Vector((math.sin(phi) * math.sin(a), -math.sin(phi) * math.cos(a), math.cos(phi))))
    for z in low:
        for i in range(segs):
            a = math.tau * i / segs
            origins.append(Vector((0, -.045, z)))
            dirs.append(Vector((math.sin(a), -math.cos(a), 0)))
    rows = len(cap) + len(low)
    r = shell_radii(tree, origins, dirs, rows, segs, .013, 4)
    verts = []
    for k in range(rows * segs):
        row, i = divmod(k, segs)
        a = math.tau * i / segs
        bulk = .0025 * math.sin(a * 5 + row * .9) + .002 * math.sin(a * 11 - row * 1.7)
        if row < 3:
            bulk += .010 * (3 - row) / 3
        verts.append(origins[k] + dirs[k] * (r[row, i] + bulk))
    top = len(verts)
    verts.append(center + Vector((0, .006, r[0].mean() + .028)))
    faces = grid_faces(rows, segs)
    faces += [(top, (i + 1) % segs, i) for i in range(segs)]
    # Eye slit: drop the front faces at eye level.
    keep = []
    for f in faces:
        c = sum((Vector(verts[i]) for i in f), Vector()) / len(f)
        if not (c.y < -.09 and 1.707 < c.z < 1.738 and abs(c.x) < .068):
            keep.append(f)
    obj = new_object("Outfit_hood", verts, keep, [mat], rig)
    grid_uv(obj, rows, segs, 1, 1)
    head, neck = obj.vertex_groups.new(name="head"), obj.vertex_groups.new(name="neck_01")
    for v in obj.data.vertices:
        w = max(0, min(1, (v.co.z - 1.57) / .07))
        head.add([v.index], max(w, .001), 'REPLACE')
        if w < 1:
            neck.add([v.index], 1 - w, 'REPLACE')
    return obj


def scarf(rig, mat, tree):
    # Striped bandana over the nose and mouth that hangs to a point on the chest, knotted at the back.
    segs = 48
    rows = 13
    verts, origins, dirs = [], [], []
    for row in range(rows):
        t = row / (rows - 1)
        for i in range(segs):
            a = math.tau * i / segs
            front = max(math.cos(a), 0)
            back = max(-math.cos(a), 0)
            top = 1.703 - .028 * (1 - front) - .02 * back
            bottom = 1.56 - .115 * front ** 3 - .01 * back
            z = top + (bottom - top) * t
            origins.append(Vector((0, -.045, z)))
            dirs.append(Vector((math.sin(a), -math.cos(a), 0)))
    r = shell_radii(tree, origins, dirs, rows, segs, .03, 6)
    for k in range(rows * segs):
        row, i = divmod(k, segs)
        a = math.tau * i / segs
        t = row / (rows - 1)
        front = max(math.cos(a), 0)
        rad = min(r[row, i], .125 + .02 * t + .025 * front * t)
        rad += .006 * t * (1 + 2 * front) + .004 * math.sin(a * 7 + row * 1.1) * (.4 + t)
        rad = max(rad, skin_distance(tree, origins[k], dirs[k], 0) + .02)
        verts.append(origins[k] + dirs[k] * rad)
    faces = grid_faces(rows, segs)
    # Knot and two hanging tails at the back of the neck.
    knot = Vector((0, .072, 1.655))
    for side, sway in ((-1, .01), (1, -.006)):
        base = len(verts)
        for j, (dz, w, out) in enumerate(((0, .03, 0), (-.04, .026, .008), (-.085, .02, .014), (-.125, .014, .02))):
            c = knot + Vector((side * (.012 + .012 * j) + sway * j, out, dz))
            verts += [c + Vector((-w / 2, 0, 0)), c + Vector((w / 2, .004, 0))]
        faces += [tuple(base + q for q in (2 * j, 2 * j + 1, 2 * j + 3, 2 * j + 2)) for j in range(3)]
    base = len(verts)
    for j in range(8):
        a = math.tau * j / 8
        verts.append(knot + Vector((.022 * math.cos(a), -.004 + .012 * math.sin(a), .016 * math.sin(a))))
    verts.append(knot + Vector((0, .02, 0)))
    faces += [(base + j, base + (j + 1) % 8, base + 8) for j in range(8)]
    obj = new_object(GARMENTS["cloth_facewrap"], verts, faces, [mat], rig)
    grid_uv(obj, rows, segs, 1, 1)
    head, neck = obj.vertex_groups.new(name="head"), obj.vertex_groups.new(name="neck_01")
    spine = obj.vertex_groups.new(name="spine_03")
    for v in obj.data.vertices:
        z = v.co.z
        w = max(0, min(1, (z - 1.56) / .1))
        s = max(0, min(1, (1.55 - z) / .08))
        if w:
            head.add([v.index], w, 'REPLACE')
        if s:
            spine.add([v.index], s, 'REPLACE')
        if 1 - w - s > 0:
            neck.add([v.index], 1 - w - s, 'REPLACE')
    return obj


def shirt(rig, cloth, seam, rope, patches):
    obj = clone("Outfit_shirt", GARMENTS["canvas_shirt"], cloth)
    subdivide(obj)
    wrinkle(obj, .007, 3, lambda p: .5 + smooth01((1.16 - p.z) / .12) + smooth01((abs(p.x) - .2) / .08))
    # Torn hems: the right sleeve was torn off unevenly and hangs longer and more ragged than the left.
    fray(obj, .035, 4, lambda p: p.z < 1.45 and p.x > -.2)
    fray(obj, .06, 5, lambda p: p.z < 1.45 and p.x <= -.2)

    def wear(p, n):
        dirt = .12 + .14 * grain(p, 11, 1) + .18 * max(0, grain(p, 5, 2)) + .35 * smooth01((1.12 - p.z) / .12)
        dirt += .3 * smooth01((1.5 - abs(p.z - 1.5) * 40)) * smooth01(-n.y)  # sweat at the collar
        dirt += .25 * smooth01((abs(p.x) - .27) / .06)  # grimy sleeve ends
        fade = .55 * smooth01((p.z - 1.36) / .14) * smooth01(n.z + .3) + .2 * max(0, grain(p, 4, 3))
        alt = 1.0 if p.x < -.205 and p.z > 1.2 else 0.0  # sleeve resewn from another shirt
        return dirt, fade, alt

    bake_wear(obj, cloth, 3, wear)
    pts = world_points(obj)
    shirt_world = BVHTree.FromPolygons(pts, [list(p.vertices) for p in obj.data.polygons])

    def front(x, z, out=.003):
        hit = shirt_world.ray_cast(Vector((x, -.4, z)), Vector((0, 1, 0)), .5)
        return Vector((x, hit[0].y - out if hit[0] else -.12, z))

    # Torn neck slit laced shut with cord instead of buttons.
    verts, faces = [], []
    for k, z in enumerate(np.linspace(1.50, 1.33, 8)):
        w = .006 + .004 * (k % 3 == 1)
        verts += [front(-w, z), front(w, z)]
        if k:
            b = 2 * k
            faces.append((b - 2, b - 1, b + 1, b))
    slit = new_object("slit", verts, faces, [seam], rig)
    verts, faces = [], []
    for k, z in enumerate(np.linspace(1.49, 1.35, 5)):
        for x0, x1, dz in ((-.016, .016, -.022), (.016, -.016, -.022)):
            base = len(verts)
            a, b = front(x0, z, .006), front(x1, z + dz, .006)
            t = Vector((0, 0, .0025))
            verts += [a - t, a + t, b + t, b - t]
            faces.append((base, base + 1, base + 2, base + 3))
    laces = new_object("laces", verts, faces, [rope], rig)
    # Twisted rope belt, knotted at the front with ends hanging down.
    def radius(r, a, z):
        d = Vector((math.sin(a), -math.cos(a), 0))
        hit = shirt_world.ray_cast(Vector((0, -.02, z)), d, .5)
        rr = (hit[3] if hit[0] else .17) + .004 + (.0, .006, .008, .006, .0)[r] * (1 + .35 * math.sin(a * 24))
        return (rr, rr)
    belt = ring_band("belt", lambda z: (0, -.02), [1.046, 1.05, 1.058, 1.066, 1.07], 64, radius, [rope], rig)
    verts, faces = [], []
    knot = front(.055, 1.058, .012)
    for j in range(8):
        a = math.tau * j / 8
        verts.append(knot + Vector((.014 * math.cos(a), -.004 * abs(math.sin(a)), .011 * math.sin(a))))
    verts.append(knot + Vector((0, -.012, 0)))
    faces += [(j, (j + 1) % 8, 8) for j in range(8)]
    for x, length in ((.05, .11), (.064, .075)):
        base = len(verts)
        for j in range(5):
            q = front(x + .004 * j, 1.05 - length * j / 4, .008)
            verts += [q + Vector((-.004, 0, 0)), q + Vector((.004, 0, 0))]
        faces += [(base + 2 * j, base + 2 * j + 1, base + 2 * j + 3, base + 2 * j + 2) for j in range(4)]
    tie = new_object("belt_knot", verts, faces, [rope], rig)
    sewn = [patch(obj, Vector((.075, -.12, 1.30)), Vector((0, -1, 0)), .075, .065, .12, patches[0], rig, 1),
            patch(obj, Vector((-.06, .1, 1.22)), Vector((0, 1, 0)), .11, .085, -.2, patches[1], rig, 2),
            patch(obj, Vector((.27, -.02, 1.43)), Vector((1, -.2, .25)), .05, .045, .3, patches[1], rig, 3)]
    for extra in [slit, laces, belt, tie, *sewn]:
        join(obj, extra)
    return obj


def pants(rig, cloth, cuff_mat, patches):
    obj = clone("Outfit_pants", GARMENTS["canvas_pants"], cloth)
    subdivide(obj, 2)
    mesh = obj.data
    # Baggy, shapeless trousers: room everywhere, bunching on the shins and behind the knees.
    mesh.update()
    normals = [v.normal.copy() for v in mesh.vertices]
    for v, nn in zip(mesh.vertices, normals):
        p = obj.matrix_world @ v.co
        n = Vector((nn.x, nn.y, 0))
        loose = .012 + .01 * smooth01((.75 - p.z) / .35)
        v.co += n * loose
    wrinkle(obj, .009, 7, lambda p: .4 + smooth01((.75 - p.z) / .3) + .6 * smooth01((p.z - .9) / .1))
    # Worn through at the right knee and the back of the left thigh.
    tear_holes(obj, [(Vector((-.15, -.10, .56)), .04, Vector((0, -1, 0))),
                     (Vector((.13, .085, .80)), .03, Vector((0, 1, 0))),
                     (Vector((.17, -.07, .45)), .02, Vector((.4, -1, 0)))], 9)
    fray(obj, .008, 10, lambda p: .38 < p.z < .9)
    # One leg rolled higher than the other.
    cuts = {-1: .345, 1: .315}
    bm = bmesh.new()
    bm.from_mesh(mesh)
    gone = []
    for f in bm.faces:
        c = obj.matrix_world @ f.calc_center_median()
        if c.z < cuts[1 if c.x > 0 else -1]:
            gone.append(f)
    bmesh.ops.delete(bm, geom=gone, context='FACES')
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()

    def wear(p, n):
        dirt = .14 + .14 * grain(p, 11, 4) + .18 * max(0, grain(p, 5, 5)) + .45 * smooth01((.65 - p.z) / .3)
        dirt += .5 * math.exp(-((p.z - .56) / .07) ** 2) * smooth01(-n.y)  # kneeling
        dirt += .35 * smooth01((p.z - .85) / .1) * smooth01(n.y)  # sitting
        fade = .3 * smooth01((p.z - .7) / .3) * smooth01(-n.y) + .15 * max(0, grain(p, 4, 6))
        return dirt, fade, 0.0

    bake_wear(obj, cloth, 3, wear)
    # Rolled-up cuffs, lopsided and loose.
    pts = [obj.matrix_world @ v.co for v in mesh.vertices]
    extras = []
    for side in (-1, 1):
        cut = cuts[side]
        leg = [p for p in pts if abs(p.z - cut) < .03 and p.x * side > 0]
        lowest = min(p.z for p in leg)
        leg = [p for p in leg if p.z < lowest + .012]
        cx = sum(p.x for p in leg) / len(leg)
        cy = sum(p.y for p in leg) / len(leg)
        segs = 32
        prof = []
        for i in range(segs):
            a = math.tau * i / segs
            d = Vector((math.sin(a), -math.cos(a), 0))
            reach = [Vector((p.x - cx, p.y - cy, 0)) for p in leg]
            reach = [o.dot(d) for o in reach if o.length and o.normalized().dot(d) > .85]
            prof.append(max(reach) if reach else .07)
        prof = np.array(prof)
        prof = (prof + np.roll(prof, 1) + np.roll(prof, -1)) / 3
        tall = .05 if side < 0 else .07

        def radius(r, a, z, prof=prof, tall=tall):
            i = int(round(a / math.tau * segs)) % segs
            out = (.0, .012, .016, .014, .004)[r]
            rr = prof[i] + out + .004 * math.sin(a * 5 + r) + .003 * grain((a, r, side), 3)
            return (rr, rr)
        zs = [lowest + .004, lowest - .008, lowest + .02, lowest + tall - .01, lowest + tall]
        band = ring_band("cuff", lambda z, cx=cx, cy=cy: (cx, cy), zs, segs, radius, [cuff_mat], rig)
        for v in band.data.vertices:
            a = math.atan2(v.co.x - cx, -(v.co.y - cy))
            if v.co.z > lowest + .015:
                v.co.z += .012 * math.sin(a + side) + .005 * grain(v.co, 40, side)
        fray(band, .01, 11 + side, lambda p: True)
        extras.append(band)
    extras += [patch(obj, Vector((.15, -.11, .62)), Vector((0, -1, 0)), .085, .1, -.15, patches[0], rig, 4),
               patch(obj, Vector((-.12, .1, .92)), Vector((.2, 1, 0)), .08, .07, .25, patches[1], rig, 5)]
    for extra in extras:
        join(obj, extra)
    return obj


def wraps(rig, cloth, rope, strap):
    obj = clone("Outfit_boots", GARMENTS["canvas_boots"], cloth)
    subdivide(obj)
    # Sacking tied around the feet: puffy, wrinkled, gathered and flared at the ankle tie.
    obj.data.update()
    normals = [v.normal.copy() for v in obj.data.vertices]
    for v, n in zip(obj.data.vertices, normals):
        p = obj.matrix_world @ v.co
        puff = .008 + .006 * abs(grain(p, 30, 2)) + .006 * smooth01((.12 - p.z) / .1)
        if p.z > .19:
            puff += (p.z - .19) * .45
        elif p.z > .16:
            puff -= .01 * (1 - abs(p.z - .175) / .015)
        v.co += n * puff
    wrinkle(obj, .006, 12)
    fray(obj, .02, 13, lambda p: p.z > .2)

    def wear(p, n):
        mud = smooth01((.07 - p.z) / .06)
        return .3 + .15 * grain(p, 12, 7) + .6 * mud + .15 * max(0, grain(p, 5, 8)), .1, 0.0

    bake_wear(obj, cloth, 2, wear)
    pts = world_points(obj)
    tree = BVHTree.FromPolygons(pts, [list(p.vertices) for p in obj.data.polygons])
    for side in (-1, 1):
        leg = [p for p in pts if abs(p.z - .175) < .01 and p.x * side > 0]
        cx = sum(p.x for p in leg) / len(leg)
        cy = sum(p.y for p in leg) / len(leg)
        rad = max((Vector((p.x - cx, p.y - cy, 0)).length for p in leg)) + .002
        verts, faces = [], []
        segs, sides = 28, 6
        for i in range(segs):
            a = math.tau * i / segs
            for j in range(sides):
                b = math.tau * j / sides
                rr = rad + .006 * math.cos(b) + .002 * math.sin(a * 9)
                verts.append((cx + rr * math.sin(a), cy - rr * math.cos(a), .175 + .006 * math.sin(b) + .004 * math.sin(a * 2)))
        for i in range(segs):
            for j in range(sides):
                n, m = (i + 1) % segs, (j + 1) % sides
                faces.append((i * sides + j, n * sides + j, n * sides + m, i * sides + m))
        tie = new_object("tie", verts, faces, [rope], rig)
        join(obj, tie)
        # A strip of old cloth wound around the ankle and over the instep.
        verts, faces = [], []
        steps = 70
        for k in range(steps):
            t = k / (steps - 1)
            a = t * math.tau * 2.2 + side
            z = .05 + .1 * t
            d = Vector((math.sin(a), -math.cos(a), 0))
            for dz in (-.013, .013):
                q = Vector((cx, cy, z + dz + .02 * math.sin(a)))
                hit = tree.ray_cast(q + d * .3, -d, .3)
                verts.append(hit[0] + d * .004 if hit[0] else q + d * .08)
            if k:
                b = 2 * k
                faces.append((b - 2, b - 1, b + 1, b))
        band = new_object("strap", verts, faces, [strap], rig)
        uv = band.data.uv_layers.new()
        for poly in band.data.polygons:
            for li in poly.loop_indices:
                vi = band.data.loops[li].vertex_index
                uv.data[li].uv = (vi // 2 / 12, vi % 2)
        join(obj, band)
    return obj


def prepare(source):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    bpy.context.view_layer.update()
    rig = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
    khaki = textile("OldKhakiCotton", (.62, .58, .44), 55, grime=.22)
    canvas = textile("WornCanvas", (.60, .55, .41), 69, grime=.22)
    cuffcloth = textile("GrimyCuffCanvas", (.44, .39, .29), 70, grime=.35)
    hoodcloth = textile("DirtyCreamCloth", (.70, .66, .53), 31, grime=.2)
    scarfcloth = textile("FadedStripedRag", (.72, .68, .56), 95, ((.30, .25, .19), 7), grime=.2)
    seam = textile("TornSlitShadow", (.22, .19, .14), 17)
    wrapcloth = textile("SackingCloth", (.60, .55, .42), 84, grime=.2)
    strap = textile("OldGreyRag", (.42, .41, .37), 86, grime=.2)
    rope = textile("TwineRope", (.55, .49, .36), 12, grime=.1)
    patches = [stitched_patch("PatchOliveRag", (.40, .41, .30), (.18, .15, .11), 3),
               stitched_patch("PatchBrownSack", (.47, .39, .29), (.78, .74, .62), 8)]
    tree = body_tree(1.35)
    shirt(rig, khaki, seam, rope, patches)
    pants(rig, canvas, cuffcloth, patches)
    wraps(rig, wrapcloth, rope, strap)
    cap = hood(rig, hoodcloth, tree)
    fray(cap, .006, 21, lambda p: p.z > 1.69)  # ragged eye slit
    bake_wear(cap, hoodcloth, 3, lambda p, n: (.1 + .14 * grain(p, 12, 9) + .18 * max(0, grain(p, 5, 10))
                                             + .35 * smooth01(1 - abs(p.z - 1.722) / .03) * smooth01(-n.y - .3),
                                             .4 * smooth01(n.z), 0.0))
    wrap = scarf(rig, scarfcloth, tree)
    fray(wrap, .035, 22, lambda p: p.z < 1.64)
    bake_wear(wrap, scarfcloth, 1, lambda p, n: (.12 + .14 * grain(p, 12, 11) + .18 * max(0, grain(p, 5, 12))
                                               + .4 * smooth01(1 - abs(p.z - 1.66) / .035) * smooth01(-n.y - .4),
                                               .2, 0.0))
    # The hood and bandana are one wearable (the face wrap item).
    for m in cap.data.materials:
        wrap.data.materials.append(m)
    with bpy.context.temp_override(active_object=wrap, selected_editable_objects=[wrap, cap],
                                   object=wrap, selected_objects=[wrap, cap]):
        bpy.ops.object.join()


def review(folder):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 22
    sc.cycles.use_denoising = True
    sc.render.film_transparent = True
    sc.world = bpy.data.worlds.new("Fitting studio")
    sc.world.use_nodes = True
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (.39, .42, .44, 1)
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = .54
    for at, power in (((1.2, -2, 3), 190), ((-1.5, .6, 2.3), 120), ((.4, -2, 2.6), 80)):
        lamp = bpy.data.lights.new("Softbox", 'AREA')
        lamp.energy, lamp.shape, lamp.size = power, 'DISK', 2.2
        obj = bpy.data.objects.new(lamp.name, lamp)
        sc.collection.objects.link(obj)
        obj.location = at
        obj.rotation_euler = (Vector((0, 0, 1)) - obj.location).to_track_quat('-Z', 'Y').to_euler()
    cam = bpy.data.objects.new("Fitting camera", bpy.data.cameras.new("Fitting camera"))
    sc.collection.objects.link(cam)
    cam.data.type = 'ORTHO'
    sc.camera = cam
    models = [o for o in sc.objects if o.type == 'MESH']
    for ob in models:
        # The body colour attribute is the game's clothing-discard mask.
        if ".body" not in ob.name:
            continue
        for mat in ob.data.materials:
            shader = mat.node_tree.nodes.get("Principled BSDF")
            for node in mat.node_tree.nodes:
                if node.type == 'TEX_IMAGE' and node.image and node.image.colorspace_settings.name == 'sRGB':
                    mat.node_tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
                    break
            for link in list(shader.inputs["Alpha"].links):
                mat.node_tree.links.remove(link)
            mask = mat.node_tree.nodes.new("ShaderNodeVertexColor")
            mask.layer_name = ob.data.color_attributes[0].name
            channels = mat.node_tree.nodes.new("ShaderNodeVectorMath")
            channels.operation = 'DOT_PRODUCT'
            # Rolled-up trousers leave the shins bare, so the pants channel (B) stays drawn.
            channels.inputs[1].default_value = (1.0, 0.0, 0.0)
            mat.node_tree.links.new(mask.outputs["Color"], channels.inputs[0])
            total = mat.node_tree.nodes.new("ShaderNodeMath")
            total.operation = 'ADD'
            mat.node_tree.links.new(channels.outputs["Value"], total.inputs[0])
            mat.node_tree.links.new(mask.outputs["Alpha"], total.inputs[1])
            keep = mat.node_tree.nodes.new("ShaderNodeMath")
            keep.operation = 'LESS_THAN'
            keep.inputs[1].default_value = 0.5
            mat.node_tree.links.new(total.outputs[0], keep.inputs[0])
            mat.node_tree.links.new(keep.outputs[0], shader.inputs["Alpha"])

    def shot(label, visible, pos, target, scale, size):
        for obj in models:
            obj.hide_render = obj.name not in visible
        cam.location = pos
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat('-Z', 'Y').to_euler()
        cam.data.ortho_scale = scale
        sc.render.resolution_x, sc.render.resolution_y = size
        sc.render.filepath = str(folder / (label + ".png"))
        bpy.ops.render.render(write_still=True)

    dressed = set(GARMENTS.values()) | {m.name for m in models if m.name.endswith((".body", ".high-poly", ".eyebrow001", ".eyelashes02"))}
    for label, pos in (("front", (.32, -3, 1.23)), ("side", (3, -.06, 1.26)), ("back", (-.25, 3, 1.26))):
        shot(label, dressed, pos, (0, 0, .91), 2.02, (530, 690))
    shot("face", dressed, (.25, -3, 1.66), (0, -.03, 1.62), .55, (480, 480))
    shot("feet", dressed, (.6, -3, .3), (0, 0, .25), .9, (480, 480))


def export(path):
    bpy.ops.object.select_all(action='DESELECT')
    for name in GARMENTS.values():
        bpy.data.objects[name].select_set(True)
    next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE').select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format='GLB', use_selection=True,
                             export_vertex_color='ACTIVE', export_animations=False)


args = sys.argv[sys.argv.index("--") + 1:]
if args[0] == "--review":
    folder = Path(args[2]).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    prepare(Path(args[1]).resolve())
    bpy.ops.wm.save_as_mainfile(filepath=str(folder / "basic_cloth_outfit.blend"))
    review(folder)
elif args[0] == "--export":
    export(Path(args[1]).resolve())
