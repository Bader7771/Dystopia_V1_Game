class_name SmokingPose
extends RefCounted
## Both survivor rigs sample the same hand choreography. Props follow solved palms.

const PACK_IDLE := Vector3(-0.149, -0.154, -0.386)
const PACK_OPEN := Vector3(-0.082, -0.171, -0.445)
const MATCH_FINGERS := [0.93, 0.86, 0.69, 0.85, 0.95]

var _prop: Node3D
var _tip: MeshInstance3D
var _wisp: CPUParticles3D
var _paper: Node3D
var _paper_owner: Node3D
var _match: MeshInstance3D
var _flame: MeshInstance3D


static func pack_idle() -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(-0.26, 0.17, 0.11)), PACK_IDLE)


static func cigarette_idle() -> Transform3D:
	var palm := HoldProfiles.contact("r", Vector3(0.172, -0.173, -0.384),
		Vector3(-0.33, 0.72, -0.61), Vector3(-0.95, -0.18, 0.13), Vector3.ZERO)
	return palm * cigarette_grip().affine_inverse()


static func cigarette_grip() -> Transform3D:
	# The filter sits at the index/middle gap. The paper angles out from
	# the palm instead of lying flush against the two fingers.
	return _cigarette_socket(Vector3(0.0, 0.64, -0.77))


static func _cigarette_socket(axis: Vector3) -> Transform3D:
	var in_palm := HoldProfiles.tool_pose(Vector3(0.0255, 0.003, -0.060), axis, Vector3.RIGHT)
	in_palm.origin -= in_palm.basis.y * 0.030
	return in_palm.affine_inverse()


static func held_cigarette_grip() -> Transform3D:
	var profile := HoldProfiles.get_profile(SmokingSession.CIGARETTE)
	var frame: Transform3D = profile.grips.r
	frame.origin *= float(profile.get("scale", 1.0))
	return frame


static func _extract_grip(settle: float) -> Transform3D:
	var grip := _cigarette_socket(Vector3(0.0, 0.96, -0.28))
	var profile := HoldProfiles.get_profile(SmokingSession.CIGARETTE)
	grip.origin *= float(profile.get("scale", 1.0))
	return grip.interpolate_with(held_cigarette_grip(), settle)


static func _match_grip() -> Transform3D:
	return HoldProfiles.grip(Vector3(0, -0.011, 0), Vector3.DOWN, Vector3.RIGHT, 0.009)


static func active(id: StringName, session: SmokingSession) -> bool:
	return (id == SmokingSession.PACK and session.stage == SmokingSession.Stage.EXTRACT) 		or (id == SmokingSession.CIGARETTE and session.stage >= SmokingSession.Stage.HOLD)


static func primary(id: StringName, session: SmokingSession) -> Transform3D:
	var t := session.elapsed
	if id == SmokingSession.PACK:
		var open := Transform3D(Basis.from_euler(Vector3(-0.29, 0.12, -0.46)), PACK_OPEN)
		var unpack := smoothstep(0.0, 0.36, t)
		var stow := smoothstep(0.86, SmokingSession.EXTRACT_TIME, t)
		var lowered := pack_idle()
		lowered.origin += Vector3(-0.10, -0.25, 0.07)
		return pack_idle().interpolate_with(open, unpack).interpolate_with(lowered, stow)

	var low := cigarette_idle()
	var at_lips := HoldProfiles.tool_pose(Vector3(0.052, -0.084, -0.222), Vector3(-0.63, 0.31, -0.71), Vector3.UP)
	if session.stage == SmokingSession.Stage.SMOKE:
		low.origin.y += sin(t * 2.1) * 0.0035
	low = low.interpolate_with(at_lips, mouth_weight(session))
	if session.stage == SmokingSession.Stage.FINISH:
		var progress := smoothstep(0.0, SmokingSession.FINISH_TIME, t)
		low.basis = Basis(Vector3.FORWARD, progress * 0.8) * low.basis
		low.origin += Vector3(0.085, -0.26, 0.08) * progress
	return low


static func mouth_weight(session: SmokingSession) -> float:
	var t := session.elapsed
	if session.stage == SmokingSession.Stage.LIGHT:
		return smoothstep(0.07, 0.64, t) * (1.0 - smoothstep(1.32, SmokingSession.LIGHT_TIME, t))
	if session.stage == SmokingSession.Stage.SMOKE:
		var period := maxf(3.1, session.duration / 3.0)
		var phase := fmod(t + 0.24, period)
		return smoothstep(0.35, 1.10, phase) * (1.0 - smoothstep(1.86, 2.55, phase)) \
			* (1.0 - smoothstep(session.duration - 0.68, session.duration, t))
	return 0.0


