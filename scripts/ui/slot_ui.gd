class_name SlotUI
extends Control
## One inventory slot: icon, quantity, optional hotkey number; supports drag & drop and right-click split.

signal hovered(slot_index: int)
signal unhovered(slot_index: int)
signal activated(slot: SlotUI)   ## double-click
signal clicked(slot: SlotUI)     ## left press (selection)

var inventory: Inventory
var index := -1
var hotkey := ""
var selected := false
var placeholder := ""    # e.g. "HEAD" for empty equipment slots
var flat := false        ## inventory-screen look: square, muted, light selection outline
var _hover := false
var read_only := false
var remote_take: Callable


func _init(inv: Inventory = null, i: int = -1, size_px := 76) -> void:
	inventory = inv
	index = i
	custom_minimum_size = Vector2(size_px, size_px)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func(): _hover = true; hovered.emit(index); queue_redraw())
	mouse_exited.connect(func(): _hover = false; unhovered.emit(index); queue_redraw())


func _ready() -> void:
	if inventory:
		inventory.changed.connect(queue_redraw)


func get_slot():
	if inventory == null or index < 0:
		return null
	return inventory.get_slot(index)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := UIStyle.SLOT_HOVER if _hover else UIStyle.SLOT
	if flat:
		bg = UIStyle.INV_SLOT_HOVER if _hover else UIStyle.INV_SLOT
	draw_style_box(UIStyle.box(bg, 1 if flat else 3, Color(1, 1, 1, 0.07)), r)
	# inner bevel
	draw_rect(Rect2(2, 2, size.x - 4, 1), Color(1, 1, 1, 0.04))
	draw_rect(Rect2(2, size.y - 3, size.x - 4, 1), Color(0, 0, 0, 0.25))
	var s = get_slot()
	if s != null:
		var data: ItemData = Items.get_item(s.id)
		if data and data.icon:
			var pad := size.x * 0.1
			draw_texture_rect(data.icon, Rect2(pad, pad * 0.8, size.x - pad * 2, size.y - pad * 2), false)
		if data and data.max_stack > 1:
			var f := UIStyle.body_font()
			var txt := UIStyle.format_qty(s.qty)
			var fs := 15
			var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string_outline(f, Vector2(size.x - w - 5, size.y - 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.7))
			draw_string(f, Vector2(size.x - w - 5, size.y - 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UIStyle.TEXT)
		elif data and data.weapon and s.has("ammo"):
			var f := UIStyle.body_font()
			var txt := str(int(s.ammo))
			var fs := 13
			var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var col := UIStyle.TEXT if int(s.ammo) > 0 else UIStyle.HEALTH
			draw_string_outline(f, Vector2(size.x - w - 5, size.y - 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.7))
			draw_string(f, Vector2(size.x - w - 5, size.y - 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	elif placeholder != "":
		var f := UIStyle.title_font()
		var w := f.get_string_size(placeholder, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(f, Vector2((size.x - w) * 0.5, size.y * 0.5 + 5), placeholder, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.16))
	if hotkey != "":
		draw_string(UIStyle.title_font(), Vector2(6, 17), hotkey, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.45))
	if selected and flat:
		draw_style_box(UIStyle.box(Color(0, 0, 0, 0), 1, UIStyle.SELECT, 2), r)
	elif selected:
		draw_style_box(UIStyle.box(Color(0, 0, 0, 0), 3, UIStyle.ACCENT, 2), r)
		draw_rect(Rect2(6, size.y - 4, size.x - 12, 2), UIStyle.ACCENT)


func _get_drag_data(_at: Vector2):
	var s = get_slot()
	if s == null:
		return null
	var data: ItemData = Items.get_item(s.id)
	var prev := TextureRect.new()
	prev.texture = data.icon
	prev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	prev.size = Vector2(64, 64)
	prev.modulate = Color(1, 1, 1, 0.85)
	prev.position = -prev.size * 0.5
	var holder := Control.new()
	holder.add_child(prev)
	set_drag_preview(holder)
	return {"type": "inv_slot", "index": index, "inventory": inventory, "read_only": read_only}


func _can_drop_data(_at: Vector2, data) -> bool:
	if typeof(data) != TYPE_DICTIONARY or data.get("type") != "inv_slot" or inventory == null or index < 0:
		return false
	var src: Inventory = data.inventory
	var s = src.get_slot(data.index)
	if read_only or s == null or not inventory.accepts(index, s.id):
		return false
	if data.get("read_only", false):
		return remote_take.is_valid() and not inventory.is_equip_slot(index)
	return true


func _drop_data(_at: Vector2, data) -> void:
	if data.get("read_only", false):
		if remote_take.is_valid():
			remote_take.call(data.index)
		return
	if not read_only and inventory.transfer(data.inventory, data.index, index):
		Sfx.play("cloth", -10.0, 0.15)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and inventory and index >= 0:
		if not read_only:
			inventory.split(index)
		accept_event()
	elif event is InputEventMouseButton and event.pressed and event.double_click and event.button_index == MOUSE_BUTTON_LEFT and inventory and index >= 0:
		activated.emit(self)
		accept_event()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and inventory and index >= 0:
		clicked.emit(self)
