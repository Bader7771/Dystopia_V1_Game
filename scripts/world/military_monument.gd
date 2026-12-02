class_name MilitaryMonument
extends Node3D
## The Abandoned Military Supply Station: a fenced gravel yard in the east meadow (IslandMap.MONUMENT), reached by
## the dirt road from the old campfire clearing. Built only from the generated models in assets/models/monument
## (tools/blender/make_monument.py) plus the three military crate models.
##
## Layout (local metres from IslandMap.MONUMENT, +x east, +z south; the yard spans x -30..30, z -26..26):
##   west gate (z ~1.5) with a sandbag checkpoint, warning signs and a jersey-barrier chicane
##   north-west: Quonset hangar, door facing the drive       south-west: warehouse, loading door facing the drive
##   north-east: chimney platform with the ruined brick hut   south-east: container yard (stacked + one open box)
##   lattice tower with dish (SE corner), power pylon (NW corner), broken concrete walls, barrels, pallets, rubble
## Everything is fixed (not per session) so the map and every player see the same monument. Loot crates are
## MilitaryCrate nodes: their contents are rolled by the server and respawn on a timer.

const DIR := "res://assets/models/monument/"
const YARD_FENCE := Vector2(29.3, 25.3)     # perimeter fence line (inside the levelled yard)
const GATE_Z := Vector2(-3.6, 6.6)          # west-side opening

## model, x, z, yaw (deg), y offset, collision ("tri" | "convex" | "none")
const STRUCTURES := [
	["hangar", -13.0, -14.2, 0.0, 0.0, "tri"],
	["warehouse", -12.0, 15.2, 180.0, 0.0, "tri"],
	["chimney", 17.0, -13.0, 0.0, 0.0, "tri"],
	["tower_dish", 25.5, 21.0, 200.0, 0.0, "tri"],
	["pylon", -25.3, -19.0, 90.0, 0.0, "tri"],
	# container yard
	["container_red", 8.0, 13.2, 0.0, 0.0, "tri"],
	["container_white", 10.6, 13.2, 0.0, 0.0, "tri"],
	["container_olive", 9.3, 13.0, 92.0, 2.59, "tri"],          # stacked across the two below
	["container_open", 21.0, 12.2, -90.0, 0.0, "tri"],
	["container_olive", 25.6, 3.6, 8.0, 0.0, "tri"],
	["container_white", 4.2, 22.0, 95.0, 0.0, "tri"],
	# broken concrete walls inside the yard (cover)
	["wall_a", 1.5, -19.5, 0.0, 0.0, "tri"],
	["wall_b", 2.0, 9.5, 12.0, 0.0, "tri"],
	["wall_b", -1.5, -8.5, 75.0, 0.0, "tri"],
]

