class_name BuildingRaids
extends Node3D
## The construction authority owns placement, fuse deadlines and the atomic damage save.

var manager: BuildingWorld
var _models: Dictionary = {}
var _next_ember: Dictionary = {}
var _retry_at := 0.0
const MAX_VISIBLE_BREAKS := 5


func restore() -> void:
	for key in manager.state.charges:
		_show_charge(key)
	set_physics_process(not _models.is_empty())


func has_attachment(piece_id: int) -> bool:
	for charge: Dictionary in manager.state.charges.values():
		if int(charge.target) == piece_id:
			return true
	return false


func candidate(who: PlayerInteraction) -> Dictionary:
	if not manager.supported() or who.player != manager._player or who.player.stats.dead:
		return {"reason": "Raiding is unavailable in this session"}
	if manager.state.has("unreadable"):
		return {"reason": "The building save could not be loaded"}
	var hit := who.aim_surface(BuildingData.SATCHEL_REACH)
	var piece := hit.get("collider") as BuildingPiece
	if not piece or manager.pieces.get(piece.id) != piece:
		return {"reason": "Aim at a nearby building piece"}
	var normal: Vector3 = hit.normal
	var up := Vector3.UP if absf(normal.y) < 0.9 else who.player.global_basis.z
	var right := up.cross(normal).normalized()
	var basis := Basis(right, normal.cross(right), normal)
	var depth := BuildingData.SATCHEL_SURFACE_OFFSET
	if piece.kind == BuildingData.DOOR:
		depth -= 0.029
	var xf := Transform3D(basis, hit.position + normal * depth)
	var reason := ""
	var box := piece.shape_owner_get_owner(piece.shape_find_owner(hit.shape)) as CollisionShape3D
	var size := (box.shape as BoxShape3D).size * 0.5 + Vector3.ONE * 0.006
	for x in [-0.115, 0.115]:
		for y in [-0.16, 0.16]:
			var corner := box.to_local(hit.position + basis.x * x + basis.y * y)
			if absf(corner.x) > size.x or absf(corner.y) > size.y or absf(corner.z) > size.z:
				reason = "Aim at a larger flat area"
	if manager.state.charges.size() >= BuildingData.MAX_ACTIVE_SATCHELS:
		reason = "Wait for the placed charges to detonate"
	for model: Node3D in _models.values():
		if model.global_position.distance_squared_to(xf.origin) < 0.27 * 0.27:
			return {"reason": "Too close to another charge"}
	return {"piece": piece, "xf": xf, "reason": reason}


func place(who: PlayerInteraction) -> String:
	if not Game.is_playing() or who.body.held_item() != BuildingData.SATCHEL:
		return "Equip a satchel charge"
	var inventory := who.inventory
	var slot = inventory.get_slot(who.active_slot)
	if slot == null or slot.id != BuildingData.SATCHEL or slot.qty < 1:
		return "Equip a satchel charge"
	var spot := candidate(who)
	if spot.reason != "":
		return spot.reason
	var piece: BuildingPiece = spot.piece
	var xf: Transform3D = spot.xf
	var space := piece.get_world_3d().direct_space_state
	if manager._blocked(space, xf, Vector3(0.23, 0.32, 0.153), [piece.get_rid()]):
		return "The charge needs a clear surface"
	var local := piece.attachment_root().global_transform.affine_inverse() * xf
	var state := manager.state
	var charge_id := int(state.next_id)
	var key := str(charge_id)
	state.charges[key] = {"target": piece.id, "owner": manager.owner_id(),
		"fuse_end": Time.get_unix_time_from_system() + BuildingData.SATCHEL_FUSE, "xf": _pack_transform(local)}
	state.next_id = charge_id + 1
	var previous := inventory.slots.duplicate(true)
	inventory.set_block_signals(true)
	inventory.take_from(who.active_slot, 1)
	inventory.set_block_signals(false)
	if not manager._save_state():
		state.next_id = charge_id
		state.charges.erase(key)
		inventory.slots = previous
		return "Couldn't save the charge"
	_show_charge(key)
	set_physics_process(true)
	inventory.changed.emit()
	Sfx.play_at("cloth", xf.origin, -5.0)
	return ""


