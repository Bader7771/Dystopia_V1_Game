class_name Terrain
extends Node3D
## Builds the chunked terrain mesh and the heightmap collider from an IslandMap.

const CHUNK := 64

var map: IslandMap
var material: ShaderMaterial


func build(island: IslandMap) -> void:
	map = island
	material = _make_material()
	var chunks := IslandMap.SIZE / CHUNK
	for cz in chunks:
		for cx in chunks:
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			mi.mesh = _build_chunk(cx * CHUNK, cz * CHUNK)
			mi.material_override = material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi)
	_build_collision()


func _build_chunk(ox: int, oz: int) -> ArrayMesh:
	var n := CHUNK + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	verts.resize(n * n)
	normals.resize(n * n)
	uvs.resize(n * n)
	for j in n:
		for i in n:
			var gi := ox + i
			var gj := oz + j
			var x := float(gi - IslandMap.HALF)
			var z := float(gj - IslandMap.HALF)
			var k := j * n + i
			verts[k] = Vector3(x, map.heights[map._idx(gi, gj)], z)
			var hl := map.heights[map._idx(gi - 1, gj)]
			var hr := map.heights[map._idx(gi + 1, gj)]
			var hd := map.heights[map._idx(gi, gj - 1)]
			var hu := map.heights[map._idx(gi, gj + 1)]
			normals[k] = Vector3(hl - hr, 2.0, hd - hu).normalized()
			uvs[k] = Vector2(x, z)
	idx.resize(CHUNK * CHUNK * 6)
	var p := 0
	for j in CHUNK:
		for i in CHUNK:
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
