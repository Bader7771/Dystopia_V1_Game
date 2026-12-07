class_name UalLibrary
extends RefCounted
## Quaternius "Universal Animation Library" (CC0, assets/animations/ual) played on our MakeHuman / UE-style
## skeletons (survivor and hazmat soldier) by runtime retargeting.
##
## Clips are sampled on the library's own (Rigify DEF-*) skeleton, never in the scene tree. Every source bone gives
## a model-space rotation delta D = global_pose * global_rest^-1. Both skeletons share the same model space (+Y up,
## +Z forward, +X = character's left), so a target bone's global orientation is  D * C * target_global_rest,  where
## C turns the target bone's rest direction onto the source bone's rest direction (library T-pose vs our A-pose).
## Local poses are then derived down the target hierarchy; unmapped target bones (twist / metacarpal / extra spine
## bones) keep their rest relative to their parent.
##
## Model-space edits (lean, look pitch, leg yaw) act on a Pose before it is applied: rotate_subtree() premultiplies
## a rotation onto a bone and everything below it (it turns that part of the body about the bone's joint).

const PATH := "res://assets/animations/ual/AnimationLibrary_Godot_Standard.glb"
const LOOPS := [&"Idle", &"Walk", &"Jog_Fwd", &"Sprint", &"Crouch_Idle", &"Crouch_Fwd", &"Jump", &"Pistol_Idle",
	&"Sword_Idle", &"Idle_Torch", &"Swim_Idle", &"Swim_Fwd", &"Sitting_Idle", &"Push"]

## source bone -> target bone candidates (first one the target skeleton has wins)
const MAP := {
	"DEF-hips": ["pelvis"], "DEF-spine.001": ["spine_01"], "DEF-spine.002": ["spine_02"],
	"DEF-spine.003": ["spine_03"], "DEF-neck": ["neck_01"], "DEF-head": ["head"],
	"DEF-shoulder.L": ["clavicle_l"], "DEF-upper_arm.L": ["upperarm_l"], "DEF-forearm.L": ["lowerarm_l"], "DEF-hand.L": ["hand_l"],
	"DEF-shoulder.R": ["clavicle_r"], "DEF-upper_arm.R": ["upperarm_r"], "DEF-forearm.R": ["lowerarm_r"], "DEF-hand.R": ["hand_r"],
	"DEF-thigh.L": ["thigh_l"], "DEF-shin.L": ["calf_l"], "DEF-foot.L": ["foot_l"], "DEF-toe.L": ["ball_l"],
	"DEF-thigh.R": ["thigh_r"], "DEF-shin.R": ["calf_r"], "DEF-foot.R": ["foot_r"], "DEF-toe.R": ["ball_r"],
}
const FINGER_MAP := {"f_index": "index", "f_middle": "middle", "f_ring": "ring", "f_pinky": "pinky", "thumb": "thumb"}


class Pose:
	extends RefCounted
	var rot: Array[Quaternion] = []     ## model-space delta per source bone
	var hips := Vector3.ZERO            ## hips displacement from rest (source metres, model space)

	func duplicate_pose() -> Pose:
		var p := Pose.new()
		p.rot = rot.duplicate()
		p.hips = hips
		return p

	## Premultiply `q` (model space) onto bone `name` and every bone below it.
	func rotate_subtree(name: String, q: Quaternion) -> void:
		for i in UalLibrary.subtree(name):
			rot[i] = q * rot[i]

	## Blend `other` into this pose with weight w (0 keeps this pose).
	func blend(other: Pose, w: float) -> void:
		if w <= 0.0:
			return
		if w >= 1.0:
			rot = other.rot.duplicate()
			hips = other.hips
			return
		for i in rot.size():
			rot[i] = rot[i].slerp(other.rot[i], w)
		hips = hips.lerp(other.hips, w)


static var _loaded := false
static var names: PackedStringArray = []
static var _parent: PackedInt32Array = []
static var _rest_local: Array[Quaternion] = []
static var _rest_pos_local: Array[Vector3] = []
static var _rest_global: Array[Quaternion] = []
static var _rest_gpos: Array[Vector3] = []
static var _clips := {}        # name -> {anim, rot: PackedInt32Array, pos: PackedInt32Array, length, speed, offset}
static var _subtrees := {}
static var _hips := -1
static var leg_length := 1.0   ## hip joint -> ankle height of the library mannequin


