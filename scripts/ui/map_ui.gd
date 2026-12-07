class_name MapUI
extends Control
## Full island map (M). Painted once from the IslandMap data (sea depth, beaches, grass / forest, rock, hill shading,
## contour lines, roads) with crisp vector overlays on top: road line, monument yard and building footprints,
## named locations, a lettered grid, and the local player's position + facing.
## Only the local player is drawn: other players never appear on the map.
## Mouse wheel / + - zoom (around the cursor), drag to pan, C centres on you, M or Esc closes.
##
## Respawn mode (open_respawn, Game.State.RESPAWN, opened automatically after the death fall): the same map with
## the death spot, the cause of death, and the player's own sleeping bags (from the server's death event: other
## players' bags are never known here). The right panel lists "Random beach" and each bag; a bag can also be
## picked by clicking it on the map. RESPAWN asks the server (RespawnSystem.request_respawn) which validates it.

const MIN_ZOOM := 1.2       # pixels per metre
const MAX_ZOOM := 9.0
const GRID := 64.0          # metres per grid cell (8 x 8 over the 512 m island)

const C_DEEP := Color(0.07, 0.15, 0.2)
const C_SHALLOW := Color(0.2, 0.37, 0.42)
const C_SAND := Color(0.76, 0.7, 0.53)
const C_GRASS := Color(0.4, 0.47, 0.25)
const C_FOREST := Color(0.2, 0.3, 0.16)
const C_ROCK := Color(0.52, 0.5, 0.46)
const C_ROAD := Color(0.6, 0.53, 0.4)
const C_YARD := Color(0.47, 0.44, 0.38)
const C_BUILDING := Color(0.2, 0.19, 0.17)
const C_MONUMENT := Color(0.86, 0.42, 0.16)
const C_RADIATION := Color(0.9, 0.8, 0.15)

var map: IslandMap
var world: World
var _tex: ImageTexture
var _view: Control
var _zoom := 1.6
var _origin := Vector2.ZERO          # screen position (in _view) of world (-HALF, -HALF)
var _dragging := false
var _places: Array = []              # [name, Vector2 world xz, kind]
var _footprints: Array = []
var _coords: Label
var _fitted := false
var _title: Label
var _legend: Control
var _respawn_panel: PanelContainer
var _respawn_list: VBoxContainer
var _cause_label: Label
var _error_label: Label
var _confirm: Button
var respawn_info := {}               ## latest death event from the server: death_id, pos, cause, bags[, error]
var respawn_choice := 0              ## 0 = random beach, else a sleeping bag id
var _choice_buttons := {}            ## choice -> Button
var _waiting := false


func setup(p_world: World) -> void:
	world = p_world
	name = "Map"
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.03, 0.88)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_view = Control.new()
	_view.clip_contents = true
	_view.anchor_right = 1.0
	_view.anchor_bottom = 1.0
	_view.offset_left = 40; _view.offset_top = 64; _view.offset_right = -300; _view.offset_bottom = -40
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_view.draw.connect(_draw_map)
	_view.gui_input.connect(_on_view_input)
	_view.resized.connect(func(): _fitted = false)
	add_child(_view)
	_title = UIStyle.label("ISLAND MAP", 30, UIStyle.TEXT, true)
	_title.position = Vector2(40, 16)
	add_child(_title)
	_coords = UIStyle.label("", 16, UIStyle.TEXT_DIM)
	_coords.position = Vector2(250, 28)
	add_child(_coords)
	_legend = _make_legend()
	add_child(_legend)
	_respawn_panel = _make_respawn_panel()
	_respawn_panel.visible = false
	add_child(_respawn_panel)
	if world.map:
		_on_world_built()
	else:
		world.built.connect(_on_world_built)


func _on_world_built() -> void:
	map = world.map
	var t := Time.get_ticks_msec()
	_tex = ImageTexture.create_from_image(_paint())
	_footprints = MilitaryMonument.footprints_world() + ExclusionZone.footprints_world()
	_places = [
		["Military Supply Station", IslandMap.MONUMENT, "monument"],
		["Exclusion Zone", IslandMap.ZONE, "radiation"],
		["Old Campfire", IslandMap.SPAWN, "camp"],
		["Shipwreck Beach", map.wake_spot, "beach"],
	]
	var camp := world.loot.get_node_or_null("AbandonedCamp") if world.loot else null
	if camp and camp.get_child_count() > 0:
		var p: Vector3 = (camp.get_child(0) as Node3D).position
		_places.append(["Abandoned Camp", Vector2(p.x, p.z), "camp"])
	_places.append(["Summit", _summit(), "peak"])
	if world.respawn:
		world.respawn.respawn_options.connect(_on_respawn_options)
	print("[Map] painted in %d ms" % (Time.get_ticks_msec() - t))


