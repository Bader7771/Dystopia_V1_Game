"""Game skin texture set for the MPFB survivor body (imported by make_character.py).

From the MakeHuman diffuse it builds, in the body's own UV layout (so every outfit mask and the rig stay valid):
    T_Survivor_Skin_BC.png   base colour: bald scalp (painted hair removed), warm brown grade, light jaw stubble,
                             soft ambient occlusion in the creases (no directional light)
    T_Survivor_Skin_ORM.png  R ambient occlusion, G roughness (oily forehead / nose / scalp, matte palms), B metal 0
    T_Survivor_Skin_N.png    tangent-space normal, OpenGL (+Y): pores + painted skin detail
Everything is measured in world space through a baked position map, so the regions follow the mesh, not
hand-placed UV boxes. Target look: the Rust Legacy survivor reference (source_assets/reference/).
"""
import bpy, os
import numpy as np

RES = 2048
# Median sRGB texture color for the medium-light brown skin grade.
SKIN_COLOR = np.array([0.616, 0.493, 0.437], dtype=np.float32)


# ------------------------------------------------------------------------------------------------ numpy helpers
def _img_to_np(im):
    w, h = im.size
    a = np.empty(w * h * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(h, w, 4)


def _np_to_img(name, arr, path, non_color):
    h, w = arr.shape[:2]
    im = bpy.data.images.new(name, w, h, alpha=False, float_buffer=False)
    if non_color:
        im.colorspace_settings.name = 'Non-Color'
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[..., :arr.shape[2]] = np.clip(arr, 0, 1)
    im.pixels.foreach_set(rgba.ravel())
    im.filepath_raw = path
    im.file_format = 'PNG'
    im.save()
    return im


def _blur(a, r):
    """Box blur of radius r (separable, edge-clamped), applied twice ~ gaussian."""
    if r < 1:
        return a
    for _ in range(2):
        for ax in (0, 1):
            pad = [(0, 0)] * a.ndim
            pad[ax] = (r + 1, r)
            c = np.cumsum(np.pad(a, pad, mode='edge'), axis=ax)
            hi = np.take(c, np.arange(2 * r + 1, c.shape[ax]), axis=ax)
            lo = np.take(c, np.arange(0, c.shape[ax] - 2 * r - 1), axis=ax)
            a = (hi - lo) / (2 * r + 1)
    return a


def _pushpull(img, w):
    """Fill pixels with weight 0 from their valid neighbours (pyramid push-pull inpainting)."""
    levels = []
    I = img * w[..., None]
    W = w.astype(np.float32)
    while min(W.shape) > 1:
        levels.append((I, W))
        I = I[0::2, 0::2] + I[1::2, 0::2] + I[0::2, 1::2] + I[1::2, 1::2]
        W = W[0::2, 0::2] + W[1::2, 0::2] + W[0::2, 1::2] + W[1::2, 1::2]
    C = I / np.maximum(W, 1e-6)[..., None]
    for I, W in reversed(levels):
        up = _blur(np.repeat(np.repeat(C, 2, 0), 2, 1), 1)
        a = np.clip(W, 0, 1)[..., None]
        C = (I / np.maximum(W, 1e-6)[..., None]) * a + up * (1 - a)
    return C


def _smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _noise(shape, r, seed):
    g = np.random.default_rng(seed).standard_normal(shape).astype(np.float32)
    g = _blur(g, r)
    return g / (g.std() + 1e-6)


# ------------------------------------------------------------------------------------------------ baking
def _bake(body, kind, keep_visible=()):
    """Cycles bake into a float image in the body's UV layout. kind: 'POS' (world position) or 'AO'."""
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    sc.cycles.samples = 1 if kind == 'POS' else 64
    sc.render.bake.margin = 8
    im = bpy.data.images.new("_bake_" + kind, RES, RES, alpha=True, float_buffer=True)
    im.generated_color = (0, 0, 0, 0)
    mat = bpy.data.materials.new("_bake_mat")
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    if kind == 'POS':
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        add = nt.nodes.new("ShaderNodeVectorMath"); add.operation = 'ADD'
        add.inputs[1].default_value = (2.0, 2.0, 0.0)          # keep the colour positive
        em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(geo.outputs["Position"], add.inputs[0])
        nt.links.new(add.outputs["Vector"], em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
    else:
        bs = nt.nodes.new("ShaderNodeBsdfDiffuse")
        nt.links.new(bs.outputs["BSDF"], out.inputs["Surface"])
    tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = im
    nt.nodes.active = tex
    saved = list(body.data.materials)
    body.data.materials.clear(); body.data.materials.append(mat)
    hidden = {}
    for o in sc.objects:
        if o.type == 'MESH' and o is not body:
            hidden[o.name] = o.hide_render
            o.hide_render = o.name not in keep_visible
    for o in sc.objects:
        o.select_set(o is body)
    bpy.context.view_layer.objects.active = body
    if kind == 'AO':
        sc.world = sc.world or bpy.data.worlds.new("bake_world")
        sc.world.light_settings.distance = 0.12        # creases and sockets, not whole limbs
        sc.cycles.samples = 64
        bpy.ops.object.bake(type='AO', margin=8)
    else:
        bpy.ops.object.bake(type='EMIT', margin=8)
    body.data.materials.clear()
    for m in saved:
        body.data.materials.append(m)
    for n, v in hidden.items():
        bpy.data.objects[n].hide_render = v
    a = _img_to_np(im)[::-1].copy()       # row 0 = top of the texture (v = 1)
    bpy.data.images.remove(im); bpy.data.materials.remove(mat)
    if kind == 'POS':
        a[..., 0] -= 2.0; a[..., 1] -= 2.0
    return a


# ------------------------------------------------------------------------------------------------ build
def build(body, armature, eyes, diffuse_path, out_dir, report=print):
    os.makedirs(out_dir, exist_ok=True)
    src = bpy.data.images.load(diffuse_path)
    if tuple(src.size) != (RES, RES):
        src.scale(RES, RES)
    base = _img_to_np(src)[::-1][..., :3].copy()

    pos = _bake(body, 'POS')
    covered = pos[..., 3] > 0.5
    P = pos[..., :3]
    x, y, z = P[..., 0], P[..., 1], P[..., 2]

    # landmarks (world, Z up, character faces -Y)
    mw = armature.matrix_world
    neck_top = (mw @ armature.data.bones["head"].head_local)
    eye_c = sum((eyes.matrix_world @ v.co for v in eyes.data.vertices), neck_top * 0) / len(eyes.data.vertices)
    top_z = float(z[covered].max())
    head = covered & (z > neck_top.z - 0.03)
    hc_y = float(np.median(y[head]))
    report("SKIN landmarks: neck_top z %.3f, eyes z %.3f y %.3f, top z %.3f, head y %.3f" %
           (neck_top.z, eye_c.z, eye_c.y, top_z, hc_y))

    lum = base @ np.array([0.3, 0.55, 0.15], dtype=np.float32)
    face = head & (y < eye_c.y + 0.03) & (z < eye_c.z) & (z > eye_c.z - 0.09)
    face_lum = float(np.median(lum[face]))

    # --- bald scalp: hair is the dark paint above the brows / behind the ears -----------------------------
    scalp_zone = head & ((z > eye_c.z + 0.045) | ((y > hc_y - 0.01) & (z > neck_top.z - 0.02))
                         | ((np.abs(x) > 0.058) & (z > eye_c.z - 0.035) & (y > eye_c.y + 0.035)))   # sideburns
    scalp_zone = _blur(scalp_zone.astype(np.float32), 3) > 0.5
    hair = scalp_zone * _smooth(face_lum * 0.97 - lum, 0.0, face_lum * 0.3)
    hair = np.clip(_blur(np.clip(hair * 1.6, 0, 1), 4) * 1.4, 0, 1)
    report("SKIN hair pixels removed: %d (face lum %.3f)" % (int((hair > 0.5).sum()), face_lum))
    valid = (covered & (hair < 0.05)).astype(np.float32)
    fill = _pushpull(base, valid)
    # skin micro-variation for the filled scalp: multi-scale noise, a little blotchy like real skin
    var = 1.0 + 0.035 * _noise(lum.shape, 1, 3) + 0.04 * _noise(lum.shape, 12, 4) + 0.03 * _noise(lum.shape, 40, 5)
    scalp_col = fill * var[..., None]
    # freshly shaved: a faint cooler shadow where the hair was thickest
    shadow = 1.0 - 0.05 * hair * _smooth(_noise(lum.shape, 0, 6), -0.5, 1.5)
    scalp_col *= shadow[..., None]
    col = base * (1 - hair[..., None]) + scalp_col * hair[..., None]

    # Grade the whole UV atlas before applying scene lighting. Retain the painted skin detail
    # while setting one undertone for the face, body and first-person hands.
    source_luma = col @ np.array([0.30, 0.55, 0.15], dtype=np.float32)
    median = max(0.001, float(np.median(source_luma[covered])))
    tone = (np.maximum(source_luma, 0.0) / median) ** 0.60
    source_chroma = col / np.maximum(source_luma[..., None], 0.015)
    neutral_chroma = np.median(source_chroma[covered], axis=0)
    local_chroma = np.clip(source_chroma - neutral_chroma, -0.45, 0.45)
    col = np.clip(tone[..., None] * (SKIN_COLOR + 0.072 * local_chroma), 0, 1)

    # --- light stubble on jaw, chin, upper lip -----------------------------------------------------------
    front = _smooth(hc_y + 0.03 - y, 0.0, 0.03)
    jaw = head & (z < eye_c.z - 0.045) & (z > neck_top.z - 0.06)
    jaw_f = jaw * front * _smooth(z, neck_top.z - 0.06, neck_top.z - 0.025)
    # keep the lips clean: ellipse round the mouth
    mz = eye_c.z - 0.078
    lips = ((x / 0.028) ** 2 + ((z - mz) / 0.011) ** 2) < 1.0
    stub = _blur((jaw_f * (~lips)).astype(np.float32), 6)
    # stubble: soft, irregular grain (single-pixel dots read as a printed pattern once magnified)
    dots = np.clip(0.5 + 0.35 * _noise(lum.shape, 1, 7) + 0.25 * _noise(lum.shape, 4, 17), 0, 1)
    col *= (1.0 - stub * (0.08 + 0.14 * dots))[..., None]

    # --- ambient occlusion (creases, eye sockets, armpits): soft, not a baked light ----------------------
    ao = _bake(body, 'AO', keep_visible=(eyes.name,))[..., 0]
    ao = np.where(covered, ao, 1.0)
    ao = _pushpull(ao[..., None], covered.astype(np.float32))[..., 0]
    col *= (0.73 + 0.27 * ao ** 0.85)[..., None]
    col = np.where(covered[..., None], col, _pushpull(col, covered.astype(np.float32)))

    # --- roughness: oily forehead / nose / scalp, matte hands and soles ----------------------------------
    rough = np.full(lum.shape, 0.55, dtype=np.float32)
    tzone = head & (z > eye_c.z - 0.06) & ((x / 0.03) ** 2 < 1.0 + (z > eye_c.z + 0.02) * 30)
    rough -= 0.12 * _blur(tzone.astype(np.float32), 10)
    rough -= 0.07 * _blur(scalp_zone.astype(np.float32), 8)
    rough -= 0.06 * _smooth(z, 1.25, 1.45) * (~head)          # shoulders / upper chest catch the sun
    rough += 0.06 * stub
    rough += 0.08 * _noise(lum.shape, 6, 8) * 0.5
    hands_feet = covered & ((z < 0.12) | (np.abs(x) > 0.62))
    rough += 0.15 * _blur(hands_feet.astype(np.float32), 6)
    rough = np.clip(rough, 0.32, 0.9)

    # --- normal: pores + the painted detail of the texture as height -------------------------------------
    hp = lum - _blur(lum, 2)                                   # fine painted detail: wrinkles, knuckles
    pores = _noise(lum.shape, 0, 9) * 0.7 + _noise(lum.shape, 1, 10) * 0.3
    h = hp * 0.9 + pores * 0.0045
    h = np.where(covered, h, 0.0)
    gy, gx = np.gradient(h)
    k = 6.0
    n = np.dstack([-gx * k, gy * k, np.ones_like(h)])          # +V = up in the image (OpenGL green)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    nrm = n * 0.5 + 0.5

    flip = lambda a: a[::-1]
    bc = _np_to_img("T_Survivor_Skin_BC", flip(col), os.path.join(out_dir, "T_Survivor_Skin_BC.png"), False)
    orm = np.dstack([ao, rough, np.zeros_like(rough)])
    om = _np_to_img("T_Survivor_Skin_ORM", flip(orm), os.path.join(out_dir, "T_Survivor_Skin_ORM.png"), True)
    nm = _np_to_img("T_Survivor_Skin_N", flip(nrm), os.path.join(out_dir, "T_Survivor_Skin_N.png"), True)
    report("SKIN roughness mean %.2f (min %.2f max %.2f), AO mean %.2f" %
           (float(rough[covered].mean()), float(rough[covered].min()), float(rough[covered].max()), float(ao[covered].mean())))

    # --- delivery material (glTF: base colour, metallicRoughness from ORM G/B, normal) -------------------
    m = bpy.data.materials.new("Survivor.skin")
    nt = m.node_tree
    bsdf = next(nd for nd in nt.nodes if nd.type == 'BSDF_PRINCIPLED')
    t_bc = nt.nodes.new("ShaderNodeTexImage"); t_bc.image = bc
    t_orm = nt.nodes.new("ShaderNodeTexImage"); t_orm.image = om
    t_n = nt.nodes.new("ShaderNodeTexImage"); t_n.image = nm
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(t_bc.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(t_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    nt.links.new(t_n.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Subsurface Weight"].default_value = 0.15
    bsdf.inputs["Subsurface Scale"].default_value = 0.01
    body.data.materials.clear()
    body.data.materials.append(m)
    return m
