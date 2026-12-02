class_name Viewmodel
extends Node3D
## First-person presentation of the held item: a pair of real arms (the survivor model, arms only) solved onto the
## item every frame by ArmRig, using the grips and poses in HoldProfiles.
##
## The item is driven by a pose (idle / aim / throw stance) plus additive layers: walk bob, sprint pose, keyframed
## clips (attack, reload, throw), recoil springs, mouse sway, and the raise / lower used when switching items.
## The anchor hand is solved toward the item first and the item is then attached to where that hand actually
## ended up, so the item can never float away from the hand; the second hand is solved onto the item afterwards.
## Gameplay (WeaponController) asks for actions (play a clip, aim, draw the bow, kick) and listens to clip_event
## for the moments that matter ("hit", "release", "mag_in", ...).

signal clip_event(name: String)
signal switched(id: StringName)

const MODEL := "res://assets/models/character/survivor.glb"
const VM_SHADER := preload("res://shaders/viewmodel.gdshader")
const FLASH_SHADER := preload("res://shaders/viewmodel_flash.gdshader")
const ARMS_OFFSET := Vector3(0.0, -1.62, 0.07)   ## skeleton origin relative to the camera
const LOWER_TIME := 0.2
const RAISE_TIME := 0.32
const BASE_FOV := 60.0
const ADS_FOV := 50.0

var arms: Node3D
var skel: Skeleton3D
var rig := ArmRig.new()
var item_root: Node3D
var item: Node3D
var item_id: StringName = &""        ## what is in the hands right now (lags wanted_id during a switch)
var wanted_id: StringName = &""
var profile := {}
var parts := {}

# --- animation state
var raise := 0.0
var _lowering := false
var clip_name := ""
var clip_t := 0.0
var _clip := {}
var _fired := {}
var aim := 0.0
var aim_want := false
var throw_ready := 0.0
var throw_want := false
var draw := 0.0
var draw_want := false
var draw_time := 0.0
var arrow_nocked := false
var vm_fov := 50.0
var _carry := [Vector3.ZERO, Vector3.ZERO]   ## pose of an interrupted clip, eased back to rest                    ## current viewmodel field of view (mirrors the "viewmodel_fov" global)
var can_nock := true                 ## set by the weapon logic: arrows available?
var _nock_t := -1.0
var _string_snap := 0.0
var _pump_off := 0.0                 ## shotgun: pump slide offset (item space, +Z = back)
var _shot_t := 9.0                   ## seconds since the last shot (shotgun pump cycle)
var _cyl_angle := 0.0                ## revolver cylinder rotation
var _cyl_target := 0.0
var mag_state := 0                   ## rifle reload: 0 seated, 1 in hand (old), 2 gone, 3 in hand (new)
var _move := 0.0
var _sprint := 0.0
var _crouch := 0.0
var _phase := 0.0
var _t := 0.0
var _kick := Vector3.ZERO            ## recoil: x = push back (m), y = pitch up (deg), z = yaw (deg)
var _kick_v := Vector3.ZERO
var _sway := Vector2.ZERO
var _rig_off := Vector3.ZERO
var _left_w := 0.0                   ## how much the left hand is on the item
var _flash: MeshInstance3D
var _flash_light: OmniLight3D
var _flash_t := 0.0
var _casings: Array = []
var _player: PlayerController
var attack_progress := 0.0           ## 0..1 while a strike clip plays (drives the world body's arm too)


