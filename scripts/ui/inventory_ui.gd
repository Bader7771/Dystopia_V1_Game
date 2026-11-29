class_name InventoryUI
extends Control
## Full inventory screen (TAB): character preview + equipment slots, backpack grid, belt (hotbar), item info.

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
	_show_info(-1)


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
	for nm in ["HEAD", "CHEST", "LEGS", "FEET"]:
		var s := SlotUI.new(null, -1, 59)
		s.placeholder = nm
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
	for i in range(Inventory.HOTBAR_SIZE, inventory.size()):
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
	_slots.append(s)
	return s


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
	_info_empty = UIStyle.label("Hover over an item to see its details.\n\nDrag items to move them.\nRight-click a stack to split it.", 15, UIStyle.TEXT_DIM)
	_info_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_empty.custom_minimum_size = Vector2(218, 0)
	c.add_child(_info_empty)
	return v


func _show_info(i: int) -> void:
	var s = inventory.get_slot(i) if i >= 0 else null
	var has := s != null
	for n in [_info_icon, _info_name, _info_cat, _info_qty, _info_desc]:
		n.visible = has
	_info_empty.visible = not has
	if not has:
		return
	var d: ItemData = Items.get_item(s.id)
	_info_icon.texture = d.icon
	_info_name.text = d.display_name
	_info_cat.text = d.category_name().to_upper()
	_info_qty.text = "Quantity: %d   ·   Stack: %d" % [s.qty, d.max_stack] if d.max_stack > 1 else "Hotbar slot: equip with 1-6"
	_info_desc.text = d.description


func open() -> void:
	visible = true
	_preview.set_process(true)
	_show_info(-1)


func close() -> void:
	visible = false
	_preview.set_process(false)


# -------- automated-test helpers
func debug_slot_count() -> int:
	return _slots.size()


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
		var body := (load(PlayerBody.MODEL) as PackedScene).instantiate() as Node3D
		_pivot.add_child(body)
		_skel = body.find_children("*", "Skeleton3D", true, false)[0]
		_anim.setup(_skel)
		set_process(false)

	func _process(delta: float) -> void:
		_pivot.rotation.y += delta * 0.45
		_anim.update(delta, 0.0, 1.0, true, false, false, 0.0)
		CharacterAnimator.apply(_skel, _anim.body_pose)
