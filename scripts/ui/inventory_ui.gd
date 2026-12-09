class_name InventoryUI
extends Control
## Full inventory screen (TAB), drawn over the live game world (blurred and darkened, never a solid backdrop):
##
##   [ 3D survivor ] [ equipment ] [ backpack + belt      ] [ crafting: recipes, details, queue ]
##                    head ... feet  [ selected item panel ]   (an open crate's loot replaces crafting)
##
## Slots: drag & drop between any slots (equipment only accepts matching clothing), right-click splits a stack,
## double-click wears / takes off clothing, eats or uses consumables, or moves items between crate and backpack.
## Click selects (details + USE / SPLIT / DROP). Dragging an item out onto the world drops it on the ground.
## Hovering shows a tooltip. Crafting uses the player's CraftingQueue (scripts/crafting).

const SLOT := 64
const EQ_SLOT := 68

var inventory: Inventory
var interaction: PlayerInteraction
var crafting: CraftingQueue
var _slots: Array[SlotUI] = []
var _preview: CharacterPreview
var _stats_label: Label
var _tooltip: Tooltip
var _selected: SlotUI
# selected item panel
var _sel_icon: TextureRect
var _sel_name: Label
var _sel_cat: Label
var _sel_desc: Label
var _sel_empty: Label
var _btn_use: Button
var _btn_split: Button
var _btn_drop: Button
# crafting
var _craft_col: Control
var _recipe_list: VBoxContainer
var _recipe_buttons := {}
var _recipe: Recipe
var _craft_amount := 1
var _r_icon: TextureRect
var _r_name: Label
var _r_desc: Label
var _r_mats: VBoxContainer
var _r_amount: Label
var _r_total: Label
var _craft_btn: Button
var _queue_box: VBoxContainer
var _queue_title: Label
var _queue_bar: ProgressBar
# loot
var _loot_col: Control
var _loot_title: Label
var _loot_hint: Label
var _loot_grid: GridContainer
var _loot_inv: Inventory
var _loot_slots: Array[SlotUI] = []


func setup(p_interaction: PlayerInteraction) -> void:
	interaction = p_interaction
	inventory = interaction.inventory
	crafting = interaction.get_parent().get_node_or_null("Crafting") as CraftingQueue
	name = "Inventory"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	# the live world behind the inventory: blurred and slightly darkened; drop items here to throw them out
	var bg := DropZone.new()
	bg.ui = self
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/ui_blur.gdshader")
	sm.set_shader_parameter("blur_lod", 1.7)                               # slight blur: the world stays readable
	sm.set_shader_parameter("tint", Color(0.04, 0.04, 0.035, 0.36))
	bg.material = sm
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	center.add_child(root)
	root.add_child(_build_header())
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 10)
	root.add_child(cols)
	cols.add_child(_build_character_column())
	cols.add_child(_build_equipment_column())
	cols.add_child(_build_inventory_column())
	var right := Control.new()
	right.custom_minimum_size = Vector2(450, 0)
	cols.add_child(right)
	_craft_col = _build_crafting_column()
	_craft_col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	right.add_child(_craft_col)
	_loot_col = _build_loot_column()
	_loot_col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	right.add_child(_loot_col)

	_tooltip = Tooltip.new()
	add_child(_tooltip)

	var equipment: EquipmentManager = interaction.get_parent().get_node_or_null("Equipment")
	if equipment:
		equipment.outfit_changed.connect(func(worn): _preview.set_outfit(worn); _update_stats())
		_preview.set_outfit.call_deferred(equipment.worn)
	inventory.changed.connect(_on_inventory_changed)
	if crafting:
		crafting.queue_changed.connect(_refresh_queue)
	_select(null)
	_choose_recipe(crafting.recipes[0] if crafting else null)
	_update_stats()


# ================================================================ building blocks

func _panel(title: String, dark := false) -> Array:
	var p := PanelContainer.new()
	var st := UIStyle.box(UIStyle.INV_PANEL_DARK if dark else UIStyle.INV_PANEL, 1, UIStyle.INV_BORDER)
	st.content_margin_left = 12; st.content_margin_right = 12; st.content_margin_top = 8; st.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", st)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	if title != "":
		var t := UIStyle.label(title, 15, UIStyle.TEXT_DIM, true)
		v.add_child(t)
		v.add_child(_rule())
	return [p, v]