static func load_library() -> void:
	if _loaded:
		return
	_loaded = true
	var root := (load(PATH) as PackedScene).instantiate()
	var skel := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := root.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for i in skel.get_bone_count():
		names.append(skel.get_bone_name(i))
		_parent.append(skel.get_bone_parent(i))
		var rest := skel.get_bone_rest(i)
		_rest_local.append(rest.basis.get_rotation_quaternion())
		_rest_pos_local.append(rest.origin)
		var g := skel.get_bone_global_rest(i)
		_rest_global.append(g.basis.get_rotation_quaternion())
		_rest_gpos.append(g.origin)
	_hips = names.find("DEF-hips")
	leg_length = _rest_gpos[names.find("DEF-thigh.L")].y - _rest_gpos[names.find("DEF-foot.L")].y
	for clip_name in player.get_animation_list():
		var anim := player.get_animation(clip_name)
		var rot := PackedInt32Array()
		var pos := PackedInt32Array()
		rot.resize(names.size())
		pos.resize(names.size())
		rot.fill(-1)
		pos.fill(-1)
		for t in anim.get_track_count():
			var bone := names.find(anim.track_get_path(t).get_concatenated_subnames())
			if bone < 0:
				continue
			if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				rot[bone] = t
			elif anim.track_get_type(t) == Animation.TYPE_POSITION_3D:
				pos[bone] = t
		_clips[StringName(clip_name)] = {"anim": anim, "rot": rot, "pos": pos, "length": anim.length,
			"loop": StringName(clip_name) in LOOPS}
	for c in _clips:
		if c in [&"Walk", &"Jog_Fwd", &"Sprint", &"Crouch_Fwd"]:
			_measure_gait(c)
	root.free()


## The child that defines a bone's direction (-1 for end bones).
static func main_child(s: int, to_target: Dictionary) -> int:
	var best := -1
	var best_rank := 99
	for c in names.size():
		if _parent[c] != s or not to_target.has(names[c]):
			continue
		var nm := names[c]
		var rank := 0
		if nm.contains("thigh") or nm.contains("shoulder"):
			rank = 3
		elif nm.contains("thumb") or nm.contains("f_index") or nm.contains("f_ring") or nm.contains("f_pinky"):
			rank = 2
		if rank < best_rank:
			best_rank = rank
			best = c
	return best


static func has_clip(clip: StringName) -> bool:
	load_library()
	return _clips.has(clip)


static func clip_length(clip: StringName) -> float:
	load_library()
	return _clips[clip].length


## Ground speed of a locomotion loop (m/s on the library mannequin) measured from the planted foot.
static func clip_speed(clip: StringName) -> float:
	load_library()
	return _clips[clip].get("speed", 0.0)


## Normalised time at which the left foot is furthest forward (so blended gaits stay in step).
static func clip_offset(clip: StringName) -> float:
	load_library()
	return _clips[clip].get("offset", 0.0)


static func subtree(name: String) -> PackedInt32Array:
	if not _subtrees.has(name):
		var root := names.find(name)
		var out := PackedInt32Array()
		for i in names.size():
			var j := i
			while j >= 0 and j != root:
				j = _parent[j]
			if j == root and root >= 0:
				out.append(i)
		_subtrees[name] = out
	return _subtrees[name]


## Sample `clip` at `time` seconds (wrapped for loops, clamped otherwise).
static func sample(clip: StringName, time: float) -> Pose:
	load_library()
	var c: Dictionary = _clips[clip]
	var anim: Animation = c.anim
	var t := fposmod(time, c.length) if c.loop else clampf(time, 0.0, c.length)
	var rot_tracks: PackedInt32Array = c.rot
	var pos_tracks: PackedInt32Array = c.pos
	var pose := Pose.new()
	var n := names.size()
	pose.rot.resize(n)
	var glob: Array[Quaternion] = []
	glob.resize(n)
	var gpos_hips := Vector3.ZERO
	for i in n:
		var local := _rest_local[i] if rot_tracks[i] < 0 else anim.rotation_track_interpolate(rot_tracks[i], t)
		var p := _parent[i]
		glob[i] = local if p < 0 else glob[p] * local
		pose.rot[i] = glob[i] * _rest_global[i].inverse()
		if i == _hips:
			var lp := _rest_pos_local[i] if pos_tracks[i] < 0 else anim.position_track_interpolate(pos_tracks[i], t)
			var root_pos := Vector3.ZERO
			if p >= 0:
				root_pos = _rest_gpos[p] if pos_tracks[p] < 0 else anim.position_track_interpolate(pos_tracks[p], t)
				gpos_hips = root_pos + glob[p] * lp
			else:
				gpos_hips = lp
	pose.hips = gpos_hips - _rest_gpos[_hips]
	return pose


