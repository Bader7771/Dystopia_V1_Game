class_name Vegetation
extends Node3D
## Scatters trees, grass, ferns and saplings over the island using chunked MultiMeshes.

const TREE_CHUNK := 64.0
const TREE_CARD_DISTANCE := 86.0
const TREE_VISIBILITY := 460.0
const GRASS_CHUNK := 32.0
const TREE_CELL := 5.2
const GRASS_CELL := 0.62

var map: IslandMap
var rng := RandomNumberGenerator.new()
var tree_positions: Array[Vector3] = []   # used by props to avoid overlap
## One record per tree, used by the ResourceManager to chop individual trees:
## {pos, xf, mesh, is_pine, mmi (MultiMeshInstance3D), index (instance in mmi), shape (CollisionShape3D)}
var tree_records: Array = []

var _fir_meshes: Array[Mesh] = []
var _pine_meshes: Array[Mesh] = []
var _ground_cover: Dictionary = {}
var _hidden_cover: Dictionary = {}


func build(island: IslandMap) -> void:
	map = island
	rng.seed = 4242
	_load_trees()
	var t0 := Time.get_ticks_msec()
	_scatter_trees()
	var t1 := Time.get_ticks_msec()
	_scatter_grass()
	var t2 := Time.get_ticks_msec()
	_scatter_ferns()
	_scatter_saplings()
	print("[Vegetation] trees %d (%d ms), grass %d ms, rest %d ms" % [tree_positions.size(), t1 - t0, t2 - t1, Time.get_ticks_msec() - t2])


# ---------------------------------------------------------------- materials

func _foliage_mat(albedo: String, normal: String, tint := Color(1, 1, 1)) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/foliage.gdshader")
	m.set_shader_parameter("albedo_tex", load(albedo))
	m.set_shader_parameter("normal_tex", load(normal))
	m.set_shader_parameter("tint", tint)
	return m


func _bark_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var B := "res://assets/textures/bark/knotted_pine_bark_"
	m.albedo_texture = load(B + "diffuse_2k.jpg")
	m.albedo_color = Color(0.82, 0.76, 0.7)
	m.normal_enabled = true
	m.normal_texture = load(B + "nor_gl_2k.jpg")
	m.normal_scale = 1.2
	m.ao_enabled = true
	m.ao_texture = load(B + "arm_2k.jpg")
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness_texture = load(B + "arm_2k.jpg")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	return m


func _load_trees() -> void:
	var F := "res://assets/textures/foliage/"
	var bark := _bark_mat()
	var fir_leaf := _foliage_mat(F + "fir_branch_albedo.png", F + "fir_branch_normal.png", Color(0.95, 1.0, 0.95))
	var fir_top := _foliage_mat(F + "fir_side_albedo.png", F + "fir_side_normal.png")
	var pine_leaf := _foliage_mat(F + "pine_branch_albedo.png", F + "pine_branch_normal.png", Color(1.0, 1.0, 0.92))
	var pine_top := _foliage_mat(F + "pine_side_albedo.png", F + "pine_side_normal.png")
	for i in range(1, 5):
		_fir_meshes.append(_prep_tree("res://assets/models/trees/fir_%02d.glb" % i, bark, fir_leaf, fir_top))
	for i in range(1, 4):
		_pine_meshes.append(_prep_tree("res://assets/models/trees/pine_%02d.glb" % i, bark, pine_leaf, pine_top))


func _prep_tree(path: String, bark: Material, leaf: Material, top: Material) -> Mesh:
	var mesh := _first_mesh(load(path))
	for s in mesh.get_surface_count():
		var nm := ""
		var cur := mesh.surface_get_material(s)
		if cur:
			nm = cur.resource_name
		if nm.contains("top"):
			mesh.surface_set_material(s, top)
		elif nm.contains("leaves"):
			mesh.surface_set_material(s, leaf)
		else:
			mesh.surface_set_material(s, bark)
	return mesh


static func _first_mesh(scene: PackedScene) -> Mesh:
	var inst := scene.instantiate()
	var found: Mesh = null
	var stack: Array = [inst]
	while stack.size() > 0 and found == null:
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			found = n.mesh
		stack.append_array(n.get_children())
	inst.free()
	return found


static func meshes_by_name(scene: PackedScene) -> Dictionary:
	var out := {}
	var inst := scene.instantiate()
	var stack: Array = [inst]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			out[String(n.name)] = n.mesh
		stack.append_array(n.get_children())
	inst.free()
	return out


# ---------------------------------------------------------------- trees