func _rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.1)
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func _button(text: String, size := 15, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", UIStyle.title_font())
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", UIStyle.TEXT)
	b.add_theme_color_override("font_disabled_color", Color(UIStyle.TEXT_DIM, 0.45))
	var base := Color(0.38, 0.42, 0.3, 0.85) if accent else Color(1, 1, 1, 0.07)
	b.add_theme_stylebox_override("normal", UIStyle.box(base, 1, UIStyle.INV_BORDER))
	b.add_theme_stylebox_override("hover", UIStyle.box(base.lightened(0.15), 1, UIStyle.INV_BORDER))
	b.add_theme_stylebox_override("pressed", UIStyle.box(base.darkened(0.2), 1, UIStyle.INV_BORDER))
	b.add_theme_stylebox_override("disabled", UIStyle.box(Color(1, 1, 1, 0.03), 1, Color(1, 1, 1, 0.04)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _make_slot(inv: Inventory, i: int, px := SLOT) -> SlotUI:
	var s := SlotUI.new(inv, i, px)
	s.flat = true
	s.hovered.connect(func(_i): _tooltip.show_for(s))
	s.unhovered.connect(func(_i): _tooltip.hide_for(s))
	s.activated.connect(_on_activated)
	s.clicked.connect(_select)
	if inv == inventory:
		s.remote_take = _take_loot
		_slots.append(s)
	return s


func _build_header() -> Control:
	var h := HBoxContainer.new()
	var t := UIStyle.label("INVENTORY", 26, UIStyle.TEXT, true)
	h.add_child(t)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	var hint := UIStyle.label("Drag to move  ·  Right-click to split  ·  Double-click to use / wear  ·  Drag out of the window to drop", 13, UIStyle.TEXT_DIM)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(hint)
	var sp2 := Control.new(); sp2.custom_minimum_size = Vector2(18, 0)
	h.add_child(sp2)
	var close := _button("TAB  CLOSE", 14)
	close.custom_minimum_size = Vector2(110, 30)
	close.pressed.connect(func(): Game.set_state(Game.State.PLAYING))
	h.add_child(close)
	return h


func _build_character_column() -> Control:
	var pv: Array = _panel("SURVIVOR")
	(pv[0] as Control).custom_minimum_size = Vector2(300, 0)
	_preview = CharacterPreview.new()
	_preview.custom_minimum_size = Vector2(276, 560)
	pv[1].add_child(_preview)
	pv[1].add_child(_rule())
	_stats_label = UIStyle.label("", 14, UIStyle.TEXT_DIM)
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv[1].add_child(_stats_label)
	return pv[0]


func _build_equipment_column() -> Control:
	var pv: Array = _panel("WORN", true)
	var v: VBoxContainer = pv[1]
	v.add_theme_constant_override("separation", 4)
	for k in Inventory.EQUIP_SIZE:
		var l := UIStyle.label(ItemData.SLOT_LABELS[k].to_upper(), 11, UIStyle.TEXT_DIM, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		var s := _make_slot(inventory, Inventory.EQUIP_START + k, EQ_SLOT)
		s.placeholder = ItemData.SLOT_NAMES[k]
		s.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(s)
	return pv[0]


func _build_inventory_column() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	var pv: Array = _panel("BACKPACK")
	col.add_child(pv[0])
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	pv[1].add_child(grid)
	for i in range(Inventory.HOTBAR_SIZE, inventory.storage_size):
		grid.add_child(_make_slot(inventory, i))
	pv[1].add_child(UIStyle.label("BELT", 13, UIStyle.TEXT_DIM, true))
	var belt := HBoxContainer.new()
	belt.add_theme_constant_override("separation", 5)
	pv[1].add_child(belt)
	for i in Inventory.HOTBAR_SIZE:
		var s := _make_slot(inventory, i)
		s.hotkey = str(i + 1)
		belt.add_child(s)
	col.add_child(_build_selected_panel())
	return col


func _build_selected_panel() -> Control:
	var pv: Array = _panel("", true)
	(pv[0] as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	pv[1].add_child(h)
	_sel_icon = TextureRect.new()
	_sel_icon.custom_minimum_size = Vector2(78, 78)
	_sel_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sel_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(_sel_icon)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	_sel_name = UIStyle.label("", 19, UIStyle.TEXT, true)
	info.add_child(_sel_name)
	_sel_cat = UIStyle.label("", 12, UIStyle.TEXT_DIM, true)
	info.add_child(_sel_cat)
	_sel_desc = UIStyle.label("", 13, UIStyle.TEXT)
	_sel_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sel_desc.custom_minimum_size = Vector2(200, 0)
	info.add_child(_sel_desc)
	var btns := VBoxContainer.new()
	btns.add_theme_constant_override("separation", 4)
	h.add_child(btns)
	_btn_use = _button("USE", 13)
	_btn_split = _button("SPLIT", 13)
	_btn_drop = _button("DROP", 13)
	for b in [_btn_use, _btn_split, _btn_drop]:
		b.custom_minimum_size = Vector2(78, 26)
		btns.add_child(b)
	_btn_use.pressed.connect(func(): if _selected: _on_activated(_selected))
	_btn_split.pressed.connect(func(): if _selected and _selected.inventory: _selected.inventory.split(_selected.index))
	_btn_drop.pressed.connect(func(): if _selected: drop_slot(_selected.inventory, _selected.index))
	_sel_empty = UIStyle.label("Click an item to select it.", 13, UIStyle.TEXT_DIM)
	pv[1].add_child(_sel_empty)
	return pv[0]


func _build_crafting_column() -> Control:
	var pv: Array = _panel("CRAFTING")
	var v: VBoxContainer = pv[1]
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	# recipe list
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(172, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_recipe_list = VBoxContainer.new()
	_recipe_list.add_theme_constant_override("separation", 2)
	_recipe_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_recipe_list)
	var group := ""
	if crafting:
		for r in crafting.recipes:
			if r.group != group:
				group = r.group
				var gl := UIStyle.label(group.to_upper(), 11, UIStyle.TEXT_DIM, true)
				_recipe_list.add_child(gl)
			var d: ItemData = Items.get_item(r.output)
			var b := Button.new()
			b.text = d.display_name
			b.icon = d.icon
			b.expand_icon = false
			b.add_theme_constant_override("icon_max_width", 26)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.focus_mode = Control.FOCUS_NONE
			b.toggle_mode = true
			b.add_theme_font_override("font", UIStyle.body_font())
			b.add_theme_font_size_override("font_size", 14)
			b.add_theme_stylebox_override("normal", UIStyle.box(Color(0, 0, 0, 0), 1, Color(0, 0, 0, 0)))
			b.add_theme_stylebox_override("hover", UIStyle.box(Color(1, 1, 1, 0.07), 1, Color(0, 0, 0, 0)))
			b.add_theme_stylebox_override("pressed", UIStyle.box(Color(1, 1, 1, 0.12), 1, UIStyle.SELECT))
			b.add_theme_stylebox_override("hover_pressed", UIStyle.box(Color(1, 1, 1, 0.14), 1, UIStyle.SELECT))
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			b.pressed.connect(_choose_recipe.bind(r))
			_recipe_list.add_child(b)
			_recipe_buttons[r] = b
	# details
	var det := VBoxContainer.new()
	det.add_theme_constant_override("separation", 6)
	det.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(det)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	det.add_child(top)
	_r_icon = TextureRect.new()
	_r_icon.custom_minimum_size = Vector2(84, 84)
	_r_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_r_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_bg := PanelContainer.new()
	icon_bg.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.INV_SLOT, 1, UIStyle.INV_BORDER))
	icon_bg.add_child(_r_icon)
	top.add_child(icon_bg)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tv)
	_r_name = UIStyle.label("", 19, UIStyle.TEXT, true)
	_r_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_r_name.custom_minimum_size = Vector2(150, 0)
	tv.add_child(_r_name)
	_r_total = UIStyle.label("", 13, UIStyle.TEXT_DIM)
	_r_total.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_r_total.custom_minimum_size = Vector2(150, 0)
	tv.add_child(_r_total)
	_r_desc = UIStyle.label("", 13, UIStyle.TEXT)
	_r_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_r_desc.custom_minimum_size = Vector2(200, 0)
	det.add_child(_r_desc)
	det.add_child(UIStyle.label("REQUIRES", 12, UIStyle.TEXT_DIM, true))
	_r_mats = VBoxContainer.new()
	_r_mats.add_theme_constant_override("separation", 3)
	det.add_child(_r_mats)
	var sp := Control.new(); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	det.add_child(sp)
	var amt := HBoxContainer.new()
	amt.add_theme_constant_override("separation", 4)
	det.add_child(amt)
	amt.add_child(UIStyle.label("AMOUNT", 12, UIStyle.TEXT_DIM, true))
	var gap := Control.new(); gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amt.add_child(gap)
	var minus := _button("−", 16)
	minus.custom_minimum_size = Vector2(30, 28)
	minus.pressed.connect(func(): _set_amount(_craft_amount - 1))
	amt.add_child(minus)
	_r_amount = UIStyle.label("1", 17, UIStyle.TEXT, true)
	_r_amount.custom_minimum_size = Vector2(34, 0)
	_r_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	amt.add_child(_r_amount)
	var plus := _button("+", 16)
	plus.custom_minimum_size = Vector2(30, 28)
	plus.pressed.connect(func(): _set_amount(_craft_amount + 1))
	amt.add_child(plus)
	var mx := _button("MAX", 13)
	mx.custom_minimum_size = Vector2(46, 28)
	mx.pressed.connect(func(): if _recipe: _set_amount(maxi(1, _recipe.max_crafts(inventory))))
	amt.add_child(mx)
	_craft_btn = _button("CRAFT", 18, true)
	_craft_btn.custom_minimum_size = Vector2(0, 40)
	_craft_btn.pressed.connect(craft_selected)
	det.add_child(_craft_btn)
	# queue
	v.add_child(_rule())
	_queue_title = UIStyle.label("QUEUE", 13, UIStyle.TEXT_DIM, true)
	v.add_child(_queue_title)
	_queue_bar = ProgressBar.new()
	_queue_bar.show_percentage = false
	_queue_bar.custom_minimum_size = Vector2(0, 6)
	_queue_bar.add_theme_stylebox_override("background", UIStyle.box(Color(0, 0, 0, 0.4), 0, Color(0, 0, 0, 0), 0))
	_queue_bar.add_theme_stylebox_override("fill", UIStyle.box(UIStyle.OK, 0, Color(0, 0, 0, 0), 0))
	v.add_child(_queue_bar)
	_queue_box = VBoxContainer.new()
	_queue_box.add_theme_constant_override("separation", 3)
	_queue_box.custom_minimum_size = Vector2(0, 96)
	v.add_child(_queue_box)
	_refresh_queue()
	return pv[0]


func _build_loot_column() -> Control:
	var pv: Array = _panel("")
	var v: VBoxContainer = pv[1]
	_loot_title = UIStyle.label("SUPPLY CRATE", 15, UIStyle.TEXT_DIM, true)
	v.add_child(_loot_title)
	v.add_child(_rule())
	_loot_grid = GridContainer.new()
	_loot_grid.columns = 6
	_loot_grid.add_theme_constant_override("h_separation", 5)
	_loot_grid.add_theme_constant_override("v_separation", 5)
	v.add_child(_loot_grid)
	var take := _button("TAKE ALL", 16, true)
	take.custom_minimum_size = Vector2(0, 38)
	take.pressed.connect(take_all)
	v.add_child(take)
	_loot_hint = UIStyle.label("", 13, UIStyle.TEXT_DIM)
	v.add_child(_loot_hint)
	(pv[0] as Control).visible = false
	return pv[0]


# ================================================================ selection, stats

func _select(s: SlotUI) -> void:
	if _selected and is_instance_valid(_selected):
		_selected.selected = false
		_selected.queue_redraw()
	_selected = s
	if s:
		s.selected = true
		s.queue_redraw()
	_refresh_selected()


func _refresh_selected() -> void:
	var s = _selected.get_slot() if _selected and is_instance_valid(_selected) else null
	var has: bool = s != null
	for n in [_sel_icon, _sel_name, _sel_cat, _sel_desc, _btn_use, _btn_split, _btn_drop]:
		n.visible = has
	_sel_empty.visible = not has
	if not has:
		return
	var d: ItemData = Items.get_item(s.id)
	_sel_icon.texture = d.icon
	_sel_name.text = d.display_name + ("  ×%d" % s.qty if d.max_stack > 1 else "")
	_sel_cat.text = (d.category_name() + "   " + item_stats(d, s)).to_upper()
	_sel_desc.text = d.description.get_slice("\n", 0)
	var in_loot := _selected.inventory == _loot_inv
	if in_loot:
		_btn_use.text = "TAKE"
	elif d.category == ItemData.Category.CLOTHING:
		_btn_use.text = "TAKE OFF" if inventory.is_equip_slot(_selected.index) else "WEAR"
	elif d.id == SmokingSession.PACK and not _can_store_loot():
		_btn_use.text = "EQUIP"
	elif d.category == ItemData.Category.CONSUMABLE:
		_btn_use.text = "EAT" if d.restore.has("food") else "USE"
	else:
		_btn_use.text = "STORE" if _can_store_loot() else "USE"
	_btn_use.disabled = not (in_loot or d.category == ItemData.Category.CLOTHING or d.category == ItemData.Category.CONSUMABLE or d.id == SmokingSession.PACK or _can_store_loot())
	_btn_split.disabled = s.qty < 2 or _selected.read_only
	_btn_drop.disabled = in_loot


## One line of numbers for an item (shown in the tooltip and the selected-item panel).
static func item_stats(d: ItemData, s) -> String:
	if d.category == ItemData.Category.CLOTHING:
		var t := "Warmth +%d" % d.warmth
		if d.armor > 0.0:
			t += "  ·  Armour %d%%" % roundi(d.armor * 100.0)
		return t
	if d.id == SmokingSession.PACK and s != null:
		return "%d / %d per packet" % [SmokingSession.remaining(s), SmokingSession.CAPACITY]
	if d.weapon and d.weapon.kind == WeaponData.Kind.FIREARM:
		return "Damage %d  ·  Magazine %d / %d" % [d.weapon.damage, int(s.get("ammo", 0)) if s else 0, d.weapon.mag_size]
	if d.weapon and d.weapon.kind == WeaponData.Kind.BOW:
		return "Damage up to %d  ·  uses Arrows" % d.weapon.damage
	if d.weapon and d.category == ItemData.Category.WEAPON:
		return "Damage %d  ·  Reach %.1f m" % [d.weapon.damage, d.weapon.reach]
	if d.weapon:
		return "Damage %d" % d.weapon.damage
	if d.restore.has("food"):
		return "Food +%d" % d.restore.food
	if d.restore.has("health"):
		return "Health +%d" % d.restore.health
	if d.max_stack > 1:
		return "Stacks to %d" % d.max_stack
	return ""


func _update_stats() -> void:
	var warmth := 0
	for id in inventory.equipped():
		warmth += Items.get_item(id).warmth
	var stats := interaction.get_parent().get_node("Stats") as PlayerStats
	_stats_label.text = "ARMOUR %d%%     WARMTH +%d" % [roundi(stats.armor_fraction() * 100.0), warmth]


func _on_inventory_changed() -> void:
	if not visible:
		return
	_refresh_selected()
	_refresh_recipe()
	_update_stats()


# ================================================================ actions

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
	elif _can_store_loot() and not inv.is_equip_slot(i):
		if _loot_inv.quick_add_from(inv, i):
			Sfx.play("cloth", -8.0)
	elif d.id == SmokingSession.PACK:
		if i >= Inventory.HOTBAR_SIZE:
			inv.move(i, interaction.active_slot)
			i = interaction.active_slot
		interaction.select_slot(i)
		Game.set_state(Game.State.PLAYING)
	_refresh_selected()


## Throw the whole stack in slot i out into the world.
func drop_slot(inv: Inventory, i: int) -> bool:
	if inv == null or inv == _loot_inv:
		return false
	var ok := interaction.drop(inv, i)
	_refresh_selected()
	return ok


func _remote_crate() -> MilitaryCrate:
	var crate := Game.container as MilitaryCrate
	return crate if crate and not multiplayer.is_server() else null


func _can_store_loot() -> bool:
	return _loot_inv != null and _remote_crate() == null


## Move everything from the open crate into the player's inventory.
func take_all() -> void:
	if _loot_inv == null:
		return
	var crate := _remote_crate()
	if crate:
		var indices: Array[int] = []
		indices.assign(range(_loot_inv.size()))
		crate.take_remote(indices)
		return
	var any := false
	for i in _loot_inv.size():
		any = _take_loot(i) or any
	if any:
		Sfx.play("cloth", -4.0)


func _take_loot(i: int) -> bool:
	var crate := _remote_crate()
	if crate:
		return crate.take_remote([i])
	var s = _loot_inv.get_slot(i)
	if s == null:
		return false
	var got := interaction.give(s.id, s.qty, Inventory.extra_of(s))
	if got > 0:
		_loot_inv.take_from(i, got)
	return got > 0


# ================================================================ crafting

func _choose_recipe(r: Recipe) -> void:
	_recipe = r
	for k in _recipe_buttons:
		(_recipe_buttons[k] as Button).button_pressed = k == r
	_craft_amount = 1
	_refresh_recipe()


func _set_amount(n: int) -> void:
	_craft_amount = clampi(n, 1, 99)
	_refresh_recipe()


func _refresh_recipe() -> void:
	if crafting == null:
		return
	# list: dim what cannot be made right now
	for r in _recipe_buttons:
		var b: Button = _recipe_buttons[r]
		var ok: bool = r.max_crafts(inventory) > 0
		b.add_theme_color_override("font_color", UIStyle.TEXT if ok else UIStyle.TEXT_DIM)
		b.add_theme_color_override("font_pressed_color", UIStyle.TEXT if ok else UIStyle.TEXT_DIM)
		b.modulate.a = 1.0 if ok else 0.6
	if _recipe == null:
		return
	var d: ItemData = Items.get_item(_recipe.output)
	_r_icon.texture = d.icon
	_r_name.text = d.display_name
	_r_desc.text = d.description.get_slice("\n", 0)
	_r_amount.text = str(_craft_amount)
	_r_total.text = "Makes %d × %s  ·  %s" % [_recipe.amount * _craft_amount, d.display_name, _fmt_time(_recipe.time * _craft_amount)]
	for c in _r_mats.get_children():
		c.queue_free()
	for id in _recipe.cost:
		var need: int = int(_recipe.cost[id]) * _craft_amount
		var have := inventory.count(id)
		var md: ItemData = Items.get_item(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var ic := TextureRect.new()
		ic.texture = md.icon
		ic.custom_minimum_size = Vector2(26, 26)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(ic)
		var nl := UIStyle.label(md.display_name, 14, UIStyle.TEXT)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		row.add_child(UIStyle.label("%d / %d" % [have, need], 14, UIStyle.OK if have >= need else UIStyle.BAD, true))
		_r_mats.add_child(row)
	_craft_btn.disabled = not crafting.can_craft(_recipe, _craft_amount)
	_craft_btn.text = "CRAFT" if crafting.jobs.size() < CraftingQueue.MAX_JOBS else "QUEUE FULL"


func craft_selected() -> bool:
	if crafting == null or _recipe == null:
		return false
	var ok := crafting.enqueue(_recipe, _craft_amount)
	if ok:
		_craft_amount = 1
	_refresh_recipe()
	return ok


func select_recipe(id: StringName) -> void:
	if crafting:
		_choose_recipe(crafting.recipe_for(id))


func _refresh_queue() -> void:
	if crafting == null or _queue_box == null:
		return
	for c in _queue_box.get_children():
		c.queue_free()
	if crafting.jobs.is_empty():
		_queue_title.text = "QUEUE  ·  EMPTY"
		_queue_bar.value = 0.0
	else:
		_queue_title.text = "QUEUE  ·  %s LEFT" % _fmt_time(crafting.time_left())
	for k in crafting.jobs.size():
		var j: CraftingQueue.Job = crafting.jobs[k]
		var d: ItemData = Items.get_item(j.recipe.output)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var ic := TextureRect.new()
		ic.texture = d.icon
		ic.custom_minimum_size = Vector2(22, 22)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(ic)
		var l := UIStyle.label("%s  ×%d" % [d.display_name, j.count * j.recipe.amount], 13, UIStyle.TEXT if k == 0 else UIStyle.TEXT_DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UIStyle.label("crafting" if k == 0 else "waiting", 12, UIStyle.TEXT_DIM))
		var x := _button("✕", 12)
		x.custom_minimum_size = Vector2(24, 22)
		x.tooltip_text = "Cancel (materials are returned)"
		x.pressed.connect(crafting.cancel.bind(k))
		row.add_child(x)
		_queue_box.add_child(row)
	_refresh_recipe()


static func _fmt_time(t: float) -> String:
	var s := ceili(t)
	return "%d:%02d" % [s / 60, s % 60]


func _process(_delta: float) -> void:
	if crafting and not crafting.jobs.is_empty():
		_queue_bar.value = crafting.current_progress() * 100.0
		_queue_title.text = "QUEUE  ·  %s LEFT" % _fmt_time(crafting.time_left())


# ================================================================ loot

func _set_container(c: Node) -> void:
	for s in _loot_slots:
		s.queue_free()
	_loot_slots.clear()
	_loot_inv = null
	_loot_col.visible = c != null
	_craft_col.visible = c == null
	if c == null:
		return
	_loot_inv = c.inventory
	_loot_title.text = String(c.display_name).to_upper()
	_loot_hint.text = "Drag items between your backpack and the box." if c is BuildingPiece \
		else "Double-click or drag items into your backpack."
	for i in _loot_inv.size():
		var s := _make_slot(_loot_inv, i)
		s.read_only = _remote_crate() != null
		_loot_grid.add_child(s)
		_loot_slots.append(s)


func open() -> void:
	visible = true
	_preview.set_process(true)
	_set_container(Game.container)
	_select(null)
	_refresh_recipe()
	_refresh_queue()
	_update_stats()
	set_process(true)


func close() -> void:
	visible = false
	_tooltip.hide_now()
	_preview.set_process(false)
	_set_container(null)
	set_process(false)


# ================================================================ automated-test helpers

func debug_slot_count() -> int:
	return _slots.size()


func debug_loot_visible() -> bool:
	return _loot_col.visible and _loot_slots.size() > 0


func debug_activate(inv: Inventory, i: int) -> void:
	for s in _slots + _loot_slots:
		if s.inventory == inv and s.index == i:
			_on_activated(s)
			return


func debug_select(inv: Inventory, i: int) -> void:
	for s in _slots + _loot_slots:
		if s.inventory == inv and s.index == i:
			_select(s)
			_tooltip.show_for(s, true)
			return


func debug_filled_count() -> int:
	var n := 0
	for i in inventory.size():
		if inventory.get_slot(i) != null:
			n += 1
	return n


func debug_hover_slot(i: int) -> void:
	debug_select(inventory, i)


func debug_craft_enabled() -> bool:
	return not _craft_btn.disabled


func debug_set_amount(n: int) -> void:
	_set_amount(n)


# ================================================================ widgets

## Full-screen layer under the panels: shows the live world (blur shader) and accepts dropped items.
class DropZone extends ColorRect:
	var ui: InventoryUI

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _can_drop_data(_at: Vector2, data) -> bool:
		return typeof(data) == TYPE_DICTIONARY and data.get("type") == "inv_slot" and data.inventory == ui.inventory

	func _drop_data(_at: Vector2, data) -> void:
		ui.drop_slot(data.inventory, data.index)


## Item tooltip that follows the mouse.
class Tooltip extends PanelContainer:
	var _for: SlotUI
	var _name: Label
	var _cat: Label
	var _stats: Label
	var _desc: Label
	var _delay := 0.0

	func _init() -> void:
		top_level = true
		z_index = 100
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var st := UIStyle.box(Color(0.08, 0.08, 0.078, 0.94), 1, Color(1, 1, 1, 0.14))
		st.content_margin_left = 10; st.content_margin_right = 10; st.content_margin_top = 6; st.content_margin_bottom = 8
		add_theme_stylebox_override("panel", st)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(v)
		_name = UIStyle.label("", 16, UIStyle.TEXT, true)
		_cat = UIStyle.label("", 11, UIStyle.TEXT_DIM, true)
		_stats = UIStyle.label("", 13, UIStyle.SELECT)
		_desc = UIStyle.label("", 13, UIStyle.TEXT)
		_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_desc.custom_minimum_size = Vector2(250, 0)
		for l in [_name, _cat, _stats, _desc]:
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(l)
		visible = false

	func show_for(s: SlotUI, now := false) -> void:
		var it = s.get_slot()
		if it == null:
			hide_now()
			return
		_for = s
		var d: ItemData = Items.get_item(it.id)
		_name.text = d.display_name + ("  ×%d" % it.qty if d.max_stack > 1 else "")
		_cat.text = d.category_name().to_upper()
		_stats.text = InventoryUI.item_stats(d, it)
		_stats.visible = _stats.text != ""
		_desc.text = d.description
		reset_size()
		_delay = 0.0 if now else 0.25
		visible = now
		if now:
			_place(s.get_global_rect().get_center())

	func hide_for(s: SlotUI) -> void:
		if s == _for:
			hide_now()

	func hide_now() -> void:
		_for = null
		visible = false

	func _process(delta: float) -> void:
		if _for == null or not is_instance_valid(_for) or not _for.is_visible_in_tree():
			visible = false
			return
		if get_viewport().gui_is_dragging():
			visible = false
			return
		_delay -= delta
		if _delay <= 0.0:
			visible = true
			_place(get_global_mouse_position())

	func _place(at: Vector2) -> void:
		var vp := get_viewport_rect().size
		var p := at + Vector2(18, 18)
		if p.x + size.x > vp.x - 8:
			p.x = at.x - size.x - 18
		if p.y + size.y > vp.y - 8:
			p.y = vp.y - size.y - 8
		global_position = p


## Live 3D view of the survivor (same model and outfit as in the world), standing on a shadow-catching floor.
## Drag with the left mouse button to turn him.
class CharacterPreview extends SubViewportContainer:
	var _vp: SubViewport
	var _pivot: Node3D
	var _anim := CharacterAnimator.new()
	var _skel: Skeleton3D
	var _body: Node3D
	var _drag := false
	var _yaw := -0.35

	func _init() -> void:
		stretch = true
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _ready() -> void:
		_vp = SubViewport.new()
		_vp.own_world_3d = true
		_vp.transparent_bg = true
		_vp.msaa_3d = Viewport.MSAA_4X
		add_child(_vp)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.6, 0.62, 0.66)
		env.ambient_light_energy = 0.55
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.ssao_enabled = true
		var we := WorldEnvironment.new(); we.environment = env
		_vp.add_child(we)
		var key := DirectionalLight3D.new()
		key.light_color = Color(1.0, 0.93, 0.84); key.light_energy = 1.7
		key.rotation_degrees = Vector3(-42, -32, 0)
		key.shadow_enabled = true
		key.shadow_blur = 2.0
		key.directional_shadow_max_distance = 8.0
		_vp.add_child(key)
		var rim := DirectionalLight3D.new()
		rim.light_color = Color(0.62, 0.74, 1.0); rim.light_energy = 1.1
		rim.rotation_degrees = Vector3(-12, 150, 0)
		_vp.add_child(rim)
		var fill := OmniLight3D.new()
		fill.light_energy = 0.5; fill.omni_range = 6.0
		fill.position = Vector3(1.6, 1.4, 2.4)
		_vp.add_child(fill)
		var cam := Camera3D.new()
		cam.fov = 30
		cam.position = Vector3(0, 0.97, 4.2)
		cam.rotation_degrees = Vector3(-1.5, 0, 0)
		_vp.add_child(cam)
		# floor that only shows the character's shadow
		var floor_mi := MeshInstance3D.new()
		var pm := PlaneMesh.new(); pm.size = Vector2(4, 4)
		floor_mi.mesh = pm
		var fm := StandardMaterial3D.new()
		fm.shadow_to_opacity = true
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.albedo_color = Color(0, 0, 0, 1)
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		floor_mi.material_override = fm
		_vp.add_child(floor_mi)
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

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed
			accept_event()
		elif event is InputEventMouseMotion and _drag:
			_yaw += event.relative.x * 0.012
			accept_event()

	func _process(delta: float) -> void:
		_pivot.rotation.y = lerp_angle(_pivot.rotation.y, _yaw, minf(1.0, delta * 12.0))
		_anim.update(delta, 0.0, 1.0, true, false, false, 0.0)
		CharacterAnimator.apply(_skel, _anim.body_pose)
