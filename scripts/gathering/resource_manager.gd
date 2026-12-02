class_name ResourceManager
extends Node3D
## Owns every gatherable resource node on the island:
##   - trees (one TreeResourceNode per tree of the Vegetation forest)
##   - stone deposits (RockResourceNode), placed with the per-session seed
## and spawns the resource pickups they leave behind.

const DEPOSIT_COUNT := 70

var map: IslandMap
var vegetation: Vegetation
var props: Props
var occupancy: SpatialGrid
var trees: Array[TreeResourceNode] = []
var deposits: Array[RockResourceNode] = []
var rng := RandomNumberGenerator.new()
var _deposit_meshes: Array = []
var _shape_cache := {}
var _pickups: Node3D


func build(island: IslandMap, veg: Vegetation, p: Props, grid: SpatialGrid, seed_value: int) -> void:
	map = island
	vegetation = veg
	props = p
	occupancy = grid
	rng.seed = seed_value
	_pickups = Node3D.new()
	_pickups.name = "Pickups"
	add_child(_pickups)
	for rec in vegetation.tree_records:
		trees.append(TreeResourceNode.new(rec, self, rng))
	_place_deposits()
	print("[Resources] %d trees, %d stone deposits" % [trees.size(), deposits.size()])


# ---------------------------------------------------------------- stone deposits

func _place_deposits() -> void:
	var N := "res://assets/models/nature/"
	for path in ["namaqualand_boulder_02/namaqualand_boulder_02.gltf", "namaqualand_boulder_05/namaqualand_boulder_05.gltf"]:
		_deposit_meshes.append_array(Vegetation.meshes_by_name(load(N + path)).values())
	var parent := Node3D.new()
	parent.name = "StoneDeposits"
	add_child(parent)
	# a couple of deposits within a short walk of the wake-up beach, then the rest across the island
	var near := 0
	var tries := 0
	while near < 3 and tries < 4000:
		tries += 1
		var a := rng.randf() * TAU
		var r := rng.randf_range(14.0, 42.0)
		var x := map.wake_spot.x + cos(a) * r
		var z := map.wake_spot.y + sin(a) * r
		if _try_deposit(parent, x, z, 3.6):
			near += 1
	tries = 0
	while deposits.size() < DEPOSIT_COUNT and tries < 30000:
		tries += 1
		var x := rng.randf_range(-IslandMap.HALF + 20, IslandMap.HALF - 20)
		var z := rng.randf_range(-IslandMap.HALF + 20, IslandMap.HALF - 20)
		var h := map.height_at(x, z)
		# more deposits on hills and rocky ground, fewer in deep forest
		var w := 0.25 + smoothstep(8.0, 30.0, h) * 0.75 - map.forest_at(x, z) * 0.15
		if rng.randf() > w:
			continue
		_try_deposit(parent, x, z, 3.6)


func _try_deposit(parent: Node3D, x: float, z: float, hmin: float) -> bool:
	var h := map.height_at(x, z)
	if h < hmin or h > 62.0 or not map.is_inside(x, z, 20.0):
		return false
	var n := map.normal_at(x, z)
	if n.y < 0.8 or map.wake_dist(x, z) < 12.0 or Vector2(x, z).distance_to(IslandMap.SPAWN) < 9.0 or map.keep_clear(x, z, 6.0):
		return false
	var size := rng.randf()
	var radius := lerpf(0.9, 1.3, size)
	var p := Vector3(x, h, z)
	if not occupancy.is_free(p, radius, 1.2):
		return false
	for d in deposits:
		if d.world_position().distance_to(p) < 14.0:
			return false
	var mesh: Mesh = _deposit_meshes[rng.randi_range(0, _deposit_meshes.size() - 1)]
	var aabb := mesh.get_aabb()
	var target_h := lerpf(0.85, 1.35, size)
	var s := target_h / maxf(aabb.size.y, 0.01)
	s = minf(s, radius * 2.0 / maxf(aabb.size.x, aabb.size.z))
	var up := Vector3.UP.lerp(n, 0.5).normalized()
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, rng.randf() * TAU)
	var body := StaticBody3D.new()
	body.name = "StoneDeposit_%d" % deposits.size()
	parent.add_child(body)
	body.transform = Transform3D(basis.scaled(Vector3.ONE * s), Vector3(x, h - 0.18 * aabb.size.y * s - aabb.position.y * s, z))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.visibility_range_end = 300.0
	mi.material_overlay = _deposit_overlay()
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = _convex(mesh)
	body.add_child(cs)
	occupancy.add(p, radius)
	deposits.append(RockResourceNode.new(body, mi, self, rng, size))
	return true


