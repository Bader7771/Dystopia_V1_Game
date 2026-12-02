class_name ArmRig
extends RefCounted
## First-person arm solver for the survivor skeleton (MakeHuman game-engine rig, the same model as the body).
##
## Hands are placed by *palm frames*: a transform whose origin sits on the palm surface, X runs across the palm
## along the natural grip line (heel of the hand -> index knuckle, i.e. along a gripped handle toward the thumb
## side), Y is the palm normal (out of the palm, toward the gripped object) and Z = X x Y. The same convention is
## used by the grip frames in HoldProfiles, so a hand lands on a handle with the correct orientation.
##
## Per arm, every frame:
##   1. optional clavicle protraction when the target is at the edge of the reach (shoulders roll forward),
##   2. two-bone IK (shoulder -> wrist) with an elbow pole; the upper arm and forearm are rotated with frame
##      alignment so the elbow hinge stays in its anatomical plane (no twisted elbows),
##   3. the hand gets the exact target orientation; part of the wrist roll is moved into the forearm (there is no
##      twist bone, this avoids a "candy wrapper" wrist),
##   4. fingers and thumb curl about their own joint axes (derived from the rest pose).
## All maths happens in skeleton space with absolute (global) bone bases; local poses are written at the end.

const FINGERS := ["thumb", "index", "middle", "ring", "pinky"]
const RELAXED_CURL := [0.25, 0.30, 0.30, 0.30, 0.35]
## joint curl at full grip (radians) for segments 01, 02, 03
const CURL := {"thumb": [0.35, 0.55, 0.65], "index": [1.2, 1.5, 0.9], "middle": [1.25, 1.55, 0.9],
	"ring": [1.25, 1.55, 0.9], "pinky": [1.3, 1.5, 0.85]}

class ArmSide:
	var s := ""                 # "l" / "r"
	var clav := -1
	var upper := -1
	var lower := -1
	var hand := -1
	var fingers := {}           # name -> [idx01, idx02, idx03]
	var axes := {}              # bone idx -> local bend axis
	var thumb_spread_axis := Vector3.ZERO
	var len_a := 0.0
	var len_b := 0.0
	var u_rest := Vector3.ZERO  # rest directions (skeleton space)
	var f_rest := Vector3.ZERO
	var n_rest := Vector3.ZERO  # rest elbow hinge normal
	var palm_local := Transform3D.IDENTITY   # palm frame in hand-bone space
	var clav_len := 0.0
	# results of the last solve (skeleton space)
	var hand_xf := Transform3D.IDENTITY
	var reached := true

var skel: Skeleton3D
var sides := {}
var _grest := {}   # idx -> Transform3D global rest


func setup(p_skel: Skeleton3D) -> void:
	skel = p_skel
	for i in skel.get_bone_count():
		_grest[i] = skel.get_bone_global_rest(i)
	for s in ["l", "r"]:
		var sd := ArmSide.new()
		sd.s = s
		sd.clav = skel.find_bone("clavicle_" + s)
		sd.upper = skel.find_bone("upperarm_" + s)
		sd.lower = skel.find_bone("lowerarm_" + s)
		sd.hand = skel.find_bone("hand_" + s)
		for f in FINGERS:
			sd.fingers[f] = [skel.find_bone("%s_01_%s" % [f, s]), skel.find_bone("%s_02_%s" % [f, s]), skel.find_bone("%s_03_%s" % [f, s])]
		var S := _pos(sd.upper)
		var E := _pos(sd.lower)
		var W := _pos(sd.hand)
		sd.len_a = S.distance_to(E)
		sd.len_b = E.distance_to(W)
		sd.u_rest = (E - S).normalized()
		sd.f_rest = (W - E).normalized()
		sd.n_rest = sd.u_rest.cross(sd.f_rest).normalized()
		sd.clav_len = S.distance_to(_pos(sd.clav))
		# palm frame from the rest skeleton
		var idx1 := _pos(sd.fingers["index"][0])
		var pky1 := _pos(sd.fingers["pinky"][0])
		var knuckles := (idx1 + _pos(sd.fingers["middle"][0]) + _pos(sd.fingers["ring"][0]) + pky1) * 0.25
		var fdir := (knuckles - W).normalized()
		var across := (idx1 - pky1).normalized()
		var n := fdir.cross(across).normalized()
		var thumb_tip := _pos(sd.fingers["thumb"][2]) + (_grest[sd.fingers["thumb"][2]] as Transform3D).basis.y * 0.025
		if n.dot(thumb_tip - W) < 0.0:
			n = -n
		var heel := W + (pky1 - W) * 0.35
		var x := (idx1 - heel)
		x = (x - n * x.dot(n)).normalized()
		var palm_c := W.lerp(knuckles, 0.62) + n * 0.016
		var palm := Transform3D(Basis(x, n, x.cross(n)), palm_c)
		sd.palm_local = (_grest[sd.hand] as Transform3D).affine_inverse() * palm
		# finger joint bend axes (local to each bone): curl turns the finger toward the palm normal
		for f in FINGERS:
			for k in 3:
				var bi: int = sd.fingers[f][k]
				if bi < 0:
					continue
				var g: Transform3D = _grest[bi]
				var dir := g.basis.y.normalized()   # bones point along +Y
				var ax_model := dir.cross(n).normalized()
				if f == "thumb":
					# the thumb flexes across the palm toward the little finger
					ax_model = dir.cross((n * 0.6 + (pky1 - _pos(bi)).normalized() * 0.4).normalized()).normalized()
				sd.axes[bi] = (g.basis.inverse() * ax_model).normalized()
		sides[s] = sd