## Props: model, x, z, yaw, y offset, collision, tilt (deg, about the local X axis: tipped barrels / leaning things)
const PROPS := [
	# gate checkpoint
	["sign_restricted", -31.0, -2.6, -90.0, 0.0, "tri", 0.0],
	["sign_danger", -31.0, 5.9, -90.0, 0.0, "tri", 6.0],
	["sandbags", -26.2, -5.4, 0.0, 0.0, "convex", 0.0],
	["sandbags", -26.2, -5.4, 0.0, 0.48, "convex", 0.0],
	["sandbags", -27.6, -6.9, 90.0, 0.0, "convex", 0.0],
	["sandbags", -26.2, 8.6, 180.0, 0.0, "convex", 0.0],
	["sandbags", -26.2, 8.6, 180.0, 0.48, "convex", 0.0],
	["sandbags", -27.6, 10.1, 90.0, 0.0, "convex", 0.0],
	["jersey", -25.0, 4.3, 0.0, 0.0, "convex", 0.0],
	["jersey", -20.5, -0.6, 4.0, 0.0, "convex", 0.0],
	["barrel_rust", -24.6, -7.6, 0.0, 0.0, "convex", 0.0],
	["barrel_olive", -24.0, -8.1, 40.0, 0.0, "convex", 0.0],
	["lamp", -23.0, -3.3, 0.0, 0.0, "tri", 0.0],
	["lamp", -3.5, -3.6, 0.0, 0.0, "tri", 0.0],
	["lamp", 9.0, 6.2, 180.0, 0.0, "tri", 0.0],
	["lamp", 13.0, -5.2, 0.0, 0.0, "tri", 0.0],
	# hangar interior + door
	["pallet", -10.5, -19.0, 10.0, 0.0, "convex", 0.0],
	["pallet", -10.5, -19.0, 4.0, 0.12, "convex", 0.0],
	["pallet", -10.5, -19.0, 14.0, 0.24, "convex", 0.0],
	["barrel_rust", -17.2, -22.0, 0.0, 0.12, "convex", 0.0],
	["barrel_rust", -16.5, -22.4, 0.0, 0.12, "convex", 0.0],
	["barrel_olive", -7.9, -21.4, 0.0, 0.12, "convex", 0.0],
	["barrel_olive", -8.6, -10.0, 70.0, 0.42, "convex", 90.0],
	["sandbags", -6.0, -1.9, 90.0, 0.0, "convex", 0.0],
	# warehouse interior + front
	["pallet", -8.6, 20.6, 0.0, 0.12, "convex", 0.0],
	["pallet", -8.6, 20.6, 6.0, 0.24, "convex", 0.0],
	["pallet", -8.6, 19.2, -8.0, 0.12, "convex", 0.0],
	["pallet", -14.5, 12.0, 30.0, 0.12, "convex", 0.0],
	["barrel_olive", -17.2, 21.8, 0.0, 0.12, "convex", 0.0],
	["barrel_olive", -16.5, 22.1, 0.0, 0.12, "convex", 0.0],
	["barrel_rust", -4.4, 6.0, 0.0, 0.0, "convex", 0.0],
	["barrel_olive", -3.8, 6.7, 0.0, 0.0, "convex", 0.0],
	["barrel_rust", -4.7, 6.9, 0.0, 0.0, "convex", 0.0],
	["barrel_olive", -2.9, 5.7, 120.0, 0.3, "convex", 90.0],
	# container yard
	["barrel_rust", 5.4, 17.6, 0.0, 0.0, "convex", 0.0],
	["barrel_rust", 5.0, 18.3, 0.0, 0.0, "convex", 0.0],
	["barrel_olive", 5.9, 18.7, 0.0, 0.0, "convex", 0.0],
	["barrel_rust", 6.8, 19.6, 200.0, 0.3, "convex", 90.0],
	["pallet", 14.6, 17.8, 20.0, 0.0, "convex", 0.0],
	["pallet", 14.6, 17.8, 26.0, 0.12, "convex", 0.0],
	["pallet", 16.0, 18.4, -15.0, 0.0, "convex", 0.0],
	["jersey", 14.5, 4.6, 90.0, 0.0, "convex", 0.0],
	["jersey", 18.0, 4.9, 84.0, 0.0, "convex", 0.0],
	["sandbags", 22.0, 17.6, 30.0, 0.0, "convex", 0.0],
	["sandbags", 21.3, 19.6, 100.0, 0.0, "convex", 0.0],
	# chimney platform
	["sign_danger", 14.2, -5.4, 0.0, 0.0, "tri", -4.0],
	["barrel_rust", 9.0, -9.0, 0.0, 0.0, "convex", 0.0],
	["barrel_rust", 9.5, -8.3, 0.0, 0.0, "convex", 0.0],
	["pallet", 10.6, -4.6, 35.0, 0.0, "convex", 0.0],
	# rubble and debris
	["rubble", 0.2, -17.6, 0.0, 0.0, "tri", 0.0],
	["rubble", 3.2, 8.0, 120.0, 0.0, "tri", 0.0],
	["rubble", 9.0, -20.5, 250.0, 0.0, "tri", 0.0],
	["rubble", -2.0, -10.0, 60.0, 0.0, "tri", 0.0],
	["rubble", 26.0, -2.5, 300.0, 0.0, "tri", 0.0],
	["rubble", -27.0, 18.0, 180.0, 0.0, "tri", 0.0],
]

## Loot crates: kind, elite, x, z, y offset, yaw
const CRATES := [
	[MilitaryLoot.Kind.WEAPON, true, -13.6, -21.8, 0.12, 0.0],      # back of the hangar
	[MilitaryLoot.Kind.WEAPON, true, 19.4, 12.2, 0.17, -90.0],       # inside the open container
	[MilitaryLoot.Kind.SPECIAL, false, 21.65, -15.4, 1.4, 180.0],   # guarded hut, clear of the fallen beam
	[MilitaryLoot.Kind.WEAPON, false, -26.0, -6.8, 0.0, 0.0],       # gate checkpoint
	[MilitaryLoot.Kind.ARMOR, false, -15.2, 20.6, 0.12, 0.0],       # warehouse, back wall
	[MilitaryLoot.Kind.ARMOR, false, -16.6, 9.4, 0.12, 90.0],       # warehouse, near the front
	[MilitaryLoot.Kind.ARMOR, true, 22.9, 18.9, 0.0, 210.0],        # sandbag nest under the tower
	[MilitaryLoot.Kind.MEDICAL, false, -8.4, -6.2, 0.12, -90.0],    # hangar, by the door
	[MilitaryLoot.Kind.MEDICAL, false, 6.3, 8.3, 0.0, 20.0],        # container yard
	[MilitaryLoot.Kind.MEDICAL, false, -26.1, 10.4, 0.0, 180.0],    # south checkpoint
]