func setup(player: PlayerController) -> void:
	_player = player
	name = "ViewModel"
	var scene: PackedScene = load(MODEL)
	arms = scene.instantiate() as Node3D
	arms.name = "ViewArms"
	add_child(arms)
	arms.rotation.y = PI          # the model faces +Z; the camera looks down -Z
	arms.position = ARMS_OFFSET
	skel = PlayerBody.find_skeleton(arms)
	Outfit.prepare(arms, 2, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	rig.setup(skel)
	item_root = Node3D.new()
	item_root.name = "Held"
	add_child(item_root)
	_make_flash()
	rig.rest_arm("l", 0.0)
	rig.rest_arm("r", 0.0)
	vm_fov = BASE_FOV
	RenderingServer.global_shader_parameter_set("viewmodel_fov", vm_fov)


# ================================================================ public API

## Show item `id` (or nothing for &""): lowers the current item, swaps, raises the new one.
func set_item(id: StringName) -> void:
	wanted_id = id
	if id == item_id and not _lowering:
		return
	if item_id == &"":
		_swap()
		return
	_lowering = true
	_cancel_actions()


func is_ready() -> bool:
	return item_id != &"" and item_id == wanted_id and not _lowering and raise > 0.97


func is_busy() -> bool:
	return not is_ready() or clip_name != ""


func has_clip(nm: String) -> bool:
	return profile.get("clips", {}).has(nm)


## Play a keyframed clip from the profile. Returns false if busy or the clip does not exist.
func play(nm: String) -> bool:
	if not is_ready() or clip_name != "" or not has_clip(nm):
		return false
	clip_name = nm
	_clip = profile.clips[nm]
	clip_t = 0.0
	_fired = {}
	return true


func clip_length(nm: String) -> float:
	return profile.get("clips", {}).get(nm, {}).get("len", 0.0)


## Recoil kick: push back (m), muzzle climb (deg), random yaw (deg).
func kick(back: float, climb: float, yaw: float) -> void:
	_kick_v += Vector3(back * 30.0, climb * 30.0, yaw * 30.0)


func muzzle_flash() -> void:
	_flash_t = 0.05
	if _flash:
		_flash.rotation.z = randf() * TAU
		var s := randf_range(0.85, 1.25)
		_flash.scale = Vector3(s, s, s)
	_eject_casing()


## Bow: arrow leaves the string.
func release_arrow() -> void:
	arrow_nocked = false
	_string_snap = 1.0
	draw = 0.0
	draw_time = 0.0
	_nock_t = -0.35          # short pause, then the hand fetches the next arrow


func cancel_clip() -> void:
	if clip_name != "" and not _clip.is_empty():
		# keep the pose the clip was in and ease it out (no snap when e.g. firing interrupts the inspection)
		var c := _sample_clip(_clip, clip_t)
		_carry = [c[0], c[1]]
	clip_name = ""
	_clip = {}
	attack_progress = 0.0


func add_look_sway(rel: Vector2) -> void:
	_sway += rel * 0.00011
	_sway = _sway.limit_length(0.05)


## Where a viewmodel point (world position of a viewmodel node) appears to be in the real world. The viewmodel is
## drawn with its own field of view, so a point at camera-space (x, y, z) shows on screen where the world camera
## would show (x, y, z) * vm_focal / world_focal in x and y. Projectiles start here so they leave the visible model.
func apparent_world(p: Vector3) -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return p
	var k := tan(deg_to_rad(cam.fov) * 0.5) / tan(deg_to_rad(vm_fov) * 0.5)
	var cs := cam.global_transform.affine_inverse() * p
	return cam.global_transform * Vector3(cs.x * k, cs.y * k, cs.z)


## Bow: tip and tail of the nocked arrow as they appear in the world (see apparent_world), or empty if none.
func nocked_arrow_world() -> Array:
	var a: Node3D = parts.get("NockedArrow")
	if item_id != &"bow" or a == null or not a.visible:
		return []
	return [apparent_world(a.global_transform * Vector3(0, 0, -0.76)), apparent_world(a.global_position)]


func muzzle_global() -> Vector3:
	var m: Node3D = parts.get("Muzzle")
	return m.global_position if m else global_position


# ================================================================ item swap

func _cancel_actions() -> void:
	cancel_clip()
	aim_want = false
	draw_want = false
	throw_want = false


func _swap() -> void:
	if item:
		item.queue_free()
		item = null
	parts.clear()
	for c in _casings:
		c.node.queue_free()
	_casings.clear()
	item_id = wanted_id
	raise = 0.0
	_lowering = false
	aim = 0.0
	draw = 0.0
	throw_ready = 0.0
	mag_state = 0
	_left_w = 0.0
	profile = {}
	if item_id == &"":
		switched.emit(item_id)
		return
	var data: ItemData = Items.get_item(item_id)
	profile = HoldProfiles.get_profile(item_id)
	if profile.is_empty():
		profile = HoldProfiles.get_profile(&"stone_hatchet")
	if data and data.held_model:
		item = data.held_model.instantiate() as Node3D
		item_root.add_child(item)
		convert_materials(item)
		for n in item.find_children("*", "Node3D", true, false):
			parts[String(n.name)] = n
	if item_id == &"torch":
		var flame := preload("res://scripts/environment/campfire_fx.gd").new()
		flame.torch = true
		flame.position = Vector3(0, 0.43, 0)
		item.add_child(flame)
	elif item_id == &"bow":
		_setup_bow()
	elif _mag_rifle():
		var m: Node3D = parts.get("Magazine")
		if m:
			parts["mag_rest"] = m.transform
		var b: Node3D = parts.get("Bolt")
		if b:
			parts["bolt_rest"] = b.transform
	arrow_nocked = item_id == &"bow" and can_nock
	switched.emit(item_id)


## Swap the imported materials for the viewmodel shader (keeps textures and values).
## Magazine-fed rifles share the mag-swap reload choreography.
func _mag_rifle() -> bool:
	return item_id == &"ak47" or item_id == &"m4"


static func convert_materials(root: Node) -> void:
	for c in root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s) as BaseMaterial3D
			var m := ShaderMaterial.new()
			m.shader = VM_SHADER
			if src:
				m.set_shader_parameter("albedo_color", src.albedo_color)
				if src.albedo_texture:
					m.set_shader_parameter("albedo_tex", src.albedo_texture)
					m.set_shader_parameter("has_albedo", true)
				if src.normal_enabled and src.normal_texture:
					m.set_shader_parameter("normal_tex", src.normal_texture)
					m.set_shader_parameter("has_normal", true)
					m.set_shader_parameter("normal_strength", src.normal_scale)
				if src.roughness_texture:
					m.set_shader_parameter("orm_tex", src.roughness_texture)
					m.set_shader_parameter("has_orm", true)
				m.set_shader_parameter("roughness", src.roughness)
				m.set_shader_parameter("metallic", src.metallic)
				m.set_shader_parameter("uv_xform", Vector4(src.uv1_scale.x, src.uv1_scale.y, src.uv1_offset.x, src.uv1_offset.y))
				m.set_shader_parameter("use_vertex_color", src.vertex_color_use_as_albedo)
			mi.set_surface_override_material(s, m)