func _show_charge(key: String) -> void:
	var charge: Dictionary = manager.state.charges[key]
	var piece: BuildingPiece = manager.pieces.get(int(charge.target))
	var model := Items.get_item(BuildingData.SATCHEL).held_model.instantiate() as Node3D
	model.name = "Satchel_" + key
	var parent := piece.attachment_root() if piece else self
	parent.add_child(model)
	model.transform = _unpack_transform(charge.xf)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = 85.0
	_models[key] = model
	_next_ember[key] = 0.0


func _physics_process(_delta: float) -> void:
	if not manager.supported() or Game.state == Game.State.LOADING or not is_instance_valid(manager._player):
		return
	var now := Time.get_unix_time_from_system()
	if now < _retry_at:
		return
	for key: String in manager.state.charges.keys():
		var charge: Dictionary = manager.state.charges[key]
		var model: Node3D = _models[key]
		if now >= float(charge.fuse_end):
			if not _detonate(key, model.global_transform):
				_retry_at = now + 1.0
				return
		elif now >= float(_next_ember[key]) and manager._player.global_position.distance_squared_to(model.global_position) < 625.0:
			var tip := model.to_global(Vector3(0.012, 0.144, 0.025))
			if DisplayServer.get_name() != "headless":
				ImpactFX.satchel_ember(self, tip)
			Sfx.play_at("satchel_fuse", tip, -14.0, 0.05)
			_next_ember[key] = now + 0.58
	set_physics_process(not _models.is_empty())


func _detonate(key: String, xf: Transform3D) -> bool:
	var state := manager.state
	var target := int(state.charges[key].target)
	var changed := {}
	var destroyed := {}
	for piece: BuildingPiece in manager.pieces.values():
		if piece.id != target and piece.global_position.distance_to(xf.origin) > BuildingData.SATCHEL_RADIUS + 2.6:
			continue
		var falloff := 1.0 if piece.id == target else 0.75 * (1.0 - piece.blast_distance(xf.origin) / BuildingData.SATCHEL_RADIUS)
		if falloff <= 0.0:
			continue
		var resistance: float = BuildingData.PIECES[piece.kind].blast_resistance
		var remaining := piece.health() - BuildingData.SATCHEL_DAMAGE * falloff * (1.0 - resistance)
		if remaining <= 0.0:
			destroyed[piece.id] = true
		else:
			var record := piece.record.duplicate()
			record.health = remaining
			changed[str(piece.id)] = record
	_collapse_dependents(destroyed)

	var previous_pieces: Dictionary = state.pieces
	var previous_charges: Dictionary = state.charges
	state.pieces = previous_pieces.duplicate()
	state.pieces.merge(changed, true)
	for id in destroyed:
		state.pieces.erase(str(id))
	state.charges = previous_charges.duplicate()
	state.charges.erase(key)
	var detached := {}
	for other: String in state.charges:
		var charge: Dictionary = state.charges[other]
		if destroyed.has(int(charge.target)):
			var model: Node3D = _models[other]
			var saved := charge.duplicate()
			saved.target = 0
			saved.xf = _pack_transform(global_transform.affine_inverse() * model.global_transform)
			state.charges[other] = saved
			detached[other] = true
	if not manager._save_state():
		state.pieces = previous_pieces
		state.charges = previous_charges
		return false

	for other in detached:
		(_models[other] as Node3D).reparent(self)
	var rendered := DisplayServer.get_name() != "headless"
	var break_order := destroyed.keys()
	if destroyed.has(target):
		break_order.erase(target)
		break_order.push_front(target)
	var visible_breaks := 0
	for id: int in break_order:
		var piece: BuildingPiece = manager.pieces[id]
		if rendered and visible_breaks < MAX_VISIBLE_BREAKS \
				and manager._player.global_position.distance_squared_to(piece.global_position) < 34.0 * 34.0:
			visible_breaks += 1
			manager._despawn(piece, true)
			piece.record.health = 0.0
			piece.react_to_blast(xf.basis.z, true)
			var sequence := piece.create_tween()
			sequence.tween_interval(BuildingBreakFX.BREAK_TIME)
			sequence.tween_callback(_finish_break.bind(piece, xf))
		else:
			manager._despawn(piece)
	for piece_key: String in changed:
		var piece: BuildingPiece = manager.pieces.get(int(piece_key))
		if piece:
			piece.record = changed[piece_key]
			if rendered and piece.id == target:
				piece.react_to_blast(xf.basis.z, false)
				ImpactFX.wood_chips(self, xf.origin, xf.basis.z)
	(_models[key] as Node3D).queue_free()
	_models.erase(key)
	_next_ember.erase(key)
	_explosion_feedback(xf)
	return true


