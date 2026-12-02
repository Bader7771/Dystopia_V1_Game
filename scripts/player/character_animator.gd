class_name CharacterAnimator
extends RefCounted
## Procedural animation for the MakeHuman "game_engine" skeleton.
## Rotations are authored in skeleton (model) space: +Y up, +Z forward, +X = character's left.
## A bone's model-space delta R is converted to its local pose with its global rest:  local = rest * (G^-1 R G).
## Totals are accumulated top-down so arms can be aimed with two-bone IK at absolute targets.
##
## Two poses are produced every frame:
##   body_pose  - full-body locomotion (legs, torso following camera pitch, arm swing) for the world body.
##   view_pose  - first-person viewmodel arms (IK hand targets relative to the eyes), no locomotion of the legs.

const BONES := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head",
	"clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
	"clavicle_r", "upperarm_r", "lowerarm_r", "hand_r",
	"thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]

var _idx := {}
var _grest := {}      # bone -> Quaternion global rest rotation
var _gpos := {}       # bone -> Vector3 global rest position (head)
var _rest := {}       # bone -> Quaternion local rest rotation
var _parent := {}
var _rest_dir := {}
var _len := {}

var phase := 0.0
var swing := 0.0        # 0..1 tool swing progress (attack / gather)
var _blend_move := 0.0
var _blend_run := 0.0
var _blend_air := 0.0
var _blend_crouch := 0.0
var _blend_hold := 0.0
var _t := 0.0
var _gait_velocity := Vector3.ZERO
var _look_pitch := 0.0
var _turn := 0.0
var _landing := 0.0
var _pelvis_offset := Vector3.ZERO
var _pelvis_rest := Vector3.ZERO
var _pelvis_parent := Basis.IDENTITY
var _leg_lengths := {}
var pelvis_position := Vector3.ZERO

var body_pose := {}
var view_pose := {}
var hand_target := Vector3.ZERO   # viewmodel wrist position (skeleton space)
var fore_dir := Vector3.FORWARD   # viewmodel forearm direction
var hold_blend := 0.0


func setup(skel: Skeleton3D) -> void:
	for b in BONES:
		var i := skel.find_bone(b)
		if i < 0:
			push_warning("CharacterAnimator: missing bone " + b)
			continue
		_idx[b] = i
		var g := skel.get_bone_global_rest(i)
		_grest[b] = g.basis.get_rotation_quaternion()
		_gpos[b] = g.origin
		_rest[b] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
		var p := skel.get_bone_parent(i)
		_parent[b] = skel.get_bone_name(p) if p >= 0 else ""
	for pair in [["upperarm_l", "lowerarm_l"], ["lowerarm_l", "hand_l"], ["upperarm_r", "lowerarm_r"], ["lowerarm_r", "hand_r"]]:
		var d: Vector3 = _gpos[pair[1]] - _gpos[pair[0]]
		_rest_dir[pair[0]] = d.normalized()
		_len[pair[0]] = d.length()


	_pelvis_rest = skel.get_bone_rest(_idx["pelvis"]).origin
	var parent := skel.get_bone_parent(_idx["pelvis"])
	if parent >= 0:
		_pelvis_parent = skel.get_bone_global_rest(parent).basis.inverse()
	for side in ["l", "r"]:
		var thigh: Vector3 = _gpos["thigh_" + side]
		var knee: Vector3 = _gpos["calf_" + side]
		var ankle: Vector3 = _gpos["foot_" + side]
		_leg_lengths[side] = Vector2(thigh.distance_to(knee), knee.distance_to(ankle))
	pelvis_position = _pelvis_rest


func land(impact_speed: float) -> void:
	_landing = clampf((impact_speed - 1.0) / 8.0, 0.0, 1.0)


