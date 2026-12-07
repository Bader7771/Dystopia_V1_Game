class_name SleepingBag
extends StaticBody3D
## A placed sleeping bag (the user's model, assets/models/survival/sleeping_bag.glb): a respawn point for its owner.
## Created only by RespawnSystem (server-validated, saved with the world). Solid: players walk over it, bullets
## and placement checks hit it. The owner can pick it up again with E (it stops being a respawn point).

const MODEL := preload("res://assets/models/survival/sleeping_bag.glb")
const ITEM := &"sleeping_bag"
const FOOTPRINT := Vector2(1.25, 2.05)     ## metres (x across, z along), matches the model
const MAX_SLOPE_DROP := 0.32               ## metres of height difference allowed over the footprint
const PLACE_REACH := 4.0

var bag_id := 0
var owner_key := ""
var placed_at := 0
var _bounds := AABB()


func _ready() -> void:
	var m := MODEL.instantiate() as Node3D
	m.name = "Model"
	add_child(m)
	var first := true
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 140.0
		matte_cloth(mi)
		var a: AABB = mi.transform * mi.mesh.get_aabb()
		_bounds = a if first else _bounds.merge(a)
		first = false
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(_bounds.size.x, maxf(_bounds.size.y, 0.12), _bounds.size.z)
	cs.shape = box
	cs.position = _bounds.get_center()
	add_child(cs)
	collision_layer = 1
	add_to_group("sleeping_bags")


## The supplied model's roughness map averages 0.09 (a gloss map in the roughness slot): the cloth came out
## mirror-shiny and grey from sky reflections. Keep its colour, normal and AO maps; only make the cloth matte.
static func matte_cloth(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if src:
			var m := src.duplicate() as BaseMaterial3D
			m.roughness_texture = null
			m.roughness = 0.9
			m.metallic = 0.0
			m.metallic_texture = null
			mi.set_surface_override_material(i, m)


func is_mine() -> bool:
	return owner_key == Game.player_name


func interact_prompt() -> String:
	return "Pick up Sleeping Bag" if is_mine() else "Sleeping Bag"


func interact(_who: PlayerInteraction) -> void:
	if not is_mine():
		Game.toast("This sleeping bag belongs to someone else", null, Game.Note.WARN)
		return
	var rs := RespawnSystem.find(self)
	if rs:
		Sfx.play("cloth", -4.0)
		rs.request_pickup(bag_id)


## Why a sleeping bag cannot lie at `xf` ("" = it can). Used by the placement preview and again by the server.
## Needs dry, fairly flat ground, out of the monument, with nothing solid (rock, tree, crate, building, another
## bag, a creature) on the footprint.
static func check_spot(world: World, xf: Transform3D, space: PhysicsDirectSpaceState3D, ignore: Array[RID] = []) -> String:
	if world == null or world.map == null:
		return "No ground here"
	var map := world.map
	var p := xf.origin
	if not map.is_inside(p.x, p.z, 6.0):
		return "Too close to the edge of the island"
	var hx := xf.basis.x.normalized() * FOOTPRINT.x * 0.5
	var hz := xf.basis.z.normalized() * FOOTPRINT.y * 0.5
	var lo := 1e9
	var hi := -1e9
	for o in [Vector3.ZERO, hx + hz, hx - hz, -hx + hz, -hx - hz, hz, -hz]:
		var q: Vector3 = p + o
		var h := map.height_at(q.x, q.z)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if lo < IslandMap.SEA_LEVEL + 0.25:
		return "Can't place in water"
	if hi - lo > MAX_SLOPE_DROP or map.normal_at(p.x, p.z).y < 0.88:
		return "Ground is too steep"
	if absf(p.y - map.height_at(p.x, p.z)) > 0.6:
		return "Must be placed on the ground"
	if map.near_monument(p.x, p.z, 4.0):
		return "Can't place inside the military station"
	if space:
		var q := PhysicsShapeQueryParameters3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(FOOTPRINT.x, 1.0, FOOTPRINT.y)
		q.shape = box
		# from just above the lowest ground point (the terrain itself is skipped below), so low things count too
		q.transform = Transform3D(xf.basis.orthonormalized(), Vector3(p.x, lo + 0.04 + 0.5, p.z))
		q.collision_mask = 1 | 16 | ResourcePickup.LAYER
		q.exclude = ignore
		for hit in space.intersect_shape(q, 8):
			var c = hit.collider
			if c is Node and (c as Node).name == "TerrainCollider":
				continue
			if c is SleepingBag:
				return "Too close to another sleeping bag"
			return "Something is in the way"
	return ""
