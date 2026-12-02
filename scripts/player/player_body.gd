class_name PlayerBody
extends Node3D
## The player's human body, built from one rigged model used two ways (like classic survival games, the first-person
## view shows only arms and hands; the full body is still simulated so the player casts a real human shadow):
##   ShadowBody - full body, shadows only, walking / running / jumping / crouching procedurally (CharacterAnimator)
##   ViewModel  - arms only, attached to the camera, holding tools and weapons (Viewmodel + ArmRig + HoldProfiles)

const MODEL := "res://assets/models/character/survivor.glb"

var animator := CharacterAnimator.new()
var shadow_root: Node3D
var view_arms: Node3D
var viewmodel: Viewmodel
var cinematic := false
var shadow_skel: Skeleton3D
var held_root: Node3D       ## the first-person item (child of the viewmodel)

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
	Outfit.apply(shadow_root, worn)
	Outfit.apply(view_arms, worn)


## Cinematic mode (wake-up): the full body is rendered (not just its shadow), posed from outside,
## and the first-person arms are hidden.
func set_cinematic(on: bool) -> void:
	cinematic = on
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


func _process(delta: float) -> void:
	if cinematic:
		return
	var v := player.velocity
	var local_v := player.global_transform.basis.inverse() * v
	var fwd := -1.0 if local_v.z > 0.3 else 1.0
	animator.swing = viewmodel.attack_progress   # the world body (shadow) swings along
	animator.update(delta, player.horizontal_speed(), fwd, player.is_on_floor(), player.is_crouching, is_holding(), player.head.pitch)
	CharacterAnimator.apply(shadow_skel, animator.body_pose)
	var drop := (player.stand_height - (player.collider.shape as CapsuleShape3D).height) * 0.9
	(shadow_skel.get_parent() as Node3D).position.y = -drop
