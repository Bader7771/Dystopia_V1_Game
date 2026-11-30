class_name WakeUpSequence
extends Node3D
## New-game intro: the survivor lies asleep on the grass above the beach, seen through a slowly drifting
## cinematic camera. SPACE starts the wake-up: the body stirs, props itself up, sits, pushes up through a crouch
## and stands, while the camera glides into the head and hands over seamlessly to the first-person camera.
## Runs once per new game (not on respawn or when opening menus).

signal finished

const DURATION := 5.2

var waiting := false        ## true while "PRESS SPACE" is shown
var waking := false
var progress := 0.0         ## 0..1 during the wake-up

var player: PlayerController
var body: PlayerBody
var map: IslandMap
var cam: Camera3D
var _skel: Skeleton3D
var _anim: CharacterAnimator
var _head_idx := -1
var _pelvis_root := Vector3.ZERO     # pelvis rest position in the model root's space
var _root_to_skel := Transform3D.IDENTITY
var _keys: Array = []
var _t := 0.0
var _idle_t := 0.0
var _cine_from: Transform3D
var _clip_set := false
var _head_hidden := false
var _origin_y := 0.0


func start(p: PlayerController, island: IslandMap) -> void:
	player = p
	map = island
	body = p.get_node("Body")
	_skel = body.shadow_skel
	_anim = body.animator
	_head_idx = _skel.find_bone("head")
	_root_to_skel = body.shadow_root.global_transform.affine_inverse() * _skel.global_transform
	_pelvis_root = _root_to_skel * _anim.bone_rest_position("pelvis")
	_origin_y = player.global_position.y
	_build_keys()
	body.set_cinematic(true)
	_apply_pose(0.0, 0.0)
	cam = Camera3D.new()
	cam.name = "IntroCamera"
	cam.fov = 50.0
	cam.near = 0.05
	cam.far = 1200.0
	add_child(cam)
	cam.global_transform = _cinematic_xf(0.0)
	cam.current = true
	Game.set_state(Game.State.INTRO)
	Sfx.start_ambience()


## Called once the loading screen has faded: show the prompt after a short, quiet moment.
func reveal() -> void:
	get_tree().create_timer(1.4).timeout.connect(func(): waiting = true)


func _unhandled_input(event: InputEvent) -> void:
	if waiting and not waking and Game.state == Game.State.INTRO and event.is_action_pressed("jump"):
		get_viewport().set_input_as_handled()
		begin()


func begin() -> void:
	if waking:
		return
	waiting = false
	waking = true
	_t = 0.0
	_cine_from = cam.global_transform
	Sfx.play("wake_breath", -2.0, 0.0)
	get_tree().create_timer(DURATION * 0.42).timeout.connect(func(): Sfx.play("cloth", -4.0))
	get_tree().create_timer(DURATION * 0.7).timeout.connect(func(): Sfx.play("cloth", -6.0))


# ---------------------------------------------------------------- pose keys

func _ground(local: Vector3) -> float:
	var w := player.global_transform * Vector3(local.x, 0, local.z)
	return map.height_at(w.x, w.z) - _origin_y


