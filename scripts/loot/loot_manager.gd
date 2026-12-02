class_name LootManager
extends Node3D
## Places a handful of supply crates at believable spots and fills them from a curated loot pool.
##   beach  - washed-up crates on the sand        forest - dumped between trees
##   camp   - beside the two abandoned camps      hill   - stashed next to boulders and cliffs
## The closest crate holds the basic cloth set. The four closest crates each hold one classic clothing piece.
## Other supplies are rolled from the session seed.
## Weapons: a spear and a bow with arrows are guaranteed in crates a short walk inland; the AK-47 is rare - one is
## guaranteed in the most remote crate (a hill stash or the far camp) with a partly loaded magazine and spare ammo,
## anything else comes from (low-weight) random rolls.

## id, weight, min qty, max qty
const POOL := [
	[&"shirt", 9, 1, 1], [&"jacket", 6, 1, 1], [&"pants", 8, 1, 1], [&"boots", 8, 1, 1],
	[&"canned_beans", 14, 1, 3], [&"bandage", 12, 1, 2], [&"cloth", 12, 6, 20],
	[&"metal", 6, 10, 35], [&"torch", 5, 1, 1],
	[&"arrow", 8, 5, 12], [&"spear", 4, 1, 1], [&"bow", 3, 1, 1], [&"rifle_ammo", 2, 12, 30], [&"ak47", 1, 1, 1],
]
const CLOTHING := [&"shirt", &"jacket", &"pants", &"boots"]
const BASIC_CLOTH_SET := [&"cloth_facewrap", &"canvas_shirt", &"canvas_pants", &"canvas_boots"]

var map: IslandMap
var grid: SpatialGrid
var tree_grid: SpatialGrid
var rng := RandomNumberGenerator.new()
var crates: Array[LootContainer] = []


func build(island: IslandMap, occupancy: SpatialGrid, trees: SpatialGrid, anchors: Array, seed_value: int) -> void:
	map = island
	grid = occupancy
	tree_grid = trees
	rng.seed = seed_value
	# old camp (campfire clearing) and a second abandoned camp in a meadow
	_camp_crate(IslandMap.SPAWN + Vector2(-2.6, 2.2), "camp")
	var camp2 := _find_spot(func(x, z, h): return h > 5.0 and h < 16.0 and map.forest_at(x, z) < 0.15 and map.normal_at(x, z).y > 0.97 \
		and map.wake_dist(x, z) > 70.0 and Vector2(x, z).distance_to(IslandMap.SPAWN) > 60.0, 3.0)
	if camp2 != Vector3.INF:
		_abandoned_camp(camp2)
	# one washed-up crate within sight of the wake-up spot, then the rest of the coast
	var near_beach := _find_spot(func(x, z, h): return h > 1.7 and h < 3.0 and map.wake_dist(x, z) > 14.0 and map.wake_dist(x, z) < 34.0, 1.0)
	if near_beach != Vector3.INF:
		_crate_at(near_beach, "beach")
	for i in 2:
		var p := _find_spot(func(x, z, h): return h > 1.7 and h < 2.9 and map.wake_dist(x, z) > 60.0 and _far_from_crates(x, z, 80.0), 1.0)
		if p != Vector3.INF:
			_crate_at(p, "beach")
	for i in 3:
		var p := _find_spot(func(x, z, h): return map.forest_at(x, z) > 0.55 and tree_grid.nearest(Vector3(x, h, z), 4.0) < 3.0 \
			and _far_from_crates(x, z, 60.0), 1.0)
		if p != Vector3.INF:
			_crate_at(p, "forest")
	var hill_tries := 0
	var hills := 0
	while hills < 2 and hill_tries < 200 and anchors.size() > 0:
		hill_tries += 1
		var a: Array = anchors[rng.randi_range(0, anchors.size() - 1)]
		var c: Vector3 = a[0]
		if c.y < 12.0:
			continue
		var ang := rng.randf() * TAU
		var r: float = a[1] + 1.2
		var x := c.x + cos(ang) * r
		var z := c.z + sin(ang) * r
		if _far_from_crates(x, z, 60.0) and _ok(x, z):
			_crate_at(Vector3(x, map.height_at(x, z), z), "hill")
			hills += 1
	_fill_loot()
	print("[Loot] %d crates: %s" % [crates.size(), ", ".join(crates.map(func(c): return c.location_kind))])


func _far_from_crates(x: float, z: float, d: float) -> bool:
	for c in crates:
		if Vector2(c.global_position.x, c.global_position.z).distance_to(Vector2(x, z)) < d:
			return false
	return true


func _ok(x: float, z: float) -> bool:
	if not map.is_inside(x, z, 20.0):
		return false
	var h := map.height_at(x, z)
	if h < 1.5 or map.normal_at(x, z).y < 0.9 or map.wake_dist(x, z) < 6.0 or map.keep_clear(x, z, 8.0):
		return false
	var p := Vector3(x, h, z)
	return tree_grid.nearest(p, 2.0) > 1.2 and grid.is_free(p, 0.6, 0.4)