# ================================================================ per frame

func _process(delta: float) -> void:
	if _player == null or not visible:
		return
	_t += delta
	_update_state(delta)
	if item_id == &"" or item == null:
		rig.rest_arm("l", 0.0)
		rig.rest_arm("r", 0.0)
		return
	var view_xf := _item_pose(delta)
	var to_skel := skel.global_transform.affine_inverse() * global_transform
	var item_skel := to_skel * view_xf
	var grips: Dictionary = profile.grips
	var anchor: String = profile.get("anchor", "r")
	var other := "l" if anchor == "r" else "r"
	# anchor hand -> item follows the hand
	rig.solve_arm(anchor, item_skel * grips[anchor], profile.poles.get(anchor, Vector3.DOWN))
	var actual := rig.palm_xf(anchor) * (grips[anchor] as Transform3D).affine_inverse()
	item_root.global_transform = skel.global_transform * actual
	_animate_parts(delta)
	# second hand
	var target = _other_hand_target(other, actual, to_skel)
	if target == null:
		rig.rest_arm(other, 0.0)
	else:
		rig.solve_arm(other, target, profile.poles.get(other, Vector3.DOWN))
		if _mag_rifle() and (mag_state == 1 or mag_state == 3):
			_attach_mag_to_hand()
	rig.curl(anchor, profile.curls.get(anchor, [0.8, 0.9, 0.9, 0.9, 0.9]))
	if target != null:
		rig.curl(other, _other_curl(other))
	_update_flash(delta)
	_update_casings(delta)