func _scatter_trees() -> void:
	var buckets := {}  # key -> Array[Transform3D]
	var steps := int(IslandMap.SIZE / TREE_CELL)
	var colliders := {}   # one StaticBody3D per 64 m chunk, so the WorldStreamer can switch chunks on and off
	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.32
	trunk_shape.height = 8.0
	for gz in steps:
		for gx in steps:
			var x := -IslandMap.HALF + (gx + rng.randf_range(0.1, 0.9)) * TREE_CELL
			var z := -IslandMap.HALF + (gz + rng.randf_range(0.1, 0.9)) * TREE_CELL
			var f := map.forest_at(x, z)
			var h := map.height_at(x, z)
			if h < 3.2:
				continue
			var p := f * 0.9 + 0.025
			if Vector2(x, z).distance_to(IslandMap.SPAWN) < IslandMap.SPAWN_CLEARING_RADIUS + 4.0:
				p = 0.0
			if map.wake_dist(x, z) < IslandMap.WAKE_CLEAR_RADIUS:
				p = 0.0
			if rng.randf() > p:
				continue
			var n := map.normal_at(x, z)
			if n.y < 0.82:
				continue
			var is_pine := rng.randf() < (0.25 + (1.0 - f) * 0.5 + smoothstep(18.0, 32.0, h) * 0.3)
			var meshes := _pine_meshes if is_pine else _fir_meshes
			var vi := rng.randi_range(0, meshes.size() - 1)
			var s := rng.randf_range(0.8, 1.25)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.1), s))
			var pos := Vector3(x, h - 0.25, z)
			if map.keep_clear(x, z, 7.0):
				continue
			var key := "%s%d_%d_%d" % ["p" if is_pine else "f", vi, int(floor(x / TREE_CHUNK)), int(floor(z / TREE_CHUNK))]
			if not buckets.has(key):
				buckets[key] = {"mesh": meshes[vi], "xf": [], "records": []}
			var xf := Transform3D(basis, pos)
			buckets[key].xf.append(xf)
			tree_positions.append(pos)
			var cs := CollisionShape3D.new()
			cs.shape = trunk_shape
			cs.position = pos + Vector3(0, 4.0, 0)
			var ck := Vector2i(int(floor(x / TREE_CHUNK)), int(floor(z / TREE_CHUNK)))
			if not colliders.has(ck):
				var body := StaticBody3D.new()
				body.name = "TreeColliders_%d_%d" % [ck.x, ck.y]
				add_child(body)
				colliders[ck] = body
			(colliders[ck] as StaticBody3D).add_child(cs)
			var rec := {"pos": pos, "xf": xf, "mesh": meshes[vi], "is_pine": is_pine, "scale": s,
				"index": buckets[key].xf.size() - 1, "shape": cs, "mmi": null}
			buckets[key].records.append(rec)
			tree_records.append(rec)
	var foliage := "res://assets/textures/foliage/"
	var cards := [
		_card_mesh(foliage + "fir_side_albedo.png", foliage + "fir_side_normal.png", 1.0, 1.0),
		_card_mesh(foliage + "pine_side_albedo.png", foliage + "pine_side_normal.png", 1.0, 1.0),
	]
	for key in buckets:
		var bucket: Dictionary = buckets[key]
		var size: Vector3 = (bucket.mesh as Mesh).get_aabb().size
		var card_scale := Vector3(maxf(size.x, size.z) * 0.92, size.y, maxf(size.x, size.z) * 0.92)
		var card_xfs: Array = []
		for xf: Transform3D in bucket.xf:
			card_xfs.append(xf.scaled_local(card_scale))
		var mmi := _make_multimesh("Trees_" + key, bucket.mesh, bucket.xf, 0.0, TREE_CARD_DISTANCE, true)
		var lod := _make_multimesh("TreeCards_" + key, cards[int(key.begins_with("p"))],
			card_xfs, TREE_CARD_DISTANCE, TREE_VISIBILITY, false)
		mmi.visibility_range_end_margin = 0.0
		for rec in bucket.records:
			rec.mmi = mmi
			rec.lod = lod
			rec.lod_scale = card_scale


