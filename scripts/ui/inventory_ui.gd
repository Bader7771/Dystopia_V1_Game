class_name InventoryUI
extends Control
## Full inventory screen (TAB): character preview + equipment slots, backpack grid, belt (hotbar), item info,
## and the contents of an open loot crate. Drag & drop between any slots; double-click equips / unequips clothing,
## uses consumables, and moves items between the crate and the backpack.

const SLOT := 74

var inventory: Inventory
var interaction: PlayerInteraction
var _slots: Array[SlotUI] = []
var _info_icon: TextureRect
var _info_name: Label
var _info_cat: Label
var _info_qty: Label
var _info_desc: Label
var _info_empty: Label
var _preview: CharacterPreview
var _info_extra: Label
var _loot_col: VBoxContainer
var _loot_title: Label
var _loot_grid: GridContainer
var _loot_inv: Inventory
var _loot_slots: Array[SlotUI] = []


func setup(p_interaction: PlayerInteraction) -> void:
	interaction = p_interaction
	inventory = interaction.inventory
	name = "Inventory"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	# blurred, darkened game view behind the panel
	var blur := ColorRect.new()
	blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/ui_blur.gdshader")
	blur.material = sm
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(blur)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	var ps := UIStyle.box(UIStyle.PANEL, 6, Color(1, 1, 1, 0.07))
	ps.content_margin_left = 22; ps.content_margin_right = 22; ps.content_margin_top = 16; ps.content_margin_bottom = 22
	ps.shadow_color = Color(0, 0, 0, 0.5); ps.shadow_size = 24
	panel.add_theme_stylebox_override("panel", ps)
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	panel.add_child(root)

	# header
	var header := HBoxContainer.new()
	root.add_child(header)
	var title := UIStyle.label("INVENTORY", 30, UIStyle.TEXT, true)
	header.add_child(title)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)
	var close := Button.new()
	close.text = "TAB  CLOSE   ✕"
	close.add_theme_font_override("font", UIStyle.title_font())
	close.add_theme_font_size_override("font_size", 15)
	close.add_theme_color_override("font_color", UIStyle.TEXT_DIM)
	close.add_theme_color_override("font_hover_color", UIStyle.TEXT)
	close.add_theme_stylebox_override("normal", UIStyle.box(Color(1, 1, 1, 0.04), 3))
	close.add_theme_stylebox_override("hover", UIStyle.box(Color(UIStyle.ACCENT, 0.35), 3))
	close.add_theme_stylebox_override("pressed", UIStyle.box(Color(UIStyle.ACCENT, 0.5), 3))
	close.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	close.pressed.connect(func(): Game.set_state(Game.State.PLAYING))
	header.add_child(close)
	var rule := ColorRect.new(); rule.color = Color(UIStyle.ACCENT, 0.7); rule.custom_minimum_size = Vector2(0, 2)
	root.add_child(rule)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 22)
	root.add_child(cols)

	cols.add_child(_build_character_column())
	cols.add_child(_build_grid_column())
	cols.add_child(_build_info_column())
	cols.add_child(_build_loot_column())
	_show_info(-1)
	var equipment: EquipmentManager = interaction.get_parent().get_node_or_null("Equipment")
	if equipment:
		equipment.outfit_changed.connect(func(worn): _preview.set_outfit(worn))
		_preview.set_outfit.call_deferred(equipment.worn)


func _section(text: String) -> Label:
	var l := UIStyle.label(text, 15, UIStyle.TEXT_DIM, true)
	return l


func _build_character_column() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.add_child(_section("SURVIVOR"))
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIStyle.box(Color(0.12, 0.12, 0.11, 0.7), 4, Color(1, 1, 1, 0.05)))
	v.add_child(frame)
	_preview = CharacterPreview.new()
	_preview.custom_minimum_size = Vector2(250, 340)
	frame.add_child(_preview)
	var eq := GridContainer.new()
	eq.columns = 4
	eq.add_theme_constant_override("h_separation", 5)
	eq.add_theme_constant_override("v_separation", 5)
	v.add_child(eq)
	for k in Inventory.EQUIP_SIZE:
		var s := SlotUI.new(inventory, Inventory.EQUIP_START + k, 59)
		s.placeholder = ItemData.SLOT_NAMES[k]
		s.hovered.connect(_show_info)
		s.activated.connect(_on_activated)
		_slots.append(s)
		eq.add_child(s)
	return v


func _build_grid_column() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.add_child(_section("BACKPACK"))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for i in range(Inventory.HOTBAR_SIZE, inventory.storage_size):
		grid.add_child(_make_slot(i))
	var gap := Control.new(); gap.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap)
	v.add_child(_section("BELT"))
	var belt := HBoxContainer.new()
	belt.add_theme_constant_override("separation", 6)
	v.add_child(belt)
	for i in Inventory.HOTBAR_SIZE:
		var s := _make_slot(i)
		s.hotkey = str(i + 1)
		belt.add_child(s)
	return v