func open() -> void:
	_set_respawn_mode(false)
	visible = true
	if not _fitted:
		_fit()
	if _zoom <= _fit_zoom() * 1.05:
		_center_island()       # zoomed out: the whole island, the player's marker is on it
	else:
		_center_on_player()
	set_process(true)


func close() -> void:
	if _respawn_panel and _respawn_panel.visible:
		_set_respawn_mode(false)
	visible = false
	_dragging = false
	set_process(false)


func _process(_delta: float) -> void:
	_view.queue_redraw()
	if _respawn_panel.visible:
		_coords.text = ""
		return
	var p := _player_xz()
	_coords.text = "You are at  %s   (%d, %d)" % [grid_name(p), roundi(p.x), roundi(p.y)]


# ---------------------------------------------------------------- coordinates

func world_to_view(w: Vector2) -> Vector2:
	return _origin + (w + Vector2(IslandMap.HALF, IslandMap.HALF)) * _zoom


func view_to_world(v: Vector2) -> Vector2:
	return (v - _origin) / _zoom - Vector2(IslandMap.HALF, IslandMap.HALF)


static func grid_name(w: Vector2) -> String:
	var cx := clampi(int((w.x + IslandMap.HALF) / GRID), 0, 7)
	var cz := clampi(int((w.y + IslandMap.HALF) / GRID), 0, 7)
	return "%s%d" % [char(65 + cx), cz + 1]


func _player_xz() -> Vector2:
	if Game.player:
		var p: Vector3 = (Game.player as Node3D).global_position
		return Vector2(p.x, p.z)
	return Vector2.ZERO


func _fit_zoom() -> float:
	return clampf(minf(_view.size.x, _view.size.y) / IslandMap.SIZE, MIN_ZOOM, MAX_ZOOM)


func _fit() -> void:
	if _view.size.x < 10:
		return
	_zoom = _fit_zoom()
	_fitted = true


func _center_island() -> void:
	_origin = (_view.size - Vector2.ONE * IslandMap.SIZE * _zoom) * 0.5


func _center_on_player() -> void:
	_origin = _view.size * 0.5 - (_player_xz() + Vector2(IslandMap.HALF, IslandMap.HALF)) * _zoom
	_clamp_origin()


func _clamp_origin() -> void:
	# keep at least a third of the view covered by the island
	var span := IslandMap.SIZE * _zoom
	var s := _view.size
	if span <= s.x:
		_origin.x = clampf(_origin.x, 0.0, s.x - span)
	else:
		_origin.x = clampf(_origin.x, s.x * 0.66 - span, s.x * 0.34)
	if span <= s.y:
		_origin.y = clampf(_origin.y, 0.0, s.y - span)
	else:
		_origin.y = clampf(_origin.y, s.y * 0.66 - span, s.y * 0.34)


func _zoom_at(v: Vector2, factor: float) -> void:
	var w := view_to_world(v)
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_origin = v - (w + Vector2(IslandMap.HALF, IslandMap.HALF)) * _zoom
	_clamp_origin()


# ---------------------------------------------------------------- input

func _on_view_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.15)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.15)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed and _respawn_panel.visible:
				for e in respawn_info.get("bags", []):
					var bp: Vector3 = e.pos
					if world_to_view(Vector2(bp.x, bp.z)).distance_to(mb.position) < 14.0:
						_select_choice(int(e.id))
						_dragging = false
						return
			if mb.double_click and not _respawn_panel.visible:
				_center_on_player()
	elif event is InputEventMouseMotion and _dragging:
		_origin += (event as InputEventMouseMotion).relative
		_clamp_origin()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed():
		return
	var k := (event as InputEventKey).physical_keycode
	if k == KEY_EQUAL or k == KEY_KP_ADD:
		_zoom_at(_view.size * 0.5, 1.25)
	elif k == KEY_MINUS or k == KEY_KP_SUBTRACT:
		_zoom_at(_view.size * 0.5, 0.8)
	elif k == KEY_C and not _respawn_panel.visible:
		_center_on_player()
	elif (k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE) and _respawn_panel.visible:
		confirm_respawn()
	else:
		return
	get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- drawing

