class_name Outfit
extends RefCounted
## Shows the clothing a survivor wears. Works on any instance of the survivor model (world body, first-person
## arms, inventory preview). The model contains every wearable piece as its own skinned mesh (see
## tools/blender/make_character.py); worn pieces are shown, the rest hidden, and the body shader discards skin
## under worn clothes. The linen shorts are always worn unless trousers cover them.

const FP_SHADER := preload("res://shaders/fp_body.gdshader")
const SHORTS := "Outfit_shorts"
const BASIC_PACK := "res://assets/models/character/basic_cloth_outfit.glb"
const BASIC_SHIRT := "Outfit_canvas_shirt"
const BASIC_PANTS := "Outfit_canvas_pants"
const BASIC_BOOTS := "Outfit_canvas_boots"
const BASIC_WRAP := "Outfit_facewrap"
const BASIC_PIECES := [BASIC_SHIRT, BASIC_PANTS, BASIC_BOOTS, BASIC_WRAP]
static var _basic_assets := {}
const PIECES := ["Outfit_shirt", "Outfit_jacket", "Outfit_pants", "Outfit_boots", "Outfit_helmet", "Outfit_vest",
	"Outfit_gloves", SHORTS, BASIC_SHIRT, BASIC_PANTS, BASIC_BOOTS, BASIC_WRAP]
## body mask channel hidden by each piece (R shirt, G jacket, B pants, A boots)
const MASK := {
	"Outfit_shirt": Vector4(1, 0, 0, 0), "Outfit_jacket": Vector4(0, 1, 0, 0),
	"Outfit_pants": Vector4(0, 0, 1, 0), "Outfit_boots": Vector4(0, 0, 0, 1),
	BASIC_SHIRT: Vector4(1, 0, 0, 0), BASIC_BOOTS: Vector4(0, 0, 0, 1),  # rolled-up canvas pants leave the shins bare
}
## clothes that carry their own mask (R = under the chest armour), hidden there while the armour is worn
const UNDER_ARMOUR := ["Outfit_jacket", "Outfit_shirt", BASIC_SHIRT]
const ARMOUR := "Outfit_vest"
## Worn look: shared with the icon renders (tools/blender/make_survival_assets.py CLOTH_TINT).
const TINTS := {"Outfit_shirt": Color(0.86, 0.8, 0.68), SHORTS: Color(0.36, 0.33, 0.27),
	"Outfit_helmet": Color(0.38, 0.34, 0.3), "Outfit_vest": Color(0.62, 0.55, 0.45), "Outfit_gloves": Color(0.28, 0.25, 0.22)}
## never drawn on the first-person arms (only the arms, hands, gloves and sleeves are)
const VIEW_HIDDEN := ["eyebrow", "eyelashes", "low-poly", "high-poly", "short02", "outfit_pants", "outfit_boots", "outfit_shorts",
	"outfit_helmet", "outfit_vest"]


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
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as BaseMaterial3D
		var m := ShaderMaterial.new()
		m.shader = FP_SHADER
		m.set_shader_parameter("clip_mode", clip_mode)
		if src:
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
		mi.set_surface_override_material(s, m)


static func _attach_basic(root: Node, piece: String) -> void:
	var clip_mode: int = root.get_meta("outfit_clip", 0)
	if clip_mode == 2 and piece != BASIC_SHIRT:
		return
	var skeletons := root.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return
	var rig := skeletons[0] as Skeleton3D
	if rig.has_node(NodePath(piece)):
		return
	if _basic_assets.is_empty():
		var pack := (load(BASIC_PACK) as PackedScene).instantiate()
		for source: MeshInstance3D in pack.find_children("*", "MeshInstance3D", true, false):
			_basic_assets[String(source.name)] = [source.mesh, source.skin]
		pack.free()
	var asset: Array = _basic_assets[piece]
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
	if not visible.has("Outfit_pants") and not visible.has(BASIC_PANTS):
		visible[SHORTS] = true
	for piece in BASIC_PIECES:
		if visible.has(piece):
			_attach_basic(root, piece)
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


const HEAD_PARTS := ["eyebrow", "eyelashes", "low-poly", "high-poly", "short02", "outfit_helmet", "outfit_facewrap"]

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
