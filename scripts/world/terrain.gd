class_name Terrain
extends Node3D
## Builds the chunked terrain mesh and the heightmap collider from an IslandMap.

const CHUNK := 64

var map: IslandMap
var material: ShaderMaterial


## Distance LODs per 64 m chunk: [grid step in metres, visible from, visible to] (0 = no limit). Distances are
## measured from the chunk centre, so a chunk's LOD0 covers everything within ~80 m of the camera at least.
## Collision always uses the full-resolution heightmap, whatever LOD is drawn.
const LODS := [[1, 0.0, 128.0], [2, 128.0, 256.0], [4, 256.0, 0.0]]
const SKIRT := 3.0            ## metres the edge skirts hang down: hides cracks between chunks drawn at different LODs

var chunk_nodes := {}         ## Vector2i -> Array[MeshInstance3D] (one per LOD)


func build(island: IslandMap) -> void:
	map = island
	material = _make_material()
	var chunks := IslandMap.SIZE / CHUNK
	var levels: Array = LODS if not WorldStreamer.disabled_by_args() else [[1, 0.0, 0.0]]   # A/B: the old terrain
	for cz in chunks:
		for cx in chunks:
			var lods: Array[MeshInstance3D] = []
			for l in levels.size():
				var lod: Array = levels[l]
				var mi := MeshInstance3D.new()
				mi.name = "Chunk_%d_%d" % [cx, cz] if l == 0 else "Chunk_%d_%d_L%d" % [cx, cz, l]
				# the node sits at the chunk centre (vertices are local) so visibility ranges measure from there
				mi.position = Vector3(cx * CHUNK + CHUNK * 0.5 - IslandMap.HALF, 0.0, cz * CHUNK + CHUNK * 0.5 - IslandMap.HALF)
				mi.mesh = _build_chunk(cx * CHUNK, cz * CHUNK, lod[0], mi.position, levels.size() > 1)
				mi.material_override = material
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				mi.visibility_range_begin = lod[1]
				mi.visibility_range_end = lod[2]
				# no margins: with fade off Godot uses margins as hysteresis, and after a teleport a chunk in the
				# margin band could keep both neighbouring LODs hidden (a hole). Exact complementary ranges and one
				# shared AABB per chunk mean every LOD measures the same distance: always exactly one is drawn.
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
				if l > 0:
					mi.custom_aabb = lods[0].mesh.get_aabb()
				add_child(mi)
				lods.append(mi)
			chunk_nodes[Vector2i(cx, cz)] = lods
	_build_collision()


## One chunk at grid `step` (1, 2 or 4 m), vertices relative to `origin`. Every LOD samples the same heightmap
## points (a coarser grid is a subset of the finer one), uses the full-resolution normals and gets a skirt round
## its border, so neighbouring chunks at different LODs meet without holes.
func _build_chunk(ox: int, oz: int, step: int, origin: Vector3, skirt: bool) -> ArrayMesh:
	var cells := CHUNK / step
	var n := cells + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	verts.resize(n * n)
	normals.resize(n * n)
	uvs.resize(n * n)
	for j in n:
		for i in n:
			var gi := ox + i * step
			var gj := oz + j * step
			var x := float(gi - IslandMap.HALF)
			var z := float(gj - IslandMap.HALF)
			var k := j * n + i
			verts[k] = Vector3(x - origin.x, map.heights[map._idx(gi, gj)], z - origin.z)
			var hl := map.heights[map._idx(gi - 1, gj)]
			var hr := map.heights[map._idx(gi + 1, gj)]
			var hd := map.heights[map._idx(gi, gj - 1)]
			var hu := map.heights[map._idx(gi, gj + 1)]
			normals[k] = Vector3(hl - hr, 2.0, hd - hu).normalized()
			uvs[k] = Vector2(x, z)
	idx.resize(cells * cells * 6)
	var p := 0
	for j in cells:
		for i in cells:
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			# alternate the diagonal to avoid directional artefacts
			if (i + j) % 2 == 0:
				idx[p] = a; idx[p + 1] = b; idx[p + 2] = c
				idx[p + 3] = b; idx[p + 4] = d; idx[p + 5] = c
			else:
				idx[p] = a; idx[p + 1] = d; idx[p + 2] = c
				idx[p + 3] = a; idx[p + 4] = b; idx[p + 5] = d
			p += 6
	# skirt: the border ring copied SKIRT m down, stitched to the edge (both windings: seen from either side)
	var ring: Array[int] = []
	for i in (n if skirt else 0):
		ring.append(i)                       # north edge, west -> east
	if skirt:
		for j in range(1, n):
			ring.append(j * n + cells)       # east edge
		for i in range(cells - 1, -1, -1):
			ring.append(cells * n + i)       # south edge
		for j in range(cells - 1, 0, -1):
			ring.append(j * n)               # west edge
	var base := verts.size()
	for r in ring:
		verts.append(verts[r] - Vector3(0, SKIRT, 0))
		normals.append(normals[r])
		uvs.append(uvs[r])
	for q in ring.size():
		var top_a: int = ring[q]
		var top_b: int = ring[(q + 1) % ring.size()]
		var bot_a := base + q
		var bot_b := base + (q + 1) % ring.size()
		idx.append_array(PackedInt32Array([top_a, bot_a, top_b, top_b, bot_a, bot_b,
			top_a, top_b, bot_a, top_b, bot_b, bot_a]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainCollider"
	var shape := HeightMapShape3D.new()
	shape.map_width = IslandMap.N
	shape.map_depth = IslandMap.N
	shape.map_data = map.heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


func _make_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/terrain.gdshader")
	var T := "res://assets/textures/terrain/"
	var sets := {
		"grass": "leafy_grass", "grass2": "sparse_grass", "forest": "forrest_ground_01",
		"dirt": "forest_ground_04", "rock": "lichen_rock", "sand": "coast_sand_01",
	}
	for key in sets:
		var nm: String = sets[key]
		m.set_shader_parameter(key + "_albedo", load("%s%s/%s_diffuse_2k.jpg" % [T, nm, nm]))
		m.set_shader_parameter(key + "_normal", load("%s%s/%s_nor_gl_2k.jpg" % [T, nm, nm]))
	var ctrl := ImageTexture.create_from_image(map.make_control_image())
	m.set_shader_parameter("control_map", ctrl)
	m.set_shader_parameter("map_size", float(IslandMap.N))
	var macro := NoiseTexture2D.new()
	macro.width = 512; macro.height = 512; macro.seamless = true
	var fn := FastNoiseLite.new(); fn.frequency = 0.008; fn.fractal_octaves = 4
	macro.noise = fn
	m.set_shader_parameter("macro_noise", macro)
	return m