## Soldiers: gun, patrol route (local x, z points; empty = guard), guard post (x, z, y offset), post yaw (deg)
const SOLDIERS := [
	["rifle", [], Vector3(-25.8, 0.2, 0.0), 90.0],                     # gate checkpoint, covering the opening
	["rifle", [], Vector3(13.5, -9.8, 1.4), 135.0],                    # chimney deck: watches the yard and the cache
	["rifle", [Vector2(-22, 1.8), Vector2(-4.8, 1.8), Vector2(-4.8, -18.5), Vector2(-4.8, 1.8)], Vector3.ZERO, 0.0],
	["shotgun", [Vector2(2, 3.5), Vector2(12.2, 2.5), Vector2(12.9, 8.0), Vector2(16.2, 8.5), Vector2(16.0, 15.2),
		Vector2(13.3, 15.2), Vector2(12.9, 8.0), Vector2(12.2, 2.5)], Vector3.ZERO, 0.0],
	["rifle", [Vector2(8, -3), Vector2(24, -4.5), Vector2(27, -6), Vector2(27, -22), Vector2(9, -23), Vector2(6, -23),
		Vector2(6, -6)], Vector3.ZERO, 0.0],
]
const SOLDIER_RESPAWN := 600.0            ## seconds after a body is gone, and only with no player within 60 m

## Ground footprints (model-local x0, z0, x1, z1) of the solid buildings: no grass underneath, drawn on the map.
const FOOTPRINTS := {
	"hangar": [-6.35, -9.3, 6.35, 9.3],
	"warehouse": [-6.5, -8.35, 6.5, 8.35],
	"chimney": [-7.05, -4.55, 7.05, 4.55],
	"container_red": [-1.22, -3.05, 1.22, 3.05],
	"container_white": [-1.22, -3.05, 1.22, 3.05],
	"container_olive": [-1.22, -3.05, 1.22, 3.05],
	"container_open": [-1.22, -3.05, 1.22, 3.05],
}

## Chain-link panels: soldiers see and shoot through these (players still collide with them).
static var see_through: Array[RID] = []

var map: IslandMap
var crates: Array[MilitaryCrate] = []
var soldiers: Array = []                  ## per slot: the Soldier, or null while waiting to respawn
var _respawn_at: Array[float] = []
var _check_t := 0.0
var _spawner: MultiplayerSpawner
var _gen := 0
var _scenes := {}
var _shapes := {}


func build(island: IslandMap) -> void:
	map = island
	var t := Time.get_ticks_msec()
	see_through.clear()
	position = Vector3(IslandMap.MONUMENT.x, 0.0, IslandMap.MONUMENT.y)
	var structures := _group("Structures")
	for s in STRUCTURES:
		_put(structures, s[0], s[1], s[2], s[3], s[4], s[5], 0.0, 600.0)
	_perimeter(_group("Perimeter"))
	var props := _group("Props")
	for p in PROPS:
		_put(props, p[0], p[1], p[2], p[3], p[4], p[5], p[6], 220.0)
	var loot := _group("Crates")
	for i in CRATES.size():
		var c: Array = CRATES[i]
		var crate := MilitaryCrate.new()
		crate.name = "MilCrate_%d" % i           # stable name: the RPC path is the same on every peer
		crate.setup(c[0], c[1], 7919 * (i + 1) + Game.session_seed)
		crate.position = Vector3(c[2], _ground(c[2], c[3]) + c[4], c[3])
		crate.rotation.y = deg_to_rad(c[5])
		loot.add_child(crate)
		crates.append(crate)
	_spawner = MultiplayerSpawner.new()
	_spawner.name = "SoldierSpawner"
	add_child(_spawner)
	_spawner.spawn_path = _spawner.get_path_to(self)
	_spawner.spawn_function = _make_soldier
	for i in SOLDIERS.size():
		soldiers.append(null)
		_respawn_at.append(0.0)
		if multiplayer.is_server():
			_spawn_soldier(i)
	print("[Monument] built in %d ms: %d crates, %d soldiers" % [Time.get_ticks_msec() - t, crates.size(), soldiers.size()])