## Global positions of every source bone for a pose (analysis only).
static func _positions(pose: Pose) -> Array[Vector3]:
	var out: Array[Vector3] = []
	out.resize(names.size())
	for i in names.size():
		var p := _parent[i]
		if p < 0:
			out[i] = _rest_gpos[i]
		else:
			var gp := pose.rot[p] * _rest_global[p]
			out[i] = out[p] + gp * _rest_pos_local[i]
		if i == _hips:
			out[i] = _rest_gpos[i] + pose.hips
	return out


static func _measure_gait(clip: StringName) -> void:
	var c: Dictionary = _clips[clip]
	var foot := names.find("DEF-foot.L")
	var steps := 64
	var ys := PackedFloat32Array()
	var zs := PackedFloat32Array()
	for k in steps:
		var pts := _positions(sample(clip, c.length * k / steps))
		ys.append(pts[foot].y)
		zs.append(pts[foot].z)
	var lowest := ys[0]
	var front := 0
	for k in steps:
		lowest = minf(lowest, ys[k])
		if zs[k] > zs[front]:
			front = k
	var travel := 0.0
	var time := 0.0
	var dt: float = c.length / steps
	for k in steps:
		var k2 := (k + 1) % steps
		if ys[k] < lowest + 0.025 and ys[k2] < lowest + 0.025 and zs[k2] < zs[k]:
			travel += zs[k] - zs[k2]
			time += dt
	c["speed"] = travel / time if time > 0.0 else 1.0
	c["offset"] = float(front) / steps


# ================================================================ per skeleton

