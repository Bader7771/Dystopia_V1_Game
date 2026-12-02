class_name WildlifeManager
extends Node3D
## Spawns and maintains the island's animals.
##   wolves: 4 packs of 2-3 in dense forest, far from where the player wakes up (>= 90 m)
##   bears:  2 solitary bears in forest edges / hills (>= 110 m)
## Sites are spread out (minimum distance between them). Killed animals respawn at their site after a while,
## but never in sight of the player (respawn only when the player is > 80 m away). Hard cap on live animals.

const WOLF_PACKS := 4
const BEARS := 2
const MAX_ALIVE := 14
const RESPAWN_TIME := 240.0
const MIN_SITE_GAP := 55.0

var map: IslandMap
var rng := RandomNumberGenerator.new()
var sites: Array = []        # {species, pos, size, members: Array, timer}
var wolf_sp := AnimalSpecies.wolf()
var bear_sp := AnimalSpecies.bear()


func build(p_map: IslandMap, seed_value: int) -> void:
	map = p_map
	rng.seed = seed_value
	var taken: Array = []
	for i in WOLF_PACKS:
		var p := _find_site(taken, 0.45, 90.0)
		if p != Vector3.INF:
			taken.append(p)
			sites.append({"species": wolf_sp, "pos": p, "size": rng.randi_range(2, 3), "members": [], "timer": 0.0})
	for i in BEARS:
		var p := _find_site(taken, 0.2, 110.0)
		if p != Vector3.INF:
			taken.append(p)
			sites.append({"species": bear_sp, "pos": p, "size": 1, "members": [], "timer": 0.0})
	for s in sites:
		_populate(s)
	print("[Wildlife] %d sites, %d animals" % [sites.size(), get_tree().get_nodes_in_group("animals").size() if is_inside_tree() else 0])


func _find_site(taken: Array, min_forest: float, min_wake: float) -> Vector3:
	for attempt in 600:
		var x := rng.randf_range(-170.0, 170.0)
		var z := rng.randf_range(-170.0, 170.0)
		if not map.is_inside(x, z, 30.0):
			continue
		var h := map.height_at(x, z)
		if h < IslandMap.SEA_LEVEL + 3.0 or map.normal_at(x, z).y < 0.85:
			continue
		var relax := attempt / 600.0
		if map.forest_at(x, z) < min_forest * (1.0 - relax * 0.8):
			continue
		if map.wake_dist(x, z) < min_wake * (1.0 - relax * 0.3):
			continue
		var p := Vector3(x, h, z)
		var ok := true
		for t in taken:
			if Vector2(t.x - x, t.z - z).length() < MIN_SITE_GAP * (1.0 - relax * 0.4):
				ok = false
				break
		if ok:
			return p
	return Vector3.INF


func _populate(site: Dictionary) -> void:
	var members: Array = []
	for i in site.size:
		if _alive_count() >= MAX_ALIVE:
			break
		var off := Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4))
		var at: Vector3 = site.pos + off
		at.y = map.height_at(at.x, at.z) + 0.3
		var a := Animal.create(site.species, map, at, site.pos, rng.randi())
		a.home_radius = 35.0 if site.species == wolf_sp else 45.0
		add_child(a)
		members.append(a)
	for a in members:
		a.pack = members
	site.members = members


func _alive_count() -> int:
	var n := 0
	for c in get_children():
		if c is Animal and not (c as Animal).is_dead():
			n += 1
	return n


func _process(delta: float) -> void:
	var player := Game.player as Node3D
	if player == null:
		return
	for s in sites:
		var alive := 0
		for m in s.members:
			if is_instance_valid(m) and not (m as Animal).is_dead():
				alive += 1
		if alive > 0:
			s.timer = 0.0
			continue
		s.timer += delta
		var far := Vector2(player.global_position.x - s.pos.x, player.global_position.z - s.pos.z).length() > 80.0
		if s.timer > RESPAWN_TIME and far:
			s.timer = 0.0
			_populate(s)
