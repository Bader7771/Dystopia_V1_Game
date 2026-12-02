class_name QuadrupedRig
extends RefCounted
## Procedural animation for the animal rigs made by tools/blender/make_animals.py.
## Bones: root, spine_0, spine_1, neck_0, head, snout, tail_0..2 and three bones per leg (fl_/fr_/hl_/hr_ 0..2).
## Rotations are authored as model-space deltas about the lateral X axis: a positive angle swings a hanging leg
## forward and pitches the front of the body / the head UP. Deltas accumulate down the chain (as CharacterAnimator).
##
## Layers, blended by weights the AI sets every frame:
##   gait     walk (lateral sequence) -> trot (diagonal pairs) -> gallop (rotary), by speed; legs swing in stance
##            and fold during the swing phase; body bob, spine flex, head counter-bob, tail sway
##   idle     breathing, occasional sniffing of the ground, slow tail
##   look     head and neck turn toward a target (alert / chasing)
##   attack   wolf: crouch and lunge with a head snap; bear: rear up and swipe with a forepaw
##   death    collapse onto the side, legs relaxed

const LEGS := ["fl", "fr", "hl", "hr"]

var skel: Skeleton3D
var bear_style := false
var _idx := {}
var _grest := {}
var _rest := {}
var _parent := {}
var _order: Array = []
var _root_pos := Vector3.ZERO

# inputs
var speed := 0.0
var stride := Vector3(1.1, 1.7, 2.7)
var look_yaw := 0.0
var look_pitch := 0.0
var look_w := 0.0
var attack := 0.0        ## 0..1 progress of the current attack (0 = none)
var death := 0.0         ## 0..1 collapse
var alert := 0.0         ## ears / tail up, crouched stance for wolves
var sniff := 0.0
var turn := 0.0          ## yaw rate (rad/s), leans the body into turns

var _phase := 0.0
var _t := 0.0
var _walk_w := 0.0
var _trot_w := 0.0
var _gallop_w := 0.0
var _death_side := 1.0


func setup(p_skel: Skeleton3D, is_bear: bool) -> void:
	skel = p_skel
	bear_style = is_bear
	_death_side = 1.0 if randf() < 0.5 else -1.0
	for i in skel.get_bone_count():
		var nm := skel.get_bone_name(i)
		_idx[nm] = i
		_grest[nm] = skel.get_bone_global_rest(i).basis.get_rotation_quaternion()
		_rest[nm] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
		var p := skel.get_bone_parent(i)
		_parent[nm] = skel.get_bone_name(p) if p >= 0 else ""
	# parents before children
	var added := {}
	while _order.size() < _idx.size():
		for nm in _idx:
			if added.has(nm):
				continue
			if _parent[nm] == "" or added.has(_parent[nm]):
				_order.append(nm)
				added[nm] = true
	if _idx.has("root"):
		_root_pos = skel.get_bone_rest(_idx["root"]).origin


func update(delta: float) -> void:
	_t += delta
	var gw := clampf(speed / 0.4, 0.0, 1.0)            # moving at all
	var trot := clampf((speed - stride.x * 1.6) / 1.2, 0.0, 1.0)
	var gallop := clampf((speed - stride.y * 2.3) / 1.5, 0.0, 1.0)
	_walk_w = lerpf(_walk_w, gw * (1.0 - trot), delta * 6.0)
	_trot_w = lerpf(_trot_w, gw * trot * (1.0 - gallop), delta * 6.0)
	_gallop_w = lerpf(_gallop_w, gw * gallop, delta * 6.0)
	var cur_stride := stride.x * _walk_w + stride.y * _trot_w + stride.z * _gallop_w
	if cur_stride > 0.05:
		_phase = fmod(_phase + speed / cur_stride * delta, 1.0)
	var R := _pose()
	_apply(R)


