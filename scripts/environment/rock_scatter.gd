class_name RockScatter
extends Node3D
## Decorative stones of every size on top of the large scanned props: medium rocks (with collision), small
## rocks and pebbles (no collision), placed in natural clusters with rules per terrain type:
##   beach: pebble bands and a few rocks; forest: rocks around tree roots; meadow: sparse; hills / steep ground
##   and around cliffs and boulders: rubble. Positions come from the per-session seed, stay fixed for the session,
##   sit on the terrain (aligned to the slope, slightly sunk) and keep clear of trees, props, deposits and crates.
## Rendered with chunked MultiMeshes so thousands of stones stay cheap.

const CHUNK := 64.0

var map: IslandMap
var grid: SpatialGrid
var tree_grid: SpatialGrid
var rng := RandomNumberGenerator.new()
var counts := {"medium": 0, "small": 0, "pebble": 0}

var _rock_meshes: Array = []
var _pebble_meshes: Array = []
var _buckets := {}     # key -> {mesh, xf: Array, vis}
var _colliders := {}   # Vector2i chunk -> StaticBody3D (switched on and off per chunk by the WorldStreamer)
var _shape_cache := {}


func build(island: IslandMap, occupancy: SpatialGrid, trees: SpatialGrid, anchors: Array, seed_value: int) -> void:
	map = island
	grid = occupancy
	tree_grid = trees
	rng.seed = seed_value
	var N := "res://assets/models/nature/"
	_rock_meshes = Vegetation.meshes_by_name(load(N + "rock_moss_set_01/rock_moss_set_01.gltf")).values()
	_rock_meshes.append_array(Vegetation.meshes_by_name(load(N + "rock_moss_set_02/rock_moss_set_02.gltf")).values())
	_pebble_meshes = Vegetation.meshes_by_name(load("res://assets/models/survival/pebbles.glb")).values()
	var t0 := Time.get_ticks_msec()

	# cluster centres: random biome-weighted spots + rubble around big rocks / cliffs
	var centres: Array = []
	var tries := 0
	while centres.size() < 420 and tries < 20000:
		tries += 1
		var x := rng.randf_range(-IslandMap.HALF + 12, IslandMap.HALF - 12)
		var z := rng.randf_range(-IslandMap.HALF + 12, IslandMap.HALF - 12)
		var h := map.height_at(x, z)
		if h < 0.4:
			continue
		var kind := _biome(x, z, h)
		var w: float = {"beach": 0.55, "forest": 0.5, "meadow": 0.22, "hill": 0.9}[kind]
		if rng.randf() < w:
			centres.append([Vector3(x, h, z), kind])
	for a in anchors:   # [position, radius] of boulders and cliffs
		if rng.randf() < 0.7:
			centres.append([a[0], "rubble", a[1]])

	for c in centres:
		_cluster(c)
	# a light, even sprinkle of pebbles between clusters
	for i in 2600:
		var x := rng.randf_range(-IslandMap.HALF + 8, IslandMap.HALF - 8)
		var z := rng.randf_range(-IslandMap.HALF + 8, IslandMap.HALF - 8)
		var h := map.height_at(x, z)
		if h < 0.6 or h > 70.0:
			continue
		_try_place("pebble", x, z, rng.randf_range(0.6, 1.4))
	_flush()
	print("[RockScatter] medium %d, small %d, pebbles %d in %d ms" % [counts.medium, counts.small, counts.pebble, Time.get_ticks_msec() - t0])


func _biome(x: float, z: float, h: float) -> String:
	if h < 3.2:
		return "beach"
	if h > 14.0 or map.normal_at(x, z).y < 0.88:
		return "hill"
	if map.forest_at(x, z) > 0.45:
		return "forest"
	return "meadow"


func _cluster(c: Array) -> void:
	var centre: Vector3 = c[0]
	var kind: String = c[1]
	var radius := rng.randf_range(2.5, 7.0)
	var n_med := 0
	var n_small := 0
	var n_peb := 0
	match kind:
		"beach":
			n_med = 1 if rng.randf() < 0.25 else 0; n_small = rng.randi_range(1, 4); n_peb = rng.randi_range(8, 22)
		"forest":
			n_med = 1 if rng.randf() < 0.4 else 0; n_small = rng.randi_range(1, 4); n_peb = rng.randi_range(3, 9)
		"meadow":
			n_med = 1 if rng.randf() < 0.3 else 0; n_small = rng.randi_range(0, 3); n_peb = rng.randi_range(2, 7)
		"hill":
			n_med = rng.randi_range(0, 2); n_small = rng.randi_range(2, 6); n_peb = rng.randi_range(6, 16)
		"rubble":
			radius = float(c[2]) + rng.randf_range(1.0, 3.5)
			n_med = rng.randi_range(0, 2); n_small = rng.randi_range(2, 5); n_peb = rng.randi_range(5, 14)
	for i in n_med:
		var p := _around(centre, radius)
		_try_place("medium", p.x, p.y, rng.randf_range(0.0, 1.0))
	for i in n_small:
		var p := _around(centre, radius)
		_try_place("small", p.x, p.y, rng.randf_range(0.0, 1.0))
	for i in n_peb:
		var p := _around(centre, radius * 1.2)
		_try_place("pebble", p.x, p.y, rng.randf_range(0.6, 1.6))