func _build_keys() -> void:
	var A := CharacterAnimator
	var stand_pelvis := Basis(Vector3.UP, PI) * _pelvis_root
	# pelvis targets in Body space: +Z is behind the standing player (the head end), feet toward the sea
	_keys = [
		{"t": 0.0, "p": -PI * 0.5, "roll": 0.1, "pelvis": Vector3(0.0, 0.13, 0.55), "R": {
			"head": A.ry(0.55) * A.rx(-0.08), "neck_01": A.ry(0.12),
			"upperarm_l": A.rz(-0.62) * A.rx(0.08), "lowerarm_l": A.rx(0.3),
			"upperarm_r": A.rz(0.2) * A.rx(-0.42), "lowerarm_r": A.rx(1.55), "hand_r": A.rx(0.2),
			"thigh_l": A.rz(0.1), "calf_l": A.rx(0.08), "foot_l": A.rx(0.45),
			"thigh_r": A.rx(-0.5) * A.rz(-0.16), "calf_r": A.rx(0.95), "foot_r": A.rx(0.2)}},
		{"t": 0.18, "p": -PI * 0.5 + 0.05, "roll": 0.04, "pelvis": Vector3(0.0, 0.13, 0.55), "R": {
			"head": A.ry(0.15) * A.rx(-0.3), "neck_01": A.rx(-0.1),
			"upperarm_l": A.rz(-0.5) * A.rx(0.35), "lowerarm_l": A.rx(0.7),
			"upperarm_r": A.rz(0.5) * A.rx(0.35), "lowerarm_r": A.rx(0.7),
			"thigh_l": A.rz(0.08), "calf_l": A.rx(0.12), "foot_l": A.rx(0.4),
			"thigh_r": A.rx(-0.35) * A.rz(-0.1), "calf_r": A.rx(0.7), "foot_r": A.rx(0.25)}},
		{"t": 0.4, "p": -0.95, "roll": 0.0, "pelvis": Vector3(0.0, 0.13, 0.5), "R": {
			"spine_02": A.rx(0.12), "head": A.rx(0.3), "neck_01": A.rx(0.1),
			"upperarm_l": A.rz(-0.38) * A.rx(0.75), "lowerarm_l": A.rx(1.25),
			"upperarm_r": A.rz(0.38) * A.rx(0.75), "lowerarm_r": A.rx(1.25),
			"thigh_l": A.rx(-0.6) * A.rz(0.06), "calf_l": A.rx(0.35), "foot_l": A.rx(0.2),
			"thigh_r": A.rx(-0.75) * A.rz(-0.06), "calf_r": A.rx(0.7), "foot_r": A.rx(0.1)}},
		{"t": 0.62, "p": -0.2, "roll": 0.0, "pelvis": Vector3(0.0, 0.14, 0.4), "R": {
			"spine_01": A.rx(0.22), "spine_02": A.rx(0.18), "spine_03": A.rx(0.05), "head": A.rx(0.12),
			"upperarm_l": A.rz(-0.32) * A.rx(-0.95), "lowerarm_l": A.rx(0.85),
			"upperarm_r": A.rz(0.32) * A.rx(-0.95), "lowerarm_r": A.rx(0.85),
			"thigh_l": A.rx(-1.95) * A.rz(0.1), "calf_l": A.rx(1.9), "foot_l": A.rx(-0.35),
			"thigh_r": A.rx(-1.55) * A.rz(-0.08), "calf_r": A.rx(1.2), "foot_r": A.rx(-0.1)}},
		{"t": 0.8, "p": 0.42, "roll": 0.0, "pelvis": Vector3(0.0, 0.58, 0.14), "R": {
			"spine_02": A.rx(0.08), "head": A.rx(-0.25), "neck_01": A.rx(-0.15),
			"upperarm_l": A.rz(-0.42) * A.rx(-0.55), "lowerarm_l": A.rx(0.6),
			"upperarm_r": A.rz(0.42) * A.rx(-0.55), "lowerarm_r": A.rx(0.6),
			"thigh_l": A.rx(-1.45) * A.rz(0.06), "calf_l": A.rx(1.85), "foot_l": A.rx(-0.45),
			"thigh_r": A.rx(-1.35) * A.rz(-0.06), "calf_r": A.rx(1.7), "foot_r": A.rx(-0.4)}},
		{"t": 1.0, "p": 0.0, "roll": 0.0, "pelvis": stand_pelvis, "stand": true, "R": _anim.idle_rotations()},
	]


func _bones() -> Array:
	return CharacterAnimator.BONES