func _pose() -> Dictionary:
	var R := {}
	var move := clampf(_walk_w + _trot_w + _gallop_w, 0.0, 1.0)
	var still := 1.0 - move
	var amp := lerpf(0.32, 0.5, _trot_w) * (1.0 - _gallop_w) + 0.75 * _gallop_w
	if bear_style:
		amp *= 0.8
	# per-leg phase offsets: walk (LH, LF, RH, RF), trot (diagonals), gallop (rotary)
	var offs := {
		"hl": 0.0 * _walk_w + 0.0 * _trot_w + 0.0 * _gallop_w,
		"fl": 0.25 * _walk_w + 0.5 * _trot_w + 0.55 * _gallop_w,
		"hr": 0.5 * _walk_w + 0.5 * _trot_w + 0.1 * _gallop_w,
		"fr": 0.75 * _walk_w + 0.0 * _trot_w + 0.65 * _gallop_w,
	}
	var duty := lerpf(0.62, 0.5, _trot_w) * (1.0 - _gallop_w) + 0.38 * _gallop_w
	var body_bob := 0.0
	for leg in LEGS:
		var ph := fmod(_phase + offs[leg] + 1.0, 1.0)
		var swing_a := 0.0
		var lift := 0.0
		if ph < duty:
			swing_a = lerpf(1.0, -1.0, ph / duty)            # stance: foot travels backward under the body
		else:
			var u := (ph - duty) / (1.0 - duty)
			swing_a = lerpf(-1.0, 1.0, u * u * (3.0 - 2.0 * u))
			lift = sin(u * PI)
		var a := swing_a * amp * move
		var front: bool = leg.begins_with("f")
		var k := lift * move
		if front:
			R[leg + "_0"] = _rx(a * 0.8 + 0.05 * move)
			R[leg + "_1"] = _rx(-k * (0.5 + 0.6 * _gallop_w))
			R[leg + "_2"] = _rx(-k * (0.9 + 0.4 * _gallop_w) + 0.12 * maxf(0.0, -swing_a) * move)
		else:
			R[leg + "_0"] = _rx(a * 0.75 - 0.05 * move)
			R[leg + "_1"] = _rx(-k * (0.45 + 0.3 * _gallop_w))
			R[leg + "_2"] = _rx(k * (0.7 + 0.3 * _gallop_w))
		body_bob += absf(cos(ph * TAU)) * 0.25
	# body
	var bob := (body_bob / 4.0 - 0.15) * move * (0.03 if not bear_style else 0.04) * (1.0 + _gallop_w * 1.5)
	var gal := sin(_phase * TAU) * _gallop_w
	var breathe := sin(_t * 1.7) * 0.012 * still
	R["spine_0"] = _rx(-gal * 0.12) * _rz(turn * 0.05)
	R["spine_1"] = _rx(gal * 0.16 + breathe) * _ry(-turn * 0.06)
	R["root"] = _rz(sin(_phase * TAU) * 0.025 * move * (1.0 if bear_style else 0.5))
	# head & neck: counter-bob while moving, look-at, sniffing
	var sniffing := sniff * still
	var alert_head := 0.1 if bear_style else -0.12
	var neck_p := -0.15 * _gallop_w - 0.55 * sniffing + alert_head * alert + look_pitch * 0.4 * look_w
	var head_p := 0.1 * _gallop_w - 0.35 * sniffing + sin(_t * 9.0) * 0.04 * sniffing + look_pitch * 0.6 * look_w
	var yaw := clampf(look_yaw, -1.2, 1.2) * look_w
	R["neck_0"] = _ry(yaw * 0.55) * _rx(neck_p + sin(_phase * TAU * 2.0) * 0.04 * move)
	R["head"] = _ry(yaw * 0.45) * _rx(head_p)
	# tail: hangs while walking, streams out at a gallop, raised when alert (wolf), gentle sway
	var tail_lift := -0.6 * _gallop_w - 0.45 * alert
	var sway := sin(_t * (2.0 + 6.0 * move)) * (0.15 + 0.1 * move)
	R["tail_0"] = _rx(tail_lift) * _ry(sway)
	R["tail_1"] = _rx(tail_lift * 0.4) * _ry(sway * 0.8)
	R["tail_2"] = _ry(sway * 0.6)
	# alert crouch (wolf: head low, shoulders lowered)
	if alert > 0.0 and not bear_style:
		R["spine_1"] = R["spine_1"] * _rx(-0.06 * alert)
	if attack > 0.0:
		_attack_layer(R)
	if death > 0.0:
		_death_layer(R)
	return R


