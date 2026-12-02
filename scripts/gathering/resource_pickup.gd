class_name ResourcePickup
extends RigidBody3D
## A bundle of a resource lying in the world (logs, stone chunks). Tossed out by physics, then settles and
## freezes. Press E while looking at it to put it into the player's inventory; if the inventory is full the
## remainder stays on the ground.

const LAYER := 4   # physics layer 3: pickups (the player does not collide with them)

var item_id: StringName
var amount := 0
var extra := {}          ## per-item data that must survive being dropped (e.g. rounds in a rifle magazine)
var _model: Node3D
var _settle_t := 0.0
var _taken := false


static func create(id: StringName, qty: int, p_extra := {}) -> ResourcePickup:
	var p := ResourcePickup.new()
	p.item_id = id
	p.amount = qty
	p.extra = p_extra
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
	var shape := BoxShape3D.new()
	if d and d.pickup_model:
		_model = d.pickup_model.instantiate()
		add_child(_model)
		var aabb := _aabb(_model)
		shape.size = aabb.size.max(Vector3(0.12, 0.12, 0.12))
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = aabb.get_center()
		add_child(cs)
		for mi in _model.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if item_id == &"stone":   # same broken granite look as the deposits it came from
				(mi as MeshInstance3D).material_overlay = load("res://scripts/gathering/granite_overlay.tres")
	else:
		# no 3D model (clothing, consumables): a small upright card with the item icon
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


func _aabb(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var a := m.transform * m.get_aabb()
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
	var got := who.give(item_id, amount, extra)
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
