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
		"pose": tool_pose(Vector3(0.2, -0.165, -0.42), Vector3(-0.3, 1.0, -0.32), Vector3(-0.35, 0.15, -1.0)),
		"sprint": [Vector3(-0.02, -0.06, 0.04), Vector3(-15, 20, 10)],
		"grips": {"r": tool_grip_r}, "anchor": "r",
		"curls": {"r": FIST}, "poles": {"r": POLE_R},
		"clips": {
			"attack": {"len": 0.62, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.17, Vector3(0.035, 0.11, 0.07), Vector3(42, -6, -12)],
				[0.29, Vector3(-0.07, -0.03, -0.13), Vector3(-58, 12, 16)],
				[0.35, Vector3(-0.085, -0.075, -0.15), Vector3(-72, 14, 18)],
				[0.62, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.12, "swing"], [0.31, "hit"]]},
		},
	}
	# ---------------------------------------------------------------- stone pickaxe (longer, heavier swing)
	_cache[&"stone_pickaxe"] = {
		"pose": tool_pose(Vector3(0.2, -0.175, -0.41), Vector3(-0.28, 1.0, -0.36), Vector3(-0.3, 0.2, -1.0)),
		"sprint": [Vector3(-0.02, -0.07, 0.04), Vector3(-15, 20, 10)],
		"grips": {"r": tool_grip_r}, "anchor": "r",
		"curls": {"r": FIST}, "poles": {"r": POLE_R},
		"clips": {
			"attack": {"len": 0.78, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.24, Vector3(0.04, 0.13, 0.08), Vector3(48, -8, -12)],
				[0.38, Vector3(-0.06, -0.04, -0.13), Vector3(-62, 10, 14)],
				[0.44, Vector3(-0.08, -0.09, -0.15), Vector3(-78, 12, 16)],
				[0.78, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.16, "swing"], [0.4, "hit"]]},
		},
	}
	# ---------------------------------------------------------------- torch (raised in front, flame up)
	_cache[&"torch"] = {
		"pose": tool_pose(Vector3(0.175, -0.15, -0.43), Vector3(-0.16, 1.0, -0.2), Vector3(-0.3, 0.0, -1.0)),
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
	# Item space: trigger at the origin, bore along -Z (y 0.032), sights at y 0.079, rear sight z -0.208.
	var rifle_r := grip(Vector3(0, -0.058, 0.058), Vector3(0, 0.957, -0.29), Vector3(-1, 0, 0), 0.017)
	var rifle_l := grip(Vector3(0.0, 0.012, -0.3), Vector3(0, 0.15, -1), Vector3(0.45, 1, 0), 0.027)
	_cache[&"ak47"] = {
		"pose": gun_pose(Vector3(0.125, -0.155, -0.23), Vector3(-0.035, 0.02, -1), Vector3(-0.08, 1, 0)),
		"ads": gun_pose(Vector3(0.0, -0.079, -0.075), Vector3(0, 0, -1), Vector3.UP),
		"sprint": [Vector3(-0.04, -0.05, 0.05), Vector3(-14, 38, 18)],
		"grips": {"r": rifle_r, "l": rifle_l,
			"l_mag": grip(Vector3(0.0, -0.1, -0.115), Vector3(0, -0.2, -1), Vector3(1, 0, 0.1), 0.015),
			"l_bolt": grip(Vector3(0.05, 0.035, -0.12), Vector3(0, 0, 1), Vector3(0.6, -1, 0), 0.008)},
		"anchor": "r",
		"curls": {"r": [0.7, 0.32, 1.0, 1.0, 1.0], "l": [0.55, 0.75, 0.78, 0.8, 0.85]},
		"poles": {"r": Vector3(-0.8, -1.0, -0.4), "l": Vector3(0.5, -1.0, -0.15)},
		"rig_offset": Vector3(0, 0.0, -0.05),
		"clips": {
			"reload": {"len": 2.6, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.25, Vector3(-0.05, 0.03, 0.02), Vector3(8, 6, -24)],
				[1.6, Vector3(-0.05, 0.035, 0.02), Vector3(10, 6, -26)],
				[1.8, Vector3(-0.03, 0.04, 0.03), Vector3(6, 2, 18)],
				[2.15, Vector3(-0.03, 0.035, 0.03), Vector3(4, 2, 16)],
				[2.6, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.42, "mag_out"], [1.42, "mag_in"], [2.0, "bolt"], [2.1, "reloaded"]]},
			# F: bring the rifle in and roll it to look over the right side (ejection port, selector), then
			# flip it to the left side, then back to the hip
			"inspect": {"len": 3.4, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.5, Vector3(-0.085, 0.05, 0.035), Vector3(6, 28, 55)],
				[1.45, Vector3(-0.09, 0.055, 0.035), Vector3(8, 31, 58)],
				[2.05, Vector3(-0.06, 0.04, 0.02), Vector3(4, 10, -50)],
				[2.85, Vector3(-0.06, 0.045, 0.02), Vector3(5, 12, -54)],
				[3.4, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.05, "handle"], [1.7, "handle"]]},
		},
	}
	# ---------------------------------------------------------------- M4 carbine (same handling as the AK)
	# Item space: trigger at the origin, bore along -Z (y 0.032), A2 rear aperture y 0.1045 at z +0.0745,
	# front post tip y 0.1045 at z -0.346 (tools/blender/m4_model.py).
	var m4: Dictionary = _cache[&"ak47"].duplicate(true)
	m4.grips = {
		"r": grip(Vector3(0, -0.07, 0.045), Vector3(0, 0.88, -0.47), Vector3(-1, 0, 0), 0.017),
		"l": grip(Vector3(0.0, 0.008, -0.27), Vector3(0, 0.15, -1), Vector3(0.45, 1, 0), 0.026),
		"l_mag": grip(Vector3(0.0, -0.1, -0.075), Vector3(0, -0.2, -1), Vector3(1, 0, 0.1), 0.015),
		"l_bolt": grip(Vector3(0.0, 0.058, 0.1), Vector3(0, 0, 1), Vector3(0.6, -1, 0), 0.008)}
	m4.ads = gun_pose(Vector3(0.0, -0.1045, -0.2), Vector3(0, 0, -1), Vector3.UP)
	m4.clips.erase("inspect")
	_cache[&"m4"] = m4
	# ---------------------------------------------------------------- pump shotgun
	# Item space: trigger at the origin, bore along -Z (y 0.038), bead / rib sight line y 0.057, pump at z -0.28.
	_cache[&"shotgun"] = {
		"pose": gun_pose(Vector3(0.125, -0.15, -0.24), Vector3(-0.035, 0.02, -1), Vector3(-0.08, 1, 0)),
		"ads": gun_pose(Vector3(0.0, -0.057, -0.12), Vector3(0, 0, -1), Vector3.UP),
		"sprint": [Vector3(-0.04, -0.05, 0.05), Vector3(-14, 38, 18)],
		"grips": {"r": grip(Vector3(0, -0.04, 0.1), Vector3(0, 0.8, -0.6), Vector3(-1, 0, 0), 0.02),
			"l": grip(Vector3(0.0, 0.016, -0.28), Vector3(0, 0.15, -1), Vector3(0.45, 1, 0), 0.021)},
		"anchor": "r",
		"curls": {"r": [0.7, 0.32, 1.0, 1.0, 1.0], "l": [0.55, 0.75, 0.78, 0.8, 0.85]},
		"poles": {"r": Vector3(-0.8, -1.0, -0.4), "l": Vector3(0.5, -1.0, -0.15)},
		"rig_offset": Vector3(0, 0.0, -0.05),
		"clips": {
			# roll the gun over and thumb shells into the tube, then rack the pump
			"reload": {"len": 2.4, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.3, Vector3(-0.03, 0.03, 0.02), Vector3(6, -4, -30)],
				[1.7, Vector3(-0.03, 0.032, 0.02), Vector3(7, -4, -32)],
				[2.0, Vector3(-0.01, 0.01, 0.03), Vector3(2, 0, -8)],
				[2.4, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.45, "shell"], [0.8, "shell"], [1.15, "shell"], [1.5, "shell"], [1.9, "pump"], [2.05, "reloaded"]]},
		},
	}
	# ---------------------------------------------------------------- revolver (one hand)
	# Item space: trigger at the origin, bore along -Z (y 0.038), sight line y 0.058.
	_cache[&"revolver"] = {
		"pose": gun_pose(Vector3(0.12, -0.13, -0.33), Vector3(-0.03, 0.02, -1), Vector3(-0.05, 1, 0)),
		"ads": gun_pose(Vector3(0.0, -0.058, -0.37), Vector3(0, 0, -1), Vector3.UP),
		"sprint": [Vector3(-0.02, -0.08, 0.06), Vector3(-30, 10, 10)],
		"grips": {"r": grip(Vector3(0, -0.05, 0.032), Vector3(0, 0.96, -0.29), Vector3(-1, 0, 0), 0.016)},
		"anchor": "r",
		"curls": {"r": [0.7, 0.32, 1.0, 1.0, 1.0]},
		"poles": {"r": Vector3(-0.8, -1.0, -0.4)},
		"rig_offset": Vector3(0, 0.0, -0.05),
		"clips": {
			"reload": {"len": 2.2, "keys": [
				[0.0, Vector3.ZERO, Vector3.ZERO],
				[0.3, Vector3(-0.06, 0.04, 0.05), Vector3(12, 4, -42)],
				[1.7, Vector3(-0.06, 0.042, 0.05), Vector3(13, 4, -44)],
				[2.0, Vector3(-0.02, 0.01, 0.01), Vector3(3, 1, -10)],
				[2.2, Vector3.ZERO, Vector3.ZERO]],
				"events": [[0.35, "cylinder"], [1.8, "cylinder"], [1.95, "reloaded"]]},
		},
	}
	# ---------------------------------------------------------------- bow (held in the left hand)
	# Item space: grip at the origin, limbs along Y, the bow faces -Z, string at z +0.15 when at rest.
	_cache[&"bow"] = {
		"pose": gun_pose(Vector3(-0.115, -0.085, -0.46), Vector3(0.12, 0.02, -1), Vector3(0.18, 1, 0)),
		"drawn": gun_pose(Vector3(0.104, -0.156, -0.52), Vector3(-0.155, 0.17, -0.97), Vector3(0.3, 1, 0)),
		"sprint": [Vector3(0.02, -0.12, 0.06), Vector3(-25, -10, -30)],
		"grips": {"l": grip(Vector3(0, -0.012, 0.004), Vector3.UP, Vector3(1, 0, 0.25), 0.02)},
		"anchor": "l",
		"curls": {"l": [0.7, 0.85, 0.9, 0.95, 1.0], "r": [0.85, 0.55, 0.58, 0.62, 0.95]},
		"poles": {"l": Vector3(0.9, -0.6, -0.4), "r": Vector3(-0.6, -0.4, -1.0)},
		"rig_offset": Vector3(0, 0.0, -0.06),
		"draw_len": 0.14,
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
