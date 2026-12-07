class_name UalLocomotion
extends RefCounted
## Locomotion from the Universal Animation Library (see UalLibrary): idle / walk / jog / sprint, crouch idle /
## crouch walk and the jump loop, blended by ground speed, with the gait cycle advanced by distance travelled
## (so the planted foot stays put), backwards walking (the forward cycle played in reverse) and strafing (the legs
## turn toward the movement while the upper body keeps facing forward).
##
## Usage per frame: var pose := loco.update(delta, local_velocity, grounded, crouch); then edit the pose (look
## pitch, ...) and retarget.apply(pose). Model space: +Z forward, +X the character's left.

const GAITS := [&"Walk", &"Jog_Fwd", &"Sprint"]

var scale := 1.0             ## target leg length / library leg length (Retarget.scale)
var phase := 0.0             ## gait cycle 0..1
var idle_clip := &"Idle"
var _t := 0.0
var _move := 0.0
var _air := 0.0
var _crouch := 0.0
var _gait := 0.0             ## continuous index into GAITS
var _yaw := 0.0
var _reverse := 1.0
var _speed := 0.0


func _init(p_scale := 1.0) -> void:
	scale = p_scale


func _cycle(clip: StringName) -> float:
	## metres travelled per loop of a gait clip on the target body
	return maxf(UalLibrary.clip_speed(clip) * UalLibrary.clip_length(clip) * scale, 0.2)


func _speed_of(clip: StringName) -> float:
	return UalLibrary.clip_speed(clip) * scale


func _at(clip: StringName, p: float) -> UalLibrary.Pose:
	return UalLibrary.sample(clip, (p + UalLibrary.clip_offset(clip)) * UalLibrary.clip_length(clip))


func update(delta: float, velocity: Vector3, grounded: bool, crouch: float) -> UalLibrary.Pose:
	_t += delta
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var speed := flat.length() if grounded else 0.0
	_speed = lerpf(_speed, speed, 1.0 - exp(-delta * 10.0))
	_air = lerpf(_air, 0.0 if grounded else 1.0, 1.0 - exp(-delta * (14.0 if grounded else 6.0)))
	_crouch = lerpf(_crouch, crouch, 1.0 - exp(-delta * 12.0))
	var walk := _speed_of(&"Walk")
	_move = lerpf(_move, clampf(_speed / (walk * 0.55), 0.0, 1.0), 1.0 - exp(-delta * 9.0))
	# which gait: 0 walk .. 1 jog .. 2 sprint, from speed
	var jog := _speed_of(&"Jog_Fwd")
	var sprint := _speed_of(&"Sprint")
	var g := 0.0
	if _speed > walk:
		g = clampf((_speed - walk) / maxf(jog - walk, 0.1), 0.0, 1.0)
		if _speed > jog:
			g = 1.0 + clampf((_speed - jog) / maxf(sprint - jog, 0.1), 0.0, 1.0)
	_gait = lerpf(_gait, g, 1.0 - exp(-delta * 8.0))
	# heading of the legs: backwards = forward cycle reversed; sideways = legs turned up to ~70 degrees
	if speed > 0.25:
		var ang := atan2(flat.x, flat.z)
		var back := absf(ang) > deg_to_rad(105.0)
		_reverse = lerpf(_reverse, -1.0 if back else 1.0, 1.0 - exp(-delta * 10.0))
		var leg_ang := ang
		if back:
			leg_ang = wrapf(ang + PI, -PI, PI)
		_yaw = lerpf(_yaw, clampf(leg_ang, -1.2, 1.2), 1.0 - exp(-delta * 8.0))
	else:
		_yaw = lerpf(_yaw, 0.0, 1.0 - exp(-delta * 6.0))
	# advance the cycle by distance (blend of the two neighbouring gaits' stride lengths)
	var lo := int(clampf(floorf(_gait), 0.0, 1.0))
	var w := clampf(_gait - lo, 0.0, 1.0)
	var cycle := lerpf(_cycle(GAITS[lo]), _cycle(GAITS[lo + 1]), w)
	if _crouch > 0.5:
		cycle = _cycle(&"Crouch_Fwd")
	var travel := maxf(_speed, walk * 0.45 * _move)
	phase = fposmod(phase + signf(_reverse) * travel * delta / cycle, 1.0)

	# --- standing
	var pose := UalLibrary.sample(idle_clip, _t)
	if _move > 0.001:
		var gait := _at(GAITS[lo], phase)
		gait.blend(_at(GAITS[lo + 1], phase), w)
		pose.blend(gait, _move)
	# --- crouched
	if _crouch > 0.001:
		var low := UalLibrary.sample(&"Crouch_Idle", _t)
		if _move > 0.001:
			low.blend(_at(&"Crouch_Fwd", phase), _move)
		pose.blend(low, _crouch)
		# the library crouch hunches deep over the knees: keep the chest and head up (a survivor sneaking, looking ahead)
		pose.rotate_subtree("DEF-spine.002", Quaternion(Vector3.RIGHT, -0.32 * _crouch))
		pose.rotate_subtree("DEF-neck", Quaternion(Vector3.RIGHT, -0.30 * _crouch))
	# --- airborne
	if _air > 0.001:
		pose.blend(UalLibrary.sample(&"Jump", _t), _air)
	# legs follow the movement direction, the upper body stays on the camera / aim
	if absf(_yaw) > 0.001:
		var q := Quaternion(Vector3.UP, _yaw * _move * (1.0 - _air))
		pose.rotate_subtree("DEF-thigh.L", q)
		pose.rotate_subtree("DEF-thigh.R", q)
		pose.rotate_subtree("DEF-hips", Quaternion(Vector3.UP, _yaw * _move * 0.3))
		pose.rotate_subtree("DEF-spine.001", Quaternion(Vector3.UP, -_yaw * _move * 0.3))
	return pose


## Upper body pitch spread over the spine, neck and head (positive = look up). Turns each bone and the body above it.
static func look_pitch(pose: UalLibrary.Pose, pitch: float, spine_share := 0.55) -> void:
	var p := -pitch   # +X is the character's left: a positive rotation about +X tips the body forward
	pose.rotate_subtree("DEF-spine.002", Quaternion(Vector3.RIGHT, p * spine_share * 0.45))
	pose.rotate_subtree("DEF-spine.003", Quaternion(Vector3.RIGHT, p * spine_share * 0.55))
	pose.rotate_subtree("DEF-neck", Quaternion(Vector3.RIGHT, p * (1.0 - spine_share) * 0.45))
	pose.rotate_subtree("DEF-head", Quaternion(Vector3.RIGHT, p * (1.0 - spine_share) * 0.55))
