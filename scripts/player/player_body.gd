class_name PlayerBody
extends Node3D
## The player's human body, built from one rigged model used two ways (like classic survival games, the first-person
## view shows only arms and hands; the full body is still simulated so the player casts a real human shadow):
##   ShadowBody - full body, shadows only, walking / running / jumping / crouching procedurally (CharacterAnimator)
##   ViewModel  - arms only, attached to the camera, holding tools and weapons (Viewmodel + ArmRig + HoldProfiles)

const MODEL := "res://assets/models/character/survivor.glb"

var animator := CharacterAnimator.new()     ## gait phase for camera / viewmodel bob, wake-up posing
var retarget := UalLibrary.Retarget.new()   ## Universal Animation Library clips on the survivor skeleton
var locomotion: UalLocomotion
var shadow_root: Node3D
var view_arms: Node3D
var viewmodel: Viewmodel
var cinematic := false
var shadow_skel: Skeleton3D
var _previous_yaw := 0.0
var _yaw_lag := 0.0
var _reach_time := 0.0
var _world_rig := ArmRig.new()
var _head_bone := -1
var _world_item: Node3D
var _world_moving_parts: Dictionary[String, Node3D] = {}
var _world_item_id: StringName = &""
var _world_item_pose := Transform3D.IDENTITY
var _world_smoking := SmokingPose.new()
var held_root: Node3D       ## the first-person item (child of the viewmodel)
var dying := false          ## death clip playing / lying dead: the full body is shown, its outfit is frozen
var _death_t := 0.0
var _pending_outfit = null

@onready var player: PlayerController = get_parent()


func _ready() -> void:
	var scene: PackedScene = load(MODEL)
	shadow_root = _spawn(scene, "ShadowBody", self)
	shadow_skel = _find_skeleton(shadow_root)
	Outfit.prepare(shadow_root, 0, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)

	var cam: Camera3D = get_parent().get_node("Head/Camera")
	viewmodel = Viewmodel.new()
	cam.add_child(viewmodel)
	viewmodel.setup(player)
	view_arms = viewmodel.arms
	held_root = viewmodel.item_root
	animator.setup(shadow_skel)
	retarget.setup(shadow_skel)
	locomotion = UalLocomotion.new(retarget.scale)
	_world_rig.setup(shadow_skel)
	_head_bone = shadow_skel.find_bone("head")
	_previous_yaw = player.rotation.y
	player.landed.connect(animator.land)


func _spawn(scene: PackedScene, nm: String, parent: Node) -> Node3D:
	var n := scene.instantiate() as Node3D
	n.name = nm
	parent.add_child(n)
	n.rotation.y = PI  # model faces +Z; Godot forward is -Z
	return n


func _find_skeleton(n: Node) -> Skeleton3D:
	return find_skeleton(n)


static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := find_skeleton(c)
		if s:
			return s
	return null


## Show the worn clothing on the world body and the first-person arms.
func apply_outfit(worn: Array) -> void:
	if dying:
		_pending_outfit = worn     # the dead body keeps what it wore; applied on respawn
		return
	Outfit.apply(shadow_root, worn)
	Outfit.apply(view_arms, worn)