## Server: one soldier per slot. Spawned through a MultiplayerSpawner so clients build the same node (same
## name and setup) and receive its replicated state.
func _spawn_soldier(i: int) -> void:
	_gen += 1
	soldiers[i] = _spawner.spawn([i, _gen, 9001 * (i + 1) + Game.session_seed + _gen])


func _make_soldier(data: Variant) -> Node:
	var i: int = data[0]
	var s: Array = SOLDIERS[i]
	var route: Array[Vector3] = []
	for p: Vector2 in s[1]:
		route.append(Vector3(IslandMap.MONUMENT.x + p.x, _ground(p.x, p.y) + 0.1, IslandMap.MONUMENT.y + p.y))
	var post_l: Vector3 = s[2]
	var post := Vector3(IslandMap.MONUMENT.x + post_l.x, _ground(post_l.x, post_l.y) + post_l.z + 0.1, IslandMap.MONUMENT.y + post_l.y)
	var sol := Soldier.new()
	sol.name = "Soldier_%d_%d" % [i, data[1]]
	sol.setup(s[0], route, post, deg_to_rad(s[3]), Vector3(IslandMap.MONUMENT.x, map.monument_height, IslandMap.MONUMENT.y), map, data[2])
	return sol


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or soldiers.is_empty():
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 5.0
	var now := Time.get_ticks_msec() / 1000.0
	for i in soldiers.size():
		var s = soldiers[i]
		if s != null and is_instance_valid(s):
			continue
		if s != null:                    # the body just disappeared: start the respawn clock
			soldiers[i] = null
			_respawn_at[i] = now + SOLDIER_RESPAWN
		if now >= _respawn_at[i] and not _player_near(60.0):
			_spawn_soldier(i)


func _player_near(r: float) -> bool:
	for n in get_tree().get_nodes_in_group("players"):
		if (n as Node3D).global_position.distance_to(global_position) < r + 30.0:
			return true
	return false


func _group(nm: String) -> Node3D:
	var g := Node3D.new()
	g.name = nm
	add_child(g)
	return g


## Ground height at a local position (the yard is exactly flat; props just outside it follow the terrain).
func _ground(lx: float, lz: float) -> float:
	return map.height_at(IslandMap.MONUMENT.x + lx, IslandMap.MONUMENT.y + lz)


func _put(parent: Node3D, model: String, lx: float, lz: float, yaw: float, y_off: float, collide: String, tilt: float, vis: float) -> Node3D:
	if not _scenes.has(model):
		_scenes[model] = load(DIR + model + ".glb")
	var n := (_scenes[model] as PackedScene).instantiate() as Node3D
	n.name = model.capitalize().replace(" ", "")
	var basis := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(tilt))
	n.transform = Transform3D(basis, Vector3(lx, _ground(lx, lz) + y_off, lz))
	parent.add_child(n)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		var helper := String(mi.name).begins_with("COL")
		mi.visible = not helper
		mi.visibility_range_end = vis
		if collide == "none" and not helper:
			continue
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape_kind := "tri" if helper else ("box" if model == "fence" else collide)
		cs.shape = _shape(mi.mesh, shape_kind)
		if shape_kind == "box":
			cs.position = mi.mesh.get_aabb().get_center()
		if String(mi.name) == "COLStairs":
			# the stair ramp sits below the tread nosings (0.2 m lips the player can't step over): push it 0.45 m
			# out along the stair run so it rides just above every tread edge, ending level with the deck
			body.position = Vector3(0.0, 0.0, 0.45)
		body.add_child(cs)
		mi.add_child(body)
		if model == "fence":
			see_through.append(body.get_rid())
	return n


func _shape(mesh: Mesh, kind: String) -> Shape3D:
	var key := "%d_%s" % [mesh.get_instance_id(), kind]
	if not _shapes.has(key):
		if kind == "box":
			var panel := BoxShape3D.new()
			panel.size = mesh.get_aabb().size
			_shapes[key] = panel
		else:
			_shapes[key] = mesh.create_trimesh_shape() if kind == "tri" else mesh.create_convex_shape(true, true)
	return _shapes[key]


