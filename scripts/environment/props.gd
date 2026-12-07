class_name Props
extends Node3D
## Places scanned rocks, cliffs, stumps, logs and the spawn campfire.

var map: IslandMap
var rng := RandomNumberGenerator.new()
var _shape_cache := {}
var _avoid: Array[Vector3] = []
var placed: Array = []   ## [Vector3 position, float radius] of every solid prop, so later scatter can avoid them
var stump_meshes: Array = []


func build(island: IslandMap, trees: Array[Vector3]) -> void:
	map = island
	rng.seed = 777
	_avoid = trees
	var N := "res://assets/models/nature/"
	var rocks := _meshes(N + "rock_moss_set_01/rock_moss_set_01.gltf")
	rocks.append_array(_meshes(N + "rock_moss_set_02/rock_moss_set_02.gltf"))
	var boulders := _meshes(N + "boulder_01/boulder_01.gltf")
	boulders.append_array(_meshes(N + "namaqualand_boulder_02/namaqualand_boulder_02.gltf"))
	boulders.append_array(_meshes(N + "namaqualand_boulder_05/namaqualand_boulder_05.gltf"))
	var cliff := _meshes(N + "mountainside/mountainside.gltf")
	var stumps := _meshes(N + "tree_stump_01/tree_stump_01.gltf")
	stumps.append_array(_meshes(N + "tree_stump_02/tree_stump_02.gltf"))
	var logs := _meshes(N + "dead_tree_trunk/dead_tree_trunk.gltf")
	var branches := _meshes(N + "dry_branches_medium_01/dry_branches_medium_01.gltf")

	stump_meshes = stumps
	var t := Time.get_ticks_msec()
	_scatter("Rocks", rocks, 170, 0.5, 1.9, 3.0, 34.0, 0.7, func(f, h): return 0.35 + f * 0.4, true, 0.25)
	_scatter("Boulders", boulders, 70, 1.4, 3.4, 8.0, 95.0, 0.5, func(f, h): return smoothstep(10.0, 30.0, h) * 0.85 + 0.08, true, 0.35)
	var tc := Time.get_ticks_msec()
	_scatter_cliffs(cliff)
	if not cliff.is_empty():
		var sh := _trimesh(cliff[0]) as ConcavePolygonShape3D
		print("[Props] cliff collider %d triangles (mesh %d), built in %d ms" % [sh.get_faces().size() / 3,
			cliff[0].surface_get_array_index_len(0) / 3, Time.get_ticks_msec() - tc])
	_scatter("Stumps", stumps, 40, 0.8, 1.1, 3.5, 30.0, 0.85, func(f, h): return f, true, 0.12)
	_scatter("Logs", logs, 35, 1.0, 1.6, 3.5, 30.0, 0.85, func(f, h): return f * 0.9 + 0.05, true, 0.08)
	_scatter("Branches", branches, 140, 1.0, 1.6, 3.2, 32.0, 0.8, func(f, h): return f, false, 0.03)
	_scatter("BeachRocks", rocks, 40, 0.35, 1.2, 0.2, 2.6, 0.7, func(f, h): return 1.0, true, 0.3)
	_campfire(N, logs)
	print("[Props] built in %d ms" % (Time.get_ticks_msec() - t))


func _meshes(path: String) -> Array:
	return Vegetation.meshes_by_name(load(path)).values()


func _near_tree(p: Vector3, r: float) -> bool:
	for t in _avoid:
		if absf(t.x - p.x) < r and absf(t.z - p.z) < r:
			return true
	return false


func _trimesh(mesh: Mesh) -> Shape3D:
	var key := str(mesh.get_instance_id()) + "_tri"
	if not _shape_cache.has(key):
		_shape_cache[key] = simplified_trimesh(mesh, COLLIDER_CELL)
	return _shape_cache[key]


## Cell size (mesh units) for the simplified cliff collider: the scanned mountainside is 153k triangles, and a
## player pressed against a full-resolution trimesh costs ~20 ms per physics step (the "barely can move"
## slow-motion found by --autotest=island-walk). Clustered to 0.22 m it keeps the shape within a few cm.
const COLLIDER_CELL := 0.22


## A collision trimesh from `mesh` by vertex clustering: every vertex snaps to the average of its grid cell,
## triangles that collapse or repeat are dropped. Same surface, far fewer triangles.
static func simplified_trimesh(mesh: Mesh, cell: float) -> ConcavePolygonShape3D:
	var cells := {}          # Vector3i -> index
	var sums := PackedVector3Array()
	var counts := PackedInt32Array()
	var tris := PackedInt32Array()
	var seen := {}
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var remap := PackedInt32Array()
		remap.resize(verts.size())
		for i in verts.size():
			var v := verts[i]
			var k := Vector3i(floori(v.x / cell), floori(v.y / cell), floori(v.z / cell))
			var c: int = cells.get(k, -1)
			if c < 0:
				c = sums.size()
				cells[k] = c
				sums.append(Vector3.ZERO)
				counts.append(0)
			sums[c] += v
			counts[c] += 1
			remap[i] = c
		if idx.is_empty():
			idx.resize(verts.size())
			for i in verts.size():
				idx[i] = i
		for t in range(0, idx.size() - 2, 3):
			var a := remap[idx[t]]
			var b := remap[idx[t + 1]]
			var c2 := remap[idx[t + 2]]
			if a == b or b == c2 or a == c2:
				continue
			# one entry per unordered triangle (both windings collide the same for a trimesh)
			var lo := mini(a, mini(b, c2))
			var hi := maxi(a, maxi(b, c2))
			var key := Vector3i(lo, a + b + c2 - lo - hi, hi)
			if seen.has(key):
				continue
			seen[key] = true
			tris.append(a)
			tris.append(b)
			tris.append(c2)
	var faces := PackedVector3Array()
	faces.resize(tris.size())
	for i in tris.size():
		faces[i] = sums[tris[i]] / float(counts[tris[i]])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