func _make_multimesh(nm: String, mesh: Mesh, xfs: Array, vis_begin: float, vis_end: float, shadows: bool, custom: Array = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom.size() > 0
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		if custom.size() > 0:
			mm.set_instance_custom_data(i, custom[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.visibility_range_begin = vis_begin
	mmi.visibility_range_end = vis_end
	mmi.visibility_range_end_margin = 10.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	if nm.begins_with("Grass_") or nm.begins_with("Ferns_") or nm.begins_with("Saplings_"):
		var positions := PackedVector2Array()
		positions.resize(xfs.size())
		for i in xfs.size():
			var pos: Vector3 = xfs[i].origin
			positions[i] = Vector2(pos.x, pos.z)
		var cell := _cover_cell(positions[0])
		if not _ground_cover.has(cell):
			_ground_cover[cell] = []
		_ground_cover[cell].append({"mesh": mm, "positions": positions})
	return mmi


func _cover_cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / TREE_CHUNK), floori(point.y / TREE_CHUNK))


## Suppress only decorative plants under a physical floor. Reference counts let adjacent
## tiles share the cleared rim and restore the exact scatter transforms when removed.
func set_foundation_cover(center: Vector3, half_width: float, covered: bool) -> void:
	var margin := Vector2.ONE * (half_width + 0.60)
	var point := Vector2(center.x, center.z)
	var bounds := Rect2(point - margin, margin * 2.0)
	var first := _cover_cell(bounds.position)
	var last := _cover_cell(bounds.end)
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for batch: Dictionary in _ground_cover.get(Vector2i(x, z), []):
				_update_foundation_cover(batch.mesh, batch.positions, bounds, covered)


func _update_foundation_cover(mesh: MultiMesh, positions: PackedVector2Array, bounds: Rect2, covered: bool) -> void:
	var hidden: Dictionary = _hidden_cover.get(mesh, {})
	for i in positions.size():
		if not bounds.has_point(positions[i]):
			continue
		var entry: Dictionary = hidden.get(i, {})
		if covered:
			if entry.is_empty():
				var xf := mesh.get_instance_transform(i)
				hidden[i] = {"transform": xf, "count": 1}
				mesh.set_instance_transform(i, xf.scaled_local(Vector3.ONE * 0.001))
			else:
				entry.count += 1
		elif not entry.is_empty():
			entry.count -= 1
			if entry.count == 0:
				mesh.set_instance_transform(i, entry.transform)
				hidden.erase(i)
	if hidden.is_empty():
		_hidden_cover.erase(mesh)
	else:
		_hidden_cover[mesh] = hidden


# ---------------------------------------------------------------- grass

func _grass_mesh() -> ArrayMesh:
	# three crossed quads, 1.0 m wide, 0.55 m tall, base at y=0; UV.x 0..1 remapped per instance in shader
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var a := k * PI / 3.0 + 0.2
		var dx := Vector3(cos(a), 0, sin(a)) * 0.5
		var nrm := Vector3.UP
		var v := [-dx, dx, dx + Vector3(0, 0.55, 0), -dx + Vector3(0, 0.55, 0)]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(nrm)
			st.set_uv(uv[idx])
			st.add_vertex(v[idx])
	var mesh := st.commit()
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/grass.gdshader")
	m.set_shader_parameter("albedo_tex", load("res://assets/textures/foliage/grass_card_albedo.png"))
	mesh.surface_set_material(0, m)
	return mesh


func _scatter_grass() -> void:
	var mesh := _grass_mesh()
	var chunks := int(IslandMap.SIZE / GRASS_CHUNK)
	var per := int(GRASS_CHUNK / GRASS_CELL)
	var total := 0
	for cz in chunks:
		for cx in chunks:
			var ox := -IslandMap.HALF + cx * GRASS_CHUNK
			var oz := -IslandMap.HALF + cz * GRASS_CHUNK
			# quick reject chunks that are entirely sea
			if map.height_at(ox + GRASS_CHUNK * 0.5, oz + GRASS_CHUNK * 0.5) < -3.0 and map.height_at(ox, oz) < -3.0:
				continue
			var xfs := []
			var custom := []
			for j in per:
				for i in per:
					var x := ox + (i + rng.randf()) * GRASS_CELL
					var z := oz + (j + rng.randf()) * GRASS_CELL
					var h := map.height_at(x, z)
					if h < 2.4:
						continue
					var f := map.forest_at(x, z)
					var v := map.variation_at(x, z)
					var p := (1.0 - f) * 0.85 + f * 0.1
					p *= smoothstep(2.4, 3.6, h) * (1.0 - smoothstep(34.0, 42.0, h))
					var wd := map.wake_dist(x, z)
					if wd < 3.2:
						p *= lerpf(0.06, 1.0, smoothstep(1.6, 3.2, wd))  # flattened where the survivor sleeps
					p *= 0.55 + v * 0.6
					if rng.randf() > p:
						continue
					var n := map.normal_at(x, z)
					if n.y < 0.78:
						continue
					var s := rng.randf_range(0.7, 1.15)
					var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, 1.0, s))
					var cc := Color(0.5 * float(rng.randi_range(0, 1)) + rng.randf_range(-0.02, 0.02), clampf(v + rng.randf_range(-0.2, 0.2), 0.0, 1.0), rng.randf_range(0.7, 1.15) * (1.0 + (1.0 - f) * 0.15), 0)
					# overgrown but trodden: thin on the road and the gravel yard, none under the buildings
					if map.road_at(x, z) > rng.randf() * 1.15 or MilitaryMonument.blocks_grass(x, z) or ExclusionZone.blocks_grass(x, z):
						continue
					xfs.append(Transform3D(basis, Vector3(x, h - 0.04, z)))
					custom.append(cc)
			if xfs.size() > 0:
				total += xfs.size()
				_make_multimesh("Grass_%d_%d" % [cx, cz], mesh, xfs, 0.0, 56.0, false, custom)
	print("[Vegetation] grass clumps: ", total)