## Chain-link fence round the yard in 3 m panels; some panels replaced by broken concrete, some leaning, a few
## missing with rubble in the gap. Fixed seed: the same fence for everyone.
func _perimeter(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var fx := YARD_FENCE.x
	var fz := YARD_FENCE.y
	# start corner, direction, yaw (fence panels run along their local +X)
	var sides := [
		[Vector2(-fx, -fz), Vector2(1, 0), 0.0],
		[Vector2(fx, -fz), Vector2(0, 1), -90.0],
		[Vector2(fx, fz), Vector2(-1, 0), 180.0],
		[Vector2(-fx, fz), Vector2(0, -1), 90.0],
	]
	for side in sides:
		var a: Vector2 = side[0]
		var d: Vector2 = side[1]
		var yaw: float = side[2]
		var length := (fx if d.x != 0.0 else fz) * 2.0
		var n := int(length / 3.0)
		var skip := 0
		for k in n:
			if skip > 0:
				skip -= 1
				continue
			var p := a + d * (3.0 * k)
			var mid := p + d * 1.5
			if d.y != 0.0 and absf(a.x + fx) < 0.1 and mid.y > GATE_Z.x - 1.5 and mid.y < GATE_Z.y + 1.5:
				continue                                   # west gate opening
			var r := rng.randf()
			if r < 0.07 and k < n - 2:
				_put(parent, "wall_a", p.x + d.x * 4.0, p.y + d.y * 4.0, yaw, 0.0, "tri", 0.0, 400.0)
				skip = 1
			elif r < 0.15:
				_put(parent, "wall_b", p.x + d.x * 1.0, p.y + d.y * 1.0, yaw, 0.0, "tri", 0.0, 400.0)
			elif r < 0.21:
				_put(parent, "rubble", mid.x, mid.y, rng.randf() * 360.0, 0.0, "tri", 0.0, 220.0)
			elif r < 0.30:
				_put(parent, "fence", p.x, p.y, yaw, -0.12, "tri", rng.randf_range(-16.0, -9.0) if rng.randf() < 0.5 else rng.randf_range(9.0, 16.0), 300.0)
			else:
				_put(parent, "fence", p.x, p.y, yaw, 0.0, "tri", 0.0, 300.0)
	# gate posts: a wall stub either side of the opening
	_put(parent, "wall_b", -fx, GATE_Z.x + 1.1, 90.0, 0.0, "tri", 0.0, 400.0)
	_put(parent, "wall_b", -fx, GATE_Z.y + 2.0, 90.0, 0.0, "tri", 0.0, 400.0)


# ---------------------------------------------------------------- static queries (vegetation, map)

## World-space corner polygons of every building footprint (for the island map).
static func footprints_world() -> Array:
	var out: Array = []
	for s in STRUCTURES:
		if not FOOTPRINTS.has(s[0]) or s[4] > 0.5:
			continue
		var f: Array = FOOTPRINTS[s[0]]
		var b := Basis(Vector3.UP, deg_to_rad(s[3]))
		var c := Vector3(IslandMap.MONUMENT.x + s[1], 0, IslandMap.MONUMENT.y + s[2])
		var poly := PackedVector2Array()
		for q in [Vector3(f[0], 0, f[1]), Vector3(f[2], 0, f[1]), Vector3(f[2], 0, f[3]), Vector3(f[0], 0, f[3])]:
			var w: Vector3 = c + b * q
			poly.append(Vector2(w.x, w.z))
		out.append(poly)
	return out


## True under a building / container: the grass scatter leaves these spots bare.
static func blocks_grass(x: float, z: float) -> bool:
	var lx := x - IslandMap.MONUMENT.x
	var lz := z - IslandMap.MONUMENT.y
	if absf(lx) > IslandMap.MONUMENT_HALF.x or absf(lz) > IslandMap.MONUMENT_HALF.y:
		return false
	for s in STRUCTURES:
		if not FOOTPRINTS.has(s[0]):
			continue
		var f: Array = FOOTPRINTS[s[0]]
		var a := deg_to_rad(s[3])
		var dx: float = lx - s[1]
		var dz: float = lz - s[2]
		var mx := cos(a) * dx - sin(a) * dz
		var mz := sin(a) * dx + cos(a) * dz
		if mx > f[0] - 0.3 and mx < f[2] + 0.3 and mz > f[1] - 0.3 and mz < f[3] + 0.3:
			return true
	return false