func _convex(mesh: Mesh) -> Shape3D:
	if not _shape_cache.has(mesh):
		_shape_cache[mesh] = mesh.create_convex_shape(true, true)
	return _shape_cache[mesh]


func _place(parent: Node3D, mesh: Mesh, xf: Transform3D, collide: bool, trimesh := false) -> void:
	if collide:
		var sz := mesh.get_aabb().size * xf.basis.get_scale()
		placed.append([xf.origin, maxf(sz.x, sz.z) * 0.5])
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	mi.visibility_range_end = 380.0
	parent.add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = _trimesh(mesh) if trimesh else _convex(mesh)
		body.add_child(cs)
		mi.add_child(body)


func _scatter(nm: String, meshes: Array, count: int, smin: float, smax: float, hmin: float, hmax: float, min_ny: float, weight: Callable, collide: bool, sink: float) -> void:
	var parent := Node3D.new()
	parent.name = nm
	add_child(parent)
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 60:
		tries += 1
		var x := rng.randf_range(-IslandMap.HALF + 10, IslandMap.HALF - 10)
		var z := rng.randf_range(-IslandMap.HALF + 10, IslandMap.HALF - 10)
		var h := map.height_at(x, z)
		if h < hmin or h > hmax:
			continue
		var n := map.normal_at(x, z)
		if n.y < min_ny:
			continue
		if Vector2(x, z).distance_to(IslandMap.SPAWN) < IslandMap.SPAWN_CLEARING_RADIUS - 2.0 and nm != "Branches":
			continue
		if map.wake_dist(x, z) < IslandMap.WAKE_CLEAR_RADIUS - 1.0:
			continue
		if rng.randf() > weight.call(map.forest_at(x, z), h):
			continue
		var s := rng.randf_range(smin, smax)
		if _near_tree(Vector3(x, h, z), 1.2 * s + 0.6):
			continue
		var up := Vector3.UP.lerp(n, 0.6).normalized()
		var basis := Basis(Vector3.UP, rng.randf() * TAU)
		basis = Basis(Quaternion(Vector3.UP, up)) * basis
		basis = basis.scaled(Vector3.ONE * s)
		var mesh: Mesh = meshes[rng.randi_range(0, meshes.size() - 1)]
		if map.keep_clear(x, z, 4.0 + s):
			placed += 1      # counted but not placed: keeps every other prop exactly where it was
			continue
		var aabb := mesh.get_aabb()
		var y := h - sink * aabb.size.y * s - aabb.position.y * s * 0.0
		_place(parent, mesh, Transform3D(basis, Vector3(x, y, z)), collide)
		placed += 1


func _scatter_cliffs(meshes: Array) -> void:
	var parent := Node3D.new()
	parent.name = "Cliffs"
	add_child(parent)
	var placed := 0
	var tries := 0
	while placed < 22 and tries < 8000:
		tries += 1
		var x := rng.randf_range(-200, 120)
		var z := rng.randf_range(-210, 60)
		var h := map.height_at(x, z)
		var n := map.normal_at(x, z)
		if h < 12.0 or n.y > 0.72 or n.y < 0.4:
			continue
		var s := rng.randf_range(1.3, 2.0)
		var yaw := atan2(n.x, n.z) + PI  # face the slope outward
		var basis := Basis(Vector3.UP, yaw + rng.randf_range(-0.4, 0.4)).scaled(Vector3.ONE * s)
		_place(parent, meshes[0], Transform3D(basis, Vector3(x, h - 5.5 * s, z)), true, true)
		placed += 1


func _campfire(N: String, logs: Array) -> void:
	var c := Node3D.new()
	c.name = "Campfire"
	add_child(c)
	var sx := IslandMap.SPAWN.x + 4.0
	var sz := IslandMap.SPAWN.y - 3.0
	var h := map.height_at(sx, sz)
	var pit := _meshes(N + "stone_fire_pit/stone_fire_pit.gltf")
	_place(c, pit[0], Transform3D(Basis(), Vector3(sx, h - 0.05, sz)), true)
	# two sitting logs
	for k in 2:
		var a := 0.6 + k * 2.4
		var p := Vector3(sx + cos(a) * 2.4, 0, sz + sin(a) * 2.4)
		p.y = map.height_at(p.x, p.z) + 0.1
		var basis := Basis(Vector3.UP, -a + PI * 0.5).scaled(Vector3.ONE * 0.9)
		_place(c, logs[0], Transform3D(basis, p), true)
	var fire := preload("res://scripts/environment/campfire_fx.gd").new()
	fire.position = Vector3(sx, h + 0.15, sz)
	c.add_child(fire)