func _update_state(delta: float) -> void:
	# switching
	if _lowering:
		raise = move_toward(raise, 0.0, delta / LOWER_TIME)
		if raise <= 0.0:
			_swap()
	elif item_id != &"":
		raise = move_toward(raise, 1.0, delta / RAISE_TIME)
	# locomotion
	var speed := _player.horizontal_speed() if _player.is_on_floor() else 0.0
	_move = lerpf(_move, clampf(speed / _player.walk_speed, 0.0, 1.6), delta * 8.0)
	var sprinting := _player.is_sprinting and speed > _player.walk_speed + 0.4 and clip_name == "" and draw < 0.05
	_sprint = lerpf(_sprint, 1.0 if sprinting else 0.0, delta * 7.0)
	_crouch = lerpf(_crouch, 1.0 if _player.is_crouching else 0.0, delta * 6.0)
	_phase += delta * speed * 1.9
	aim = move_toward(aim, 1.0 if (aim_want and profile.has("ads")) else 0.0, delta / 0.18)
	throw_ready = move_toward(throw_ready, 1.0 if (throw_want and profile.has("throw")) else 0.0, delta / 0.25)
	if draw_want and arrow_nocked:
		draw = move_toward(draw, 1.0, delta / 0.75)
		draw_time += delta
	else:
		draw = move_toward(draw, 0.0, delta / 0.25)
		if draw <= 0.0:
			draw_time = 0.0
	_string_snap = move_toward(_string_snap, 0.0, delta * 6.0)
	if item_id == &"bow" and not arrow_nocked and can_nock:
		_nock_t += delta / 0.6
		if _nock_t >= 1.0:
			_nock_t = -1.0
			arrow_nocked = true
	vm_fov = lerpf(BASE_FOV, ADS_FOV, aim)
	RenderingServer.global_shader_parameter_set("viewmodel_fov", vm_fov)
	# clip time + events
	if clip_name != "":
		clip_t += delta
		for e in _clip.get("events", []):
			if clip_t >= e[0] and not _fired.has(e[1]):
				_fired[e[1]] = true
				_on_clip_event(e[1])
				clip_event.emit(e[1])
		var L: float = _clip.len
		attack_progress = clampf(clip_t / L, 0.0, 1.0) if clip_name == "attack" else 0.0
		if clip_t >= L:
			cancel_clip()
	# recoil spring (critically damped toward zero)
	var acc := -_kick * 180.0 - _kick_v * 22.0
	_kick_v += acc * delta
	_kick += _kick_v * delta
	_sway = _sway.lerp(Vector2.ZERO, delta * 7.0)
	_rig_off = _rig_off.lerp(profile.get("rig_offset", Vector3.ZERO), delta * 8.0)
	arms.position = ARMS_OFFSET + _rig_off


func _on_clip_event(nm: String) -> void:
	match nm:
		"mag_out":
			mag_state = 1
		"mag_in":
			mag_state = 0
			var m: Node3D = parts.get("Magazine")
			if m:
				m.transform = parts.mag_rest