## Player locomotion is driven by actual movement after collision resolution, in model space.
## The stance portion of each step moves the planted ankle backwards at ground speed.
func update_player(delta: float, motion: Vector3, vertical_speed: float, grounded: bool, floor_up: Vector3,
		crouch: float, pitch: float, yaw_rate: float, item: StringName, reach: float, weapon_motion: float) -> void:
	_t += delta
	var ground_motion := motion if grounded else Vector3.ZERO
	_gait_velocity = _gait_velocity.lerp(ground_motion, 1.0 - exp(-delta * 13.0))
	var speed := _gait_velocity.length()
	_blend_move = lerpf(_blend_move, clampf(speed / 1.7, 0.0, 1.0), 1.0 - exp(-1.0 - exp(-delta * 10.0)))
	_blend_run = lerpf(_blend_run, smoothstep(3.6, 6.15, speed), 1.0 - exp(-delta * 7.0))
	_blend_air = lerpf(_blend_air, 0.0 if grounded else 1.0, 1.0 - exp(-delta * (14.0 if grounded else 9.0)))
	_blend_hold = lerpf(_blend_hold, 0.0 if item == &"" else 1.0, 1.0 - exp(-1.0 - exp(-delta * 10.0)))
	_look_pitch = lerpf(_look_pitch, pitch, 1.0 - exp(-delta * 16.0))
	_turn = lerpf(_turn, clampf(yaw_rate * 0.045, -0.18, 0.18), 1.0 - exp(-1.0 - exp(-delta * 10.0)))
	_landing = move_toward(_landing, 0.0, delta * 4.0)

	var cycle_length := lerpf(1.78, 2.55, _blend_run) * lerpf(1.0, 0.65, crouch)
	phase = fposmod(phase + speed * delta * TAU / cycle_length, TAU)
	var gait_weight := _blend_move * (1.0 - _blend_air)
	var stride := sin(phase) * gait_weight
	var step := cos(phase * 2.0) * gait_weight
	var breath := sin(_t * 1.65) * 0.013 * (1.0 - gait_weight)
	var down := clampf(-_look_pitch, 0.0, 1.4)
	var up := clampf(_look_pitch, 0.0, 1.25)
	# Hips counterbalance the forward lean, while the chest and head share pitch.
	var lean := 0.045 * gait_weight + 0.13 * _blend_run + 0.21 * crouch
	var impact := sin(_landing * PI) * sqrt(_landing)
	_pelvis_offset = Vector3(
		stride * 0.025,
		-0.055 - 0.065 * gait_weight - 0.045 * _blend_run - 0.46 * crouch - 0.12 * impact + step * 0.025,
		-0.11 * crouch - 0.035 * down - 0.065 * reach)
	pelvis_position = _pelvis_rest + _pelvis_parent * _pelvis_offset

	var rotations := idle_rotations()
	var forward := clampf(_gait_velocity.z / 2.0, -1.0, 1.0)
	var side_lean := clampf(_gait_velocity.x * -0.026, -0.11, 0.11)
	rotations["pelvis"] = _ry(stride * 0.08 * forward + _turn * 0.22) * _rz(stride * 0.033 + side_lean)
	rotations["spine_01"] = _rx(lean * 0.45 + down * 0.04 + reach * 0.10) * _ry(-stride * 0.065 + _turn * 0.35)
	rotations["spine_02"] = _rx(lean * 0.35 + down * 0.07 + reach * 0.12 + breath) * _ry(-stride * 0.04 + _turn * 0.35)
	rotations["spine_03"] = _rx(lean * 0.20 + down * 0.10 - up * 0.09 + impact * 0.12 + breath)
	rotations["neck_01"] = _rx(down * 0.27 - up * 0.32 - lean * 0.35)
	rotations["head"] = _rx(down * 0.44 - up * 0.48 - lean * 0.55 - reach * 0.17) * _ry(_turn * 0.55)
	_pose_player_arms(rotations, stride, forward, crouch, item, reach, weapon_motion)
	var pelvis: Quaternion = rotations["pelvis"]
	var direction := _gait_velocity.normalized()
	var duty := lerpf(0.61, 0.50, _blend_run)
	for side in ["l", "r"]:
		var offset := 0.0 if side == "l" else 0.5
		var fraction := fposmod(phase / TAU + offset, 1.0)
		_pose_leg(rotations, side, pelvis, floor_up, direction, fraction, duty, cycle_length,
			gait_weight, crouch, vertical_speed)
	body_pose = _solve(rotations, {})