static func secondary(id: StringName, session: SmokingSession, item: Transform3D, view: Transform3D):
	var t := session.elapsed
	if id == SmokingSession.PACK:
		var approach := view * cigarette_idle()
		approach.origin += view.basis * Vector3(0.01, -0.035, -0.01)
		var reach := smoothstep(0.08, 0.51, t)
		var pull := smoothstep(0.53, 0.86, t)
		var settle := smoothstep(0.72, SmokingSession.EXTRACT_TIME, t)
		var socket := _extract_grip(settle)
		var axis := -item.basis.y.normalized()
		var direction := view.basis * Vector3(-0.30, -0.28, -1)
		var opening := item * Vector3(0.020 + smoothstep(0.65, 0.86, t) * 0.036,
			0.038 + pull * 0.093, 0.009)
		# The finger gap meets the opening at the filter, 30 mm down the cigarette.
		var pick := HoldProfiles.tool_pose(opening - axis * 0.030, axis, direction)
		var fingers := -socket.basis.z
		pick.basis *= Basis(Vector3.UP, -atan2(fingers.x, fingers.z))
		var take := approach.interpolate_with(pick, reach)
		var idle: Transform3D = HoldProfiles.get_profile(SmokingSession.CIGARETTE).pose
		return take.interpolate_with(view * idle, settle) * socket
	if id == SmokingSession.CIGARETTE and session.stage == SmokingSession.Stage.LIGHT:
		var reach := smoothstep(0.12, 0.72, t) * (1.0 - smoothstep(1.08, 1.59, t))
		if reach < 0.01:
			return null
		var rest := view * Transform3D(Basis(Vector3.FORWARD, -0.2), Vector3(-0.23, -0.31, -0.33))
		var rise := (view.basis.y + view.basis.x * 0.24).normalized()
		var tip := item * Vector3(0.0054, 0.082, 0.002)
		var match_pose := HoldProfiles.tool_pose(tip - rise * 0.019, rise, view.basis.z)
		return rest.interpolate_with(match_pose * _match_grip(), reach)
	return null


func clear() -> void:
	for node in [_prop, _tip, _wisp, _match, _flame]:
		if is_instance_valid(node):
			node.queue_free()
	_prop = null
	_tip = null
	_wisp = null
	_match = null
	_flame = null
	_paper = null
	_paper_owner = null


func update(parent: Node3D, session: SmokingSession, id: StringName, model: Node3D,
		rig: ArmRig, skeleton: Skeleton3D, vm: Viewmodel, first_person: bool) -> void:
	if id == SmokingSession.PACK:
		if _paper_owner != model:
			clear()
			_paper_owner = model
		var inv := session.who.inventory
		var slot = inv.get_slot(session.who.active_slot)
		var has_contents: bool = slot != null and slot.id == SmokingSession.PACK and SmokingSession.remaining(slot) > 0
		for mesh: MeshInstance3D in model.find_children("Packed*", "MeshInstance3D", true, false):
			mesh.visible = has_contents or session.stage == SmokingSession.Stage.EXTRACT and session.elapsed < 0.52
		if session.stage == SmokingSession.Stage.EXTRACT and session.elapsed >= 0.52:
			if not is_instance_valid(_prop):
				_prop = Items.get_item(SmokingSession.CIGARETTE).held_model.instantiate()
				parent.add_child(_prop)
				if first_person:
					Viewmodel.convert_materials(_prop)
			if not first_person:
				var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if vm.visible else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				Outfit.set_shadow(_prop, shadow)
			var settle := smoothstep(0.72, SmokingSession.EXTRACT_TIME, session.elapsed)
			var fitted := skeleton.global_transform * rig.palm_xf("r") * _extract_grip(settle).affine_inverse()
			var profile := HoldProfiles.get_profile(SmokingSession.CIGARETTE)
			fitted.basis = fitted.basis.scaled(Vector3.ONE * float(profile.get("scale", 1.0)))
			_prop.global_transform = fitted
		elif is_instance_valid(_prop):
			_prop.queue_free()
			_prop = null
		return

	if id != SmokingSession.CIGARETTE:
		if _paper_owner != null or is_instance_valid(_wisp):
			clear()
		return
	if _paper_owner != model:
		clear()
		_paper_owner = model
		_paper = model.find_child("Paper", true, false) as Node3D
		if first_person and DisplayServer.get_name() != "headless":
			_tip = _glow(model, Color(1.0, 0.28, 0.045), 0.0039, true)
			_wisp = ImpactFX.cigarette_wisp(parent)
	var paper_length := lerpf(0.057, 0.006, session.burn_fraction())
	if _paper:
		_paper.scale.y = paper_length / 0.057
	var local_tip := Vector3.UP * (0.027 + paper_length)
	if is_instance_valid(_tip):
		_tip.position = local_tip
		_tip.visible = session.lit()
		_wisp.global_position = vm.apparent_world(model.to_global(local_tip))
		_wisp.emitting = session.stage == SmokingSession.Stage.SMOKE or session.lit() and session.elapsed > 1.1
	if first_person and session.stage == SmokingSession.Stage.LIGHT and session.elapsed > 0.26 			and session.elapsed < 1.49:
		if not is_instance_valid(_match):
			_match = MeshInstance3D.new()
			var stick := BoxMesh.new()
			stick.size = Vector3(0.0024, 0.036, 0.0024)
			var finish := StandardMaterial3D.new()
			finish.albedo_color = Color(0.54, 0.33, 0.17)
			stick.material = finish
			_match.mesh = stick
			parent.add_child(_match)
			Viewmodel.convert_materials(_match)
			_flame = _glow(_match, Color(1.0, 0.61, 0.13), 0.008, true)
			_flame.position.y = 0.019
		_match.global_transform = skeleton.global_transform * rig.palm_xf("l") * _match_grip().affine_inverse()
		_flame.visible = session.elapsed >= SmokingSession.FLAME_TIME - 0.12 and session.elapsed < 1.22
	elif is_instance_valid(_match):
		_match.queue_free()
		_match = null
		_flame = null


static func _glow(parent: Node3D, color: Color, radius: float, first_person: bool) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var glow := SphereMesh.new()
	glow.radius = radius
	glow.height = radius * 1.5
	glow.radial_segments = 8
	glow.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.75
	glow.material = mat
	node.mesh = glow
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	if first_person:
		Viewmodel.convert_materials(node)
		var shader := node.get_active_material(0) as ShaderMaterial
		shader.set_shader_parameter("emission", Vector3(color.r, color.g, color.b) * 2.1)
	return node
