extends CanvasLayer
## Root of the in-game UI: builds the HUD and the inventory screen and reacts to game-state changes.

var hud: HUD
var inventory_ui: InventoryUI
var map_ui: MapUI


func _ready() -> void:
	var player := get_parent().get_node("Player")
	var interaction: PlayerInteraction = player.get_node("Interaction")
	var stats: PlayerStats = player.get_node("Stats")
	await get_tree().process_frame  # let the player create its inventory first
	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(stats, interaction)
	inventory_ui = InventoryUI.new()
	add_child(inventory_ui)
	inventory_ui.setup(interaction)
	map_ui = MapUI.new()
	add_child(map_ui)
	map_ui.setup(get_parent().get_node("World"))
	for b in inventory_ui.find_children("*", "Button", true, false):
		(b as Button).focus_mode = Control.FOCUS_NONE
	var loading := get_node_or_null("Loading")
	if loading:
		move_child(loading, get_child_count() - 1)
		var lbl: Label = loading.get_node("Label")
		lbl.add_theme_font_override("font", UIStyle.title_font())
		lbl.add_theme_font_size_override("font_size", 28)
		lbl.add_theme_color_override("font_color", UIStyle.TEXT_DIM)
	Game.state_changed.connect(_on_state)


func _on_state(s: int) -> void:
	if s == Game.State.INVENTORY:
		inventory_ui.open()
	else:
		inventory_ui.close()
	if s == Game.State.MAP:
		map_ui.open()
	elif s == Game.State.RESPAWN:
		map_ui.open_respawn()
	else:
		map_ui.close()