func _pose_leg(rotations: Dictionary, side: String, pelvis: Quaternion, floor_up: Vector3,
		direction: Vector3, fraction: float, duty: float, cycle_length: float, weight: float,
		crouch: float, vertical_speed: float) -> void:
	var thigh := "thigh_" + side
	var calf := "calf_" + side
	var foot := "foot_" + side
	var hip: Vector3 = _gpos["pelvis"]
	var thigh_rest: Vector3 = _gpos[thigh]
	var knee_rest: Vector3 = _gpos[calf]
	var ankle_rest: Vector3 = _gpos[foot]
	var shoulder := hip + _pelvis_offset + pelvis * (thigh_rest - hip)
	var swing_t := clampf((fraction - duty) / (1.0 - duty), 0.0, 1.0)
	var span := cycle_length * duty
	var travel := span * (0.5 - fraction / duty) if fraction < duty else span * (smoothstep(0.0, 1.0, swing_t) - 0.5)
	var step_height := lerpf(0.13, 0.25, _blend_run) * lerpf(1.0, 0.6, crouch)
	var ankle := ankle_rest + direction * travel * weight
	ankle.y += sin(swing_t * PI) * step_height * weight
	if floor_up.y > 0.7:
		ankle.y -= (floor_up.x * ankle.x + floor_up.z * ankle.z) / floor_up.y
	var side_sign := 1.0 if side == "l" else -1.0
	var rising := smoothstep(-3.0, 3.0, vertical_speed)
	var flight := ankle_rest + Vector3(0, 0.15 + rising * 0.12 + side_sign * 0.045, 0.04 + rising * side_sign * 0.16)
	ankle = ankle.lerp(flight, _blend_air)
	var lens: Vector2 = _leg_lengths[side]
	var bend := Vector3(0.15 * side_sign, 0.0, 1.0)
	var aim := _two_bone(shoulder, ankle, lens.x, lens.y, -bend)
	var thigh_abs := Quaternion((knee_rest - thigh_rest).normalized(), aim.upper)
	var calf_abs := Quaternion((ankle_rest - knee_rest).normalized(), aim.fore)
	var toe := _rx(-sin(swing_t * TAU) * 0.14 * weight + _blend_air * 0.26)
	var slope := Quaternion(Vector3.UP, floor_up).slerp(Quaternion.IDENTITY, _blend_air)
	rotations[thigh] = pelvis.inverse() * thigh_abs
	rotations[calf] = thigh_abs.inverse() * calf_abs
	rotations[foot] = calf_abs.inverse() * slope * toe


func _pose_player_arms(rotations: Dictionary, stride: float, forward: float, crouch: float,
		item: StringName, reach: float, weapon_motion: float) -> void:
	var arm_swing := stride * forward * lerpf(0.34, 0.69, _blend_run)
	var elbow := 0.20 + 0.53 * _blend_run + 0.20 * _blend_air
	var support := _blend_hold if item in [&"ak47", &"m4", &"shotgun", &"revolver", &"bow", &"spear", &"stone_pickaxe"] else 0.0
	var windup := smoothstep(0.0, 0.27, swing) * (1.0 - smoothstep(0.27, 0.52, swing))
	var strike := smoothstep(0.26, 0.51, swing) * (1.0 - smoothstep(0.55, 1.0, swing))
	var action := -windup * 0.85 + strike * 0.42 - weapon_motion * 0.22
	rotations["upperarm_r"] = _rx(lerpf(-arm_swing, -0.89 + action + reach * 0.30, _blend_hold)) * _rz(0.54)
	rotations["lowerarm_r"] = _rx(lerpf(-elbow, -0.90 - windup * 0.32 + strike * 0.45, _blend_hold))
	rotations["upperarm_l"] = _rx(lerpf(arm_swing - reach * 0.22, -0.79 + action * 0.7, support)) * _rz(-0.50)
	rotations["lowerarm_l"] = _rx(lerpf(-elbow - crouch * 0.20, -0.92 + strike * 0.36, support))


