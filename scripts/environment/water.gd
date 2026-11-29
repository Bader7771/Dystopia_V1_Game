class_name Water
extends MeshInstance3D
## Large ocean plane around the island.

func _ready() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(2400, 2400)
	pm.subdivide_width = 240
	pm.subdivide_depth = 240
	mesh = pm
	position.y = IslandMap.SEA_LEVEL
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/water.gdshader")
	m.set_shader_parameter("normal_a", _noise_normal(11, 0.012))
	m.set_shader_parameter("normal_b", _noise_normal(23, 0.02))
	material_override = m


func _noise_normal(s: int, freq: float) -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	t.width = 512; t.height = 512
	t.seamless = true
	t.as_normal_map = true
	t.bump_strength = 6.0
	var n := FastNoiseLite.new()
	n.seed = s
	n.frequency = freq
	n.fractal_octaves = 4
	t.noise = n
	return t