## Item transform in view space for this frame.
func _item_pose(delta: float) -> Transform3D:
	var xf: Transform3D = profile.pose
	if profile.has("ads") and aim > 0.0:
		xf = xf.interpolate_with(profile.ads, _ease(aim))
	if profile.has("drawn") and draw > 0.0:
		xf = xf.interpolate_with(profile.drawn, _ease(draw))
	if profile.has("throw") and throw_ready > 0.0:
		xf = xf.interpolate_with(profile.throw, _ease(throw_ready))
	var pos := Vector3.ZERO
	var rot := Vector3.ZERO
	# sprint pose
	var spr: Array = profile.get("sprint", [Vector3.ZERO, Vector3.ZERO])
	var sw := _sprint * (1.0 - aim)
	pos += spr[0] * sw
	rot += spr[1] * sw
	# walk / run bob (figure eight), breathing, crouch tuck
	var still := 1.0 - aim * 0.85
	var m := _move * still
	pos += Vector3(sin(_phase) * 0.011, -absf(cos(_phase)) * 0.012, 0.0) * m * (1.0 + _sprint * 0.8)
	rot += Vector3(-absf(cos(_phase)) * 1.2, sin(_phase) * 1.4, sin(_phase) * 1.0) * m
	pos.y += sin(_t * 1.7) * 0.0025 * still
	rot.x += sin(_t * 1.7 + 0.6) * 0.35 * still
	pos += Vector3(-0.01, 0.015, 0.0) * _crouch
	# bow: holding at full draw slowly gets shaky
	if draw > 0.0:
		var shake := clampf((draw_time - 2.5) / 3.0, 0.0, 1.0)
		rot += Vector3(sin(_t * 23.0), sin(_t * 17.0 + 1.0), 0.0) * shake * 0.8
		pos += Vector3(-0.01, 0.005, 0.02) * _ease(draw)
	# clip
	if clip_name != "":
		var c := _sample_clip(_clip, clip_t)
		pos += c[0]
		rot += c[1]
	_carry[0] = (_carry[0] as Vector3).lerp(Vector3.ZERO, minf(1.0, delta * 10.0))
	_carry[1] = (_carry[1] as Vector3).lerp(Vector3.ZERO, minf(1.0, delta * 10.0))
	pos += _carry[0]
	rot += _carry[1]
	# recoil
	pos.z += _kick.x
	rot.x += _kick.y
	rot.y += _kick.z
	# mouse sway
	pos += Vector3(-_sway.x, _sway.y, 0.0) * 0.6
	rot += Vector3(_sway.y * 60.0, -_sway.x * 60.0, -_sway.x * 40.0)
	# raise / lower for switching
	var lo := 1.0 - _ease(raise)
	pos += Vector3(0.02, -0.3, 0.08) * lo
	rot += Vector3(-45.0, 8.0, 15.0) * lo
	var r := Basis.from_euler(rot * (PI / 180.0), EULER_ORDER_YXZ)
	return Transform3D(r * xf.basis, xf.origin + pos)


func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


## Catmull-Rom through the clip keys: returns [pos, rot].
func _sample_clip(c: Dictionary, t: float) -> Array:
	var keys: Array = c["keys"]
	if keys.size() < 2:
		return [Vector3.ZERO, Vector3.ZERO]
	var i := 0
	while i < keys.size() - 2 and t > keys[i + 1][0]:
		i += 1
	var k1: Array = keys[i]
	var k2: Array = keys[i + 1]
	var k0: Array = keys[maxi(0, i - 1)]
	var k3: Array = keys[mini(keys.size() - 1, i + 2)]
	var u := clampf((t - k1[0]) / maxf(0.0001, k2[0] - k1[0]), 0.0, 1.0)
	return [_cr(k0[1], k1[1], k2[1], k3[1], u), _cr(k0[2], k1[2], k2[2], k3[2], u)]


static func _cr(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, u: float) -> Vector3:
	var u2 := u * u
	var u3 := u2 * u
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u3)


# ================================================================ second hand

func _other_hand_target(side: String, item_skel: Transform3D, to_skel: Transform3D):
	var grips: Dictionary = profile.grips
	match item_id:
		&"ak47", &"m4":
			return _rifle_left(item_skel)
		&"shotgun":
			var g: Transform3D = grips.l
			g.origin.z += _pump_off
			return item_skel * g
		&"bow":
			return _bow_right(item_skel, to_skel)
		&"spear":
			var w := 1.0 - throw_ready
			if w < 0.05:
				return null
			var g: Transform3D = grips.l
			# during a thrust the shaft slides through the front hand
			if clip_name == "attack":
				var c := _sample_clip(_clip, clip_t)
				g.origin.z -= c[0].z * 0.85
			var t: Transform3D = item_skel * g
			if w < 1.0:
				var away := t
				away.origin += to_skel.basis * Vector3(-0.1, -0.35, 0.15)
				t = away.interpolate_with(t, _ease(w))
			return t
	if grips.has(side):
		return item_skel * grips[side]
	return null


