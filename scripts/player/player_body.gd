class_name PlayerBody
extends Node3D
## The player's human body, built from one rigged model used two ways (like classic survival games, the first-person
## view shows only arms and hands; the full body is still simulated so the player casts a real human shadow):
##   ShadowBody - full body, shadows only, walking / running / jumping / crouching procedurally
##   ViewArms   - arms only, attached to the camera as the first-person viewmodel holding tools
## Both are driven by CharacterAnimator.

const MODEL := "res://assets/models/character/survivor.glb"

const SWING_TIME := 0.42
const SWING_HIT_AT := 0.2  ## seconds into the swing when the tool head meets the target

@export var view_offset := Vector3(0.0, -1.66, 0.12)

var animator := CharacterAnimator.new()
var shadow_root: Node3D
var view_arms: Node3D
var cinematic := false
var shadow_skel: Skeleton3D
var view_skel: Skeleton3D
var held_root: Node3D
var _held_id: StringName = &""
var _held_node: Node3D
var _view_root: Node3D
var _sway := Vector2.ZERO

@onready var player: PlayerController = get_parent()


func _ready() -> void:
	var scene: PackedScene = load(MODEL)
	shadow_root = _spawn(scene, "ShadowBody", self)
	shadow_skel = _find_skeleton(shadow_root)
	Outfit.prepare(shadow_root, 0, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)

	var cam: Camera3D = get_parent().get_node("Head/Camera")
	_view_root = Node3D.new()
	_view_root.name = "ViewModel"
	cam.add_child(_view_root)
	view_arms = _spawn(scene, "ViewArms", _view_root)
	view_skel = _find_skeleton(view_arms)
	Outfit.prepare(view_arms, 2, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	view_arms.position = Vector3(-view_offset.x, view_offset.y, view_offset.z)

	animator.setup(shadow_skel)
	held_root = Node3D.new()
	held_root.name = "Held"
	view_skel.add_child(held_root)


func _spawn(scene: PackedScene, nm: String, parent: Node) -> Node3D:
	var n := scene.instantiate() as Node3D
	n.name = nm
	parent.add_child(n)
	n.rotation.y = PI  # model faces +Z; Godot forward is -Z
	return n


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s:
			return s
	return null


## Show the worn clothing on the world body and the first-person arms.
func apply_outfit(worn: Array) -> void:
	Outfit.apply(shadow_root, worn)
	Outfit.apply(view_arms, worn)


## Cinematic mode (wake-up): the full body is rendered (not just its shadow), posed from outside,
## and the first-person arms are hidden.
func set_cinematic(on: bool) -> void:
	cinematic = on
	_view_root.visible = not on
	Outfit.set_shadow(shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	if not on:
		Outfit.set_clip(shadow_root, 0)
		shadow_root.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		animator.hold_blend = 0.0


func set_held_item(id: StringName) -> void:
	if id == _held_id:
		return
	_held_id = id
	if _held_node:
		_held_node.queue_free()
		_held_node = null
	if id == &"":
		return
	var data: ItemData = Items.get_item(id)
	if data and data.held_model and data.is_holdable():
		_held_node = data.held_model.instantiate() as Node3D
		held_root.add_child(_held_node)
		for mi in _held_node.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if id == &"torch":
			var flame := preload("res://scripts/environment/campfire_fx.gd").new()
			flame.torch = true
			flame.position = Vector3(0, 0.43, 0)
			_held_node.add_child(flame)


func is_holding() -> bool:
	return _held_id != &""


func held_item() -> StringName:
	return _held_id


func can_swing() -> bool:
	return is_holding() and animator.swing <= 0.0 and animator.hold_blend > 0.6


## Starts a tool swing. Returns false if a swing is already running or nothing is held.
func play_swing() -> bool:
	if not can_swing():
		return false
	var tw := create_tween()
	tw.tween_property(animator, "swing", 1.0, SWING_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func(): animator.swing = 0.0)
	return true


func _update_held() -> void:
	held_root.visible = animator.hold_blend > 0.05
	# grip sits a little past the wrist along the forearm; handle up, head/blade forward, leaning inward
	var grip := animator.hand_target + animator.fore_dir * 0.075 + Vector3(0.0, -0.01, 0.0)
	var b := Basis.IDENTITY
	b = b.rotated(Vector3.UP, 1.3)
	b = b.rotated(Vector3.BACK, -0.38)
	b = b.rotated(Vector3.RIGHT, 0.3 + sin(animator.swing * PI) * 1.3)
	held_root.transform = Transform3D(b, grip)


func add_look_sway(rel: Vector2) -> void:
	_sway += rel * 0.00012


func _process(delta: float) -> void:
	if cinematic:
		return
	var v := player.velocity
	var local_v := player.global_transform.basis.inverse() * v
	var fwd := -1.0 if local_v.z > 0.3 else 1.0
	animator.update(delta, player.horizontal_speed(), fwd, player.is_on_floor(), player.is_crouching, is_holding(), player.head.pitch)
	CharacterAnimator.apply(shadow_skel, animator.body_pose)
	CharacterAnimator.apply(view_skel, animator.view_pose)
	_update_held()
	var drop := (player.stand_height - (player.collider.shape as CapsuleShape3D).height) * 0.9
	(shadow_skel.get_parent() as Node3D).position.y = -drop
	# viewmodel sway lags behind mouse movement
	_sway = _sway.lerp(Vector2.ZERO, delta * 8.0)
	_view_root.position = Vector3(-_sway.x, _sway.y, 0.0)
	_view_root.rotation = Vector3(_sway.y * 1.5, -_sway.x * 1.5, 0.0)
