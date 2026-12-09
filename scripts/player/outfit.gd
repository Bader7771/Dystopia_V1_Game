class_name Outfit
extends RefCounted
## Shows the clothing a survivor wears. Works on any instance of the survivor model (world body, first-person
## arms, inventory preview). The model contains every wearable piece as its own skinned mesh (see
## tools/blender/make_character.py); worn pieces are shown, the rest hidden, and the body shader discards skin
## under worn clothes.
## Clothing packs (basic cloth outfit, blue hazmat suit) are separate glbs skinned to the same skeleton: their pieces
## are attached to the rig the first time they are worn. The hazmat suit covers the whole body: its hood and gloves
## also hide the head / hand skin (fp_body hide_regions, by bone weights) and the hair, brows and eyes.

const FP_SHADER := preload("res://shaders/fp_body.gdshader")
const SHORTS := "Outfit_shorts"
const BASIC_PACK := "res://assets/models/character/basic_cloth_outfit.glb"
const BASIC_SHIRT := "Outfit_canvas_shirt"
const BASIC_PANTS := "Outfit_canvas_pants"
const BASIC_BOOTS := "Outfit_canvas_boots"
const BASIC_WRAP := "Outfit_facewrap"
const BASIC_PIECES := [BASIC_SHIRT, BASIC_PANTS, BASIC_BOOTS, BASIC_WRAP]
const HAZMAT_PACK := "res://assets/models/character/hazmat_suit.glb"   # tools/blender/make_hazmat_suit.py
const HAZ_SUIT := "Outfit_hazmat_suit"   ## ONE complete suit: hood + visor + gas mask, body, gloves, boots
const HAZMAT_PIECES := [HAZ_SUIT]
const STREET_PACK := "res://assets/models/character/street_clothing.glb"   # tools/blender/make_user_clothing.py
const HEAVY_JACKET := "Outfit_heavy_jacket"     ## open-front black padded jacket (user model)
const BALACLAVA := "Outfit_balaclava"           ## knitted balaclava (user model)
const STREET_PIECES := [HEAVY_JACKET, BALACLAVA]
## pack -> its pieces (attached to the rig when first worn)
const ARMOR_PACK := "res://assets/models/character/survivor_armor.glb"
const PLATE_CARRIER := "Outfit_plate_carrier"
const LEG_GUARDS := "Outfit_leg_guards"
const ARMOR_PIECES := [PLATE_CARRIER, LEG_GUARDS]
const HOCKEY_PACK := "res://assets/models/character/hockey_mask.glb"   # tools/blender/make_hockey_mask.py
const FACE_GUARD := "Outfit_face_guard"   ## hockey-style ivory shell + steel brow bar + strap harness (head bone only)
const HOCKEY_PIECES := [FACE_GUARD]
const PACKS := {BASIC_PACK: BASIC_PIECES, HAZMAT_PACK: HAZMAT_PIECES, STREET_PACK: STREET_PIECES,
	ARMOR_PACK: ARMOR_PIECES, HOCKEY_PACK: HOCKEY_PIECES}
## pieces also drawn on the first-person arms
const FP_PIECES := [BASIC_SHIRT, HAZ_SUIT, HEAVY_JACKET]
static var _pack_assets := {}            ## piece -> [mesh, skin]
const PIECES := ["Outfit_shirt", "Outfit_jacket", "Outfit_pants", "Outfit_boots", "Outfit_helmet", "Outfit_vest",
	"Outfit_gloves", SHORTS, BASIC_SHIRT, BASIC_PANTS, BASIC_BOOTS, BASIC_WRAP, HAZ_SUIT, HEAVY_JACKET, BALACLAVA, PLATE_CARRIER, LEG_GUARDS, FACE_GUARD]