func apply_player(skel: Skeleton3D) -> void:
	skel.set_bone_pose_position(_idx["pelvis"], pelvis_position)
	apply(skel, body_pose)


func update(delta: float, speed: float, fwd_sign: float, on_floor: bool, crouching: bool, holding: bool, pitch: float, solve_poses := true) -> void:
	_t += delta
	_blend_move = lerpf(_blend_move, clampf(speed / 3.0, 0.0, 1.0), 1.0 - exp(-delta * 8.0))
	_blend_run = lerpf(_blend_run, clampf((speed - 4.6) / 2.0, 0.0, 1.0), 1.0 - exp(-delta * 6.0))
	_blend_air = lerpf(_blend_air, 0.0 if on_floor else 1.0, 1.0 - exp(-delta * 10.0))
	_blend_crouch = lerpf(_blend_crouch, 1.0 if crouching else 0.0, 1.0 - exp(-delta * 8.0))
	_blend_hold = lerpf(_blend_hold, 1.0 if holding else 0.0, 1.0 - exp(-delta * 8.0))
	hold_blend = _blend_hold
	var stride := lerpf(1.55, 2.3, _blend_run)
	phase += fwd_sign * speed * delta * TAU / stride
	last_rotations = _body_rotations(pitch)
	if solve_poses:
		body_pose = _solve(last_rotations, {})
		view_pose = _solve(_view_rotations(), _view_targets())


func _body_rotations(pitch: float) -> Dictionary:
	var s := sin(phase)
	var c := cos(phase)
	var leg_a := lerpf(0.42, 0.75, _blend_run) * _blend_move
	var knee_a := lerpf(0.75, 1.35, _blend_run) * _blend_move
	var arm_a := lerpf(0.32, 0.7, _blend_run) * _blend_move
	var R := {}
	var tl := -s * leg_a
	var tr := s * leg_a
	var kl := maxf(0.0, c) * knee_a + 0.06
	var kr := maxf(0.0, -c) * knee_a + 0.06
	tl = lerpf(tl, -0.55, _blend_air); tr = lerpf(tr, -0.2, _blend_air)
	kl = lerpf(kl, 1.0, _blend_air); kr = lerpf(kr, 0.6, _blend_air)
	tl = lerpf(tl, tl * 0.5 - 1.05, _blend_crouch); tr = lerpf(tr, tr * 0.5 - 1.05, _blend_crouch)
	kl = lerpf(kl, kl * 0.4 + 1.75, _blend_crouch); kr = lerpf(kr, kr * 0.4 + 1.75, _blend_crouch)
	R["thigh_l"] = _rx(tl) * _rz(0.03)
	R["thigh_r"] = _rx(tr) * _rz(-0.03)
	R["calf_l"] = _rx(kl)
	R["calf_r"] = _rx(kr)
	R["foot_l"] = _rx(-(tl + kl) * 0.55 - 0.05)
	R["foot_r"] = _rx(-(tr + kr) * 0.55 - 0.05)
	var breathe := sin(_t * 1.6) * 0.012 * (1.0 - _blend_move)
	var lean := 0.04 * _blend_move + 0.16 * _blend_run + 0.35 * _blend_crouch
	R["pelvis"] = _ry(s * 0.07 * _blend_move)
	R["spine_01"] = _rx(lean * 0.5) * _ry(-s * 0.05 * _blend_move)
	R["spine_02"] = _rx(lean * 0.3 + breathe) * _ry(-s * 0.04 * _blend_move)
	R["spine_03"] = _rx(-pitch * 0.35 + breathe) * _ry(-s * 0.03 * _blend_move)
	R["neck_01"] = _rx(-pitch * 0.25)
	R["head"] = _rx(-pitch * 0.25)
	var hold_arm := lerpf(-s * arm_a - 0.05, -1.1, _blend_hold)
	R["upperarm_l"] = _rx(s * arm_a - 0.05) * _rz(-0.52)
	R["lowerarm_l"] = _rx(0.45 - 0.75 * _blend_run - 0.15 * _blend_air)
	R["upperarm_r"] = _rx(hold_arm) * _rz(lerpf(0.52, 0.35, _blend_hold))
	R["lowerarm_r"] = _rx(0.45 - 0.75 * _blend_run - 0.15 * _blend_air - 1.3 * _blend_hold)
	return R


