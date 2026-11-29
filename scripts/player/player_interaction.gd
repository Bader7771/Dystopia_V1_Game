class_name PlayerInteraction
extends Node
## Owns the player's inventory and the active hotbar slot; shows the selected item in hand.

signal hotbar_changed(index: int)

var inventory := Inventory.new()
var active_slot := 0

@onready var player: PlayerController = get_parent()
@onready var body: PlayerBody = get_parent().get_node("Body")


func _ready() -> void:
	# starter kit for the MVP
	inventory.add_item(&"stone_hatchet", 1)
	inventory.add_item(&"stone_pickaxe", 1)
	inventory.add_item(&"torch", 1)
	inventory.add_item(&"wood", 650)
	inventory.add_item(&"stone", 420)
	inventory.add_item(&"metal", 85)
	inventory.add_item(&"cloth", 40)
	inventory.changed.connect(_refresh_held)
	select_slot(0)


func _unhandled_input(event: InputEvent) -> void:
	if not Game.is_playing():
		return
	for i in Inventory.HOTBAR_SIZE:
		if event.is_action_pressed("hotbar_%d" % (i + 1)):
			select_slot(i)
	if event.is_action_pressed("use"):
		body.play_swing()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			select_slot((active_slot + 1) % Inventory.HOTBAR_SIZE)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			select_slot((active_slot + Inventory.HOTBAR_SIZE - 1) % Inventory.HOTBAR_SIZE)


func select_slot(i: int) -> void:
	active_slot = i
	_refresh_held()
	hotbar_changed.emit(i)


func _refresh_held() -> void:
	var s = inventory.get_slot(active_slot)
	var id: StringName = &""
	if s != null:
		var d: ItemData = Items.get_item(s.id)
		if d.category != ItemData.Category.RESOURCE:
			id = s.id
	body.set_held_item(id)