## Cinematic mode (wake-up): the full body is rendered (not just its shadow), posed from outside,
## and the first-person arms are hidden.
func set_cinematic(on: bool) -> void:
	cinematic = on
	if _world_item:
		_world_item.visible = not on
	viewmodel.visible = not on
	Outfit.set_shadow(shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	if not on:
		Outfit.set_clip(shadow_root, 0)
		shadow_root.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		animator.hold_blend = 0.0


func set_held_item(id: StringName) -> void:
	viewmodel.set_item(id)


func is_holding() -> bool:
	return viewmodel.wanted_id != &""


## The item selected in the hands (the viewmodel may still be switching to it).
func held_item() -> StringName:
	return viewmodel.wanted_id


func add_look_sway(rel: Vector2) -> void:
	viewmodel.add_look_sway(rel)


## Brief weight shift when using something at knee height or below.
func reach_down() -> void:
	if player.is_on_floor() and player.head.pitch < -0.45:
		_reach_time = 0.48


## Death: the full body is rendered and plays the library death clip (falls backwards), arms / held item hidden.
func play_death() -> void:
	dying = true
	_death_t = 0.0
	_world_smoking.clear()
	viewmodel.smoking_visual.clear()
	set_cinematic(true)
	if _world_item:
		_world_item.visible = false
	get_tree().create_timer(UalLibrary.clip_length(&"Death01") * 0.6, false).timeout.connect(
		func(): if dying: Sfx.play_at("body_fall", global_position, 0.0, 0.05))


func stop_death() -> void:
	dying = false
	set_cinematic(false)
	if _pending_outfit != null:
		var worn: Array = _pending_outfit
		_pending_outfit = null
		apply_outfit(worn)


func _process(delta: float) -> void:
	if dying:
		_death_t += delta
		retarget.apply(UalLibrary.sample(&"Death01", minf(_death_t, UalLibrary.clip_length(&"Death01") - 0.001)))
		return
	if cinematic:
		_previous_yaw = player.rotation.y
		return
	var yaw_change := angle_difference(_previous_yaw, player.rotation.y)
	_previous_yaw = player.rotation.y
	_yaw_lag = clampf(_yaw_lag - yaw_change, -0.46, 0.46) * exp(-delta * 10.0)
	shadow_root.rotation.y = PI + _yaw_lag
	var grounded := player.is_on_floor()
	var inv := shadow_root.global_basis.inverse()
	var velocity := player.get_real_velocity()
	var motion := inv * Vector3(velocity.x, 0.0, velocity.z)
	var floor_up := inv * player.get_floor_normal() if grounded else Vector3.UP
	var yaw_rate := yaw_change / maxf(delta, 0.001)
	var height := (player.collider.shape as CapsuleShape3D).height
	var crouch := inverse_lerp(player.stand_height, player.crouch_height, height)
	_reach_time = move_toward(_reach_time, 0.0, delta)
	var reach := sin(_reach_time / 0.48 * PI)
	animator.swing = viewmodel.attack_progress
	animator.update_player(delta, motion, velocity.y, grounded, floor_up, crouch, player.head.pitch,
		yaw_rate, viewmodel.item_id, reach, viewmodel.body_weapon_motion())
	var pose := locomotion.update(delta, motion, grounded, crouch)
	UalLocomotion.look_pitch(pose, player.head.pitch * 0.75)
	if reach > 0.0:
		pose.rotate_subtree("DEF-spine.001", Quaternion(Vector3.RIGHT, reach * 0.35))
	retarget.apply(pose)
	_pose_world_item(delta)


func _pose_world_item(delta: float) -> void:
	if _world_item_id != viewmodel.item_id:
		if _world_item:
			_world_item.queue_free()
			_world_item = null
			_world_moving_parts.clear()
		_world_item_id = viewmodel.item_id
		if viewmodel.item:
			_world_item = Viewmodel.held_scene(_world_item_id).instantiate() as Node3D
			shadow_skel.add_child(_world_item)
			for part_name in ["BreakAction", "Magazine", "Bolt"]:
				var part := _world_item.find_child(part_name, true, false) as Node3D
				if part:
					_world_moving_parts[part_name] = part
			Outfit.set_shadow(_world_item, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
			_world_item_pose = (shadow_skel.global_transform.affine_inverse() * viewmodel.item_root.global_transform).orthonormalized()
	if _world_item == null:
		_world_smoking.clear()
		return   # empty hands: the library clip animates the arms and fingers
	var to_skel := shadow_skel.global_transform.affine_inverse()
	var camera_to_skel := to_skel * viewmodel.global_transform
	var profile := viewmodel.profile
	var target := to_skel * viewmodel.item_root.global_transform
	var smoking := viewmodel.smoking
	if smoking and SmokingPose.active(viewmodel.item_id, smoking):
		var skull := player.head.global_position - Vector3.UP * 0.1
		if _head_bone >= 0:
			skull = shadow_skel.to_global(shadow_skel.get_bone_global_pose(_head_bone).origin)
		var view_basis := shadow_root.global_basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, player.head.pitch * 0.72)
		var view := to_skel * Transform3D(view_basis, skull + view_basis * Vector3(0, 0.109, -0.029))
		camera_to_skel = view
		var pose := SmokingPose.primary(viewmodel.item_id, smoking)
		if viewmodel.item_id == SmokingSession.CIGARETTE:
			var mouth := HoldProfiles.tool_pose(Vector3(0.042, -0.144, -0.121), Vector3(0.44, -0.08, -0.895), Vector3.UP)
			pose = pose.interpolate_with(mouth, SmokingPose.mouth_weight(smoking))
		target = view * pose
	elif profile.has("world_carry"):
		var action := sin(PI * viewmodel.attack_progress)
		var pitch := player.head.pitch * lerpf(0.30, 0.85, action)
		var tool_pivot := Transform3D(player.global_basis * Basis(Vector3.RIGHT, pitch), viewmodel.global_position)
		var carry := viewmodel.global_transform.affine_inverse() * viewmodel.item_root.global_transform
		carry.origin += (profile.world_carry as Vector3) * (1.0 - action * 0.7)
		carry.basis = Basis(Vector3.BACK, -0.20 * (1.0 - action)) * carry.basis
		target = to_skel * tool_pivot * carry
	_world_item_pose = _world_item_pose.interpolate_with(target.orthonormalized(), 1.0 - exp(-delta * 30.0))
	var main: String = profile.anchor
	var support := "l" if main == "r" else "r"
	var grip := viewmodel.grip_socket(main)
	_world_rig.solve_arm(main, _world_item_pose * grip, profile.poles[main], 0.55, true)
	var item_frame := _world_rig.palm_xf(main) * grip.affine_inverse()
	_world_item.transform = viewmodel.model_frame(item_frame)
	for part_name in _world_moving_parts:
		var animated: Node3D = viewmodel.parts.get(part_name)
		if animated:
			var part := _world_moving_parts[part_name]
			part.transform = animated.transform
			part.visible = animated.visible
	var other = viewmodel.support_target(support, item_frame, camera_to_skel)
	if other != null:
		_world_rig.solve_arm(support, other, profile.poles.get(support, Vector3.DOWN), 0.55, true)
		_world_rig.curl(support, viewmodel.support_curl(support), viewmodel.hand_style(support), 0.0, viewmodel.hand_adjustments(support))
	_world_rig.curl(main, profile.curls[main], viewmodel.hand_style(main), 0.0, viewmodel.hand_adjustments(main))
	if smoking:
		_world_smoking.update(shadow_skel, smoking, _world_item_id, _world_item, _world_rig, shadow_skel, viewmodel, false)