## Pose at normalised time t (0 lying .. 1 standing). `breath` adds a slow sleeping breath.
func _apply_pose(t: float, breath: float) -> void:
	var k := 0
	while k < _keys.size() - 2 and t > _keys[k + 1].t:
		k += 1
	var a: Dictionary = _keys[k]
	var b: Dictionary = _keys[k + 1]
	var u := clampf((t - a.t) / maxf(b.t - a.t, 0.001), 0.0, 1.0)
	u = u * u * (3.0 - 2.0 * u)
	var R := {}
	for bone in _bones():
		var qa: Quaternion = a.R.get(bone, Quaternion.IDENTITY)
		var qb: Quaternion = b.R.get(bone, Quaternion.IDENTITY)
		R[bone] = qa.slerp(qb, u)
	if breath != 0.0:
		R["spine_02"] = R.get("spine_02", Quaternion.IDENTITY) * CharacterAnimator.rx(breath * 0.035)
		R["spine_03"] = R.get("spine_03", Quaternion.IDENTITY) * CharacterAnimator.rx(-breath * 0.02)
	CharacterAnimator.apply(_skel, _anim.solve_rotations(R))
	var p := lerpf(a.p, b.p, u)
	var roll := lerpf(a.roll, b.roll, u)
	var pa: Vector3 = a.pelvis
	var pb: Vector3 = b.pelvis
	if not a.has("stand"):
		pa.y += _ground(pa)
	if not b.has("stand"):
		pb.y += _ground(pb)
	var pelvis := pa.lerp(pb, u)
	var rot := Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, p) * Basis(Vector3.BACK, roll)
	body.shadow_root.transform = Transform3D(rot, pelvis - rot * _pelvis_root)


# ---------------------------------------------------------------- camera

func _cinematic_xf(time: float) -> Transform3D:
	var pb := player.global_transform.basis
	var o := player.global_position
	var sway := sin(time * 0.11) * 0.35
	var right := pb.x
	var back := pb.z
	var pos := o + right * (1.25 + sway * 0.4) + back * (2.2 - sway * 0.25) + Vector3.UP * (1.05 + sin(time * 0.07) * 0.06)
	var look := o + back * 0.45 + Vector3.UP * 0.1 - back * 0.15 * sway
	return Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)


func _eye_xf() -> Transform3D:
	var g := _skel.global_transform * _skel.get_bone_global_pose(_head_idx)
	var rest := _skel.get_bone_global_rest(_head_idx)
	var sb := _skel.global_transform.basis.orthonormalized()
	# rotation from the head's rest orientation to its current one, applied to the model's forward / up
	var delta := g.basis.orthonormalized() * (sb * rest.basis.orthonormalized()).inverse()
	var fwd := (delta * (sb * Vector3(0, 0, 1))).normalized()
	var up := (delta * (sb * Vector3.UP)).normalized()
	var pos := g.origin + up * 0.08 + fwd * 0.1
	return Transform3D(Basis.looking_at(fwd, up), pos)


func _process(delta: float) -> void:
	if cam == null:
		return
	_idle_t += delta
	if not waking:
		_apply_pose(0.0, sin(_idle_t * 1.3))
		cam.global_transform = _cinematic_xf(_idle_t)
		return
	_t += delta
	progress = clampf(_t / DURATION, 0.0, 1.0)
	_apply_pose(progress, sin(_idle_t * 1.3) * (1.0 - smoothstep(0.0, 0.15, progress)))
	var w := smoothstep(0.12, 0.88, progress)
	w = w * w * (3.0 - 2.0 * w)
	var eye := _eye_xf()
	var fp := player.head.camera.global_transform
	var k := smoothstep(0.72, 1.0, progress)
	var target := Transform3D(eye.basis.slerp(fp.basis, k), eye.origin.lerp(fp.origin, k))
	var pos := _cine_from.origin.lerp(target.origin, w)
	# arc over the body instead of cutting straight through it
	pos.y += sin(w * PI) * 0.35
	cam.global_transform = Transform3D(_cine_from.basis.slerp(target.basis, w).orthonormalized(), pos)
	cam.fov = lerpf(50.0, player.head.camera.fov, w)
	if not _clip_set and w > 0.35:
		_clip_set = true
		Outfit.set_clip(body.shadow_root, 1)   # no head geometry in front of the lens
	if not _head_hidden and w > 0.85:
		_head_hidden = true
		Outfit.hide_head(body.shadow_root)
	if progress >= 1.0:
		_finish()


func _finish() -> void:
	waking = false
	body.set_cinematic(false)
	player.head.camera.current = true
	cam.queue_free()
	cam = null
	Game.set_state(Game.State.PLAYING)
	finished.emit()