## skin hidden by the bone-weight regions (fp_body hide_regions): bit 1 head + neck, bit 2 hands, bit 4 neck base,
## bit 8 arms
const REGION_HEAD := 1
const REGION_HANDS := 2
const REGION_UPPER := 4         ## neck base and collarbones: hidden only when hood AND jacket enclose them
const REGION_ARMS := 8          ## upper and lower arms (sleeves of an open jacket: the chest stays visible)
const UPPER_BONES := ["spine_03", "clavicle_l", "clavicle_r"]
const REGION_OF := {HAZ_SUIT: REGION_HEAD | REGION_HANDS | REGION_UPPER, HEAVY_JACKET: REGION_ARMS}
const HAND_BONES := ["hand_", "thumb_", "index_", "middle_", "ring_", "pinky_"]
## hair, brows, lashes and eyes: hidden under the hazmat hood
const UNDER_HOOD := ["eyebrow", "eyelashes", "low-poly", "high-poly", "short02"]
## body mask channel hidden by each piece (R shirt, G jacket, B pants, A boots)
const MASK := {
	"Outfit_shirt": Vector4(1, 0, 0, 0), "Outfit_jacket": Vector4(0, 1, 0, 0),
	"Outfit_pants": Vector4(0, 0, 1, 0), "Outfit_boots": Vector4(0, 0, 0, 1),
	BASIC_SHIRT: Vector4(1, 0, 0, 0), BASIC_BOOTS: Vector4(0, 0, 0, 1),  # rolled-up canvas pants leave the shins bare
	HAZ_SUIT: Vector4(1, 1, 1, 1),
}
## clothes that carry their own mask (R = under the chest armour), hidden there while the armour is worn
const UNDER_ARMOUR := ["Outfit_jacket", "Outfit_shirt", BASIC_SHIRT]
const ARMOUR := "Outfit_vest"
## Worn look: shared with the icon renders (tools/blender/make_survival_assets.py CLOTH_TINT).
const TINTS := {"Outfit_shirt": Color(0.86, 0.8, 0.68), SHORTS: Color(0.53, 0.47, 0.37),
	"Outfit_helmet": Color(0.38, 0.34, 0.3), "Outfit_vest": Color(0.62, 0.55, 0.45), "Outfit_gloves": Color(0.28, 0.25, 0.22)}
## never drawn on the first-person arms (only the arms, hands, gloves and sleeves are)
const VIEW_HIDDEN := ["eyebrow", "eyelashes", "low-poly", "high-poly", "short02", "outfit_pants", "outfit_boots", "outfit_shorts",
	"outfit_helmet", "outfit_vest", "outfit_balaclava"]


static func piece_of(mi: Node) -> String:
	var nm := String(mi.name)
	for p in PIECES:
		if nm.begins_with(p):
			return p
	return ""


## Replace imported materials with the body shader (keeps the textures) and tag meshes.
## clip_mode: 0 full body, 2 first-person arms.
static func prepare(root: Node, clip_mode: int, shadow: int) -> void:
	root.set_meta("outfit_clip", clip_mode)
	root.set_meta("outfit_shadow", shadow)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		_prepare_mesh(mi, clip_mode, shadow)
	apply(root, [])


static func _prepare_mesh(mi: MeshInstance3D, clip_mode: int, shadow: int) -> void:
	mi.cast_shadow = shadow
	var nm := String(mi.name).to_lower()
	var piece := piece_of(mi)
	mi.set_meta("piece", piece)
	mi.set_meta("is_body", piece == "" and nm.contains("body"))
	if clip_mode == 2:
		for h in VIEW_HIDDEN:
			if nm.contains(h):
				mi.set_meta("never_show", true)
				mi.visible = false
	var body: bool = mi.get_meta("is_body")
	var sleeve_weights := clip_mode == 2 and piece != "" and mi.skin != null
	if body:
		_add_region_uv2(mi, false)
	elif sleeve_weights:
		_add_region_uv2(mi, true)
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if src and src.resource_name.begins_with("HazmatVisor"):
			mi.set_surface_override_material(s, _visor_material())
			continue
		var m := ShaderMaterial.new()
		m.shader = FP_SHADER
		m.set_shader_parameter("clip_mode", clip_mode)
		if src:
			m.set_shader_parameter("roughness", src.roughness)
			m.set_shader_parameter("metallic", src.metallic)
			m.set_shader_parameter("albedo_tex", src.albedo_texture)
			m.set_shader_parameter("albedo_color", src.albedo_color * TINTS.get(piece, Color.WHITE))
			if src.normal_enabled and src.normal_texture:
				m.set_shader_parameter("normal_tex", src.normal_texture)
				m.set_shader_parameter("has_normal", true)
			if src.roughness_texture:      # skin: glTF metallicRoughness (roughness in G)
				m.set_shader_parameter("roughness_tex", src.roughness_texture)
				m.set_shader_parameter("has_rough", true)
				m.set_shader_parameter("specular", 0.31)
				if mi.get_meta("is_body"):
					m.set_shader_parameter("skin_finish", true)
			m.set_shader_parameter("alpha_cut", src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)
		if piece == SHORTS:
			m.set_shader_parameter("roughness", 0.95)
		m.set_shader_parameter("use_mask", mi.get_meta("is_body") or piece in UNDER_ARMOUR)
		m.set_shader_parameter("body_arm_weights", body)
		m.set_shader_parameter("sleeve_weights", sleeve_weights)
		mi.set_surface_override_material(s, m)


static var _region_meshes := {}          ## source mesh -> copy with the region weights in UV2