func _pos(i: int) -> Vector3:
	return (_grest[i] as Transform3D).origin


## Rest pose for an arm (used when a hand is free / hidden).
func rest_arm(s: String, hang := 0.0) -> void:
	var sd: ArmSide = sides[s]
	for b in [sd.clav, sd.upper, sd.lower, sd.hand]:
		skel.set_bone_pose_rotation(b, skel.get_bone_rest(b).basis.get_rotation_quaternion())
	if hang != 0.0:
		var g_clav: Basis = (_grest[sd.clav] as Transform3D).basis
		var g_up: Basis = (_grest[sd.upper] as Transform3D).basis
		var r := Basis(Vector3.RIGHT, hang)
		skel.set_bone_pose_rotation(sd.upper, (g_clav.inverse() * r * g_up).get_rotation_quaternion())
	curl(s, RELAXED_CURL)


## Place hand `s` so its palm frame matches `palm` (skeleton space). `pole` is the preferred elbow direction.
## Returns the resulting hand bone transform (skeleton space).
func solve_arm(s: String, palm: Transform3D, pole: Vector3, twist_share := 0.5, posed_torso := false) -> Transform3D:
	var sd: ArmSide = sides[s]
	var hand_target: Transform3D = palm * sd.palm_local.affine_inverse()
	var g_clav0: Transform3D = _grest[sd.clav]
	var parent_basis := _parent_basis(sd.clav)
	if posed_torso:
		var parent := skel.get_bone_global_pose(skel.get_bone_parent(sd.clav))
		parent_basis = parent.basis
		g_clav0 = parent * skel.get_bone_rest(sd.clav)
	var S0 := g_clav0 * skel.get_bone_rest(sd.upper).origin
	var W := hand_target.origin
	var reach := sd.len_a + sd.len_b
	# 1. clavicle protraction: roll the shoulder toward a far target (up to ~7 cm)
	var excess := S0.distance_to(W) - reach * 0.93
	var clav_basis := g_clav0.basis
	var S := S0
	if excess > 0.0:
		var shift := minf(excess, 0.075)
		var want := (S0 + (W - S0).normalized() * shift - g_clav0.origin).normalized()
		var q := Quaternion((S0 - g_clav0.origin).normalized(), want)
		clav_basis = Basis(q) * g_clav0.basis
		S = g_clav0.origin + want * sd.clav_len
	# 2. two-bone IK
	var to := W - S
	var d := clampf(to.length(), absf(sd.len_a - sd.len_b) + 0.01, reach - 0.002)
	sd.reached = to.length() <= reach
	var dir := to.normalized()
	var cos_s := clampf((sd.len_a * sd.len_a + d * d - sd.len_b * sd.len_b) / (2.0 * sd.len_a * d), -1.0, 1.0)
	var ang := acos(cos_s)
	var pole_n := (pole - dir * pole.dot(dir))
	if pole_n.length_squared() < 1e-8:
		var fallback := Vector3.BACK if absf(dir.z) < 0.9 else Vector3.UP
		pole_n = fallback - dir * fallback.dot(dir)
	pole_n = pole_n.normalized()
	var u := (dir * cos(ang) + pole_n * sin(ang)).normalized()
	var elbow := S + u * sd.len_a
	var f := (S + dir * d - elbow).normalized()
	var n := u.cross(f)
	if n.length() < 1e-4:
		n = sd.n_rest
	n = n.normalized()
	# keep the hinge on the same side as at rest (n is the hinge axis; flipping it would bend the elbow backward)
	var D_u := _align(sd.u_rest, sd.n_rest, u, n)
	var D_f := _align(sd.f_rest, sd.n_rest, f, n)
	# 3. hand: exact target; move part of the roll into the forearm
	var g_hand_rest: Basis = (_grest[sd.hand] as Transform3D).basis
	var D_h := hand_target.basis.orthonormalized() * g_hand_rest.inverse()
	var rel := (D_f.inverse() * D_h).get_rotation_quaternion()
	var tw := _twist_angle(rel, sd.f_rest)
	D_f = D_f * Basis(sd.f_rest, tw * twist_share)
	var g_up := D_u * (_grest[sd.upper] as Transform3D).basis
	var g_lo := D_f * (_grest[sd.lower] as Transform3D).basis
	var g_ha := D_h * g_hand_rest
	_set_rot(sd.clav, parent_basis, clav_basis)
	_set_rot(sd.upper, clav_basis, g_up)
	_set_rot(sd.lower, g_up, g_lo)
	_set_rot(sd.hand, g_lo, g_ha)
	# actual wrist (the target may be out of reach)
	var wrist := elbow + f * sd.len_b
	sd.hand_xf = Transform3D(g_ha, wrist)
	return sd.hand_xf