func _attack_layer(R: Dictionary) -> void:
	var a := attack
	if not bear_style:
		# wolf: gather (0-0.25), lunge with an open snap (0.25-0.5), recover
		var gather := smoothstep(0.0, 0.25, a) * (1.0 - smoothstep(0.25, 0.4, a))
		var lunge := smoothstep(0.22, 0.4, a) * (1.0 - smoothstep(0.55, 1.0, a))
		R["spine_0"] = R["spine_0"] * _rx(-0.08 * gather + 0.1 * lunge)
		R["spine_1"] = R["spine_1"] * _rx(-0.12 * gather + 0.06 * lunge)
		R["neck_0"] = R["neck_0"] * _rx(-0.3 * gather - 0.05 * lunge)
		R["head"] = R["head"] * _rx(0.25 * lunge + sin(a * 40.0) * 0.1 * lunge)
		for leg in ["fl", "fr"]:
			R[leg + "_0"] = R[leg + "_0"] * _rx(0.5 * lunge - 0.2 * gather)
			R[leg + "_1"] = R[leg + "_1"] * _rx(-0.6 * lunge)
		for leg in ["hl", "hr"]:
			R[leg + "_0"] = R[leg + "_0"] * _rx(-0.35 * lunge + 0.2 * gather)
	else:
		# bear: rear up on the hind legs (0-0.45), swipe down with the right forepaw (0.4-0.6), drop back
		var rear := smoothstep(0.0, 0.4, a) * (1.0 - smoothstep(0.6, 1.0, a))
		var swipe := smoothstep(0.38, 0.55, a) * (1.0 - smoothstep(0.6, 0.9, a))
		R["root"] = R["root"] * _rx(0.55 * rear)
		R["spine_1"] = R["spine_1"] * _rx(0.12 * rear)
		R["neck_0"] = R["neck_0"] * _rx(-0.35 * rear)
		R["head"] = R["head"] * _rx(-0.15 * rear - 0.25 * swipe)
		R["fr_0"] = R["fr_0"] * _rx(1.1 * rear - 1.6 * swipe) * _rz(-0.3 * rear)
		R["fr_1"] = R["fr_1"] * _rx(-0.9 * rear + 0.5 * swipe)
		R["fl_0"] = R["fl_0"] * _rx(0.9 * rear) * _rz(0.25 * rear)
		R["fl_1"] = R["fl_1"] * _rx(-1.0 * rear)
		for leg in ["hl", "hr"]:
			R[leg + "_0"] = R[leg + "_0"] * _rx(-0.5 * rear)
			R[leg + "_1"] = R[leg + "_1"] * _rx(-0.25 * rear)


func _death_layer(R: Dictionary) -> void:
	var d := death * death * (3.0 - 2.0 * death)
	R["root"] = R.get("root", Quaternion.IDENTITY).slerp(_rz(_death_side * 1.45) * _rx(0.05), d)
	for leg in LEGS:
		var front: bool = leg.begins_with("f")
		var side := 1.0 if leg.ends_with("l") else -1.0
		R[leg + "_0"] = R.get(leg + "_0", Quaternion.IDENTITY).slerp(_rx((0.35 if front else -0.25) + side * 0.1) * _rz(side * 0.1), d)
		R[leg + "_1"] = R.get(leg + "_1", Quaternion.IDENTITY).slerp(_rx(-0.4 if front else -0.3), d)
		R[leg + "_2"] = R.get(leg + "_2", Quaternion.IDENTITY).slerp(_rx(-0.3), d)
	R["neck_0"] = R.get("neck_0", Quaternion.IDENTITY).slerp(_rx(0.25) * _rz(_death_side * -0.3), d)
	R["head"] = R.get("head", Quaternion.IDENTITY).slerp(_rx(0.1), d)
	R["tail_0"] = R.get("tail_0", Quaternion.IDENTITY).slerp(_rx(-0.2), d)


## Height of the body above the ground while lying dead (so the carcass rests on the terrain).
func death_drop(body_height: float) -> float:
	var d := death * death * (3.0 - 2.0 * death)
	return -body_height * 0.62 * d


func _apply(R: Dictionary) -> void:
	var total := {}
	for b in _order:
		var parent_total: Quaternion = total.get(_parent[b], Quaternion.IDENTITY)
		var r: Quaternion = R.get(b, Quaternion.IDENTITY)
		total[b] = parent_total * r
		var g: Quaternion = _grest[b]
		skel.set_bone_pose_rotation(_idx[b], _rest[b] * (g.inverse() * r * g))


func set_root_offset(off: Vector3) -> void:
	if _idx.has("root"):
		skel.set_bone_pose_position(_idx["root"], _root_pos + off)


static func _rx(a: float) -> Quaternion: return Quaternion(Vector3.RIGHT, a)
static func _ry(a: float) -> Quaternion: return Quaternion(Vector3.UP, a)
static func _rz(a: float) -> Quaternion: return Quaternion(Vector3.BACK, a)
