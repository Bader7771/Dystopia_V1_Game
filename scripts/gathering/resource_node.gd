class_name ResourceNode
extends RefCounted
## A gatherable world object (tree, stone deposit): health, the tools that work on it, and what it yields.
## Subclasses implement the visuals (hit reaction, destruction). The ResourceManager owns all nodes.
## Colliders point back to their node with the metadata key "resource".
##
## Yield goes straight into the gatherer's inventory, a little on every hit (Rust Legacy style), never as drops.
## Each tool has its own total range (`yields`: tool id -> Vector2i(min, max)); the total for a tool is rolled once
## per node. A hit pays out the share of that total its damage took off the node's health, with the fraction
## carried to the next hit; the last hit pays the exact remainder. A node harvested with one tool therefore gives
## exactly its rolled total for that tool, and a mixed harvest gives the blend - never more than the best total.

signal destroyed(node: ResourceNode)

var display_name := ""
var max_health := 100.0
var health := 100.0
var tool: StringName = &""          ## the best tool for this node (shown in "Needs a ..." hints)
var yields := {}                    ## tool item id -> Vector2i(min, max) total yield with that tool
var yield_item: StringName = &""
var yield_amount := 0               ## total with the best tool (rolled)
var alive := true
var manager: ResourceManager
var roll_seed := 0                  ## per-node seed for the per-tool totals (same on every peer)
var _owed := 0.0                    ## yield earned so far (fractional)
var _given := 0                     ## yield handed out so far


func health_frac() -> float:
	return health / max_health


func world_position() -> Vector3:
	return Vector3.ZERO


func accepts(tool_id: StringName) -> bool:
	return yields.has(tool_id)


## The total this node gives when harvested entirely with `tool_id` (0 if the tool does not work on it).
func total_for(tool_id: StringName) -> int:
	if not yields.has(tool_id):
		return 0
	var r: Vector2i = yields[tool_id]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([roll_seed, String(tool_id)])
	return rng.randi_range(r.x, r.y)


## Names of the tools that work here, best first ("Stone Hatchet or Rock").
func tools_text() -> String:
	var ids := yields.keys()
	ids.sort_custom(func(x, y): return yields[x].y > yields[y].y)
	var names := []
	for id in ids:
		var d: ItemData = Items.get_item(id)
		names.append(d.display_name if d else String(id))
	return " or ".join(names)


## Apply a hit with `tool_id`. `from` is where the swing came from (the player's eyes). Returns how much of
## `yield_item` this hit earned (0 for a tool that does not work here or a depleted node).
func hit(damage: float, point: Vector3, normal: Vector3, from: Vector3, tool_id: StringName = &"") -> int:
	if not alive:
		return 0
	if tool_id == &"":
		tool_id = tool
	var before := health
	health = maxf(0.0, health - damage)
	var share := (before - health) / max_health
	_owed += share * total_for(tool_id)
	var n := floori(_owed + 0.0001) - _given
	if health <= 0.0:
		n = roundi(_owed) - _given      # last hit: the exact remainder
	n = maxi(n, 0)
	_given += n
	_on_hit(point, normal, from)
	if health <= 0.0:
		alive = false
		_on_destroyed(from)
		destroyed.emit(self)
	return n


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