## Palm frame of hand `s` after the last solve (skeleton space).
func palm_xf(s: String) -> Transform3D:
	var sd: ArmSide = sides[s]
	return sd.hand_xf * sd.palm_local


## Finger curls 0..1: [thumb, index, middle, ring, pinky].
func curl(s: String, amounts: Array) -> void:
	var sd: ArmSide = sides[s]
	for fi in FINGERS.size():
		var f: String = FINGERS[fi]
		var c: float = amounts[fi] if fi < amounts.size() else 0.5
		for k in 3:
			var bi: int = sd.fingers[f][k]
			if bi < 0:
				continue
			var rest_q := skel.get_bone_rest(bi).basis.get_rotation_quaternion()
			var a: float = CURL[f][k] * c
			skel.set_bone_pose_rotation(bi, rest_q * Quaternion(sd.axes[bi], a))


func _parent_basis(i: int) -> Basis:
	var p := skel.get_bone_parent(i)
	return (_grest[p] as Transform3D).basis if p >= 0 else Basis.IDENTITY


func _set_rot(i: int, parent_global: Basis, global: Basis) -> void:
	var local := parent_global.inverse() * global
	skel.set_bone_pose_rotation(i, local.get_rotation_quaternion())


## Rotation taking the frame (a0, b0) onto (a1, b1); a is the primary axis.
static func _align(a0: Vector3, b0: Vector3, a1: Vector3, b1: Vector3) -> Basis:
	var x0 := a0.normalized()
	var y0 := (b0 - x0 * b0.dot(x0)).normalized()
	var x1 := a1.normalized()
	var y1 := (b1 - x1 * b1.dot(x1)).normalized()
	var F0 := Basis(x0, y0, x0.cross(y0))
	var F1 := Basis(x1, y1, x1.cross(y1))
	return F1 * F0.transposed()


## Signed twist of q about axis (swing-twist decomposition).
static func _twist_angle(q: Quaternion, axis: Vector3) -> float:
	var p := Vector3(q.x, q.y, q.z).dot(axis)
	var t := Quaternion(axis.x * p, axis.y * p, axis.z * p, q.w)
	if t.length_squared() < 1e-9:
		return 0.0
	t = t.normalized()
	var a := 2.0 * acos(clampf(t.w, -1.0, 1.0))
	if Vector3(t.x, t.y, t.z).dot(axis) < 0.0:
		a = -a
	if a > PI:
		a -= TAU
	elif a < -PI:
		a += TAU
	return a
