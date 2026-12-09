class_name ArmRig
extends RefCounted
## First-person arm solver for the survivor skeleton (MakeHuman game-engine rig, the same model as the body).
##
## The palm frame's X spans the knuckles toward the index finger. Y points into the palm's
## contact surface. Z completes the frame. The finger direction is +Z on left and -Z on right.
## Wrist positions, finger bend axes, and thumb opposition are derived from the skinned rest rig.

const FINGERS := ["thumb", "index", "middle", "ring", "pinky"]
const WRIST_LIMIT := deg_to_rad(57.0)
const COMFORTABLE_WRIST := deg_to_rad(25.0)

class ArmSide:
	var s := ""                 # "l" / "r"
	var clav := -1
	var upper := -1
	var lower := -1
	var hand := -1
	var fingers := {}           # name -> [idx01, idx02, idx03]
	var axes := {}              # bone idx -> local bend axis
	var spread_axes := {}
	var hand_forward := Vector3.ZERO
	var thumb_axis := Vector3.ZERO
	var thumb_roll_sign := 1.0
	var wrist_angle := 0.0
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
		var idx1 := _pos(sd.fingers["index"][0])
		var pky1 := _pos(sd.fingers["pinky"][0])
		var knuckles := (idx1 + _pos(sd.fingers["middle"][0]) + _pos(sd.fingers["ring"][0]) + pky1) * 0.25
		var forward := (knuckles - W).normalized()
		var across := idx1 - pky1
		var x := (across - forward * across.dot(forward)).normalized()
		var n := forward.cross(x).normalized()
		if n.dot(_pos(sd.fingers["thumb"][2]) - W) < 0.0:
			n = -n
		var hand_rest: Transform3D = _grest[sd.hand]
		var palm := Transform3D(Basis(x, n, x.cross(n)), W.lerp(knuckles, 0.65) + n * 0.013)
		sd.palm_local = hand_rest.affine_inverse() * palm
		sd.hand_forward = hand_rest.basis.inverse() * forward
		sd.thumb_roll_sign = -1.0 if s == "r" else 1.0
		for finger in FINGERS:
			var chain: Array = sd.fingers[finger]
			var first := (_pos(chain[1]) - _pos(chain[0])).normalized()
			var bend_plane := first.cross(n).normalized()
			for joint in 3:
				var bi: int = chain[joint]
				var g: Transform3D = _grest[bi]
				var direction := (_pos(chain[joint + 1]) - g.origin).normalized() if joint < 2 else g.basis.y.normalized()
				var axis := (bend_plane - direction * bend_plane.dot(direction)).normalized()
				if finger == "thumb":
					var across_palm := (n * 0.38 - x * (0.82 if joint == 0 else 0.58) + forward * 0.32).normalized()
					axis = direction.cross(across_palm).normalized()
					if joint == 0:
						sd.thumb_axis = g.basis.inverse() * direction
				sd.axes[bi] = (g.basis.inverse() * axis).normalized()
				if joint == 0:
					sd.spread_axes[bi] = (g.basis.inverse() * direction.cross(x)).normalized()

		sides[s] = sd


func _pos(i: int) -> Vector3:
	return (_grest[i] as Transform3D).origin


## Ease a released support hand toward its own rest pose.
func rest_arm(side: String, delta := 0.0) -> void:
	var sd: ArmSide = sides[side]
	var blend := 1.0 - exp(-delta * 19.0) if delta > 0.0 else 1.0
	for bone in [sd.clav, sd.upper, sd.lower, sd.hand]:
		var rest := skel.get_bone_rest(bone).basis.get_rotation_quaternion()
		skel.set_bone_pose_rotation(bone, skel.get_bone_pose_rotation(bone).slerp(rest, blend))
	curl(side, [], &"relaxed", delta)


## Translation that puts a palm inside the arm's reach, before posing either hand.
func reach_correction(side: String, palm: Transform3D) -> Vector3:
	var sd: ArmSide = sides[side]
	var shoulder := _pos(sd.upper)
	var wrist := (palm * sd.palm_local.affine_inverse()).origin
	var offset := wrist - shoulder
	var distance := offset.length()
	var reach := sd.len_a + sd.len_b
	var fitted := clampf(distance, absf(sd.len_a - sd.len_b) + 0.014, reach - 0.012)
	var direction := offset / distance if distance > 0.00001 else sd.f_rest
	return shoulder + direction * fitted - wrist