## The body has no vertex-colour channel for the head or the hands, so the hazmat hood and gloves hide that skin
## by bone weight: UV2.x = weight on head / neck (+ 2 x eighths of neck-base / collarbone weight), UV2.y = weight
## on hand / finger bones (+ 2 x eighths of upper / lower arm weight: the open heavy jacket's sleeves) (fp_body
## hide_regions).
## For first-person clothes UV2.x is the combined arm and hand weight. For the skin the shader
## derives that mask from the same packed weights used by the full-body material.
static func _add_region_uv2(mi: MeshInstance3D, arms: bool) -> void:
	if mi.skin == null or mi.mesh == null:
		return
	var key := [mi.mesh, arms]
	if _region_meshes.has(key):
		mi.mesh = _region_meshes[key]
		return
	var src := mi.mesh as ArrayMesh
	if src == null:
		return
	var skel := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	var kind := PackedInt32Array()
	kind.resize(mi.skin.get_bind_count())
	for i in mi.skin.get_bind_count():
		var bone := String(mi.skin.get_bind_name(i))
		if bone == "" and skel:
			bone = skel.get_bone_name(mi.skin.get_bind_bone(i))
		if arms:
			if bone.begins_with("upperarm_") or bone.begins_with("lowerarm_"):
				kind[i] = REGION_HEAD
			for h in HAND_BONES:
				if bone.begins_with(h):
					kind[i] = REGION_HEAD
		elif bone == "head" or bone == "neck_01":
			kind[i] = REGION_HEAD
		elif bone in UPPER_BONES:
			kind[i] = REGION_UPPER
		elif bone.begins_with("upperarm_") or bone.begins_with("lowerarm_"):
			kind[i] = REGION_ARMS
		else:
			for h in HAND_BONES:
				if bone.begins_with(h):
					kind[i] = REGION_HANDS
	var out := ArrayMesh.new()
	out.blend_shape_mode = src.blend_shape_mode
	for bi in src.get_blend_shape_count():
		out.add_blend_shape(src.get_blend_shape_name(bi))
	for si in src.get_surface_count():
		var arr := src.surface_get_arrays(si)
		var bones = arr[Mesh.ARRAY_BONES]
		var weights = arr[Mesh.ARRAY_WEIGHTS]
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n := verts.size()
		var uv2 := PackedVector2Array()
		uv2.resize(n)
		if bones != null and weights != null and n > 0:
			var per: int = bones.size() / n
			for v in n:
				var r := Vector2.ZERO
				var up := 0.0
				var arm := 0.0
				for k in per:
					var b: int = bones[v * per + k]
					if b < kind.size():
						if kind[b] == REGION_HEAD:
							r.x += weights[v * per + k]
						elif kind[b] == REGION_HANDS:
							r.y += weights[v * per + k]
						elif kind[b] == REGION_UPPER:
							up += weights[v * per + k]
						elif kind[b] == REGION_ARMS:
							arm += weights[v * per + k]
				# each channel packs two weights: one in [0, 1], plus 2 * (a second one in eighths)
				#   x: head + neck, and neck base / collarbones   y: hands, and upper / lower arms
				r.x = minf(r.x, 0.999) + 2.0 * roundf(clampf(up, 0.0, 1.0) * 8.0)
				r.y = minf(r.y, 0.999) + 2.0 * roundf(clampf(arm, 0.0, 1.0) * 8.0)
				uv2[v] = r
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arr[c] = null                # unused exporter extras (their format flags would have to be carried over)
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if bones != null and n > 0 and bones.size() / n == 8 else 0
		out.add_surface_from_arrays(src.surface_get_primitive_type(si), arr, src.surface_get_blend_shape_arrays(si), {}, flags)
		out.surface_set_material(si, src.surface_get_material(si))
		out.surface_set_name(si, src.surface_get_name(si))
	_region_meshes[key] = out
	mi.mesh = out


static var _visor: StandardMaterial3D

## Smoky glass: the gas mask shows through it.
static func _visor_material() -> StandardMaterial3D:
	if _visor == null:
		_visor = StandardMaterial3D.new()
		_visor.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_visor.albedo_color = Color(0.04, 0.05, 0.06, 0.74)
		_visor.roughness = 0.08
		_visor.metallic_specular = 0.8
		_visor.cull_mode = BaseMaterial3D.CULL_BACK
		# the suit is one mesh, so the hood can no longer be hidden for the first-person camera: the glass fades
		# out right in front of the eyes instead (the cloth there is clipped by fp_body clip_mode 1)
		_visor.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		_visor.distance_fade_min_distance = 0.4
		_visor.distance_fade_max_distance = 0.6
	return _visor


