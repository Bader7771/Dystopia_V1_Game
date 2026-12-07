class_name HoldProfiles
extends RefCounted
## How every holdable item sits in the first-person hands: one place to tune the viewmodel.
##
## Spaces
##   view space  - the camera: -Z forward, +Y up, +X right (metres).
##   item space  - the item model. Tools (hatchet, pickaxe, torch): +Y along the handle toward the head, +Z the
##                 blade side, origin at the grip. Weapons (rifle, bow, spear): -Z forward, +Y up, origin at the
##                 main grip / trigger.
## A profile holds
##   pose        - item transform in view space at rest (hip / idle)
##   ads         - optional aim-down-sights pose; throw - optional spear throwing pose; drawn - bow at full draw
##   sprint      - [pos offset, rot offset deg] blended in while sprinting
##   grips       - palm frames in item space, per hand ("r" / "l"); see ArmRig for the palm frame convention
##   anchor      - the hand the item follows ("r" or "l"); the other hand is solved onto the item afterwards
##   curls       - finger curl 0..1 per hand: [thumb, index, middle, ring, pinky]
##   poles       - elbow pole directions (skeleton space: +X is the character's LEFT, +Z forward)
##   clips       - additive keyframes: name -> {len, keys: [[t, pos, rot_deg], ...], events: [[t, name], ...]}
##                 rot is applied in view space about the item origin (pitch +X tips the head back toward the eye).

const HATCHET_IMPACT := 0.31
const PICKAXE_IMPACT := 0.40
const ROCK_IMPACT := 0.38

static var _cache := {}


## Palm frame on a cylindrical handle: `point` on the handle axis, `along` = handle direction toward the thumb side
## of the hand, `palm_to_axis` = from the palm toward the handle axis, `radius` of the handle.
static func grip(point: Vector3, along: Vector3, palm_to_axis: Vector3, radius: float) -> Transform3D:
	var x := along.normalized()
	var y := (palm_to_axis - x * palm_to_axis.dot(x)).normalized()
	return Transform3D(Basis(x, y, x.cross(y)), point - y * radius)


## Item basis for tools: handle direction (item +Y) and blade direction (item +Z), in view space.
static func tool_pose(pos: Vector3, handle: Vector3, blade: Vector3) -> Transform3D:
	var y := handle.normalized()
	var z := (blade - y * blade.dot(y)).normalized()
	return Transform3D(Basis(y.cross(z), y, z), pos)


## Item basis for weapons: forward (item -Z) and up (item +Y), in view space.
static func gun_pose(pos: Vector3, fwd: Vector3, up: Vector3) -> Transform3D:
	var z := -fwd.normalized()
	var y := (up - z * up.dot(z)).normalized()
	return Transform3D(Basis(y.cross(z), y, z), pos)


static func get_profile(id: StringName) -> Dictionary:
	if _cache.is_empty():
		_build()
	return _cache.get(id, {})


static func has_profile(id: StringName) -> bool:
	if _cache.is_empty():
		_build()
	return _cache.has(id)


