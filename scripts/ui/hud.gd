class_name HUD
extends Control
## In-game HUD: crosshair, health / hunger / thirst, hotbar, selected-item toast and pause overlay.

var stats: PlayerStats
var interaction: PlayerInteraction
var _bars: Array[StatBar] = []
var _hotbar: Array[SlotUI] = []
var _toast: Label
var _toast_t := 0.0
var _hint: Label
var _hint_t := 9.0
var _pause: Control


func setup(p_stats: PlayerStats, p_interaction: PlayerInteraction) -> void:
	stats = p_stats
	interaction = p_interaction
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	add_child(Crosshair.new())

	# vitals, bottom-right
	var vit := VBoxContainer.new()
	vit.add_theme_constant_override("separation", 5)
	vit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	vit.offset_left = -250; vit.offset_top = -118; vit.offset_right = -24; vit.offset_bottom = -24
	vit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(vit)
	for spec in [["health", UIStyle.HEALTH], ["food", UIStyle.FOOD], ["water", UIStyle.WATER]]:
		var b := StatBar.new(spec[0], spec[1])
		vit.add_child(b)
		_bars.append(b)

	# hotbar, bottom-centre
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 5)
	hb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	var w := 6 * 70 + 5 * 5
	hb.offset_left = -w / 2.0; hb.offset_right = w / 2.0; hb.offset_top = -94; hb.offset_bottom = -24
	add_child(hb)
	for i in Inventory.HOTBAR_SIZE:
		var s := SlotUI.new(interaction.inventory, i, 70)
		s.hotkey = str(i + 1)
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(s)
		_hotbar.append(s)
	interaction.hotbar_changed.connect(_on_hotbar)

	_toast = UIStyle.label("", 20, UIStyle.TEXT, true)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.offset_left = -200; _toast.offset_right = 200; _toast.offset_top = -130; _toast.offset_bottom = -100
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_toast)

	_hint = UIStyle.label("WASD move  ·  SHIFT sprint  ·  SPACE jump  ·  CTRL crouch  ·  TAB inventory  ·  1-6 / wheel hotbar  ·  LMB swing  ·  ESC pause", 15, UIStyle.TEXT_DIM)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_hint.position = Vector2(24, 20)
	add_child(_hint)

	_pause = _make_pause()
	add_child(_pause)
	Game.state_changed.connect(_on_state)
	_on_hotbar(interaction.active_slot)


func _on_hotbar(i: int) -> void:
	for k in _hotbar.size():
		_hotbar[k].selected = k == i
		_hotbar[k].queue_redraw()
	var s = interaction.inventory.get_slot(i)
	_toast.text = Items.get_item(s.id).display_name.to_upper() if s != null else ""
	_toast_t = 2.0


func _on_state(s: int) -> void:
	_pause.visible = s == Game.State.PAUSED
	# hide the hotbar / crosshair while the full inventory is open (it has its own belt row)
	for c in get_children():
		if c is Crosshair:
			c.visible = s == Game.State.PLAYING


func _process(delta: float) -> void:
	if stats:
		_bars[0].set_value(stats.health, stats.max_health)
		_bars[1].set_value(stats.food, stats.max_food)
		_bars[2].set_value(stats.water, stats.max_water)
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_hint_t -= delta
	_hint.modulate.a = clampf(_hint_t / 2.0, 0.0, 1.0)


func _make_pause() -> Control:
	var c := ColorRect.new()
	c.color = Color(0, 0, 0, 0.55)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.visible = false
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.offset_left = -220; v.offset_right = 220; v.offset_top = -80; v.offset_bottom = 80
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	c.add_child(v)
	var t := UIStyle.label("PAUSED", 44, UIStyle.TEXT, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UIStyle.label("Click or press ESC to resume", 17, UIStyle.TEXT_DIM)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	return c


# ---------------------------------------------------------------- widgets

class Crosshair extends Control:
	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 3.2, Color(0, 0, 0, 0.35))
		draw_circle(Vector2.ZERO, 2.0, Color(1, 1, 1, 0.9))


class StatBar extends Control:
	var kind := ""
	var color := Color.WHITE
	var value := 1.0
	var max_value := 1.0

	func _init(k: String, c: Color) -> void:
		kind = k
		color = c
		custom_minimum_size = Vector2(226, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(v: float, m: float) -> void:
		if absf(v - value) > 0.05 or m != max_value:
			value = v
			max_value = m
			queue_redraw()

	func _draw() -> void:
		var h := size.y
		draw_style_box(UIStyle.box(Color(0.06, 0.06, 0.055, 0.72), 3), Rect2(Vector2.ZERO, size))
		# icon cell
		draw_style_box(UIStyle.box(Color(color.r, color.g, color.b, 0.22), 3, Color(0, 0, 0, 0)), Rect2(0, 0, h, h))
		_icon(Vector2(h * 0.5, h * 0.5), h * 0.36)
		# bar
		var bx := h + 6
		var bw := size.x - bx - 6
		var frac := clampf(value / max_value, 0.0, 1.0)
		draw_rect(Rect2(bx, 6, bw, h - 12), Color(1, 1, 1, 0.06))
		draw_rect(Rect2(bx, 6, bw * frac, h - 12), Color(color.r, color.g, color.b, 0.92))
		draw_rect(Rect2(bx, 6, bw * frac, 2), Color(1, 1, 1, 0.18))
		var f := UIStyle.title_font()
		var txt := str(int(round(value)))
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string_outline(f, Vector2(bx + bw - tw - 6, h * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 3, Color(0, 0, 0, 0.6))
		draw_string(f, Vector2(bx + bw - tw - 6, h * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UIStyle.TEXT)

	func _icon(c: Vector2, r: float) -> void:
		var col := Color(1, 1, 1, 0.92)
		match kind:
			"health":  # cross
				draw_rect(Rect2(c.x - r * 0.28, c.y - r * 0.85, r * 0.56, r * 1.7), col)
				draw_rect(Rect2(c.x - r * 0.85, c.y - r * 0.28, r * 1.7, r * 0.56), col)
			"food":  # drumstick-ish: round meat + bone
				draw_circle(c + Vector2(-r * 0.18, -r * 0.18), r * 0.62, col)
				draw_line(c + Vector2(r * 0.1, r * 0.1), c + Vector2(r * 0.75, r * 0.75), col, r * 0.28)
				draw_circle(c + Vector2(r * 0.8, r * 0.62), r * 0.17, col)
				draw_circle(c + Vector2(r * 0.62, r * 0.8), r * 0.17, col)
			"water":  # droplet
				draw_circle(c + Vector2(0, r * 0.28), r * 0.58, col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.52, r * 0.05), c + Vector2(r * 0.52, r * 0.05), c + Vector2(0, -r * 0.95)]), col)