func _draw_map() -> void:
	if _tex == null:
		return
	var v := _view
	var span := IslandMap.SIZE * _zoom
	v.draw_rect(Rect2(Vector2.ZERO, v.size), C_DEEP)
	v.draw_texture_rect(_tex, Rect2(world_to_view(Vector2(-IslandMap.HALF, -IslandMap.HALF)), Vector2(span, span)), false)
	# grid
	var font := UIStyle.title_font()
	for i in 9:
		var a := world_to_view(Vector2(-IslandMap.HALF + i * GRID, -IslandMap.HALF))
		var b := world_to_view(Vector2(-IslandMap.HALF + i * GRID, IslandMap.HALF))
		v.draw_line(a, b, Color(0, 0, 0, 0.22), 1.0)
		a = world_to_view(Vector2(-IslandMap.HALF, -IslandMap.HALF + i * GRID))
		b = world_to_view(Vector2(IslandMap.HALF, -IslandMap.HALF + i * GRID))
		v.draw_line(a, b, Color(0, 0, 0, 0.22), 1.0)
	for i in 8:
		var top := world_to_view(Vector2(-IslandMap.HALF + (i + 0.5) * GRID, -IslandMap.HALF))
		v.draw_string(font, top + Vector2(-5, 18), char(65 + i), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.45))
		var left := world_to_view(Vector2(-IslandMap.HALF, -IslandMap.HALF + (i + 0.5) * GRID))
		v.draw_string(font, left + Vector2(6, 6), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.45))
	# road
	var road := PackedVector2Array()
	for p in IslandMap.ROAD:
		road.append(world_to_view(p))
	road.append(world_to_view(IslandMap.MONUMENT + Vector2(-IslandMap.MONUMENT_HALF.x + 2.0, 1.5)))
	var zroad := PackedVector2Array()
	zroad.append(world_to_view(IslandMap.ZONE + Vector2(IslandMap.ZONE_HALF.x - 2.0, 4.0)))
	for p in IslandMap.ZONE_ROAD:
		zroad.append(world_to_view(p))
	for r in [road, zroad]:
		v.draw_polyline(r, C_ROAD.darkened(0.35), maxf(IslandMap.ROAD_HALF_WIDTH * 2.0 * _zoom, 2.0) + 2.0, true)
		v.draw_polyline(r, C_ROAD, maxf(IslandMap.ROAD_HALF_WIDTH * 2.0 * _zoom, 2.0), true)
	# monument yard, fence and buildings
	var yr := Rect2(world_to_view(IslandMap.MONUMENT - MilitaryMonument.YARD_FENCE), MilitaryMonument.YARD_FENCE * 2.0 * _zoom)
	v.draw_rect(yr, Color(C_YARD, 0.85))
	v.draw_rect(yr, Color(0.25, 0.22, 0.2), false, maxf(1.0, _zoom * 0.35))
	var zr := Rect2(world_to_view(IslandMap.ZONE - ExclusionZone.YARD_FENCE), ExclusionZone.YARD_FENCE * 2.0 * _zoom)
	v.draw_rect(zr, Color(C_YARD, 0.85))
	v.draw_rect(zr, Color(0.25, 0.22, 0.2), false, maxf(1.0, _zoom * 0.35))
	for z in ExclusionZone.RAD_ZONES:             # contaminated areas: hatched yellow discs
		var zc := world_to_view(IslandMap.ZONE + Vector2(z[0], z[1]))
		v.draw_circle(zc, z[2] * _zoom, Color(C_RADIATION, 0.22))
		v.draw_arc(zc, z[2] * _zoom, 0.0, TAU, 32, Color(C_RADIATION, 0.6), 1.0)
	for poly: PackedVector2Array in _footprints:
		var sp := PackedVector2Array()
		for p in poly:
			sp.append(world_to_view(p))
		v.draw_colored_polygon(sp, C_BUILDING)
	# places
	for pl in _places:
		_draw_place(pl[0], pl[1], pl[2], font)
	if _respawn_panel.visible:
		_draw_respawn_marks(font)
	else:
		_draw_player()