func _make_slot(i: int) -> SlotUI:
	var s := SlotUI.new(inventory, i, SLOT)
	s.hovered.connect(_show_info)
	s.activated.connect(_on_activated)
	_slots.append(s)
	return s


func _build_loot_column() -> Control:
	_loot_col = VBoxContainer.new()
	_loot_col.add_theme_constant_override("separation", 8)
	_loot_title = _section("SUPPLY CRATE")
	_loot_col.add_child(_loot_title)
	var frame := PanelContainer.new()
	var fs := UIStyle.box(Color(0.16, 0.13, 0.09, 0.55), 4, Color(UIStyle.ACCENT, 0.35))
	fs.content_margin_left = 10; fs.content_margin_right = 10; fs.content_margin_top = 10; fs.content_margin_bottom = 10
	frame.add_theme_stylebox_override("panel", fs)
	_loot_col.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	frame.add_child(v)
	_loot_grid = GridContainer.new()
	_loot_grid.columns = 3
	_loot_grid.add_theme_constant_override("h_separation", 6)
	_loot_grid.add_theme_constant_override("v_separation", 6)
	v.add_child(_loot_grid)
	var take := Button.new()
	take.text = "TAKE ALL"
	take.focus_mode = Control.FOCUS_NONE
	take.add_theme_font_override("font", UIStyle.title_font())
	take.add_theme_font_size_override("font_size", 16)
	take.add_theme_color_override("font_color", UIStyle.TEXT)
	take.add_theme_stylebox_override("normal", UIStyle.box(Color(UIStyle.ACCENT, 0.45), 3))
	take.add_theme_stylebox_override("hover", UIStyle.box(Color(UIStyle.ACCENT, 0.7), 3))
	take.add_theme_stylebox_override("pressed", UIStyle.box(Color(UIStyle.ACCENT, 0.85), 3))
	take.custom_minimum_size = Vector2(0, 36)
	take.pressed.connect(take_all)
	v.add_child(take)
	var hint := UIStyle.label("Double-click or drag items\ninto your backpack.", 14, UIStyle.TEXT_DIM)
	v.add_child(hint)
	_loot_col.visible = false
	return _loot_col


func _set_container(c: Node) -> void:
	for s in _loot_slots:
		s.queue_free()
	_loot_slots.clear()
	_loot_inv = null
	_loot_col.visible = c != null
	if c == null:
		return
	_loot_inv = c.inventory
	_loot_title.text = String(c.display_name).to_upper()
	for i in _loot_inv.size():
		var s := SlotUI.new(_loot_inv, i, SLOT)
		s.hovered.connect(func(_i): _show_loot_info(i))
		s.activated.connect(_on_activated)
		_loot_grid.add_child(s)
		_loot_slots.append(s)


## Move everything from the open crate into the player's inventory.
func take_all() -> void:
	if _loot_inv == null:
		return
	var any := false
	for i in _loot_inv.size():
		any = _take_loot(i) or any
	if any:
		Sfx.play("cloth", -4.0)


func _take_loot(i: int) -> bool:
	var s = _loot_inv.get_slot(i)
	if s == null:
		return false
	var got := interaction.give(s.id, s.qty)
	if got > 0:
		_loot_inv.take_from(i, got)
	return got > 0


func _on_activated(slot: SlotUI) -> void:
	var inv := slot.inventory
	var i := slot.index
	var s = inv.get_slot(i)
	if s == null:
		return
	if inv == _loot_inv:
		if _take_loot(i):
			Sfx.play("cloth", -6.0)
		return
	var d: ItemData = Items.get_item(s.id)
	if d.category == ItemData.Category.CLOTHING:
		inv.toggle_equip(i)
	elif d.category == ItemData.Category.CONSUMABLE:
		interaction.consume(i)
	elif _loot_inv and not inv.is_equip_slot(i):
		if _loot_inv.quick_add_from(inv, i):
			Sfx.play("cloth", -8.0)
	_show_info(i)


func _build_info_column() -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(250, 0)
	v.add_theme_constant_override("separation", 8)
	v.add_child(_section("ITEM"))
	var card := PanelContainer.new()
	var cs := UIStyle.box(Color(0.12, 0.12, 0.11, 0.7), 4, Color(1, 1, 1, 0.05))
	cs.content_margin_left = 16; cs.content_margin_right = 16; cs.content_margin_top = 14; cs.content_margin_bottom = 16
	card.add_theme_stylebox_override("panel", cs)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(card)
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 6)
	card.add_child(c)
	_info_icon = TextureRect.new()
	_info_icon.custom_minimum_size = Vector2(150, 150)
	_info_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_info_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	c.add_child(_info_icon)
	_info_name = UIStyle.label("", 24, UIStyle.TEXT, true)
	c.add_child(_info_name)
	_info_cat = UIStyle.label("", 14, UIStyle.ACCENT, true)
	c.add_child(_info_cat)
	_info_qty = UIStyle.label("", 15, UIStyle.TEXT_DIM)
	c.add_child(_info_qty)
	_info_desc = UIStyle.label("", 15, UIStyle.TEXT)
	_info_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_desc.custom_minimum_size = Vector2(218, 0)
	c.add_child(_info_desc)
	_info_extra = UIStyle.label("", 14, UIStyle.ACCENT)
	_info_extra.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_extra.custom_minimum_size = Vector2(218, 0)
	c.add_child(_info_extra)
	_info_empty = UIStyle.label("Hover over an item to see its details.\n\nDrag items to move them.\nRight-click a stack to split it.\nDouble-click clothing to wear it.", 15, UIStyle.TEXT_DIM)
	_info_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_empty.custom_minimum_size = Vector2(218, 0)
	c.add_child(_info_empty)
	return v