func _view_rotations() -> Dictionary:
	# arms hang down (out of view) when nothing is held
	var R := {}
	R["upperarm_l"] = _rx(-0.05) * _rz(-0.6)
	R["lowerarm_l"] = _rx(-0.3)
	R["upperarm_r"] = _rx(-0.05) * _rz(0.6)
	R["lowerarm_r"] = _rx(-0.3)
	return R


## IK hand targets in skeleton space for the viewmodel (eyes are at about (0, 1.66, 0.1)).
func _view_targets() -> Dictionary:
	if _blend_hold < 0.01:
		return {}
	var bob := Vector3(sin(phase) * 0.012, absf(cos(phase)) * 0.014, 0.0) * _blend_move
	var breathe := Vector3(0, sin(_t * 1.6) * 0.004, 0)
	var sw := sin(swing * PI)
	# rest-hold position: lower right of view; swing arcs forward/left/down
	var rest_t := Vector3(-0.26, 1.42, 0.5)
	var swing_t := Vector3(-0.08, 1.3, 0.62)
	var hold := rest_t.lerp(swing_t, sw) + bob + breathe
	var drop := (1.0 - _blend_hold) * 0.6
	hold.y -= drop
	return {"right": hold}


func _solve(R: Dictionary, targets: Dictionary) -> Dictionary:
	var total := {}
	var out := {}
	var ik_aims := {}
	if targets.has("right"):
		ik_aims = _two_bone(_gpos["upperarm_r"], targets["right"], _len["upperarm_r"], _len["lowerarm_r"], Vector3(-0.6, -1.0, -0.2))
		hand_target = targets["right"]
		fore_dir = ik_aims.fore
	for b in BONES:
		if not _idx.has(b):
			continue
		var parent_total: Quaternion = total.get(_parent[b], Quaternion.IDENTITY)
		var r: Quaternion = R.get(b, Quaternion.IDENTITY)
		if b == "upperarm_r" and ik_aims.size() > 0:
			var q_abs := Quaternion(_rest_dir[b], ik_aims.upper)
			r = r.slerp(parent_total.inverse() * q_abs, _blend_hold)
		elif b == "lowerarm_r" and ik_aims.size() > 0:
			var q_abs2 := Quaternion(ik_aims.fore, -1.35) * Quaternion(_rest_dir[b], ik_aims.fore)
			r = r.slerp(parent_total.inverse() * q_abs2, _blend_hold)
		elif b == "hand_r" and ik_aims.size() > 0:
			r = r.slerp(_rx(-0.25 - swing * 0.6), _blend_hold)
		var tot := parent_total * r
		total[b] = tot
		out[b] = _rest[b] * (_grest[b].inverse() * r * _grest[b])
	return out