func _find_spot(rule: Callable, _r: float) -> Vector3:
	for i in 6000:
		var x := rng.randf_range(-IslandMap.HALF + 20, IslandMap.HALF - 20)
		var z := rng.randf_range(-IslandMap.HALF + 20, IslandMap.HALF - 20)
		var h := map.height_at(x, z)
		if rule.call(x, z, h) and _ok(x, z):
			return Vector3(x, h, z)
	return Vector3.INF


func _crate_at(p: Vector3, kind: String, yaw := INF) -> LootContainer:
	var c := LootContainer.new()
	c.name = "Crate_%s_%d" % [kind, crates.size()]
	c.location_kind = kind
	add_child(c)
	var n := map.normal_at(p.x, p.z)
	var up := Vector3.UP.lerp(n, 0.8).normalized()
	var y := rng.randf() * TAU if yaw == INF else yaw
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, y)
	if kind == "beach":   # half buried and tilted in the sand
		basis = basis * Basis(Vector3.FORWARD, rng.randf_range(-0.12, 0.12))
		p.y -= 0.09
	c.global_transform = Transform3D(basis, p + Vector3(0, -0.03, 0))
	grid.add(p, 0.6)
	crates.append(c)
	return c


func _camp_crate(xz: Vector2, kind: String) -> void:
	var h := map.height_at(xz.x, xz.y)
	_crate_at(Vector3(xz.x, h, xz.y), kind, 0.4)


## A cold fire pit, a sitting log and a crate.
func _abandoned_camp(p: Vector3) -> void:
	var N := "res://assets/models/nature/"
	var camp := Node3D.new()
	camp.name = "AbandonedCamp"
	add_child(camp)
	var pit: Mesh = Vegetation.meshes_by_name(load(N + "stone_fire_pit/stone_fire_pit.gltf")).values()[0]
	_static_mesh(camp, pit, Transform3D(Basis(), p + Vector3(0, -0.05, 0)))
	var log_mesh: Mesh = Vegetation.meshes_by_name(load(N + "dead_tree_trunk/dead_tree_trunk.gltf")).values()[0]
	var lp := p + Vector3(2.3, 0, 0.6)
	lp.y = map.height_at(lp.x, lp.z) + 0.1
	_static_mesh(camp, log_mesh, Transform3D(Basis(Vector3.UP, 1.3).scaled(Vector3.ONE * 0.85), lp))
	grid.add(p, 2.6)
	var cp := p + Vector3(-1.8, 0, -1.6)
	cp.y = map.height_at(cp.x, cp.z)
	_crate_at(cp, "camp")


func _static_mesh(parent: Node3D, mesh: Mesh, xf: Transform3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	parent.add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_convex_shape(true, true)
	body.add_child(cs)
	mi.add_child(body)


func _fill_loot() -> void:
	# the four crates nearest the wake-up spot each get one guaranteed clothing piece
	var by_dist := crates.duplicate()
	by_dist.sort_custom(func(a, b): return map.wake_dist(a.global_position.x, a.global_position.z) < map.wake_dist(b.global_position.x, b.global_position.z))
	var clothes := CLOTHING.duplicate()
	for i in range(clothes.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = clothes[i]; clothes[i] = clothes[j]; clothes[j] = t
	for i in by_dist.size():
		var c: LootContainer = by_dist[i]
		var have := {}
		if i < clothes.size():
			c.inventory.add_item(clothes[i], 1)
			have[clothes[i]] = true
		var rolls := rng.randi_range(2, 3) if i < clothes.size() else rng.randi_range(2, 4)
		for r in rolls:
			var e: Array = _roll()
			if have.has(e[0]):
				continue
			have[e[0]] = true
			c.inventory.add_item(e[0], rng.randi_range(e[2], e[3]), _extra(e[0]))
	if not by_dist.is_empty():
		for id in BASIC_CLOTH_SET:
			(by_dist[0] as LootContainer).inventory.add_item(id, 1)
	# guaranteed weapons
	if by_dist.size() >= 3:
		(by_dist[1] as LootContainer).inventory.add_item(&"spear", 1)
		var bow_crate: LootContainer = by_dist[mini(4, by_dist.size() - 2)]
		bow_crate.inventory.add_item(&"bow", 1)
		bow_crate.inventory.add_item(&"arrow", rng.randi_range(8, 14))
		var far: LootContainer = by_dist[by_dist.size() - 1]
		for c in by_dist:
			if c.location_kind == "hill" or c.location_kind == "camp":
				if map.wake_dist(c.global_position.x, c.global_position.z) > map.wake_dist(far.global_position.x, far.global_position.z) * 0.7:
					far = c
		if far.inventory.count(&"ak47") == 0:
			far.inventory.add_item(&"ak47", 1, _extra(&"ak47"))
		far.inventory.add_item(&"rifle_ammo", rng.randi_range(20, 40))
		print("[Loot] rifle stash: %s crate at %s" % [far.location_kind, str(far.global_position.round())])


func _extra(id: StringName) -> Dictionary:
	if id == &"ak47":
		return {"ammo": rng.randi_range(6, 18)}
	return {}


func _roll() -> Array:
	var total := 0
	for e in POOL:
		total += e[1]
	var r := rng.randi_range(0, total - 1)
	for e in POOL:
		r -= e[1]
		if r < 0:
			return e
	return POOL[0]