func _finish_break(piece: BuildingPiece, xf: Transform3D) -> void:
	piece.collision_layer = 0
	BuildingBreakFX.break_piece(self, piece, xf)
	var impact := piece.global_position + Vector3.UP * (1.1 if BuildingData.is_segment(piece.kind) or piece.kind == BuildingData.DOOR else 0.1)
	ImpactFX.timber_break(self, impact)
	piece.hide()
	piece.queue_free()


func _collapse_dependents(destroyed: Dictionary) -> void:
	if destroyed.is_empty():
		return
	var pending := destroyed.keys()
	var dependents := {}
	for piece: BuildingPiece in manager.pieces.values():
		if piece.kind == BuildingData.FOUNDATION:
			continue
		for id in _supports(piece):
			if not dependents.has(int(id)):
				dependents[int(id)] = []
			dependents[int(id)].append(piece.id)
	while not pending.is_empty():
		var support: int = pending.pop_back()
		for id: int in dependents.get(support, []):
			if not destroyed.has(id):
				destroyed[id] = true
				pending.append(id)


func _supports(piece: BuildingPiece) -> Array:
	if piece.kind == BuildingData.DOOR:
		return [int(piece.record.frame)]
	if piece.record.has("supports"):
		return piece.record.supports
	# Older saves placed walls around a foundation without recording its ID.
	var position := piece.global_position
	var flat := manager._tile(position)
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
		var floor_piece: BuildingPiece = manager.floors.get(flat + offset)
		if not floor_piece or floor_piece.record.owner != piece.record.owner:
			continue
		var delta := position - floor_piece.global_position
		var vertical := BuildingData.WALL_TOP if piece.kind == BuildingData.ROOF else 0.0
		if absf(delta.x) <= BuildingData.GRID + 0.04 and absf(delta.z) <= BuildingData.GRID + 0.04 \
				and absf(delta.y - vertical) < 0.27:
			return [floor_piece.id]
	return []


func _explosion_feedback(xf: Transform3D) -> void:
	var pos := xf.origin
	var distance := manager._player.global_position.distance_to(pos)
	if distance < 65.0:
		Sfx.play_at("satchel_blast", pos, 0.0, 0.03)
		if distance < 34.0 and DisplayServer.get_name() != "headless":
			ImpactFX.satchel_explosion(self, pos, xf.basis.z)
		if distance < 18.0:
			manager._player.head.shake(0.92 * (1.0 - distance / 18.0))
	Animal.broadcast_noise(get_tree(), pos, 70.0)
	Soldier.broadcast_noise(get_tree(), pos, 70.0)


static func _pack_transform(xf: Transform3D) -> Array:
	return [BuildingSave.pack_position(xf.origin), BuildingSave.pack_position(xf.basis.get_euler())]


static func _unpack_transform(data: Array) -> Transform3D:
	return Transform3D(Basis.from_euler(BuildingSave.unpack_position(data[1])), BuildingSave.unpack_position(data[0]))