func _convex(mesh: Mesh) -> Shape3D:
	if not _shape_cache.has(mesh):
		_shape_cache[mesh] = mesh.create_convex_shape(true, true)
	return _shape_cache[mesh]


## Deposits are bare, pale granite with mineral flecks; decorative rocks are dark and mossy.
var _overlay: ShaderMaterial
func _deposit_overlay() -> ShaderMaterial:
	if _overlay == null:
		_overlay = load("res://scripts/gathering/granite_overlay.tres")
	return _overlay


# ---------------------------------------------------------------- trees

func fell_tree(tree: TreeResourceNode, dir: Vector3) -> void:
	var ft := FallingTree.new()
	add_child(ft)
	ft.setup(tree.rec.mesh, tree.rec.xf, tree.rec.pos, dir, tree.rec.scale, map)
	ft.landed.connect(func(base: Vector3, d: Vector3, length: float) -> void:
		ImpactFX.tree_impact(self, base, d, length)
		get_tree().create_timer(1.1).timeout.connect(func() -> void:
			_spawn_logs(base, d, length, tree.yield_item, tree.yield_amount)))
	ft.play()
	_spawn_stump(tree)


func _spawn_logs(base: Vector3, dir: Vector3, length: float, item: StringName, total: int) -> void:
	var n := 3
	var left := total
	for i in n:
		var qty := left if i == n - 1 else int(round(float(total) / n))
		left -= qty
		var t := 0.16 + i * 0.13
		var p := base + dir * length * t
		p.y = map.height_at(p.x, p.z) + 0.5
		_spawn_one(item, qty, p, Vector3(rng.randf_range(-0.5, 0.5), 1.2, rng.randf_range(-0.5, 0.5)))


func _spawn_stump(tree: TreeResourceNode) -> void:
	if props == null or props.stump_meshes.is_empty():
		return
	var mesh: Mesh = props.stump_meshes[rng.randi_range(0, props.stump_meshes.size() - 1)]
	var aabb := mesh.get_aabb()
	var s: float = 0.75 * tree.rec.scale / maxf(maxf(aabb.size.x, aabb.size.z), 0.01)
	var pos: Vector3 = tree.rec.pos
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = "Stump"
	add_child(mi)
	mi.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(pos.x, pos.y + 0.18 - aabb.position.y * s * 0.2, pos.z))
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.3 * tree.rec.scale
	cyl.height = 0.9
	cs.shape = cyl
	body.add_child(cs)
	add_child(body)
	body.global_position = pos + Vector3(0, 0.45, 0)


# ---------------------------------------------------------------- pickups

## Split `total` of `item` into `count` pickups tossed out around `center`.
func spawn_pickups(item: StringName, total: int, count: int, center: Vector3, spread: float) -> void:
	var left := total
	for i in count:
		var qty := left if i == count - 1 else int(round(float(total) / count))
		left -= qty
		if qty <= 0:
			continue
		var a := TAU * (i + rng.randf() * 0.5) / count
		var off := Vector3(cos(a), 0, sin(a)) * spread * rng.randf_range(0.5, 1.0)
		var p := center + off + Vector3(0, 0.3, 0)
		_spawn_one(item, qty, p, off.normalized() * 1.4 + Vector3(0, 2.2, 0))


func _spawn_one(item: StringName, qty: int, pos: Vector3, vel: Vector3) -> ResourcePickup:
	var pk := ResourcePickup.create(item, qty)
	_pickups.add_child(pk)
	pk.global_position = pos
	pk.rotation = Vector3(0, rng.randf() * TAU, 0)
	pk.linear_velocity = vel
	pk.angular_velocity = Vector3(rng.randf_range(-2, 2), rng.randf_range(-2, 2), rng.randf_range(-2, 2))
	return pk
