class_name BuildingPiece
extends AnimatableBody3D
## The saved structure is the authority. Models and collision are rebuilt from its type.

var manager: BuildingWorld
var record: Dictionary
var id: int
var kind: StringName
var inventory: Inventory
var display_name: String
var _model: Node3D
var _boxes: Array[CollisionShape3D] = []
var _lid: Node3D
var _door_shape: CollisionShape3D
var _lock_mount: Node3D
var _swing: Tween
var _lid_tween: Tween
var _blast_tween: Tween
var _blast_rest := Vector3.ZERO


func setup(system: BuildingWorld, data: Dictionary) -> void:
	manager = system
	record = data
	id = int(record.id)
	kind = StringName(record.kind)
	display_name = BuildingData.PIECES[kind].title
	name = "Construction_%d" % id
	position = BuildingSave.unpack_position(record.position)
	rotation.y = float(record.yaw)
	if kind == BuildingData.STORAGE:
		inventory = Inventory.new(BuildingData.STORAGE_SLOTS, false)
		BuildingSave.restore_slots(inventory, record.get("slots", []))


func _ready() -> void:
	sync_to_physics = false
	collision_layer = 1
	collision_mask = 0
	var legacy := not record.has("supports")
	_model = BuildingData.model(kind, legacy).instantiate() as Node3D
	add_child(_model)
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = 125.0
	match kind:
		BuildingData.FOUNDATION:
			_add_box(Vector3(BuildingData.TILE, 0.15, BuildingData.TILE), Vector3(0, -0.075, 0))
		BuildingData.ROOF:
			_add_box(Vector3(BuildingData.TILE, 0.225, BuildingData.TILE), Vector3(0, 0.1125, 0))
		BuildingData.WALL:
			if legacy:
				_add_box(Vector3(2.39, 2.54, 0.23), Vector3(0, 1.03, 0))
			else:
				_add_box(Vector3(2.4, BuildingData.WALL_TOP, 0.22), Vector3.UP * BuildingData.WALL_TOP * 0.5)
		BuildingData.FRAME:
			for x in [-0.88, 0.88]:
				if legacy:
					_add_box(Vector3(0.63, 2.54, 0.24), Vector3(x, 1.03, 0))
				else:
					_add_box(Vector3(0.64, BuildingData.WALL_TOP, 0.23), Vector3(x, BuildingData.WALL_TOP * 0.5, 0))
			_add_box(Vector3(1.12, 0.26, 0.24), Vector3(0, 2.18 if legacy else 2.19, 0))
		BuildingData.DOOR:
			_door_shape = _add_box(Vector3(1.055, 2.01, 0.16), Vector3.ZERO)
			_set_swing(BuildingData.DOOR_OPEN if record.open else 0.0)
			refresh_lock()
		BuildingData.STORAGE:
			_add_box(Vector3(1.76, 0.81, 1.0), Vector3(0, 0.36, 0))
			_lid = _model.find_child("Lid", true, false) as Node3D
			inventory.changed.connect(_on_inventory_changed)


func _add_box(size: Vector3, center: Vector3) -> CollisionShape3D:
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.position = center
	collider.shape = box
	add_child(collider)
	_boxes.append(collider)
	return collider


func attachment_root() -> Node3D:
	return _model if kind == BuildingData.DOOR else self


func blast_distance(point: Vector3) -> float:
	var closest := INF
	for box in _boxes:
		var half := (box.shape as BoxShape3D).size * 0.5
		var local := box.to_local(point)
		closest = minf(closest, local.distance_to(local.clamp(-half, half)))
	return closest


func health() -> float:
	return float(record.get("health", BuildingData.PIECES[kind].health))


func _set_swing(angle: float) -> void:
	if _blast_tween and _blast_tween.is_running():
		_blast_tween.kill()
	var swing_basis := Basis(Vector3.UP, angle)
	_model.transform = Transform3D(swing_basis, BuildingData.DOOR_HINGE)
	_door_shape.transform = Transform3D(swing_basis, BuildingData.DOOR_HINGE + swing_basis * BuildingData.DOOR_CENTER)


func animate_door() -> void:
	if _swing:
		_swing.kill()
	_swing = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	var target := BuildingData.DOOR_OPEN if record.open else 0.0
	_swing.tween_method(_set_swing, _model.rotation.y, target, 0.38).set_trans(Tween.TRANS_SINE)
	Sfx.play_at("crate_open", global_position, -4.0, 0.03)


func door_busy() -> bool:
	return _swing != null and _swing.is_running()


func refresh_lock() -> void:
	if _lock_mount or not record.has("lock_owner"):
		return
	_lock_mount = Node3D.new()
	_lock_mount.name = "LockMount"
	_model.add_child(_lock_mount)
	var model := BuildingData.model(BuildingData.LOCK)
	for side in [-1.0, 1.0]:
		var plate := model.instantiate() as Node3D
		plate.position = BuildingData.LOCK_MOUNT * Vector3(1, 1, side)
		plate.rotation.y = PI if side < 0.0 else 0.0
		_lock_mount.add_child(plate)


func lock_hit(point: Vector3) -> bool:
	if not _lock_mount:
		return false
	var offset := _model.to_local(point) - BuildingData.LOCK_MOUNT
	return absf(offset.x) <= 0.085 and absf(offset.y) <= 0.105


func react_to_blast(normal: Vector3, broken: bool) -> void:
	if _blast_tween and _blast_tween.is_running():
		_blast_tween.kill()
		_model.position = _blast_rest
	if broken and _swing:
		_swing.kill()
	_blast_rest = _model.position
	var shove := global_basis.inverse() * -normal * (0.095 if broken else 0.035)
	_blast_tween = create_tween()
	_blast_tween.tween_property(_model, "position", _blast_rest + shove, 0.048).set_trans(Tween.TRANS_QUAD)
	if not broken:
		_blast_tween.tween_property(_model, "position", _blast_rest, 0.23).set_trans(Tween.TRANS_SPRING)


func can_interact() -> bool:
	return manager.pieces.get(id) == self


func interaction_door() -> BuildingPiece:
	if kind == BuildingData.DOOR:
		return self
	return manager.door_for(id) if kind == BuildingData.FRAME else null


func interact_prompt() -> String:
	var door := interaction_door()
	if door:
		return manager.door_prompt(door, self)
	if not manager.is_owner(self):
		return "%s (private)" % display_name
	return "Open large wooden box" if kind == BuildingData.STORAGE else display_name


func interact(who: PlayerInteraction) -> void:
	if not can_interact():
		return
	var door := interaction_door()
	if door:
		manager.use_door(door, who)
	elif not manager.is_owner(self, who):
		Game.toast("This construction is private", null, Game.Note.WARN)
	elif kind == BuildingData.STORAGE:
		Game.open_container(self)
		if Game.container == self:
			_move_lid(-1.39)
			Sfx.play_at("crate_open", global_position, -2.0, 0.035)


func on_closed() -> void:
	_move_lid(0.0)


func _move_lid(angle: float) -> void:
	if _lid:
		if _lid_tween:
			_lid_tween.kill()
		_lid_tween = create_tween()
		_lid_tween.tween_property(_lid, "rotation:x", angle, 0.3).set_trans(Tween.TRANS_SINE)


func is_empty() -> bool:
	return inventory == null or inventory.slots.all(func(slot): return slot == null)


func _on_inventory_changed() -> void:
	record.slots = inventory.slots.duplicate(true)
	manager.mark_dirty()