func _other_curl(side: String) -> Array:
	if _mag_rifle() and (mag_state == 2 or clip_name == "reload" and _fired.has("mag_in") and not _fired.has("reloaded")):
		return [0.6, 0.55, 0.6, 0.65, 0.7]
	return profile.curls.get(side, [0.6, 0.7, 0.75, 0.8, 0.85])


## Rifle reload choreography for the left hand: handguard -> magazine -> pull it out and away -> new magazine ->
## seat it -> charging handle -> rack -> handguard.
const RELOAD_L := [
	[0.0, "l", Vector3.ZERO], [0.25, "l_mag", Vector3.ZERO], [0.42, "l_mag", Vector3.ZERO],
	[0.62, "l_mag", Vector3(-0.01, -0.12, 0.04)], [0.85, "l_mag", Vector3(-0.08, -0.42, 0.12)],
	[1.05, "l_mag", Vector3(-0.08, -0.42, 0.12)], [1.3, "l_mag", Vector3(0.0, -0.06, 0.012)],
	[1.42, "l_mag", Vector3.ZERO], [1.62, "l_bolt", Vector3.ZERO], [1.9, "l_bolt", Vector3.ZERO],
	[2.0, "l_bolt", Vector3(0, 0, 0.075)], [2.1, "l_bolt", Vector3.ZERO], [2.6, "l", Vector3.ZERO]]


func _rifle_left(item_skel: Transform3D):
	var grips: Dictionary = profile.grips
	if clip_name != "reload":
		return item_skel * grips.l
	var t := clip_t
	var i := 0
	while i < RELOAD_L.size() - 2 and t > RELOAD_L[i + 1][0]:
		i += 1
	var a: Array = RELOAD_L[i]
	var b: Array = RELOAD_L[i + 1]
	var u := _ease(clampf((t - a[0]) / maxf(0.001, b[0] - a[0]), 0.0, 1.0))
	var ta: Transform3D = item_skel * grips[a[1]]
	ta.origin += item_skel.basis * a[2]
	var tb: Transform3D = item_skel * grips[b[1]]
	tb.origin += item_skel.basis * b[2]
	# magazine leaves the view between the two far keys
	if t > 0.85 and t < 1.05:
		if mag_state == 1:
			mag_state = 2
		if t > 0.98 and mag_state == 2:
			mag_state = 3
	return ta.interpolate_with(tb, u)


func _attach_mag_to_hand() -> void:
	var m: Node3D = parts.get("Magazine")
	if m == null:
		return
	var in_palm: Transform3D = (profile.grips.l_mag as Transform3D).affine_inverse() * (parts.mag_rest as Transform3D)
	var palm_global := skel.global_transform * rig.palm_xf("l")
	m.global_transform = palm_global * in_palm
	m.visible = mag_state != 2


# ================================================================ bow

func _setup_bow() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = VM_SHADER
	mat.set_shader_parameter("albedo_color", Color(0.86, 0.8, 0.66))
	mat.set_shader_parameter("roughness", 0.7)
	for nm in ["StringA", "StringB"]:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.0013
		cyl.bottom_radius = 0.0013
		cyl.height = 1.0
		cyl.radial_segments = 5
		cyl.rings = 1
		mi.mesh = cyl
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = nm
		item.add_child(mi)
		parts[nm] = mi
	var arrow_scene: PackedScene = Items.get_item(&"arrow").held_model
	if arrow_scene:
		var a := arrow_scene.instantiate() as Node3D
		a.name = "NockedArrow"
		item.add_child(a)
		convert_materials(a)
		parts["NockedArrow"] = a
	var n: Node3D = parts.get("Nock")
	parts["nock_rest"] = n.position if n else Vector3(-0.006, 0.07, 0.15)