func _draw_place(text: String, w: Vector2, kind: String, font: Font) -> void:
	var v := _view
	var p := world_to_view(w)
	var col := Color(0.95, 0.92, 0.85)
	match kind:
		"monument":
			var r := 9.0
			var pts := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
			v.draw_colored_polygon(pts, C_MONUMENT)
			pts.append(pts[0])
			v.draw_polyline(pts, Color(0.1, 0.08, 0.06), 2.0, true)
			col = Color(1.0, 0.72, 0.45)
		"radiation":
			v.draw_circle(p, 9.5, Color(0.1, 0.08, 0.06))
			v.draw_circle(p, 8.0, C_RADIATION)
			for k in 3:                                # trefoil blades
				var a0 := -PI / 2.0 + k * TAU / 3.0 - PI / 6.0
				var pts := PackedVector2Array([p])
				for i in 7:
					var a := a0 + PI / 3.0 * i / 6.0
					pts.append(p + Vector2(cos(a), sin(a)) * 6.5)
				v.draw_colored_polygon(pts, Color(0.1, 0.08, 0.06))
			v.draw_circle(p, 1.8, C_RADIATION)
			col = Color(0.98, 0.9, 0.45)
		"camp":
			v.draw_circle(p, 5.0, Color(0.1, 0.08, 0.06))
			v.draw_circle(p, 3.6, Color(0.95, 0.55, 0.2))
		"beach":
			v.draw_circle(p, 4.0, Color(0.1, 0.08, 0.06))
			v.draw_circle(p, 2.8, Color(0.9, 0.86, 0.7))
		"peak":
			var pts := PackedVector2Array([p + Vector2(0, -7), p + Vector2(7, 5), p + Vector2(-7, 5)])
			v.draw_colored_polygon(pts, Color(0.92, 0.9, 0.86))
			pts.append(pts[0])
			v.draw_polyline(pts, Color(0.1, 0.08, 0.06), 1.5, true)
			text += "  %d m" % roundi(map.height_at(w.x, w.y))
	var size := 17 if kind == "monument" else 14
	var at := p + Vector2(12, 5)
	v.draw_string_outline(UIStyle.title_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.75))
	v.draw_string(UIStyle.title_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _draw_player() -> void:
	if Game.player == null:
		return
	var p := world_to_view(_player_xz())
	var yaw: float = (Game.player as PlayerController).get_yaw()
	var fwd := Vector2(-sin(yaw), -cos(yaw))     # the player's facing on the map (+x east, +z down)
	var side := Vector2(-fwd.y, fwd.x)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
	_view.draw_circle(p, 14.0 + pulse * 4.0, Color(1, 1, 1, 0.12 + 0.1 * (1.0 - pulse)))
	var tri := PackedVector2Array([p + fwd * 13.0, p - fwd * 7.0 + side * 8.0, p - fwd * 3.0, p - fwd * 7.0 - side * 8.0])
	_view.draw_colored_polygon(tri, Color(0.1, 0.1, 0.1))
	var inner := PackedVector2Array([p + fwd * 10.0, p - fwd * 5.0 + side * 6.0, p - fwd * 2.0, p - fwd * 5.0 - side * 6.0])
	_view.draw_colored_polygon(inner, Color(0.98, 0.96, 0.9))


# ---------------------------------------------------------------- respawn mode

func _on_respawn_options(info: Dictionary) -> void:
	respawn_info = info
	_waiting = false
	var still := respawn_choice == 0
	for e in info.get("bags", []):
		if int(e.id) == respawn_choice:
			still = true
	if not still:
		respawn_choice = 0          # the chosen bag is gone
	if _respawn_panel.visible:
		_fill_respawn_list()


## Open as the respawn screen (after the death fall).
func open_respawn() -> void:
	_set_respawn_mode(true)
	visible = true
	if not _fitted:
		_fit()
	_zoom = _fit_zoom()
	_center_island()
	set_process(true)


func _set_respawn_mode(on: bool) -> void:
	if _respawn_panel == null:
		return
	_respawn_panel.visible = on
	_legend.visible = not on
	_title.text = "RESPAWN" if on else "ISLAND MAP"
	if on:
		_fill_respawn_list()


func _make_respawn_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.INV_PANEL_DARK, 2, UIStyle.INV_BORDER))
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -280; panel.offset_right = -40; panel.offset_top = 64
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	_cause_label = UIStyle.label("", 16, UIStyle.TEXT)
	_cause_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_cause_label)
	box.add_child(HSeparator.new())
	box.add_child(UIStyle.label("WAKE UP AT", 14, UIStyle.TEXT_DIM, true))
	_respawn_list = VBoxContainer.new()
	_respawn_list.add_theme_constant_override("separation", 4)
	box.add_child(_respawn_list)
	_error_label = UIStyle.label("", 13, UIStyle.BAD)
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_error_label)
	_confirm = InventoryUI._button("RESPAWN", 18, true)
	_confirm.custom_minimum_size = Vector2(0, 40)
	_confirm.pressed.connect(confirm_respawn)
	box.add_child(_confirm)
	return panel