func _around(c: Vector3, r: float) -> Vector2:
	# gaussian-ish falloff from the cluster centre
	var a := rng.randf() * TAU
	var d := r * sqrt(rng.randf()) * rng.randf_range(0.4, 1.0)
	return Vector2(c.x + cos(a) * d, c.z + sin(a) * d)


func _try_place(cls: String, x: float, z: float, size_t: float) -> bool:
	if not map.is_inside(x, z, 6.0):
		return false
	var h := map.height_at(x, z)
	if h < 0.35:
		return false
	var n := map.normal_at(x, z)
	if n.y < 0.62:
		return false
	var wd := map.wake_dist(x, z)
	var p := Vector3(x, h, z)
	var mesh: Mesh
	var extent: float  # target largest horizontal size (m)
	var vis := 0.0
	match cls:
		"medium":
			if wd < IslandMap.WAKE_CLEAR_RADIUS:
				return false
			mesh = _rock_meshes[rng.randi_range(0, _rock_meshes.size() - 1)]
			extent = lerpf(0.75, 1.3, size_t)
			vis = 260.0
		"small":
			if wd < 4.0:
				return false
			mesh = _rock_meshes[rng.randi_range(0, _rock_meshes.size() - 1)]
			extent = lerpf(0.25, 0.6, size_t)
			vis = 110.0
		_:
			if wd < 2.2:
				return false
			mesh = _pebble_meshes[rng.randi_range(0, _pebble_meshes.size() - 1)]
			extent = 0.0
			vis = 48.0
	var aabb := mesh.get_aabb()
	var s := size_t if cls == "pebble" else extent / maxf(maxf(aabb.size.x, aabb.size.z), 0.01)
	var r := maxf(aabb.size.x, aabb.size.z) * s * 0.5
	if tree_grid.nearest(p, 2.0) < 0.45 + r:
		return false
	if map.monument_dist(p.x, p.z) < (0.5 if cls == "pebble" else 3.0) or (cls != "pebble" and map.road_at(p.x, p.z) > 0.3):
		return false
	if cls != "pebble" and not grid.is_free(p, r, 0.25):
		return false
	if cls == "pebble" and not grid.is_free(p, r * 0.5, 0.0):
		return false
	var up := Vector3.UP.lerp(n, 0.75).normalized()
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, rng.randf() * TAU)
	if cls == "pebble":
		basis = basis * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25))
	var sy := 1.0 if cls == "medium" else rng.randf_range(0.8, 1.15)  # colliders need uniform scale
	basis = basis.scaled(Vector3(s, s * sy, s))
	# sink: the bottom of the mesh goes a little under the surface, more on slopes, so nothing floats
	var sink := (0.22 + (1.0 - n.y) * 0.6) * aabb.size.y * s
	var y := h - aabb.position.y * s - sink
	var xf := Transform3D(basis, Vector3(x, y, z))
	var key := "%s_%d_%d_%d" % [cls, mesh.get_instance_id(), int(floor(x / CHUNK)), int(floor(z / CHUNK))]
	if not _buckets.has(key):
		_buckets[key] = {"mesh": mesh, "xf": [], "vis": vis, "shadow": cls != "pebble"}
	_buckets[key].xf.append(xf)
	if cls != "pebble":
		grid.add(p, r)
	if cls == "medium":
		var cs := CollisionShape3D.new()
		cs.shape = _convex(mesh)
		cs.transform = xf
		var ck := Vector2i(int(floor(x / CHUNK)), int(floor(z / CHUNK)))
		if not _colliders.has(ck):
			var body := StaticBody3D.new()
			body.name = "RockColliders_%d_%d" % [ck.x, ck.y]
			add_child(body)
			_colliders[ck] = body
		(_colliders[ck] as StaticBody3D).add_child(cs)
	counts[cls] += 1
	return true


func _convex(mesh: Mesh) -> Shape3D:
	if not _shape_cache.has(mesh):
		_shape_cache[mesh] = mesh.create_convex_shape(true, true)
	return _shape_cache[mesh]


var _peb_ov: ShaderMaterial
func _pebble_overlay() -> ShaderMaterial:
	if _peb_ov == null:
		_peb_ov = (load("res://scripts/gathering/granite_overlay.tres") as ShaderMaterial).duplicate()
		_peb_ov.set_shader_parameter("granite", Vector3(0.5, 0.48, 0.45))
		_peb_ov.set_shader_parameter("lighten", 0.45)
	return _peb_ov


func _flush() -> void:
	for key in _buckets:
		var b: Dictionary = _buckets[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = b.mesh
		mm.instance_count = b.xf.size()
		for i in b.xf.size():
			mm.set_instance_transform(i, b.xf[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Stones_" + key
		mmi.multimesh = mm
		mmi.visibility_range_end = b.vis
		mmi.visibility_range_end_margin = 8.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if b.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not b.shadow:   # pebbles: weathered grey stone instead of the dark lichen scan
			mmi.material_overlay = _pebble_overlay()
		add_child(mmi)
