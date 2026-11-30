class_name RockResourceNode
extends ResourceNode
## A mineable stone deposit: a bare, pale granite boulder (decorative rocks are mossy and darker).
## Hits chip it and shake it; at zero health it cracks apart into stone pickups.

var body: StaticBody3D
var mesh_inst: MeshInstance3D
var _home: Vector3
var _pos: Vector3
var _shake_tw: Tween


func _init(b: StaticBody3D, mi: MeshInstance3D, mgr: ResourceManager, rng: RandomNumberGenerator, size: float) -> void:
	body = b
	mesh_inst = mi
	manager = mgr
	_home = mi.position
	_pos = b.global_position
	display_name = "Stone Deposit"
	max_health = roundf(lerpf(110.0, 160.0, size))
	health = max_health
	tool = &"stone_pickaxe"
	yield_item = &"stone"
	yield_amount = int(lerpf(30.0, 50.0, size)) + rng.randi_range(0, 6)
	body.set_meta("resource", self)


func world_position() -> Vector3:
	return _pos


func _on_hit(point: Vector3, normal: Vector3, from: Vector3) -> void:
	Sfx.play_at("pick_hit", point, 0.0)
	ImpactFX.stone_chips(manager, point, normal)
	var away := Vector3(point.x - from.x, 0, point.z - from.z).normalized() * 0.03
	if _shake_tw and _shake_tw.is_valid():
		_shake_tw.kill()
	mesh_inst.position = _home
	_shake_tw = manager.create_tween()
	_shake_tw.tween_property(mesh_inst, "position", _home + away, 0.04)
	_shake_tw.tween_property(mesh_inst, "position", _home - away * 0.5, 0.07)
	_shake_tw.tween_property(mesh_inst, "position", _home, 0.1)


func _on_destroyed(_from: Vector3) -> void:
	if _shake_tw and _shake_tw.is_valid():
		_shake_tw.kill()
	var center := body.global_position + Vector3(0, 0.4, 0)
	Sfx.play_at("rock_break", center, 2.0)
	ImpactFX.rock_burst(manager, center)
	for c in body.get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).set_deferred("disabled", true)
	# crumble: shudder, then sink and shrink into the ground
	var tw := manager.create_tween()
	var xf0 := mesh_inst.transform
	tw.tween_method(func(t: float) -> void:
		mesh_inst.transform = Transform3D(xf0.basis.scaled(Vector3.ONE * (1.0 - 0.55 * t)), xf0.origin + Vector3(randf_range(-0.03, 0.03), -0.7 * t * t, randf_range(-0.03, 0.03)))
		, 0.0, 1.0, 0.9).set_ease(Tween.EASE_IN)
	tw.tween_callback(body.queue_free)
	manager.spawn_pickups(yield_item, yield_amount, 3, center, 0.9)
