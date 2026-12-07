class_name WeaponHUD
extends Control
## Combat overlays: ammo counter (rifle magazine / reserve, arrows), hitmarker, red hurt vignette, reload hint,
## the aim-down-sights crosshair hide and the death screen.

var weapons: WeaponController
var stats: PlayerStats
var _ammo: Label
var _ammo_sub: Label
var _panel: PanelContainer
var _hit_t := 0.0
var _hit_kill := false
var _hurt := 0.0


func setup(p_weapons: WeaponController, p_stats: PlayerStats) -> void:
	weapons = p_weapons
	stats = p_stats
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ammo panel: right of the hotbar
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.PANEL, 4))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.offset_left = 232 + 14; _panel.offset_right = 232 + 14 + 120; _panel.offset_top = -94; _panel.offset_bottom = -24
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	_panel.add_child(v)
	_ammo = UIStyle.label("", 30, UIStyle.TEXT, true)
	_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_ammo)
	_ammo_sub = UIStyle.label("", 13, UIStyle.TEXT_DIM)
	_ammo_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_ammo_sub)
	weapons.ammo_changed.connect(_refresh)
	weapons.hit_confirmed.connect(func(killed): _hit_t = 0.25; _hit_kill = killed; Sfx.play("hitmarker", -8.0 if not killed else -4.0))
	stats.hurt.connect(func(amount, _from): _hurt = clampf(_hurt + amount / 30.0, 0.0, 1.0))
	_refresh()


func _refresh() -> void:
	var w := weapons.weapon()
	if w == null or not (w.kind == WeaponData.Kind.FIREARM or w.kind == WeaponData.Kind.BOW):
		_panel.visible = false
		return
	_panel.visible = true
	if w.kind == WeaponData.Kind.FIREARM:
		_ammo.text = "%d / %d" % [weapons.loaded(), w.mag_size]
		_ammo.add_theme_color_override("font_color", UIStyle.HEALTH if weapons.loaded() == 0 else UIStyle.TEXT)
		var ammo := Items.get_item(w.ammo_item)
		_ammo_sub.text = "%d %s" % [weapons.reserve(), ammo.display_name.to_lower() if ammo else "rounds"]
	else:
		var n := weapons.reserve()
		_ammo.text = str(n)
		_ammo.add_theme_color_override("font_color", UIStyle.HEALTH if n == 0 else UIStyle.TEXT)
		_ammo_sub.text = "arrows"


func _process(delta: float) -> void:
	_hit_t -= delta
	_hurt = move_toward(_hurt, 0.0, delta * 0.6)
	if weapons and weapons.reloading:
		_ammo_sub.text = "reloading..."
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	if _hit_t > 0.0:
		var a := clampf(_hit_t / 0.25, 0.0, 1.0)
		var col := Color(0.95, 0.25, 0.2, a) if _hit_kill else Color(1, 1, 1, a)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 6.0, c + d * 13.0, Color(0, 0, 0, a * 0.5), 3.5, true)
			draw_line(c + d * 6.0, c + d * 13.0, col, 2.0, true)
	if _hurt > 0.01 or (stats and stats.health < stats.max_health * 0.25 and not stats.dead):
		var low := 0.0
		if stats and stats.health < stats.max_health * 0.25:
			low = 0.25 + 0.1 * sin(Time.get_ticks_msec() * 0.006)
		var a := clampf(maxf(_hurt, low), 0.0, 1.0)
		var r := Rect2(Vector2.ZERO, size)
		var steps := 14
		for i in steps:
			var t := float(i) / steps
			var m := t * minf(size.x, size.y) * 0.22
			var col := Color(0.6, 0.02, 0.0, a * 0.09 * (1.0 - t))
			draw_rect(Rect2(r.position + Vector2(m, m), r.size - Vector2(m, m) * 2.0), col, false, minf(size.x, size.y) * 0.016)
