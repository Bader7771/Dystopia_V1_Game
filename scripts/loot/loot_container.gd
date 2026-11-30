class_name LootContainer
extends StaticBody3D
## An abandoned supply crate. Press E to open it: the lid swings up and its contents appear next to the
## player's inventory, where items can be dragged, double-clicked or taken all at once.
## Holds its loot in a regular Inventory (no separate item logic).

const MODEL := preload("res://assets/models/survival/loot_crate.glb")
const SIZE := 8

var inventory := Inventory.new(SIZE, false)
var display_name := "Supply Crate"
var location_kind := ""
var opened := false
var _lid: Node3D


func _ready() -> void:
	var m := MODEL.instantiate() as Node3D
	add_child(m)
	_lid = m.find_child("Lid", true, false) as Node3D
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visibility_range_end = 220.0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.96, 0.5, 0.6)
	cs.shape = box
	cs.position = Vector3(0, 0.25, 0)
	add_child(cs)
	add_to_group("loot")


func is_empty() -> bool:
	for s in inventory.slots:
		if s != null:
			return false
	return true


func interact_prompt() -> String:
	if opened and is_empty():
		return "Search %s  (empty)" % display_name
	return ("Search %s" if opened else "Open %s") % display_name


func interact(_who: PlayerInteraction) -> void:
	if not opened:
		opened = true
		Sfx.play_at("crate_open", global_position + Vector3(0, 0.4, 0), 0.0, 0.04)
		if _lid:
			var tw := create_tween()
			tw.tween_property(_lid, "rotation:x", -deg_to_rad(104.0), 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		Sfx.play("cloth", -6.0)
	Game.open_container(self)


func on_closed() -> void:
	pass
