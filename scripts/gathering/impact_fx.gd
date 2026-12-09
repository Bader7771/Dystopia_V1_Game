class_name ImpactFX
extends RefCounted
## One-shot particle bursts for gathering feedback (CPU particles: a few dozen at most, freed when done).

static var _chip_mesh: Mesh
static var _chunk_mesh: Mesh
static var _needle_mesh: Mesh
static var _dust_mesh: Mesh


static func _solid_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.92
	return m


static func _chip() -> Mesh:
	if _chip_mesh == null:
		var b := BoxMesh.new()
		b.size = Vector3(0.045, 0.012, 0.028)
		b.material = _solid_mat()
		_chip_mesh = b
	return _chip_mesh


static func _chunk() -> Mesh:
	if _chunk_mesh == null:
		var s := PrismMesh.new()
		s.size = Vector3(0.06, 0.04, 0.045)
		s.left_to_right = 0.3
		s.material = _solid_mat()
		_chunk_mesh = s
	return _chunk_mesh


static func _needle() -> Mesh:
	if _needle_mesh == null:
		var q := QuadMesh.new()
		q.size = Vector2(0.06, 0.018)
		var m := _solid_mat()
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		q.material = m
		_needle_mesh = q
	return _needle_mesh


static func _dust() -> Mesh:
	if _dust_mesh == null:
		var q := QuadMesh.new()
		q.size = Vector2(0.5, 0.5)
		var m := StandardMaterial3D.new()
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.9))
		g.set_color(1, Color(1, 1, 1, 0.0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64; t.height = 64
		m.albedo_texture = t
		q.material = m
		_dust_mesh = q
	return _dust_mesh


static func _ramp(cols: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for i in cols.size():
		g.add_point(float(i) / maxf(1.0, cols.size() - 1), cols[i])
	return g


static func _burst(parent: Node, pos: Vector3, mesh: Mesh, amount: int, dir: Vector3, spread: float,
		speed: float, gravity: float, life: float, cols: Array, smin := 0.7, smax := 1.3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 0.92
	p.lifetime = life
	p.local_coords = false
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -gravity, 0)
	p.damping_min = 0.5
	p.damping_max = 1.5
	p.angular_velocity_min = -540
	p.angular_velocity_max = 540
	p.particle_flag_rotate_y = true
	p.angle_min = 0
	p.angle_max = 360
	p.scale_amount_min = smin
	p.scale_amount_max = smax
	p.color_initial_ramp = _ramp(cols)
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


static func _puff(parent: Node, pos: Vector3, amount: int, col: Color, size: float, life: float, spread_r := 0.15) -> void:
	var p := _burst(parent, pos, _dust(), amount, Vector3.UP, 80.0, 0.6, -0.15, life, [col, col.darkened(0.15)], size * 0.7, size * 1.3)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = spread_r
	p.angular_velocity_min = 0
	p.angular_velocity_max = 0
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0.4))
	fade.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = fade
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func wood_chips(parent: Node, at: Vector3, normal: Vector3) -> void:
	var n := normal if normal.length() > 0.1 else Vector3.UP
	_burst(parent, at + n * 0.04, _chip(), 14, (n + Vector3(0, 0.6, 0)).normalized(), 55.0, 4.0, 9.8, 1.3,
		[Color(0.5, 0.36, 0.2), Color(0.38, 0.26, 0.15), Color(0.2, 0.14, 0.1)])
	_puff(parent, at + n * 0.05, 3, Color(0.55, 0.45, 0.33, 0.22), 0.3, 0.8)


static func needles(parent: Node, crown: Vector3, radius: float) -> void:
	var p := _burst(parent, crown, _needle(), 16, Vector3.DOWN, 30.0, 0.3, 1.6, 3.2,
		[Color(0.28, 0.36, 0.2), Color(0.42, 0.38, 0.22), Color(0.2, 0.28, 0.16)])
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius * 0.5
	p.explosiveness = 0.4


static func stone_chips(parent: Node, at: Vector3, normal: Vector3) -> void:
	var n := normal if normal.length() > 0.1 else Vector3.UP
	_burst(parent, at + n * 0.04, _chunk(), 12, (n + Vector3(0, 0.5, 0)).normalized(), 60.0, 4.5, 9.8, 1.1,
		[Color(0.4, 0.39, 0.37), Color(0.3, 0.29, 0.28), Color(0.52, 0.5, 0.47)], 0.4, 1.0)
	_puff(parent, at + n * 0.08, 4, Color(0.6, 0.58, 0.55, 0.25), 0.4, 1.1)


static func rock_burst(parent: Node, center: Vector3) -> void:
	_burst(parent, center, _chunk(), 30, Vector3.UP, 80.0, 5.0, 9.8, 1.6,
		[Color(0.42, 0.41, 0.38), Color(0.3, 0.29, 0.27), Color(0.55, 0.53, 0.5)], 1.0, 2.6)
	_puff(parent, center, 12, Color(0.62, 0.6, 0.56, 0.35), 1.1, 2.0, 0.6)


## Dust and needles where a felled tree hits the ground, spread along the trunk.
static func tree_impact(parent: Node, base: Vector3, dir: Vector3, length: float) -> void:
	for k in 4:
		var t := 0.3 + k * 0.18
		var p := base + dir * length * t
		_puff(parent, p + Vector3(0, 0.4, 0), 6, Color(0.5, 0.46, 0.38, 0.3), 1.4, 2.2, 0.9)
	var np := _burst(parent, base + dir * length * 0.65 + Vector3(0, 1.0, 0), _needle(), 40, Vector3.UP, 70.0, 3.0, 2.0, 3.0,
		[Color(0.28, 0.36, 0.2), Color(0.42, 0.38, 0.22), Color(0.2, 0.28, 0.16)])
	np.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	np.emission_sphere_radius = 2.0


## Blood spray and a little mist where a weapon hits an animal.
static func blood(parent: Node, at: Vector3, normal: Vector3) -> void:
	var n := normal if normal.length() > 0.1 else Vector3.UP
	var p := _burst(parent, at + n * 0.03, _chip(), 10, (n + Vector3(0, 0.3, 0)).normalized(), 40.0, 2.6, 9.8, 0.7,
		[Color(0.35, 0.02, 0.02), Color(0.22, 0.01, 0.01), Color(0.45, 0.05, 0.04)], 0.25, 0.6)
	p.angular_velocity_min = 0
	p.angular_velocity_max = 0
	_puff(parent, at + n * 0.05, 4, Color(0.45, 0.04, 0.03, 0.35), 0.25, 0.5, 0.05)


## Earth and grit thrown up by a bullet or arrow hitting the ground.
static func dust(parent: Node, at: Vector3, normal: Vector3) -> void:
	var n := normal if normal.length() > 0.1 else Vector3.UP
	_burst(parent, at + n * 0.03, _chunk(), 8, (n + Vector3(0, 0.8, 0)).normalized(), 35.0, 3.2, 9.8, 0.8,
		[Color(0.33, 0.27, 0.19), Color(0.24, 0.2, 0.14)], 0.2, 0.5)
	_puff(parent, at + n * 0.08, 4, Color(0.5, 0.44, 0.34, 0.3), 0.45, 1.0, 0.08)


static func cigarette_wisp(parent: Node3D) -> CPUParticles3D:
	var wisp := CPUParticles3D.new()
	wisp.amount = 7
	wisp.lifetime = 1.25
	wisp.mesh = _dust()
	wisp.emitting = false
	wisp.local_coords = false
	wisp.direction = Vector3(0.16, 1.0, 0.06)
	wisp.spread = 13.0
	wisp.initial_velocity_min = 0.13
	wisp.initial_velocity_max = 0.20
	wisp.gravity = Vector3(0.06, 0.08, 0.02)
	wisp.scale_amount_min = 0.023
	wisp.scale_amount_max = 0.035
	wisp.color_ramp = _ramp([Color(0.74, 0.77, 0.8, 0.0), Color(0.74, 0.77, 0.8, 0.045), Color(0.74, 0.77, 0.8, 0.0)])
	var expansion := Curve.new()
	expansion.add_point(Vector2(0, 0.34))
	expansion.add_point(Vector2(1, 1.45))
	wisp.scale_amount_curve = expansion
	wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(wisp)
	return wisp


static func timber_break(parent: Node, pos: Vector3) -> void:
	_puff(parent, pos, 8, Color(0.59, 0.47, 0.32, 0.33), 1.05, 1.35, 0.63)
	_burst(parent, pos, _chip(), 10, Vector3.UP, 88.0, 3.6, 9.8, 0.9,
		[Color(0.55, 0.37, 0.19), Color(0.33, 0.25, 0.15)], 0.35, 0.9)


static func satchel_ember(parent: Node, pos: Vector3) -> void:
	_puff(parent, pos, 2, Color(0.50, 0.45, 0.38, 0.32), 0.12, 0.52, 0.04)
	_burst(parent, pos, _dust(), 5, Vector3.UP, 70.0, 0.9, 2.8, 0.24,
		[Color(1.0, 0.50, 0.10, 1.0), Color(1.0, 0.77, 0.28, 1.0)], 0.055, 0.11)


static func satchel_explosion(parent: Node3D, pos: Vector3, normal: Vector3) -> void:
	_puff(parent, pos + normal * 0.17, 7, Color(1.0, 0.47, 0.12, 0.85), 2.3, 0.38, 0.38)
	_puff(parent, pos + normal * 0.34, 16, Color(0.27, 0.25, 0.22, 0.60), 2.6, 2.1, 0.62)
	_burst(parent, pos, _chip(), 20, (normal + Vector3.UP * 0.55).normalized(), 64.0, 7.0, 9.8, 1.0,
		[Color(0.43, 0.26, 0.13), Color(0.23, 0.19, 0.14), Color(0.58, 0.40, 0.23)], 0.75, 2.2)
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.56, 0.25)
	flash.light_energy = 3.7
	flash.omni_range = 6.2
	parent.add_child(flash)
	flash.global_position = pos + normal * 0.45
	var tween := flash.create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.26)
	tween.tween_callback(flash.queue_free)
