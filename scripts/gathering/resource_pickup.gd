class_name ResourcePickup
extends RigidBody3D
## An item or stack lying in the world. Tossed out by physics, then settles and
## freezes. Press E while looking at it to put it into the player's inventory; if the inventory is full the
## remainder stays on the ground.

const LAYER := 4   # physics layer 3: pickups (the player does not collide with them)

var item_id: StringName
var amount := 0
var extra := {}          ## per-item data that must survive being dropped (e.g. rounds in a rifle magazine)
var claim: Callable
var _model_override: PackedScene
var _settle_t := 0.0
var _taken := false


static func create(id: StringName, qty: int, p_extra := {}, model_override: PackedScene = null) -> ResourcePickup:
	var p := ResourcePickup.new()
	p.item_id = id
	p.amount = qty
	p.extra = p_extra
	p._model_override = model_override
	return p


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 1 | LAYER
	mass = 6.0
	continuous_cd = true
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 1.0
	physics_material_override.bounce = 0.05
	angular_damp = 2.0
	linear_damp = 0.4
	var d: ItemData = Items.get_item(item_id)
	var pickup_model := _model_override
	if pickup_model == null and d:
		pickup_model = d.pickup_model
	var shape := BoxShape3D.new()
	if pickup_model:
		var model := pickup_model.instantiate() as Node3D
		add_child(model)
		var meshes := model.find_children("*", "MeshInstance3D", true, false)
		var aabb := _mesh_bounds(meshes)
		shape.size = aabb.size.max(Vector3(0.12, 0.12, 0.12))
		if item_id == SmokingSession.PACK and SmokingSession.remaining(extra) == 0:
			for mesh in meshes:
				if String(mesh.name).begins_with("Packed"):
					mesh.hide()
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = aabb.get_center()
		add_child(cs)
		for mi in meshes:
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if _model_override == null and item_id == &"stone":   # match the natural stone deposits
				(mi as MeshInstance3D).material_overlay = load("res://scripts/gathering/granite_overlay.tres")
	else:
		# Pickups without a model can use an upright card with the item icon.
		if d and d.icon:
			var sp := Sprite3D.new()
			sp.texture = d.icon
			sp.pixel_size = 0.0016
			sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			sp.shaded = true
			sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
			sp.position.y = 0.2
			add_child(sp)
		shape.size = Vector3(0.3, 0.2, 0.3)
		var cs2 := CollisionShape3D.new()
		cs2.shape = shape
		add_child(cs2)
	add_to_group("pickups")


func _mesh_bounds(meshes: Array[Node]) -> AABB:
	# Imported models can scale or offset a mesh through several parent nodes.
	var to_local_space := global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for mi in meshes:
		var m := mi as MeshInstance3D
		var a := (to_local_space * m.global_transform) * m.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out


func _physics_process(delta: float) -> void:
	if freeze:
		return
	_settle_t += delta
	if (_settle_t > 1.2 and linear_velocity.length() < 0.15) or _settle_t > 6.0 or global_position.y < -20.0:
		freeze = true
		set_physics_process(false)


func display_name() -> String:
	var d: ItemData = Items.get_item(item_id)
	return d.display_name if d else String(item_id)


func interact_prompt() -> String:
	return "Collect %s  ×%d" % [display_name(), amount]


func interact(who: PlayerInteraction) -> void:
	if _taken:
		return
	var got: int = claim.call(who, amount, extra) if claim.is_valid() else who.give(item_id, amount, extra)
	if got <= 0:
		return
	amount -= got
	Sfx.play("pickup_" + String(item_id) if Sfx.has_sound("pickup_" + String(item_id)) else "cloth", -2.0)
	if amount <= 0:
		_taken = true
		collision_layer = 0
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector3.ONE * 0.05, 0.18).set_ease(Tween.EASE_IN)
		tw.tween_callback(queue_free)
