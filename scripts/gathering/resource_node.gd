class_name ResourceNode
extends RefCounted
## A gatherable world object (tree, stone deposit): health, the tool it needs, and what it yields.
## Subclasses implement the visuals (hit reaction, destruction). The ResourceManager owns all nodes.
## Colliders point back to their node with the metadata key "resource".

signal destroyed(node: ResourceNode)

var display_name := ""
var max_health := 100.0
var health := 100.0
var tool: StringName = &""          ## item id of the tool that gathers this
var yield_item: StringName = &""
var yield_amount := 0
var alive := true
var manager: ResourceManager


func health_frac() -> float:
	return health / max_health


func world_position() -> Vector3:
	return Vector3.ZERO


## Apply a tool hit. `from` is where the swing came from (the player's eyes).
func hit(damage: float, point: Vector3, normal: Vector3, from: Vector3) -> void:
	if not alive:
		return
	health = maxf(0.0, health - damage)
	_on_hit(point, normal, from)
	if health <= 0.0:
		alive = false
		_on_destroyed(from)
		destroyed.emit(self)


func _on_hit(_point: Vector3, _normal: Vector3, _from: Vector3) -> void:
	pass


func _on_destroyed(_from: Vector3) -> void:
	pass


## Find the resource node behind a physics ray hit (collider + shape index), or null.
static func from_hit(collider: Object, shape_idx: int) -> ResourceNode:
	if collider == null:
		return null
	if collider.has_meta("resource"):
		return collider.get_meta("resource")
	if collider is CollisionObject3D and shape_idx >= 0:
		var co := collider as CollisionObject3D
		var owner_id := co.shape_find_owner(shape_idx)
		if owner_id >= 0:
			var owner := co.shape_owner_get_owner(owner_id)
			if owner and owner.has_meta("resource"):
				return owner.get_meta("resource")
	return null