## Place hand `s` so its palm frame matches `palm` (skeleton space). `pole` is the preferred elbow direction.
## Returns the resulting hand bone transform (skeleton space).
func solve_arm(s: String, palm: Transform3D, pole: Vector3, twist_share := 0.5, posed_torso := false, preview := false) -> Transform3D:
	var sd: ArmSide = sides[s]
	palm.basis = palm.basis.orthonormalized()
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
	var dir := to.normalized() if to.length_squared() > 0.000001 else sd.f_rest
	var cos_s := clampf((sd.len_a * sd.len_a + d * d - sd.len_b * sd.len_b) / (2.0 * sd.len_a * d), -1.0, 1.0)
	var ang := acos(cos_s)
	var pole_n := (pole - dir * pole.dot(dir))
	if pole_n.length_squared() < 1e-8:
		var fallback := Vector3.BACK if absf(dir.z) < 0.9 else Vector3.UP
		pole_n = fallback - dir * fallback.dot(dir)
	pole_n = pole_n.normalized()
	# Prefer a forearm that arrives along the hand instead of forcing the wrist to
	# compensate for an elbow pole chosen independently of the grip.
	var requested := hand_target.basis.orthonormalized()
	var wrist_direction := (requested * sd.hand_forward).normalized()
	var circle_radius := sin(ang) * sd.len_a
	var forearm_along := (d - sd.len_a * cos(ang)) / sd.len_b
	var forearm_across := circle_radius / sd.len_b
	var elbow_from_hand := dir * dir.dot(wrist_direction) - wrist_direction
	if elbow_from_hand.length_squared() > 0.0001 and forearm_across > 0.0001:
		var guide := elbow_from_hand.normalized()
		# The elbow lies on a circle. Keep the preferred pole if it is comfortable,
		# otherwise move to the nearest point on the circle that meets the wrist limit.
		var arm_dot := forearm_along * dir.dot(wrist_direction)
		var elbow_dot := forearm_across * elbow_from_hand.length()
		var max_alignment := arm_dot + elbow_dot
		var preferred_alignment := arm_dot + elbow_dot * guide.dot(pole_n)
		var alignment := minf(max_alignment, maxf(cos(WRIST_LIMIT - 0.015),
			lerpf(preferred_alignment, max_alignment, 0.65)))
		alignment = minf(alignment, cos(COMFORTABLE_WRIST))
		if preferred_alignment < alignment:
			var separation := atan2(dir.dot(guide.cross(pole_n)), guide.dot(pole_n))
			var arc := acos(clampf((alignment - arm_dot) / elbow_dot, -1.0, 1.0))
			pole_n = guide.rotated(dir, clampf(separation, -arc, arc))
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
	# Limit bend relative to the solved forearm, then use the remaining rotation as wrist roll.
	var wrist_angle := f.angle_to(wrist_direction)
	var limited := requested
	sd.wrist_angle = minf(wrist_angle, WRIST_LIMIT)
	if wrist_angle > WRIST_LIMIT:
		var ahead := Basis(Quaternion(f, wrist_direction).slerp(Quaternion.IDENTITY,
			1.0 - WRIST_LIMIT / wrist_angle)) * f
		limited = Basis(Quaternion(wrist_direction, ahead)) * requested
	var wrist := elbow + f * sd.len_b
	if preview:
		return Transform3D(limited, wrist)
	var g_hand_rest: Basis = (_grest[sd.hand] as Transform3D).basis.orthonormalized()
	var D_h := limited * g_hand_rest.inverse()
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
	sd.hand_xf = Transform3D(g_ha, wrist)
	return sd.hand_xf


## Palm frame of hand `s` after the last solve (skeleton space).
func palm_xf(s: String) -> Transform3D:
	var sd: ArmSide = sides[s]
	return sd.hand_xf * sd.palm_local


## Apply the named pose with per-digit flexion weights, spread, and independent thumb roll.
func curl(side: String, amounts: Array, style := &"handle", delta := 0.0, adjustments := {}) -> void:
	var sd: ArmSide = sides[side]
	var pose := HandPoses.get_pose(style)
	var blend := 1.0 - exp(-delta * 22.0) if delta > 0.0 else 1.0
	var joint_angles: Array = adjustments.get("joints", [])
	var finger_spread: Array = adjustments.get("spread", [])
	for digit in FINGERS.size():
		var chain: Array = sd.fingers[FINGERS[digit]]
		var weight := clampf(float(amounts[digit]), 0.0, 1.0) if digit < amounts.size() else 1.0
		for joint in 3:
			var bone: int = chain[joint]
			var rest := skel.get_bone_rest(bone).basis.get_rotation_quaternion()
			var bend := float(pose.flex[digit][joint]) * weight
			var axis: Vector3 = sd.axes[bone]
			var flex := Quaternion(axis, deg_to_rad(bend))
			if joint == 0:
				var spread := float(pose.spread[digit])
				if digit < finger_spread.size():
					spread += float(finger_spread[digit])
				if digit == 0:
					spread += float(adjustments.get("thumb_spread", 0.0))
					var opposition := (float(pose.opposition) * weight + float(adjustments.get("thumb_roll", 0.0))) * sd.thumb_roll_sign
					flex *= Quaternion(sd.thumb_axis, deg_to_rad(opposition))
				flex = Quaternion(sd.spread_axes[bone], deg_to_rad(spread)) * flex
			if digit < joint_angles.size():
				var adjustment := clampf(float(joint_angles[digit][joint]), -10.0 - bend, 105.0 - bend)
				flex *= Quaternion(axis, deg_to_rad(adjustment))
			skel.set_bone_pose_rotation(bone, skel.get_bone_pose_rotation(bone).slerp(rest * flex, blend))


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