func _fill_respawn_list() -> void:
	for c in _respawn_list.get_children():
		c.queue_free()
	_choice_buttons.clear()
	_cause_label.text = RespawnSystem.describe_cause(respawn_info.get("cause", {}))
	_error_label.text = str(respawn_info.get("error", ""))
	_add_choice(0, "Random beach")
	var bags: Array = respawn_info.get("bags", [])
	for e in bags:
		var bp: Vector3 = e.pos
		_add_choice(int(e.id), "Sleeping bag   %s" % grid_name(Vector2(bp.x, bp.z)))
	if bags.is_empty():
		_respawn_list.add_child(UIStyle.label("No sleeping bags placed", 13, UIStyle.TEXT_DIM))
	_select_choice(respawn_choice)


func _add_choice(id: int, text: String) -> void:
	var b := InventoryUI._button(text, 15)
	b.toggle_mode = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("pressed", UIStyle.box(Color(0.38, 0.42, 0.3, 0.85), 1, UIStyle.SELECT))
	b.add_theme_stylebox_override("hover_pressed", UIStyle.box(Color(0.42, 0.46, 0.33, 0.9), 1, UIStyle.SELECT))
	b.pressed.connect(_select_choice.bind(id))
	if id != 0:
		b.icon = Items.get_item(SleepingBag.ITEM).icon
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 24)
	_respawn_list.add_child(b)
	_choice_buttons[id] = b


func _select_choice(id: int) -> void:
	if not _choice_buttons.has(id):
		id = 0
	respawn_choice = id
	for k in _choice_buttons:
		(_choice_buttons[k] as Button).set_pressed_no_signal(k == id)
	_confirm.text = "RESPAWN AT BEACH" if id == 0 else "RESPAWN AT SLEEPING BAG"


## Ask the server to respawn at the selected spot (one request per death event until it answers).
func confirm_respawn() -> void:
	if _waiting or Game.state != Game.State.RESPAWN or world.respawn == null:
		return
	var id := int(respawn_info.get("death_id", 0))
	if id == 0:
		return
	_waiting = true
	_error_label.text = ""
	world.respawn.request_respawn(id, respawn_choice)


func _draw_respawn_marks(font: Font) -> void:
	var v := _view
	var t := Time.get_ticks_msec() * 0.004
	# sleeping bags (only this player's own)
	for e in respawn_info.get("bags", []):
		var bp: Vector3 = e.pos
		var p := world_to_view(Vector2(bp.x, bp.z))
		var sel := int(e.id) == respawn_choice
		if sel:
			v.draw_arc(p, 13.0 + sin(t) * 1.5, 0.0, TAU, 32, Color(0.85, 0.95, 0.6), 2.5, true)
		var r := Rect2(p - Vector2(5, 8), Vector2(10, 16))
		v.draw_rect(r.grow(2.0), Color(0.08, 0.07, 0.06))
		v.draw_rect(r, Color(0.55, 0.38, 0.26))
		v.draw_rect(Rect2(p - Vector2(4, 7), Vector2(8, 4)), Color(0.78, 0.66, 0.5))
		var txt := "Sleeping bag"
		v.draw_string_outline(font, p + Vector2(12, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.75))
		v.draw_string(font, p + Vector2(12, 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.95, 0.9, 0.8) if sel else UIStyle.TEXT_DIM)
	# where the player died
	if respawn_info.has("pos"):
		var dp: Vector3 = respawn_info.pos
		var p := world_to_view(Vector2(dp.x, dp.z))
		var s := 7.0
		for w in [[5.0, Color(0.08, 0.05, 0.04)], [2.6, Color(0.92, 0.25, 0.18)]]:
			v.draw_line(p + Vector2(-s, -s), p + Vector2(s, s), w[1], w[0], true)
			v.draw_line(p + Vector2(-s, s), p + Vector2(s, -s), w[1], w[0], true)
		var txt := "You died here"
		var at := p + Vector2(-38, 24)          # under the cross (bag / place labels sit to the right)
		v.draw_string_outline(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.75))
		v.draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.6, 0.5))


