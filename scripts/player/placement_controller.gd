class_name PlacementController
extends Node
## Draws the selected deployable's placement preview.
## Sleeping bags use RespawnSystem. Satchels use the construction authority.

const REACH := 4.0
const MIN_DIST := 1.3          ## horizontal metres in front of the player (never on top of him)
const ROT_STEP := PI / 4.0

var _ghost: Node3D
var _ghost_item: StringName
var _ghost_meshes: Array[Node]
var _satchel_requested := false
var _label: Label3D
var _ok_mat := StandardMaterial3D.new()
var _bad_mat := StandardMaterial3D.new()
var _rot := 0.0
var _xf := Transform3D.IDENTITY
var _reason := ""
var _pending := false
var _pending_slot := -1

@onready var player: PlayerController = get_parent()
@onready var interaction: PlayerInteraction = get_parent().get_node("Interaction")


func _ready() -> void:
	name = "Placement"
	for m in [_ok_mat, _bad_mat]:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = false
	_ok_mat.albedo_color = Color(0.35, 0.95, 0.4, 0.42)
	_bad_mat.albedo_color = Color(1.0, 0.25, 0.2, 0.42)


## The placeable item in the selected hotbar slot, or &"".
func active_item() -> StringName:
	if interaction.building_plan_active():
		return &""
	var s = interaction.inventory.get_slot(interaction.active_slot)
	if s == null:
		return &""
	var d: ItemData = Items.get_item(s.id)
	return s.id if d and d.placeable else &""


func is_valid() -> bool:
	return _ghost != null and _ghost.visible and _reason == ""


func _process(_delta: float) -> void:
	var id := active_item()
	if id == BuildingData.SATCHEL:
		return
	_satchel_requested = false
	if id == &"" or not Game.is_playing() or player.stats.dead:
		if _ghost:
			_ghost.hide()
		return
	_update_spot()
	_draw_preview(id)


func _physics_process(_delta: float) -> void:
	if active_item() != BuildingData.SATCHEL:
		return
	if Game.is_playing() and not player.stats.dead and _update_satchel():
		_draw_preview(BuildingData.SATCHEL)
	else:
		_satchel_requested = false
		if _ghost:
			_ghost.hide()


func _draw_preview(id: StringName) -> void:
	if _ghost == null or _ghost_item != id:
		_make_ghost(id)
	_ghost.visible = true
	_ghost.global_transform = _xf
	var mat := _ok_mat if _reason == "" else _bad_mat
	for mesh: MeshInstance3D in _ghost_meshes:
		mesh.material_override = mat
	var instruction := "LMB  attach" if id == BuildingData.SATCHEL else "LMB  place     R  rotate"
	_label.text = instruction if _reason == "" else _reason
	_label.modulate = Color(0.85, 1.0, 0.85) if _reason == "" else Color(1.0, 0.55, 0.5)


func _update_satchel() -> bool:
	var world := get_tree().current_scene.get_node_or_null("World") as World
	var raids := world.construction.raids if world and world.construction else null
	if _satchel_requested:
		_satchel_requested = false
		var error := raids.place(interaction) if raids else "Raiding is unavailable in this session"
		if error != "":
			Game.toast(error, null, Game.Note.WARN)
		else:
			Game.toast("Satchel armed. Stand clear.", Items.get_item(BuildingData.SATCHEL).icon)
			return false
	if not raids:
		return false
	var spot := raids.candidate(interaction)
	_reason = spot.reason
	if not spot.has("xf"):
		return false
	_xf = spot.xf
	return true


func _make_ghost(id: StringName) -> void:
	if _ghost:
		_ghost.hide()
		_ghost.queue_free()
	_ghost_item = id
	var model := Items.get_item(id).held_model if id == BuildingData.SATCHEL else SleepingBag.MODEL
	_ghost = model.instantiate() as Node3D
	_ghost.name = "PlacementPreview"
	_ghost_meshes = _ghost.find_children("*", "MeshInstance3D", true, false)
	for mesh: MeshInstance3D in _ghost_meshes:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0011
	_label.font_size = 28
	_label.outline_size = 8
	_label.position = Vector3(0, 0.34 if id == BuildingData.SATCHEL else 0.7, 0)
	_ghost.add_child(_label)
	get_tree().current_scene.add_child(_ghost)


## Where the preview goes: the ground under the crosshair (within reach), at least MIN_DIST in front.
func _update_spot() -> void:
	var cam := player.head.camera
	var from := cam.global_position
	var dir := -cam.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * REACH, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	var p: Vector3
	if not hit.is_empty():
		p = hit.position
	else:
		var flat := Vector3(dir.x, 0.0, dir.z).normalized()
		p = player.global_position + flat * 2.6
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var rel := p - player.global_position
	var ahead := rel.dot(fwd)
	if ahead < MIN_DIST:
		p += fwd * (MIN_DIST - ahead)
	var world := get_tree().current_scene.get_node_or_null("World") as World
	if world and world.map:
		p.y = world.map.height_at(p.x, p.z)
	_xf = Transform3D(Basis(Vector3.UP, player.rotation.y + _rot), p)
	_reason = SleepingBag.check_spot(world, _xf, player.get_world_3d().direct_space_state)
	if _reason == "" and from.distance_to(p) > REACH + 0.8:
		_reason = "Too far away"
	if _reason == "" and _pending:
		_reason = "Placing..."


func _unhandled_input(event: InputEvent) -> void:
	var id := active_item()
	if not Game.is_playing() or id == &"":
		return
	if id == BuildingData.SATCHEL:
		if event.is_action_pressed("use"):
			_satchel_requested = true
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("reload"):
		_rot = wrapf(_rot + ROT_STEP, -PI, PI)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("use"):
		get_viewport().set_input_as_handled()
		place()


## Try to place the selected item at the previewed spot. Returns true if the request went out.
func place() -> bool:
	if _pending or active_item() != SleepingBag.ITEM:
		return false
	_update_spot()
	if _reason != "":
		Game.toast(_reason, null, Game.Note.WARN)
		return false
	var rs := RespawnSystem.find(self)
	if rs == null:
		return false
	if not rs.place_result.is_connected(_on_place_result):
		rs.place_result.connect(_on_place_result)
	_pending = true
	_pending_slot = interaction.active_slot
	interaction.inventory.take_from(_pending_slot, 1)
	rs.request_place(_xf)
	return true


func _on_place_result(ok: bool, reason: String) -> void:
	if not _pending:
		return
	_pending = false
	if ok:
		Sfx.play("cloth", -2.0, 0.05)
		Game.toast("Sleeping bag placed: you can respawn here", Items.get_item(SleepingBag.ITEM).icon, Game.Note.INFO)
	else:
		var left := interaction.inventory.add_item(SleepingBag.ITEM, 1)
		if left > 0:
			interaction.spawn_dropped_item(SleepingBag.ITEM, left, {})
		Game.toast(reason if reason != "" else "Can't place here", null, Game.Note.WARN)


func _exit_tree() -> void:
	if _ghost and is_instance_valid(_ghost):
		_ghost.queue_free()