## Full-body pose with both hands IK'd to skeleton-space targets (NPCs holding a long gun): `R` gives the rest of
## the body (e.g. the locomotion from update()), "right" / "left" are the wrist targets.
func solve_two_hands(R: Dictionary, right: Vector3, left: Vector3) -> Dictionary:
	var aims := {
		# _two_bone bends the elbow AWAY from its pole: these put the elbows down and out to the sides
		"r": _two_bone(_gpos["upperarm_r"], right, _len["upperarm_r"], _len["lowerarm_r"], Vector3(0.6, 1.0, 0.25)),
		"l": _two_bone(_gpos["upperarm_l"], left, _len["upperarm_l"], _len["lowerarm_l"], Vector3(-0.6, 1.0, 0.25)),
	}
	var total := {}
	var out := {}
	for b in BONES:
		if not _idx.has(b):
			continue
		var parent_total: Quaternion = total.get(_parent[b], Quaternion.IDENTITY)
		var r: Quaternion = R.get(b, Quaternion.IDENTITY)
		var side: String = b.right(1)
		if b.begins_with("upperarm_"):
			r = parent_total.inverse() * Quaternion(_rest_dir[b], aims[side].upper)
		elif b.begins_with("lowerarm_"):
			var fore: Vector3 = aims[side].fore
			r = parent_total.inverse() * Quaternion(fore, -1.35 if side == "r" else 1.35) * Quaternion(_rest_dir[b], fore)
		elif b.begins_with("hand_"):
			r = _rx(-0.2)
		var tot := parent_total * r
		total[b] = tot
		out[b] = _rest[b] * (_grest[b].inverse() * r * _grest[b])
	return out


## Model-space rotation deltas of the last update() (legs / torso locomotion), for solve_two_hands().
var last_rotations := {}


## Returns absolute aim directions for upper and fore arm so the wrist reaches target.
static func _two_bone(shoulder: Vector3, target: Vector3, a: float, b: float, pole: Vector3) -> Dictionary:
	var to := target - shoulder
	var d := clampf(to.length(), absf(a - b) + 0.01, a + b - 0.005)
	var dir := to.normalized()
	# law of cosines: angle at shoulder between dir and upper arm
	var cos_s := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var ang := acos(cos_s)
	var bend_axis := dir.cross(pole).normalized()
	if bend_axis.length() < 0.001:
		bend_axis = Vector3.RIGHT
	var upper := dir.rotated(bend_axis, -ang)
	var elbow := shoulder + upper * a
	var fore := (shoulder + dir * d - elbow).normalized()
	return {"upper": upper, "fore": fore}


static func apply(skel: Skeleton3D, pose: Dictionary) -> void:
	for b in pose:
		var i := skel.find_bone(b)
		if i >= 0:
			skel.set_bone_pose_rotation(i, pose[b])


static func _rx(a: float) -> Quaternion: return Quaternion(Vector3.RIGHT, a)
static func _ry(a: float) -> Quaternion: return Quaternion(Vector3.UP, a)
static func _rz(a: float) -> Quaternion: return Quaternion(Vector3.BACK, a)


# -------- external posing (wake-up sequence)

## Model-space rotation deltas of the standing idle pose (what _body_rotations gives at rest).
func idle_rotations() -> Dictionary:
	return {
		"thigh_l": _rz(0.03), "thigh_r": _rz(-0.03), "calf_l": _rx(0.06), "calf_r": _rx(0.06),
		"foot_l": _rx(-0.083), "foot_r": _rx(-0.083),
		"upperarm_l": _rx(-0.05) * _rz(-0.52), "lowerarm_l": _rx(0.45),
		"upperarm_r": _rx(-0.05) * _rz(0.52), "lowerarm_r": _rx(0.45),
	}


## Local bone poses for a dictionary of model-space rotation deltas (see the class comment).
func solve_rotations(R: Dictionary) -> Dictionary:
	return _solve(R, {})


func bone_rest_position(bone: String) -> Vector3:
	return _gpos.get(bone, Vector3.ZERO)


func bone_rest_rotation(bone: String) -> Quaternion:
	return _grest.get(bone, Quaternion.IDENTITY)


static func rx(a: float) -> Quaternion: return _rx(a)
static func ry(a: float) -> Quaternion: return _ry(a)
static func rz(a: float) -> Quaternion: return _rz(a)