# ---------------------------------------------------------------- legend

func _make_legend() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.INV_PANEL_DARK, 2, UIStyle.INV_BORDER))
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -280; panel.offset_right = -40; panel.offset_top = 64
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	panel.add_child(box)
	box.add_child(UIStyle.label("LEGEND", 18, UIStyle.TEXT, true))
	for e in [["You", Color(0.98, 0.96, 0.9)], ["Military monument", C_MONUMENT], ["Exclusion Zone (radiation)", C_RADIATION], ["Camp / campfire", Color(0.95, 0.55, 0.2)],
			["Building", C_BUILDING], ["Road / gravel", C_ROAD], ["Beach", C_SAND], ["Grassland", C_GRASS],
			["Forest", C_FOREST], ["Rock / mountain", C_ROCK], ["Shallow water", C_SHALLOW], ["Deep sea", C_DEEP]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var sw := ColorRect.new()
		sw.color = e[1]
		sw.custom_minimum_size = Vector2(18, 14)
		row.add_child(sw)
		row.add_child(UIStyle.label(e[0], 14, UIStyle.TEXT_DIM))
		box.add_child(row)
	var sep := HSeparator.new()
	box.add_child(sep)
	for t in ["Scroll / + -   zoom", "Drag   pan", "C / double-click   centre on you", "M / Esc   close"]:
		box.add_child(UIStyle.label(t, 13, UIStyle.TEXT_DIM))
	return panel


# ---------------------------------------------------------------- painting

func _summit() -> Vector2:
	var best := -1e9
	var at := Vector2.ZERO
	for j in range(0, IslandMap.N, 2):
		for i in range(0, IslandMap.N, 2):
			var h := map.heights[j * IslandMap.N + i]
			if h > best:
				best = h
				at = Vector2(i - IslandMap.HALF, j - IslandMap.HALF)
	return at


func _paint() -> Image:
	var n := IslandMap.N
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var hs := map.heights
	var light := Vector3(-0.6, 0.75, -0.45).normalized()   # from the north-west, as on printed maps
	for j in n:
		for i in n:
			var k := j * n + i
			var h := hs[k]
			var hl := hs[k - 1] if i > 0 else h
			var hr := hs[k + 1] if i < n - 1 else h
			var hu := hs[k - n] if j > 0 else h
			var hd := hs[k + n] if j < n - 1 else h
			var c: Color
			if h < 0.0:
				c = C_SHALLOW.lerp(C_DEEP, clampf(-h / 10.0, 0.0, 1.0))
				if h > -0.6:
					c = c.lerp(Color(0.5, 0.6, 0.58), 0.35)     # surf line
			else:
				var nrm := Vector3(hl - hr, 2.0, hu - hd).normalized()
				c = C_GRASS.lerp(C_FOREST, clampf(map.forest[k] * 1.25, 0.0, 1.0))
				c = c.lerp(C_GRASS.lightened(0.12), map.variation[k] * 0.15)
				c = C_SAND.lerp(c, smoothstep(1.2, 2.6, h))
				var rock := maxf(smoothstep(32.0, 52.0, h), smoothstep(0.82, 0.62, nrm.y))
				c = c.lerp(C_ROCK, rock)
				c = c.lerp(C_ROAD, map.road[k] * 0.85)
				if map.monument_dist(i - IslandMap.HALF, j - IslandMap.HALF) <= 0.0:
					c = c.lerp(C_YARD, 0.6)
				var shade := clampf(nrm.dot(light) * 1.25, 0.0, 1.0)
				c = c * lerpf(0.72, 1.12, shade)
				# contour lines every 10 m
				if h > 2.0 and (floori(h / 10.0) != floori(hr / 10.0) or floori(h / 10.0) != floori(hd / 10.0)):
					c = c.darkened(0.16)
				if h < 0.35:
					c = c.lerp(Color(0.88, 0.85, 0.74), 0.5)  # wet sand at the waterline
			c.a = 1.0
			img.set_pixel(i, j, c)
	return img