## Nock point (item space) for the current draw.
func _nock_point() -> Vector3:
	var p: Vector3 = parts.get("nock_rest", Vector3(-0.006, 0.07, 0.15))
	var snap := sin(_string_snap * 9.0) * _string_snap * 0.02
	return p + Vector3(0, 0, profile.get("draw_len", 0.3) * _ease(draw) - snap)


func _bow_right(item_skel: Transform3D, to_skel: Transform3D):
	var nock := _nock_point()
	# hook grip on the string: palm right of and behind the string, fingers forward around it
	var g := HoldProfiles.grip(nock + Vector3(0.0, -0.012, 0.055), Vector3.UP, Vector3(-1, 0, 0.25), 0.02)
	var t: Transform3D = item_skel * g
	if not arrow_nocked:
		# fetch the next arrow: dip out of view and come back
		var k := clampf(_nock_t, 0.0, 1.0)
		var away := sin(k * PI) if _nock_t >= 0.0 else clampf(1.0 + _nock_t / 0.35, 0.0, 1.0) * 0.4
		if not can_nock:
			away = 0.55
		t.origin += to_skel.basis * Vector3(0.12, -0.32, 0.12) * away
	return t


func _animate_parts(_delta: float) -> void:
	match item_id:
		&"bow":
			var flex := _ease(draw) * 0.2 - sin(_string_snap * 9.0) * _string_snap * 0.03
			var lu: Node3D = parts.get("LimbUpper")
			var ll: Node3D = parts.get("LimbLower")
			if lu:
				lu.rotation.x = flex
			if ll:
				ll.rotation.x = -flex
			var nock := _nock_point()
			var tu: Node3D = parts.get("TipUpper")
			var tl: Node3D = parts.get("TipLower")
			if tu and tl:
				var inv := item.global_transform.affine_inverse()
				_place_string(parts.StringA, inv * tu.global_position, nock)
				_place_string(parts.StringB, inv * tl.global_position, nock)
			var a: Node3D = parts.get("NockedArrow")
			if a:
				var showing := arrow_nocked or (_nock_t > 0.45 and can_nock)
				a.visible = showing
				if arrow_nocked:
					var rest := Vector3(-0.02, 0.066, -0.005)
					a.transform = _look(nock, (rest - nock).normalized())
				elif showing:
					# arrow in the fingers on the way to the string
					var palm := skel.global_transform * rig.palm_xf("r")
					var lp := item.global_transform.affine_inverse() * palm
					a.transform = _look(lp.origin + lp.basis.z * 0.03, (lp.basis * Vector3(0.3, 0.2, -1.0)).normalized())
		&"shotgun":
			_shot_t += _delta
			var k := clampf((_shot_t - 0.28) / 0.34, 0.0, 1.0)
			_pump_off = sin(k * PI) * 0.085 if _shot_t < 1.0 else 0.0
			if clip_name == "reload" and clip_t > 1.85 and clip_t < 2.05:
				_pump_off = sin((clip_t - 1.85) / 0.2 * PI) * 0.085
			var pm: Node3D = parts.get("Pump")
			if pm:
				if not parts.has("pump_rest"):
					parts["pump_rest"] = pm.transform
				pm.transform = (parts.pump_rest as Transform3D).translated(Vector3(0, 0, _pump_off))
		&"revolver":
			var cy: Node3D = parts.get("Cylinder")
			if cy:
				if not parts.has("cyl_rest"):
					parts["cyl_rest"] = cy.transform
				_cyl_angle = lerpf(_cyl_angle, _cyl_target, minf(1.0, _delta * 18.0))
				var rest: Transform3D = parts.cyl_rest
				var pivot := Vector3(0, 0.026, 0)    # bore axis of the cylinder (item space)
				cy.transform = Transform3D(Basis(Vector3.BACK, _cyl_angle), pivot) * Transform3D(Basis(), -pivot) * rest
		&"ak47", &"m4":
			var b: Node3D = parts.get("Bolt")
			if b and parts.has("bolt_rest"):
				var off := 0.0
				if clip_name == "reload":
					off = 0.075 * clampf(1.0 - absf(clip_t - 2.0) / 0.1, 0.0, 1.0)
				off += clampf(_kick.x * 4.0, 0.0, 0.06)
				b.transform = (parts.bolt_rest as Transform3D).translated_local(Vector3(0, 0, off))
			var m: Node3D = parts.get("Magazine")
			if m and mag_state == 0:
				m.transform = parts.mag_rest
				m.visible = true