func _show_info(i: int) -> void:
	_describe(inventory.get_slot(i) if i >= 0 else null, i >= 0 and inventory.is_equip_slot(i))


func _show_loot_info(i: int) -> void:
	_describe(_loot_inv.get_slot(i) if _loot_inv else null, false, true)


func _describe(s, worn: bool, in_crate := false) -> void:
	var has: bool = s != null
	for n in [_info_icon, _info_name, _info_cat, _info_qty, _info_desc, _info_extra]:
		n.visible = has
	_info_empty.visible = not has
	if not has:
		return
	var d: ItemData = Items.get_item(s.id)
	_info_icon.texture = d.icon
	_info_name.text = d.display_name
	_info_cat.text = d.category_name().to_upper()
	if d.max_stack > 1:
		_info_qty.text = "Quantity: %d   ·   Stack: %d" % [s.qty, d.max_stack]
	elif d.category == ItemData.Category.CLOTHING:
		_info_qty.text = "Warmth +%d" % d.warmth
	else:
		_info_qty.text = "Hotbar slot: equip with 1-6"
	_info_desc.text = d.description
	if in_crate:
		_info_extra.text = "Double-click to take."
	elif d.category == ItemData.Category.CLOTHING:
		_info_extra.text = "Worn. Double-click to take off." if worn else "Double-click to wear."
	else:
		_info_extra.text = ""


func open() -> void:
	visible = true
	_preview.set_process(true)
	_set_container(Game.container)
	_show_info(-1)


func close() -> void:
	visible = false
	_preview.set_process(false)
	_set_container(null)


# -------- automated-test helpers
func debug_slot_count() -> int:
	return _slots.size()


func debug_loot_visible() -> bool:
	return _loot_col.visible and _loot_slots.size() > 0


func debug_activate(inv: Inventory, i: int) -> void:
	for s in _slots + _loot_slots:
		if s.inventory == inv and s.index == i:
			_on_activated(s)
			return


func debug_filled_count() -> int:
	var n := 0
	for i in inventory.size():
		if inventory.get_slot(i) != null:
			n += 1
	return n


func debug_hover_slot(i: int) -> void:
	_show_info(i)


## Live 3D preview of the survivor in its own small world.
class CharacterPreview extends SubViewportContainer:
	var _vp: SubViewport
	var _pivot: Node3D
	var _anim := CharacterAnimator.new()
	var _skel: Skeleton3D
	var _body: Node3D

	func _init() -> void:
		stretch = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		_vp = SubViewport.new()
		_vp.own_world_3d = true
		_vp.transparent_bg = true
		_vp.msaa_3d = Viewport.MSAA_4X
		add_child(_vp)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.57, 0.6)
		env.ambient_light_energy = 0.6
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		var we := WorldEnvironment.new(); we.environment = env
		_vp.add_child(we)
		var key := DirectionalLight3D.new()
		key.light_color = Color(1.0, 0.92, 0.82); key.light_energy = 1.6
		key.rotation_degrees = Vector3(-30, -35, 0)
		_vp.add_child(key)
		var rim := DirectionalLight3D.new()
		rim.light_color = Color(0.6, 0.75, 1.0); rim.light_energy = 1.2
		rim.rotation_degrees = Vector3(-15, 150, 0)
		_vp.add_child(rim)
		var cam := Camera3D.new()
		cam.fov = 30
		cam.position = Vector3(0, 1.0, 4.1)
		cam.rotation_degrees = Vector3(-2, 0, 0)
		_vp.add_child(cam)
		_pivot = Node3D.new()
		_vp.add_child(_pivot)
		_body = (load(PlayerBody.MODEL) as PackedScene).instantiate() as Node3D
		_pivot.add_child(_body)
		Outfit.prepare(_body, 0, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		_skel = _body.find_children("*", "Skeleton3D", true, false)[0]
		_anim.setup(_skel)
		set_process(false)

	func set_outfit(worn: Array) -> void:
		if _body:
			Outfit.apply(_body, worn)

	func _process(delta: float) -> void:
		_pivot.rotation.y += delta * 0.45
		_anim.update(delta, 0.0, 1.0, true, false, false, 0.0)
		CharacterAnimator.apply(_skel, _anim.body_pose)