static func _build() -> void:
	var POLE_R := Vector3(-0.7, -1.0, -0.35)     # right elbow: out to the right, down, a little back
	var POLE_L := Vector3(0.7, -1.0, -0.35)
	var FIST := [0.75, 0.95, 1.0, 1.0, 1.0]

	# ---------------------------------------------------------------- stone hatchet
	# Held low on the handle in the right hand, head up and leaning forward-left, blade facing the target.
	var tool_grip_r := grip(Vector3(0, -0.005, 0), Vector3.UP, Vector3.RIGHT, 0.017)
	_cache[&"stone_hatchet"] = {
		"pose": tool_pose(Vector3(0.235, -0.225, -0.39), Vector3(-0.31, 1.0, -0.42), Vector3(-0.35, 0.15, -1.0)),
		"sprint": [Vector3(-0.02, -0.06, 0.04), Vector3(-15, 20, 10)],
		"grips": {"r": tool_grip_r}, "anchor": "r",
		"curls": {"r": FIST}, "poles": {"r": POLE_R},
		"contact": [HATCHET_IMPACT, Vector3(0, 0.32, 0.132)],
		"world_carry": Vector3(0.14, -0.21, 0.035),
		"clips": {
			"attack": {"len": 0.62, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.16, Vector3(0.045, 0.11, 0.08), Vector3(38, -12, -19)],
				[HATCHET_IMPACT, Vector3(-0.105, -0.01, -0.14), Vector3(-40, 12, 14)],
				[0.38, Vector3(-0.095, -0.075, -0.09), Vector3(-60, 13, 16)],
				[0.62, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.12, "swing"], [HATCHET_IMPACT, "hit"]]},
		},
	}
	# ---------------------------------------------------------------- stone pickaxe (longer, heavier swing)
	_cache[&"stone_pickaxe"] = {
		"pose": tool_pose(Vector3(0.18, -0.26, -0.41), Vector3(-0.62, 0.74, -0.30), Vector3(-0.35, 0.1, -1.0)),
		"sprint": [Vector3(0.015, -0.055, 0.055), Vector3(-14, 10, 8)],
		"grips": {"r": tool_grip_r,
			"l": grip(Vector3(0.0, 0.215, 0.0), Vector3.UP, Vector3(-1, 0, -0.30), 0.018)},
		"anchor": "r",
		"curls": {"r": FIST, "l": [0.65, 0.9, 0.95, 1.0, 1.0]},
		"poles": {"r": POLE_R, "l": Vector3(0.75, -1.0, -0.15)},
		"rig_offset": Vector3(0, 0.0, -0.035),
		"contact": [PICKAXE_IMPACT, Vector3(0, 0.33, 0.17)],
		"world_carry": Vector3(0.045, -0.13, 0.03),
		"clips": {
			"attack": {"len": 0.78, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.21, Vector3(0.055, 0.13, 0.09), Vector3(34, -8, -28)],
				[0.28, Vector3(0.035, 0.14, 0.075), Vector3(40, -5, -24)],
				[PICKAXE_IMPACT, Vector3(-0.095, -0.075, -0.12), Vector3(-32, 12, 11)],
				[0.50, Vector3(-0.08, -0.12, -0.05), Vector3(-52, 13, 13)],
				[0.78, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.16, "swing"], [PICKAXE_IMPACT, "hit"]]},
		},
	}
	# ---------------------------------------------------------------- rock (the castaway's starter tool)
	# The user's rock model (assets/models/items/rock.glb: ~0.30 x 0.22 x 0.22 m, pivot at its centre, longest side
	# along item Z) carried low in front in BOTH hands, palms on its left and right sides. The attack is a
	# two-handed overhead smash: lift up and back, slam forward-down. Item -Z faces the target.
	_cache[&"rock"] = {
		"pose": gun_pose(Vector3(0.0, -0.165, -0.5), Vector3(0, -0.3, -1), Vector3.UP),
		"sprint": [Vector3(0.0, -0.06, 0.06), Vector3(-12, 0, 0)],
		"grips": {
			"r": grip(Vector3(0.112, -0.02, 0.01), Vector3(0, 0.35, -1), Vector3(-1, 0.25, 0), 0.0),
			"l": grip(Vector3(-0.112, -0.02, 0.01), Vector3(0, 0.35, -1), Vector3(1, 0.25, 0), 0.0)},
		"anchor": "r",
		"curls": {"r": [0.25, 0.4, 0.45, 0.5, 0.55], "l": [0.25, 0.4, 0.45, 0.5, 0.55]},
		"poles": {"r": POLE_R, "l": POLE_L},
		"contact": [ROCK_IMPACT, Vector3(0, -0.02, -0.15)],
		"world_carry": Vector3(0.0, -0.18, 0.06),
		"clips": {
			"attack": {"len": 0.74, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.2, Vector3(0.0, 0.16, 0.1), Vector3(42, 0, 0)],
				[0.27, Vector3(0.0, 0.17, 0.09), Vector3(46, 0, 0)],
				[ROCK_IMPACT, Vector3(0.0, -0.05, -0.17), Vector3(-30, 0, 0)],
				[0.5, Vector3(0.0, -0.09, -0.12), Vector3(-40, 0, 0)],
				[0.74, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.14, "swing"], [ROCK_IMPACT, "hit"]]},
		},
	}
	# ---------------------------------------------------------------- torch (raised in front, flame up)
	_cache[&"torch"] = {
		"pose": tool_pose(Vector3(0.175, -0.15, -0.43), Vector3(-0.16, 1.0, -0.2), Vector3(-0.3, 0.0, -1.0)),
		"world_carry": Vector3(0.15, -0.21, 0.045),
		"sprint": [Vector3(0.0, -0.05, 0.05), Vector3(-10, 10, 8)],
		"grips": {"r": tool_grip_r}, "anchor": "r",
		"curls": {"r": FIST}, "poles": {"r": POLE_R},
		"clips": {
			"attack": {"len": 0.6, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.16, Vector3(0.03, 0.08, 0.06), Vector3(35, -6, -10)],
				[0.3, Vector3(-0.08, -0.04, -0.14), Vector3(-55, 12, 14)],
				[0.6, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.12, "swing"], [0.29, "hit"]]},
		},
	}
	# ---------------------------------------------------------------- AK-47
	# Fitted to the shovel-stock model from tools/blender/fit_legacy_ak.py.
	var rifle_r := grip(Vector3(0, -0.056, 0.057), Vector3(0, 0.93, -0.37), Vector3(-1, 0, 0), 0.022)
	var rifle_l := grip(Vector3(0.0, 0.015, -0.302), Vector3(0, 0.05, -1), Vector3(0.50, 1, 0), 0.027)
	_cache[&"ak47"] = {
		"pose": gun_pose(Vector3(0.138, -0.153, -0.276), Vector3(-0.063, 0.016, -1), Vector3(-0.125, 1, 0)),
		"ads": gun_pose(Vector3(0, -0.0875, -0.145), Vector3.FORWARD, Vector3.UP),
		"recoil_view": Vector3(1.06, 1.12, 1.0),
		"sprint": [Vector3(-0.04, -0.05, 0.05), Vector3(-14, 38, 18)],
		"grips": {"r": rifle_r, "l": rifle_l,
			"l_mag": grip(Vector3(0.0, -0.125, -0.142), Vector3(0, -0.28, -1), Vector3(1, 0, 0.1), 0.019),
			"l_bolt": grip(Vector3(0.028, 0.051, -0.134), Vector3(0, 0, 1), Vector3(0.3, -1, 0), 0.008)},
		"anchor": "r",
		"curls": {"r": [0.7, 0.32, 1.0, 1.0, 1.0], "l": [0.55, 0.75, 0.78, 0.8, 0.85]},
		"poles": {"r": Vector3(-0.8, -1.0, -0.4), "l": Vector3(0.5, -1.0, -0.15)},
		"rig_offset": Vector3(0, 0.0, -0.05),
		"clips": {
			"reload": {"len": 2.6, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.25, Vector3(-0.058, 0.052, -0.012), Vector3(8, 9, -27)],
				[1.6, Vector3(-0.052, 0.058, -0.017), Vector3(10, 6, -25)],
				[1.8, Vector3(-0.03, 0.04, 0.03), Vector3(6, 2, 18)],
				[2.15, Vector3(-0.03, 0.035, 0.03), Vector3(4, 2, 16)],
				[2.6, Vector3.ZERO, Vector3.ZERO]],
				"hand_keys": [
					[0.0, "l", Vector3.ZERO], [0.31, "l_mag", Vector3.ZERO], [0.42, "l_mag", Vector3.ZERO],
					[0.57, "l_mag", Vector3(-0.006, -0.055, -0.034), -0.28],
					[0.86, "l_mag", Vector3(-0.11, -0.42, 0.11), -0.36],
					[1.02, "l_mag", Vector3(-0.11, -0.42, 0.11), -0.36],
					[1.24, "l_mag", Vector3(-0.025, -0.075, -0.031), -0.29],
					[1.34, "l_mag", Vector3(0, -0.027, -0.016), -0.16],
					[1.42, "l_mag", Vector3.ZERO], [1.71, "l_bolt", Vector3.ZERO],
					[1.89, "l_bolt", Vector3.ZERO], [2.0, "l_bolt", Vector3(0, 0, 0.075)],
					[2.1, "l_bolt", Vector3.ZERO], [2.6, "l", Vector3.ZERO]],
				"events": [[0.42, "mag_out"], [1.42, "mag_in"], [2.0, "bolt"], [2.1, "reloaded"]]},
			# F: bring the rifle in and roll it to look over the right side (ejection port, selector), then
			# flip it to the left side, then back to the hip
			"inspect": {"len": 3.4, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.5, Vector3(-0.092, 0.05, -0.077), Vector3(5, 51, 43)],
				[1.45, Vector3(-0.092, 0.052, -0.079), Vector3(7, 53, 46)],
				[2.05, Vector3(-0.069, 0.057, -0.065), Vector3(6, -34, -45)],
				[2.85, Vector3(-0.069, 0.057, -0.061), Vector3(5, -36, -48)],
				[3.4, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.05, "handle"], [1.7, "handle"]]},
		},
	}
	# ---------------------------------------------------------------- M4 carbine (same handling as the AK)
	# The user's M4 (tools/blender/make_user_weapons.py --m4), measured in item space: trigger at the origin, bore
	# along -Z at y 0.073, reflex sight window / front post co-witness at y 0.141. Pistol grip front edge z 0.040
	# at y -0.03 -> 0.074 at y -0.09 (axis 0, 0.87, -0.5), 4.5 x 4 cm; vertical foregrip: 3.3 cm cylinder straight
	# down at z -0.227 (y 0.03 .. -0.08) - the left hand holds it; magazine y -0.12 .. -0.04, z -0.12 .. 0.02.
	var m4: Dictionary = _cache[&"ak47"].duplicate(true)
	m4.pose = gun_pose(Vector3(0.15, -0.19, -0.33), Vector3(-0.065, 0.025, -1), Vector3(-0.085, 1, 0))
	m4.sprint = [Vector3(-0.025, -0.065, 0.055), Vector3(-17, 31, 13)]
	m4.grips = {
		"r": grip(Vector3(0, -0.04, 0.069), Vector3(0, 0.87, -0.5), Vector3(-1, 0, 0), 0.02),
		"l": grip(Vector3(0, -0.03, -0.227), Vector3(0, 1, 0.05), Vector3(1, 0, -0.25), 0.017),
		"l_mag": grip(Vector3(0.0, -0.085, -0.08), Vector3(0, -0.25, -1), Vector3(1, 0, 0.1), 0.017),
		"l_bolt": grip(Vector3(-0.006, 0.1, 0.045), Vector3(0, 0, 1), Vector3(0.6, -1, 0), 0.008)}
	m4.curls = {"r": [0.7, 0.32, 1.0, 1.0, 1.0], "l": [0.6, 0.92, 0.95, 0.97, 1.0]}
	m4.ads = gun_pose(Vector3(0.0, -0.1412, -0.2), Vector3(0, 0, -1), Vector3.UP)
	m4.recoil_view = Vector3(0.93, 0.84, 0.72)
	m4.clips.reload.keys = [
		[0.0, Vector3.ZERO, Vector3.ZERO],
		[0.30, Vector3(-0.048, 0.031, 0.03), Vector3(5, 9, -20)],
		[1.50, Vector3(-0.043, 0.034, 0.025), Vector3(5, 9, -22)],
		[1.86, Vector3(-0.037, 0.047, 0.052), Vector3(11, -4, 7)],
		[2.17, Vector3(-0.032, 0.036, 0.04), Vector3(7, -3, 5)],
		[2.6, Vector3.ZERO, Vector3.ZERO]]
	m4.clips.reload.erase("hand_keys")
	m4.clips.erase("inspect")
	_cache[&"m4"] = m4
	# ---------------------------------------------------------------- break-action side-by-side
	_cache[&"shotgun"] = {
		"pose": gun_pose(Vector3(0.155, -0.159, -0.226), Vector3(-0.065, 0.016, -1), Vector3(-0.14, 1, 0)),
		"ads": gun_pose(Vector3(0, -0.09745, -0.163), Vector3(0, -0.0242, -1), Vector3.UP),
		"recoil_view": Vector3(1.45, 1.55, 0.8),
		"sprint": [Vector3(-0.04, -0.05, 0.05), Vector3(-14, 38, 18)],
		"grips": {
			"r": grip(Vector3(0, -0.039, 0.118), Vector3(0, 0.79, -0.61), Vector3(-1, 0, 0), 0.021),
			"l": grip(Vector3(0, 0.001, -0.385), Vector3(0, 0.07, -1), Vector3(0.62, 1, 0), 0.028),
			"l_load": grip(Vector3.ZERO, Vector3(0.45, 0.22, -0.87), Vector3(0.42, 0.9, 0), 0.018),
		},
		"anchor": "r",
		"curls": {"r": [0.7, 0.32, 1.0, 1.0, 1.0], "l": [0.58, 0.79, 0.81, 0.83, 0.88]},
		"poles": {"r": Vector3(-0.8, -1.0, -0.4), "l": Vector3(0.5, -1.0, -0.15)},
		"rig_offset": Vector3(0, 0, -0.095),
		"clips": {
			"reload": {"len": 2.05, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.30, Vector3(-0.04, 0.075, 0.04), Vector3(11, 3, -12)],
				[0.64, Vector3(-0.057, 0.09, 0.017), Vector3(11, 6, -16)],
				[1.51, Vector3(-0.050, 0.083, 0.011), Vector3(9, 5, -13)],
				[1.86, Vector3(-0.01, 0.02, 0.019), Vector3(3, 1, -4)],
				[2.05, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.23, "break_open"], [0.55, "extract"], [0.97, "shell"],
					[1.31, "shell"], [1.70, "break_close"], [1.82, "reloaded"]]},
		},
	}
	# ---------------------------------------------------------------- revolver
	# Item space: trigger at the origin, bore along -Z (y 0.051), front sight top y 0.083, hammer top y 0.089 (user
	# model, make_user_weapons.py). Aimed 4 degrees nose-up so the front sight shows over the hammer block.
	_cache[&"revolver"] = {
		"pose": gun_pose(Vector3(0.15, -0.135, -0.42), Vector3(-0.055, 0.025, -1), Vector3(-0.12, 1, 0)),
		"ads": gun_pose(Vector3(0.0, -0.095, -0.37), Vector3(0, 0.07, -1), Vector3.UP),
		"recoil_view": Vector3(0.78, 1.56, 1.2),
		"sprint": [Vector3(-0.02, -0.08, 0.06), Vector3(-30, 10, 10)],
		# measured on the user's model (tools/blender/make_user_weapons.py, trigger at the origin): the handle runs
		# from y -0.02 to -0.075, its centre line from z 0.045 (top) to 0.067 (butt): 22 deg back, 4.2 x 6 cm.
		# Right palm on the handle's right side, web high under the hammer, index finger out to the trigger;
		# the left hand wraps the right fingers from the left, its palm heel filling the handle's left side.
		"grips": {"r": grip(Vector3(0, -0.046, 0.058), Vector3(0, 0.93, -0.37), Vector3(-1, 0, -0.12), 0.021),
			"l": grip(Vector3(-0.006, -0.056, 0.044), Vector3(0, 0.9, -0.43), Vector3(1, 0.1, 0.45), 0.03),
			"l_load": grip(Vector3(-0.044, 0.018, -0.005), Vector3(0, 0, -1), Vector3(0.75, 0.6, 0), 0.016)},
		"anchor": "r",
		"curls": {"r": [0.67, 0.26, 0.97, 1.0, 1.0], "l": [0.51, 0.74, 0.82, 0.85, 0.93]},
		"poles": {"r": Vector3(-0.8, -1.0, -0.4), "l": POLE_L},
		"rig_offset": Vector3(0, 0.0, -0.05),
		"clips": {
			"reload": {"len": 2.2, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.3, Vector3(-0.06, 0.04, 0.05), Vector3(12, 4, -42)],
				[1.7, Vector3(-0.06, 0.042, 0.05), Vector3(13, 4, -44)],
				[2.0, Vector3(-0.02, 0.01, 0.01), Vector3(3, 1, -10)],
				[2.2, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.35, "cylinder_open"], [1.8, "cylinder_close"], [1.95, "reloaded"]]},
		},
	}
	# ---------------------------------------------------------------- bow (held in the left hand)
	# Item space: grip at the origin, limbs along Y, the bow faces -Z, string at z +0.15 when at rest.
	_cache[&"bow"] = {
		"pose": gun_pose(Vector3(-0.115, -0.085, -0.46), Vector3(0.12, 0.02, -1), Vector3(0.18, 1, 0)),
		"drawn": gun_pose(Vector3(0.012, -0.15, -0.52), Vector3(-0.03, 0.12, -1), Vector3(0.18, 1, 0)),
		"sprint": [Vector3(0.02, -0.12, 0.06), Vector3(-25, -10, -30)],
		"grips": {"l": grip(Vector3(0, -0.012, 0.004), Vector3.UP, Vector3(1, 0, 0.25), 0.02)},
		"anchor": "l",
		"curls": {"l": [0.7, 0.85, 0.9, 0.95, 1.0], "r": [0.85, 0.55, 0.58, 0.62, 0.95]},
		"poles": {"l": Vector3(0.9, -0.6, -0.4), "r": Vector3(-0.6, -0.4, -1.0)},
		"rig_offset": Vector3(0, 0.0, -0.06),
		"draw_len": 0.19,
		"clips": {},
	}
	# ---------------------------------------------------------------- spear (two hands, underhand, low right)
	# Item space: rear grip at the origin, point toward -Z (tip at z -1.24).
	_cache[&"spear"] = {
		"pose": gun_pose(Vector3(0.145, -0.16, -0.17), Vector3(-0.12, 0.07, -1), Vector3(0.1, 1, 0)),
		"throw": gun_pose(Vector3(0.2, -0.04, -0.14), Vector3(-0.07, 0.06, -1), Vector3(-0.3, 1, 0)),
		"sprint": [Vector3(-0.03, -0.05, 0.04), Vector3(-12, 25, 10)],
		"grips": {"r": grip(Vector3.ZERO, Vector3(0, 0.25, -1), Vector3(-1, -0.15, 0), 0.0165),
			"l": grip(Vector3(0, 0, -0.27), Vector3(0, 0, -1), Vector3(0.45, 1, 0), 0.0155)},
		"anchor": "r",
		"curls": {"r": FIST, "l": FIST},
		"poles": {"r": POLE_R, "l": POLE_L},
		"rig_offset": Vector3(0, 0.0, -0.03),
		"clips": {
			"attack": {"len": 0.58, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.13, Vector3(0.01, 0.005, 0.07), Vector3(2, -2, 0)],
				[0.24, Vector3(-0.045, 0.035, -0.3), Vector3(-3, 4, 0)],
				[0.32, Vector3(-0.045, 0.03, -0.28), Vector3(-3, 4, 0)],
				[0.58, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.12, "swing"], [0.24, "hit"]]},
			"throw": {"len": 0.55, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.12, Vector3(0.02, 0.02, 0.1), Vector3(6, 0, 0)],
				[0.22, Vector3(-0.04, -0.02, -0.3), Vector3(-4, 3, 0)],
				[0.55, Vector3(0.0, -0.3, 0.0), Vector3(-30, 0, 0)]],
				"events": [[0.2, "release"]]},
		},
	}