class Retarget:
	extends RefCounted
	var skel: Skeleton3D
	var order: PackedInt32Array = []      # target bones, parents first
	var src: PackedInt32Array = []        # target bone -> source bone (-1 unmapped)
	var parent: PackedInt32Array = []
	var corr: Array[Quaternion] = []      # C * target_global_rest
	var rest_local: Array[Quaternion] = []
	var pelvis := -1
	var pelvis_rest := Vector3.ZERO
	var pelvis_parent_inv := Basis.IDENTITY
	var scale := 1.0                      ## target leg length / library leg length
	var global_rot: Array[Quaternion] = []   ## last applied global rotations (skeleton space)
	var followers := []                   ## [helper bone, bone it copies] (UE-style ik_* helpers some meshes are skinned to)

	func setup(p_skel: Skeleton3D) -> void:
		UalLibrary.load_library()
		skel = p_skel
		var n := skel.get_bone_count()
		src.resize(n)
		src.fill(-1)
		parent.resize(n)
		corr.resize(n)
		rest_local.resize(n)
		global_rot.resize(n)
		var to_target := {}
		for s in UalLibrary.MAP:
			for cand in UalLibrary.MAP[s]:
				if skel.find_bone(cand) >= 0:
					to_target[s] = cand
					break
		for s_name in UalLibrary.names:
			for key in UalLibrary.FINGER_MAP:
				# DEF-f_index.01.L -> index_01_l
				if s_name.begins_with("DEF-" + key + "."):
					var parts := s_name.substr(4).split(".")
					var t_name := "%s_%s_%s" % [UalLibrary.FINGER_MAP[key], parts[1], parts[2].to_lower()]
					if skel.find_bone(t_name) >= 0:
						to_target[s_name] = t_name
		var t_to_s := {}
		for s in to_target:
			t_to_s[skel.find_bone(to_target[s])] = UalLibrary.names.find(s)
		for i in n:
			parent[i] = skel.get_bone_parent(i)
			rest_local[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
			src[i] = t_to_s.get(i, -1)
		# parents-first order
		var depth := {}
		for i in n:
			var d := 0
			var j := parent[i]
			while j >= 0:
				d += 1
				j = parent[j]
			depth[i] = d
		var idx := range(n)
		idx.sort_custom(func(a, b): return depth[a] < depth[b])
		order = PackedInt32Array(idx)
		# rest direction correction: aim each mapped bone along the same limb segment in both skeletons
		# (to the head of its main mapped child: spine over legs / shoulders, middle finger over the others)
		# End bones (head, toes, finger tips) have no segment to measure (and bone axes differ between rigs: +Y in
		# MakeHuman, +X in the UE-style soldier rig): they reuse the correction of their nearest mapped ancestor.
		var arc := {}
		for i in order:
			var g := skel.get_bone_global_rest(i)
			corr[i] = g.basis.get_rotation_quaternion()
			if src[i] < 0:
				continue
			var s := src[i]
			var child := UalLibrary.main_child(s, to_target)
			var q := Quaternion.IDENTITY
			if child >= 0:
				var s_dir := UalLibrary._rest_gpos[child] - UalLibrary._rest_gpos[s]
				var t_dir := skel.get_bone_global_rest(skel.find_bone(to_target[UalLibrary.names[child]])).origin - g.origin
				q = Quaternion(t_dir.normalized(), s_dir.normalized())
			else:
				# source rest relative to its parent vs target rest relative to its parent
				var j := parent[i]
				while j >= 0 and not arc.has(j):
					j = parent[j]
				q = arc.get(j, Quaternion.IDENTITY)
			arc[i] = q
			corr[i] = q * corr[i]
		for pair in [["ik_hand_r", "hand_r"], ["ik_hand_gun", "hand_r"], ["ik_hand_l", "hand_l"],
				["ik_foot_l", "foot_l"], ["ik_foot_r", "foot_r"]]:
			var a := skel.find_bone(pair[0])
			var b := skel.find_bone(pair[1])
			if a >= 0 and b >= 0:
				followers.append([a, b, skel.get_bone_global_rest(b).affine_inverse() * skel.get_bone_global_rest(a)])
		pelvis = skel.find_bone("pelvis")
		pelvis_rest = skel.get_bone_rest(pelvis).origin
		var pp := skel.get_bone_parent(pelvis)
		if pp >= 0:
			pelvis_parent_inv = skel.get_bone_global_rest(pp).basis.inverse()
		var thigh := skel.get_bone_global_rest(skel.find_bone("thigh_l")).origin
		var foot := skel.get_bone_global_rest(skel.find_bone("foot_l")).origin
		scale = (thigh.y - foot.y) / UalLibrary.leg_length

	## Write `pose` onto the skeleton. `mask` (optional): only bones whose target name passes are written.
	func apply(pose: Pose, hips_weight := 1.0) -> void:
		for i in order:
			var p := parent[i]
			var parent_g := global_rot[p] if p >= 0 else Quaternion.IDENTITY
			var g: Quaternion
			if src[i] >= 0:
				g = pose.rot[src[i]] * corr[i]
			else:
				g = parent_g * rest_local[i]
			global_rot[i] = g
			skel.set_bone_pose_rotation(i, (parent_g.inverse() * g).normalized())
		if pelvis >= 0:
			skel.set_bone_pose_position(pelvis, pelvis_rest + pelvis_parent_inv * (pose.hips * scale * hips_weight))
		sync_followers()

	## Move the ik_* helper bones onto the hands / feet they belong to (call again after IK changes the arms).
	## Without this, vertices skinned to them stay at the rest pose and stretch into a long thin spike.
	func sync_followers() -> void:
		for f in followers:
			var a: int = f[0]
			var target: Transform3D = skel.get_bone_global_pose(f[1]) * (f[2] as Transform3D)
			var p := skel.get_bone_parent(a)
			var parent_xf := skel.get_bone_global_pose(p) if p >= 0 else Transform3D.IDENTITY
			var local := parent_xf.affine_inverse() * target
			skel.set_bone_pose_position(a, local.origin)
			skel.set_bone_pose_rotation(a, local.basis.get_rotation_quaternion())
