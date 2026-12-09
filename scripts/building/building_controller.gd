class_name BuildingController
extends Node
## Interprets construction input and draws the local preview. BuildingWorld validates every placement.

const PREVIEW_INTERVAL := 0.08
var selected := 0
var rotation_index := 0
var preview: Dictionary = {}
var _pending := false
var _elapsed := 1.0
var _ghost: Node3D
var _ghost_kind: StringName
var _ghost_valid := false
var _blue := StandardMaterial3D.new()
var _red := StandardMaterial3D.new()
var _boundary: MeshInstance3D
var _remove_id := 0
var _remove_time := 0

var _hud: PanelContainer
var _summary: Label
var _status: Label
var _keys: Label
var _groups: Array[Label] = []
var _cards: Array[PanelContainer] = []
var _costs: Array[Label] = []
var _selected_style := UIStyle.box(Color(0.095, 0.21, 0.27), 4, Color(0.37, 0.72, 0.89))
var _idle_style := UIStyle.box(Color(0.055, 0.070, 0.08), 4)

@onready var player: PlayerController = get_parent()
@onready var interaction: PlayerInteraction = player.get_node("Interaction")


func _ready() -> void:
	name = "Building"
	for mat in [_blue, _red]:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_blue.albedo_color = Color(0.19, 0.55, 1.0, 0.59)
	_red.albedo_color = Color(1.0, 0.25, 0.18, 0.58)
	_make_hud()


func active() -> bool:
	return Game.is_playing() and not player.stats.dead and interaction.building_plan_active()


func _system() -> BuildingWorld:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("World/Construction") as BuildingWorld if scene else null


func _input(event: InputEvent) -> void:
	if not Game.is_playing() or player.stats.dead:
		return
	if event.is_action_pressed("building_plan", false):
		get_viewport().set_input_as_handled()
		interaction.toggle_building_plan()
		_hud.visible = active()
		if active() and _system():
			_update_hud(_system())
		else:
			_clear_preview()
		_elapsed = PREVIEW_INTERVAL
		return
	if not active():
		return
	if event.is_action_pressed("aim") or event.is_action_pressed("pause"):
		interaction.put_away_plan()
		_hud.hide()
		_clear_preview()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
		var next := posmod(_group() + (1 if event.physical_keycode == KEY_BRACKETRIGHT else -1), BuildingData.GROUPS.size())
		selected = BuildingData.GROUPS[next].first
	elif event.is_action_pressed("reload"):
		rotation_index = posmod(rotation_index + 1, 4)
	elif event.is_action_pressed("use"):
		_pending = true
	elif event.is_action_pressed("inspect"):
		_try_remove()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		selected = posmod(selected + (1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1), BuildingData.ORDER.size())
	else:
		return
	_elapsed = PREVIEW_INTERVAL
	get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	var system := _system() if active() else null
	_hud.visible = system != null
	if system == null:
		_clear_preview()
		return
	_elapsed += delta
	if not _pending and _elapsed < PREVIEW_INTERVAL:
		return
	_elapsed = 0.0
	var kind: StringName = BuildingData.ORDER[selected]
	if _pending:
		_pending = false
		var error := system.place(kind, rotation_index, interaction)
		if error != "":
			Game.toast(error, null, Game.Note.WARN)
		else:
			Game.toast("Built %s" % BuildingData.PIECES[kind].title, null, Game.Note.INFO)
	preview = system.candidate(kind, rotation_index, interaction)
	_draw_preview(kind)
	_draw_zone(system)
	_update_hud(system)


func _clear_preview() -> void:
	if _ghost:
		_ghost.hide()
	if _boundary:
		_boundary.hide()
	preview.clear()
	_elapsed = PREVIEW_INTERVAL
	_pending = false
	_remove_id = 0


func _group() -> int:
	for i in BuildingData.GROUPS.size():
		if selected < BuildingData.GROUPS[i].end:
			return i
	return 0


func _draw_preview(kind: StringName) -> void:
	if _ghost == null or _ghost_kind != kind:
		if _ghost:
			_ghost.hide()
			_ghost.queue_free()
		_ghost_kind = kind
		_ghost = Node3D.new()
		_ghost.name = "ConstructionPreview"
		var model := BuildingData.model(kind).instantiate() as Node3D
		if kind == BuildingData.DOOR:
			model.position = BuildingData.DOOR_HINGE
		_ghost.add_child(model)
		add_child(_ghost)
		_ghost.top_level = true
		for mesh: MeshInstance3D in _ghost.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.material_override = _blue if preview.reason == "" else _red
		_ghost_valid = preview.reason == ""
	if _ghost_valid != (preview.reason == ""):
		_ghost_valid = preview.reason == ""
		for mesh: MeshInstance3D in _ghost.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = _blue if _ghost_valid else _red
	_ghost.global_transform = preview.xf
	_ghost.show()


