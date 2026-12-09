class_name PlayerInteraction
extends Node
## Owns the player's inventory and the active hotbar slot; shows the selected item in hand.
## Also what the player aims at (crosshair ray): resource info, gathering hits (called by WeaponController when a
## tool swing connects), and E to interact with pickups, crates and carcasses. All items enter the inventory through
## give(), which also drives the HUD notifications.

signal hotbar_changed(index: int)
signal target_changed

const RAY_MASK := 1 | ResourcePickup.LAYER | 16   # world, pickups, creatures (carcasses)
const INFO_REACH := 4.0     ## show name / health of a resource
const HIT_REACH := 2.7      ## tool swings connect (from the eyes)
const USE_REACH := 2.8      ## E on pickups / crates
const DROP_BAG_MODEL := preload("res://assets/models/survival/prop_bag.glb")

var inventory := Inventory.new()
var active_slot := 0
var _plan_override := false

var target_resource: ResourceNode = null
var target_interactable: Node = null
var target_distance := 0.0
var aim_position := Vector3.ZERO
var _wrong_tool_t := 0.0
var _construction_use := false

@onready var player: PlayerController = get_parent()
@onready var body: PlayerBody = get_parent().get_node("Body")
@onready var smoking: SmokingSession = $Smoking


func _ready() -> void:
	body.viewmodel.smoking = smoking
	# Only a fresh player receives the starter rock here.
	for e in PlayerController.RESPAWN_KIT:
		inventory.add_item(e[0], e[1])
	inventory.changed.connect(_refresh_held)
	select_slot(0)


func _unhandled_input(event: InputEvent) -> void:
	if not Game.is_playing():
		return
	for i in Inventory.HOTBAR_SIZE:
		if event.is_action_pressed("hotbar_%d" % (i + 1)):
			select_slot(i)
	if event.is_action_pressed("interact") and is_instance_valid(target_interactable):
		if target_interactable is BuildingPiece and target_interactable.interaction_door():
			_construction_use = true
		else:
			body.reach_down()
			target_interactable.interact(self)
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("use"):
		var s = inventory.get_slot(active_slot)
		if not _plan_override and s != null and s.id == SmokingSession.PACK:
			smoking.use()
			get_viewport().set_input_as_handled()
		elif s != null and Items.get_item(s.id).category == ItemData.Category.CONSUMABLE:
			consume(active_slot)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			select_slot((active_slot + 1) % Inventory.HOTBAR_SIZE)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			select_slot((active_slot + Inventory.HOTBAR_SIZE - 1) % Inventory.HOTBAR_SIZE)


func _physics_process(delta: float) -> void:
	_wrong_tool_t -= delta
	if not Game.is_playing():
		_construction_use = false
		_set_target(null, null, 0.0)
		return
	_scan()
	if _construction_use:
		_construction_use = false
		var piece := target_interactable as BuildingPiece
		if piece and piece.interaction_door():
			piece.interact(self)


func select_slot(i: int) -> void:
	if active_slot != i:
		smoking.cancel()
	_plan_override = false
	active_slot = i
	_refresh_held()
	hotbar_changed.emit(i)


func building_plan_active() -> bool:
	return _plan_override


func toggle_building_plan() -> void:
	if _plan_override:
		put_away_plan()
		return
	smoking.cancel()
	_plan_override = true
	body.viewmodel.handoff(BuildingData.PLAN)


func put_away_plan() -> void:
	if not _plan_override:
		return
	_plan_override = false
	_refresh_held()
	body.viewmodel.handoff(body.viewmodel.wanted_id)


func _refresh_held() -> void:
	if _plan_override:
		return
	var s = inventory.get_slot(active_slot)
	if s == null or s.id != SmokingSession.PACK:
		smoking.cancel()
	elif smoking.stage >= SmokingSession.Stage.HOLD:
		body.set_held_item(SmokingSession.CIGARETTE)
		return
	var id: StringName = &""
	if s != null:
		var d: ItemData = Items.get_item(s.id)
		if d.is_holdable():
			id = s.id
	body.set_held_item(id)


# ---------------------------------------------------------------- aiming

func construction() -> BuildingWorld:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("World/Construction") as BuildingWorld if scene else null


func aim_surface(reach: float) -> Dictionary:
	var cam := player.head.camera
	var from := cam.global_position
	var to := from - cam.global_basis.z * reach
	var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, [player.get_rid()])
	q.collide_with_areas = false
	return player.get_world_3d().direct_space_state.intersect_ray(q)