func _place_string(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var L := d.length()
	if L < 0.001:
		return
	var y := d / L
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	mi.transform = Transform3D(Basis(x, y * L, z), (a + b) * 0.5)


static func _look(origin: Vector3, fwd: Vector3) -> Transform3D:
	var z := -fwd
	var up := Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(z).normalized()
	return Transform3D(Basis(x, z.cross(x), z), origin)


# ================================================================ muzzle flash + casings

func _make_flash() -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var p := Vector2(x - 31.5, y - 31.5) / 32.0
			var r := p.length()
			var a := atan2(p.y, p.x)
			var spikes := pow(absf(cos(a * 3.0)), 8.0) * 0.6 + pow(absf(cos(a * 5.0 + 0.4)), 12.0) * 0.4
			var v := clampf(exp(-r * r * 9.0) + spikes * clampf(1.0 - r, 0.0, 1.0) ** 2.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.85 + 0.15 * (1.0 - r), 0.6 * (1.0 - r), v))
	var mat := ShaderMaterial.new()
	mat.shader = FLASH_SHADER
	mat.set_shader_parameter("tex", ImageTexture.create_from_image(img))
	_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.16, 0.16)
	_flash.mesh = q
	_flash.material_override = mat
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	add_child(_flash)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.72, 0.4)
	_flash_light.omni_range = 7.0
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	add_child(_flash_light)


func _update_flash(delta: float) -> void:
	_flash_t -= delta
	var on := _flash_t > 0.0
	_flash.visible = on
	var m: Node3D = parts.get("Muzzle")
	if m and on:
		var p := m.global_position
		_flash.global_position = p + item_root.global_basis.z * -0.035
		# face the camera, spin randomly (set in muzzle_flash)
		var cam_basis := global_basis
		var roll := _flash.rotation.z
		_flash.global_basis = cam_basis
		_flash.rotate_object_local(Vector3.BACK, roll)
		_flash_light.global_position = p
	_flash_light.light_energy = 2.6 if on else move_toward(_flash_light.light_energy, 0.0, delta * 60.0)


func _eject_casing() -> void:
	var e: Node3D = parts.get("Ejection")
	if e == null:
		return
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0045
	cyl.bottom_radius = 0.0057
	cyl.height = 0.039
	cyl.radial_segments = 8
	cyl.rings = 1
	mi.mesh = cyl
	var mat := ShaderMaterial.new()
	mat.shader = VM_SHADER
	mat.set_shader_parameter("albedo_color", Color(0.78, 0.55, 0.22))
	mat.set_shader_parameter("metallic", 1.0)
	mat.set_shader_parameter("roughness", 0.3)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var local := global_transform.affine_inverse() * e.global_transform
	mi.transform = Transform3D(Basis(Vector3.BACK, PI / 2), local.origin)
	var v := Vector3(randf_range(1.6, 2.2), randf_range(1.0, 1.6), randf_range(0.2, 0.6))
	_casings.append({"node": mi, "v": v, "spin": Vector3(randf_range(-30, 30), randf_range(-20, 20), randf_range(10, 25)), "t": 0.0})


func _update_casings(delta: float) -> void:
	for i in range(_casings.size() - 1, -1, -1):
		var c: Dictionary = _casings[i]
		c.t += delta
		c.v.y -= 9.0 * delta
		var n: MeshInstance3D = c.node
		n.position += c.v * delta
		n.rotation += c.spin * delta
		if c.t > 0.55:
			n.queue_free()
			_casings.remove_at(i)
