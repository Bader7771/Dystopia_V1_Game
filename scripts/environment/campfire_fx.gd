extends Node3D
## Campfire: flame + smoke + ember particles and a flickering warm light.

var torch := false   # small handheld flame instead of a campfire
var _light: OmniLight3D
var _t := 0.0
var _base := 2.0


func _ready() -> void:
	var k := 0.28 if torch else 1.0
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.52, 0.2)
	_base = 0.55 if torch else 2.0
	_light.omni_range = 6.0 if torch else 9.0
	_light.shadow_enabled = false
	_light.light_volumetric_fog_energy = 0.0 if torch else 0.25
	_light.light_specular = 0.3
	_light.position = Vector3(0, 0.15 if torch else 0.6, 0)
	add_child(_light)
	var flame := _particles(_flame_material(), 22 if torch else 70, 0.4 if torch else 0.75, Vector3(0, 0.35 if torch else 1.4, 0), 0.32 * k, 0.12 * k, Color(1.0, 0.46, 0.12, 0.7 if torch else 1.0), 0.45 if torch else 1.2, true)
	(flame.process_material as ParticleProcessMaterial).emission_sphere_radius = 0.22 * k
	add_child(flame)
	var core := _particles(_flame_material(), 10 if torch else 20, 0.3, Vector3(0, 0.2 if torch else 0.8, 0), 0.2 * k, 0.08 * k, Color(1.0, 0.75, 0.35, 0.6 if torch else 1.0), 0.4 if torch else 1.0, true)
	(core.process_material as ParticleProcessMaterial).emission_sphere_radius = 0.1 * k
	add_child(core)
	if not torch:
		add_child(_particles(_smoke_material(), 30, 4.5, Vector3(0.25, 1.0, 0.1), 0.35, 1.6, Color(0.3, 0.29, 0.28, 0.28), 1.0, false))
	var embers := _particles(_flame_material(), 4 if torch else 22, 1.2 if torch else 1.6, Vector3(0, 0.5 if torch else 2.0, 0), 0.015 if torch else 0.025, 0.01 if torch else 0.02, Color(1.0, 0.45, 0.1), 1.5, true)
	(embers.process_material as ParticleProcessMaterial).spread = 25.0
	(embers.process_material as ParticleProcessMaterial).turbulence_enabled = true
	add_child(embers)


func _process(delta: float) -> void:
	_t += delta
	_light.light_energy = _base + sin(_t * 13.0) * 0.12 * _base + sin(_t * 7.3) * 0.15 * _base + randf() * 0.08 * _base


func _flame_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	return m


func _smoke_material() -> StandardMaterial3D:
	var m := _flame_material()
	m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return m


func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	return t


func _particles(mat: Material, amount: int, life: float, vel: Vector3, size0: float, size1: float, col: Color, energy: float, fade_hot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	var pm := ParticleProcessMaterial.new()
	pm.direction = vel.normalized()
	pm.initial_velocity_min = vel.length() * 0.7
	pm.initial_velocity_max = vel.length() * 1.2
	pm.gravity = Vector3(0, 0.2, 0)
	p.local_coords = torch
	pm.spread = 12.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	var curve := Curve.new()
	curve.add_point(Vector2(0, size0 / maxf(size0, size1)))
	curve.add_point(Vector2(1, size1 / maxf(size0, size1)))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	pm.scale_min = maxf(size0, size1)
	pm.scale_max = maxf(size0, size1) * 1.3
	var grad := Gradient.new()
	var hot := Color(col.r * energy, col.g * energy, col.b * energy, col.a)
	grad.set_color(0, hot if fade_hot else col)
	grad.set_color(1, Color(col.r * 0.3, col.g * 0.1, 0, 0) if fade_hot else Color(col.r, col.g, col.b, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