func _scan() -> void:
	var hit := aim_surface(INFO_REACH)
	if hit.is_empty():
		_set_target(null, null, 0.0)
		return
	aim_position = hit.position
	var dist := player.head.camera.global_position.distance_to(aim_position)
	var col: Object = hit.collider
	var res := ResourceNode.from_hit(col, hit.shape)
	if res and not res.alive:
		res = null
	var inter: Node = null
	if col is Node and col.has_method("interact") and dist <= USE_REACH \
			and (not col.has_method("can_interact") or col.can_interact()):
		inter = col
	_set_target(res, inter, dist)


func _set_target(res: ResourceNode, inter: Node, dist: float) -> void:
	var changed := res != target_resource or inter != target_interactable
	target_resource = res
	target_interactable = inter
	target_distance = dist
	if changed:
		target_changed.emit()


# ---------------------------------------------------------------- gathering

## A tool swing connected (WeaponController): chop / mine the resource under the crosshair. What the hit earns
## goes straight into the inventory ("+14 Wood"). Returns true if a resource node took the hit.
func gather_hit(tool: StringName, hit: Dictionary, dmg_range: Vector2) -> bool:
	var cam_pos := player.head.camera.global_position
	var res := ResourceNode.from_hit(hit.collider, hit.shape)
	if res == null or not res.alive:
		return false
	if res.accepts(tool):
		var got := res.hit(randf_range(dmg_range.x, dmg_range.y), hit.position, hit.normal, cam_pos, tool)
		if got > 0:
			give(res.yield_item, got, {}, Game.Note.HARVEST)
		target_changed.emit()
	else:
		Sfx.play_at("wrong_tool", hit.position, -4.0)
		if _wrong_tool_t <= 0.0:
			_wrong_tool_t = 2.5
			var need: ItemData = Items.get_item(res.tool)
			Game.toast("Requires a %s" % res.tools_text(), need.icon, Game.Note.WARN)
	return true


# ---------------------------------------------------------------- items

## Put items into the inventory with a HUD notification. Returns how many were taken (0 if full).
## `kind` HARVEST: one small notice per gathering hit (not merged with the previous one).
func give(id: StringName, qty: int, extra := {}, kind: int = Game.Note.GAIN) -> int:
	var d: ItemData = Items.get_item(id)
	var left := inventory.add_item(id, qty, extra)
	var got := qty - left
	if got > 0:
		Game.toast("+%d %s" % [got, d.display_name] if d.max_stack > 1 else "+ %s" % d.display_name, d.icon, kind)
	if left > 0:
		Game.toast("Inventory full", null, Game.Note.WARN)
	return got


## Drop `qty` (all if <= 0) of slot i of `inv` in front of the player as a pickup.
func drop(inv: Inventory, i: int, qty := 0) -> bool:
	var s = inv.get_slot(i)
	if s == null:
		return false
	var n: int = s.qty if qty <= 0 else mini(qty, s.qty)
	var extra := Inventory.extra_of(s)
	var id: StringName = s.id
	if id == SmokingSession.PACK and inv == inventory:
		var world := construction()
		return world != null and world.drop_packet(self, i, n, extra)
	inv.take_from(i, n)
	spawn_dropped_item(id, n, extra)
	Sfx.play("cloth", -6.0)
	return true


func spawn_dropped_item(id: StringName, qty: int, extra: Dictionary) -> void:
	var item := Items.get_item(id)
	var model_override: PackedScene = DROP_BAG_MODEL
	if item and item.category == ItemData.Category.WEAPON and item.pickup_model:
		model_override = null
	var pk := ResourcePickup.create(id, qty, extra, model_override)
	get_tree().current_scene.add_child(pk)
	var cam := player.head.camera
	var fwd := -player.global_basis.z
	pk.global_position = cam.global_position + fwd * 0.7 + Vector3.DOWN * 0.35
	pk.linear_velocity = fwd * 2.2 + Vector3.UP * 1.2


## Eat / use a consumable from slot i.
func consume(i: int) -> bool:
	var s = inventory.get_slot(i)
	if s == null:
		return false
	var d: ItemData = Items.get_item(s.id)
	if d.category != ItemData.Category.CONSUMABLE:
		return false
	var st := player.stats
	for k in d.restore:
		match k:
			"health": st.health = minf(st.max_health, st.health + d.restore[k])
			"food": st.food = minf(st.max_food, st.food + d.restore[k])
			"water": st.water = minf(st.max_water, st.water + d.restore[k])
	inventory.take_from(i, 1)
	Sfx.play("cloth", -4.0)
	Game.toast("Used %s" % d.display_name, d.icon, Game.Note.INFO)
	return true