# ---------------------------------------------------------------- ferns & saplings

func _scatter_ferns() -> void:
	var ferns := meshes_by_name(load("res://assets/models/nature/fern_02/fern_02.gltf"))
	var fern_meshes: Array = ferns.values()
	var buckets := {}
	var cell := 3.2
	var steps := int(IslandMap.SIZE / cell)
	for gz in steps:
		for gx in steps:
			var x := -IslandMap.HALF + (gx + rng.randf()) * cell
			var z := -IslandMap.HALF + (gz + rng.randf()) * cell
			var f := map.forest_at(x, z)
			if f < 0.25 or rng.randf() > f * 0.42 or map.wake_dist(x, z) < 6.0:
				continue
			var h := map.height_at(x, z)
			if h < 3.0 or map.normal_at(x, z).y < 0.8:
				continue
			var vi := rng.randi_range(0, fern_meshes.size() - 1)
			var s := rng.randf_range(0.9, 1.7)
			var key := "%d_%d_%d" % [vi, int(floor(x / TREE_CHUNK)), int(floor(z / TREE_CHUNK))]
			var fxf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, h - 0.05, z))
			if map.keep_clear(x, z, 3.0):
				continue
			if not buckets.has(key):
				buckets[key] = {"mesh": fern_meshes[vi], "xf": []}
			buckets[key].xf.append(fxf)
	for key in buckets:
		_make_multimesh("Ferns_" + key, buckets[key].mesh, buckets[key].xf, 0.0, 55.0, false)


func _card_mesh(albedo: String, normal: String, w: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var a := k * PI / 3.0
		var dx := Vector3(cos(a), 0, sin(a)) * w * 0.5
		var v := [-dx, dx, dx + Vector3(0, h, 0), -dx + Vector3(0, h, 0)]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		var col := [Color(0.2, 0.3, 0, 1), Color(0.2, 0.3, 0, 1), Color(0.8, 0.3, 0, 1), Color(0.8, 0.3, 0, 1)]
		for idx in [0, 1, 2, 0, 2, 3]:
			var p: Vector3 = v[idx]
			st.set_normal((Vector3(p.x, 0.5, p.z)).normalized())
			st.set_uv(uv[idx])
			st.set_color(col[idx])
			st.add_vertex(p)
	st.generate_tangents()
	var mesh := st.commit()
	var m := _foliage_mat(albedo, normal)
	m.set_shader_parameter("inner_dark", 0.75)
	mesh.surface_set_material(0, m)
	return mesh


func _scatter_saplings() -> void:
	var F := "res://assets/textures/foliage/"
	var kinds := [
		_card_mesh(F + "fir_side_albedo.png", F + "fir_side_normal.png", 1.4, 2.6),
		_card_mesh(F + "pine_side_albedo.png", F + "pine_side_normal.png", 1.4, 2.6),
	]
	var buckets := {}
	var cell := 7.0
	var steps := int(IslandMap.SIZE / cell)
	for gz in steps:
		for gx in steps:
			var x := -IslandMap.HALF + (gx + rng.randf()) * cell
			var z := -IslandMap.HALF + (gz + rng.randf()) * cell
			var f := map.forest_at(x, z)
			var edge := f * (1.0 - f) * 4.0  # strongest at forest edges
			if rng.randf() > 0.08 + edge * 0.35 or f < 0.05:
				continue
			var h := map.height_at(x, z)
			if h < 3.2 or map.normal_at(x, z).y < 0.85:
				continue
			if Vector2(x, z).distance_to(IslandMap.SPAWN) < IslandMap.SPAWN_CLEARING_RADIUS or map.wake_dist(x, z) < 8.0:
				continue
			var vi := rng.randi_range(0, 1)
			var s := rng.randf_range(0.5, 1.3)
			var key := "%d_%d_%d" % [vi, int(floor(x / TREE_CHUNK)), int(floor(z / TREE_CHUNK))]
			var sxf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, h - 0.1, z))
			if map.keep_clear(x, z, 5.0):
				continue
			if not buckets.has(key):
				buckets[key] = {"mesh": kinds[vi], "xf": []}
			buckets[key].xf.append(sxf)
	for key in buckets:
		_make_multimesh("Saplings_" + key, buckets[key].mesh, buckets[key].xf, 0.0, 140.0, true)