static func _attach_piece(root: Node, piece: String) -> void:
	var clip_mode: int = root.get_meta("outfit_clip", 0)
	if clip_mode == 2 and not piece in FP_PIECES:
		return
	var skeletons := root.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return
	var rig := skeletons[0] as Skeleton3D
	if rig.has_node(NodePath(piece)):
		return
	if not _pack_assets.has(piece):
		for path in PACKS:
			if piece in PACKS[path]:
				var pack := (load(path) as PackedScene).instantiate()
				for source: MeshInstance3D in pack.find_children("*", "MeshInstance3D", true, false):
					_pack_assets[String(source.name)] = [source.mesh, source.skin]
				pack.free()
	if not _pack_assets.has(piece):
		push_warning("Outfit: no mesh for %s" % piece)
		return
	var asset: Array = _pack_assets[piece]
	var mesh := MeshInstance3D.new()
	mesh.name = piece
	mesh.mesh = asset[0]
	mesh.skin = asset[1]
	mesh.skeleton = NodePath("..")
	rig.add_child(mesh)
	_prepare_mesh(mesh, clip_mode, root.get_meta("outfit_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))


## Show the pieces for the worn item ids.
static func apply(root: Node, worn: Array) -> void:
	var meshes := {}
	var tints := {}
	for id in worn:
		var d: ItemData = Items.get_item(id)
		if d and d.outfit_mesh != "":
			meshes[d.outfit_mesh] = true
			tints[d.outfit_mesh] = d.outfit_tint
	var mask := Vector4.ZERO
	for p in meshes:
		mask += MASK.get(p, Vector4.ZERO)
	var visible := meshes.duplicate()
	if visible.has("Outfit_jacket"):
		visible.erase("Outfit_shirt")
		visible.erase(BASIC_SHIRT)
	# The starter shorts are part of the base outfit, outside the inventory.
	if not visible.has("Outfit_pants") and not visible.has(BASIC_PANTS) and not visible.has(HAZ_SUIT):
		visible[SHORTS] = true
	var regions := 0
	for p in meshes:
		regions |= REGION_OF.get(p, 0)
	if root.get_meta("outfit_clip", 0) == 2:
		# first person: the arm fills the sleeve's open end at the view cut (hands stay hidden in the gloves)
		regions &= ~REGION_ARMS
		if meshes.has(HAZ_SUIT):
			mask = Vector4(0, 0, mask.z, mask.w)
	for path in PACKS:
		for piece in PACKS[path]:
			if visible.has(piece):
				_attach_piece(root, piece)
	for c in root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.get_meta("never_show", false):
			continue
		var piece: String = mi.get_meta("piece", "")
		if piece != "":
			mi.visible = visible.has(piece)
			for s in mi.get_surface_override_material_count():
				var tm := mi.get_surface_override_material(s) as ShaderMaterial
				if tm:
					tm.set_shader_parameter("recolor", tints.get(piece, Color.WHITE))
			if piece in UNDER_ARMOUR:
				var cut := Vector4(1, 0, 0, 0) if visible.has(ARMOUR) else Vector4.ZERO
				for s in mi.get_surface_override_material_count():
					var m := mi.get_surface_override_material(s) as ShaderMaterial
					if m:
						m.set_shader_parameter("hide_mask", cut)
		elif mi.get_meta("is_body", false):
			for s in mi.get_surface_override_material_count():
				var m := mi.get_surface_override_material(s) as ShaderMaterial
				if m:
					m.set_shader_parameter("hide_mask", mask)
					m.set_shader_parameter("hide_regions", regions)
		else:
			var nm := String(mi.name).to_lower()
			for h in UNDER_HOOD:
				if nm.contains(h):
					mi.visible = regions & REGION_HEAD == 0


const HEAD_PARTS := ["eyebrow", "eyelashes", "low-poly", "high-poly", "short02", "outfit_helmet", "outfit_facewrap",
	"outfit_balaclava", "outfit_face_guard"]

## Hair / eyes / brows: keep their shadow but stop drawing them (camera about to enter the head).
static func hide_head(root: Node) -> void:
	for c in root.find_children("*", "MeshInstance3D", true, false):
		var nm := String(c.name).to_lower()
		for h in HEAD_PARTS:
			if nm.contains(h):
				(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


static func set_clip(root: Node, clip_mode: int) -> void:
	root.set_meta("outfit_clip", clip_mode)
	for c in root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		for s in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(s) as ShaderMaterial
			if m:
				m.set_shader_parameter("clip_mode", clip_mode)


static func set_shadow(root: Node, shadow: int) -> void:
	if root.has_meta("outfit_shadow"):
		root.set_meta("outfit_shadow", shadow)
	for c in root.find_children("*", "MeshInstance3D", true, false):
		(c as MeshInstance3D).cast_shadow = shadow