func _draw_zone(system: BuildingWorld) -> void:
	var zone := system.personal_zone()
	if zone.is_empty():
		return
	if _boundary == null:
		_boundary = MeshInstance3D.new()
		_boundary.name = "PersonalZoneBoundary"
		_boundary.top_level = true
		_boundary.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.33, 0.72, 1.0, 0.47)
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var ring := ImmediateMesh.new()
		ring.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
		var center := BuildingSave.unpack_position(zone.center)
		for i in 104:
			var first := TAU * i / 104.0
			var last := first + TAU * 0.63 / 104.0
			var vertices: Array[Vector3] = []
			for point in [Vector2(first, zone.radius), Vector2(first, zone.radius + 0.045),
					Vector2(last, zone.radius), Vector2(last, zone.radius + 0.045)]:
				var v: Vector3 = center + Vector3(cos(point.x), 0, sin(point.x)) * point.y
				v.y = system.world.map.height_at(v.x, v.z) + 0.06
				vertices.append(v)
			for j in [0, 1, 2, 2, 1, 3]:
				ring.surface_add_vertex(vertices[j])
		ring.surface_end()
		_boundary.mesh = ring
		add_child(_boundary)
		_boundary.global_position = Vector3.ZERO
	_boundary.show()


func _make_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	_hud = PanelContainer.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_theme_stylebox_override("panel", UIStyle.box(Color(0.033, 0.047, 0.052, 0.9), 4, Color(0.33, 0.49, 0.58, 0.8)))
	layer.add_child(_hud)
	_hud.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hud.offset_left = 22
	_hud.offset_top = -258
	_hud.offset_bottom = -80
	var pad := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + edge, 10)
	_hud.add_child(pad)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	pad.add_child(column)
	_summary = UIStyle.label("", 15, UIStyle.TEXT_DIM)
	_summary.custom_minimum_size.x = 350
	column.add_child(_summary)
	var categories := HBoxContainer.new()
	categories.add_theme_constant_override("separation", 13)
	column.add_child(categories)
	for group in BuildingData.GROUPS:
		var tab := UIStyle.label(group.title, 15, UIStyle.TEXT_DIM, true)
		categories.add_child(tab)
		_groups.append(tab)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 5)
	column.add_child(cards)
	for kind in BuildingData.ORDER:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(119, 81)
		cards.add_child(card)
		_cards.append(card)
		var contents := VBoxContainer.new()
		contents.add_theme_constant_override("separation", 0)
		card.add_child(contents)
		var preview_icon := TextureRect.new()
		preview_icon.texture = load("res://assets/icons/build_%s.png" % kind)
		preview_icon.custom_minimum_size = Vector2(110, 42)
		preview_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		contents.add_child(preview_icon)
		var name_label := UIStyle.label(BuildingData.PIECES[kind].title, 15)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		contents.add_child(name_label)
		var cost := UIStyle.label("", 13)
		cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		contents.add_child(cost)
		_costs.append(cost)
	_status = UIStyle.label("", 15)
	_status.clip_text = true
	column.add_child(_status)
	_keys = UIStyle.label("", 14, UIStyle.TEXT_DIM)
	column.add_child(_keys)
	_hud.hide()


func _update_hud(system: BuildingWorld) -> void:
	var wood := interaction.inventory.count(&"wood")
	var stone := interaction.inventory.count(&"stone")
	var zone := system.personal_zone()
	var radius: float = zone.get("radius", BuildingData.RADIUS)
	var zone_label := "First build claims" if zone.is_empty() else "Personal zone ·"
	_summary.text = "Wood %d    Stone %d   •   %s %d m" % [wood, stone, zone_label, roundi(radius)]
	var kind: StringName = BuildingData.ORDER[selected]
	var group_index := _group()
	var group: Dictionary = BuildingData.GROUPS[group_index]
	for i in _groups.size():
		_groups[i].modulate = Color(0.60, 0.86, 1.0) if i == group_index else Color(0.74, 0.79, 0.84)
	for i in _cards.size():
		_cards[i].visible = i >= group.first and i < group.end
		_cards[i].add_theme_stylebox_override("panel", _selected_style if selected == i else _idle_style)
		var data: Dictionary = BuildingData.PIECES[BuildingData.ORDER[i]]
		_costs[i].text = "%d wood  ·  %d stone" % [data.wood, data.stone]
		_costs[i].modulate = Color(1.0, 0.62, 0.52) if wood < int(data.wood) or stone < int(data.stone) else Color(0.70, 0.86, 0.95)
	var reason := String(preview.get("reason", BuildingData.PLACEMENT[kind]))
	_status.text = "Ready to build" if reason.is_empty() else reason
	_status.modulate = Color(0.53, 0.8, 1.0) if reason.is_empty() else Color(1.0, 0.66, 0.56)
	var action := "LMB Install" if kind == BuildingData.DOOR else "R Rotate   LMB Place"
	if BuildingData.is_segment(kind):
		action = "R Flip   LMB Place"
	_keys.text = "[ ] Categories   Wheel Pieces   %s   RMB / Esc Cancel" % action
	var target := interaction.target_interactable as BuildingPiece
	if is_instance_valid(target) and system.is_owner(target, interaction):
		if target.id == _remove_id and Time.get_ticks_msec() < _remove_time:
			_status.text = "Press F again to remove %s" % target.display_name.to_lower()
			_status.modulate = Color(1.0, 0.74, 0.45)
		else:
			_summary.text += "   •   F Remove"


func _try_remove() -> void:
	var target := interaction.target_interactable as BuildingPiece
	var system := _system()
	if not is_instance_valid(target) or not system or not system.is_owner(target, interaction):
		return
	if target.id != _remove_id or Time.get_ticks_msec() >= _remove_time:
		_remove_id = target.id
		_remove_time = Time.get_ticks_msec() + 2500
		return
	_remove_id = 0
	var error := system.remove_piece(target, interaction)
	if error != "":
		Game.toast(error, null, Game.Note.WARN)
	else:
		Game.toast("Construction removed", null, Game.Note.INFO)
