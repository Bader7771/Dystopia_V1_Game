class_name BuildingWorld
extends Node3D
## Construction rules, ownership and the joint save for the base and its owner's inventory.

var world: World
var raids: BuildingRaids
var state: Dictionary
var pieces: Dictionary = {}
var doors: Dictionary = {}  # doorway id -> door
var floors: Dictionary = {} # foundation tile -> piece
var roofs: Dictionary = {}  # roof tile -> piece
var segments: Dictionary = {} # edge coordinates and axis -> wall or doorway
var _player: PlayerController
var _dirty := false
var _queued_save := false
var _protected: Array[Vector3] = []
var _natural_sites := SpatialGrid.new()


func setup(w: World) -> void:
	world = w
	name = "Construction"
	state = BuildingSave.read()
	state.merge({"version": BuildingSave.VERSION, "seed": Game.session_seed, "next_id": 1,
		"zones": {}, "pieces": {}, "profiles": {}, "charges": {}, "packet_pickups": {}})
	if not supported():
		return
	for node in get_tree().get_nodes_in_group("loot"):
		if node is Node3D:
			_protected.append(node.global_position)
	for point in world.respawn.beach.points:
		_protected.append(point.origin)
	# World resources are regenerated on each launch. Their original footprints must stay clear.
	for tree in world.resources.trees:
		var trunk: CollisionShape3D = tree.rec.shape
		_natural_sites.add(tree.world_position(), (trunk.shape as CylinderShape3D).radius * trunk.global_basis.x.length())
	for deposit in world.resources.deposits:
		var bounds := deposit.mesh_inst.global_transform * deposit.mesh_inst.get_aabb()
		_natural_sites.add(bounds.get_center(), maxf(bounds.size.x, bounds.size.z) * 0.5)
	for bush: Node3D in get_tree().get_nodes_in_group("cloth_bushes"):
		_natural_sites.add(bush.global_position, 0.45)
	for id in state.pieces:
		var data: Dictionary = state.pieces[id]
		if BuildingData.PIECES.has(StringName(data.kind)):
			_spawn(data)
	raids = BuildingRaids.new()
	raids.name = "Raids"
	raids.manager = self
	add_child(raids)
	raids.restore()
	if not state.has("unreadable"):
		for key: String in state.packet_pickups:
			_spawn_packet_pickup(key, state.packet_pickups[key])
		if not state.get("taken_camp_packet", false) and not world.loot.crates.is_empty():
			var camp_crate := world.loot.crates[0]
			var pos := camp_crate.global_position + Vector3.UP * 0.61
			_spawn_packet_pickup("camp", {"position": BuildingSave.pack_position(pos),
				"qty": 1, "cigarettes": SmokingSession.CAPACITY})


func supported() -> bool:
	return multiplayer.multiplayer_peer is OfflineMultiplayerPeer


func bind_player(player: PlayerController) -> void:
	if not supported():
		return
	_player = player
	var interaction := player.get_node("Interaction") as PlayerInteraction
	var crafting := player.get_node("Crafting") as CraftingQueue
	var profile: Dictionary = state.profiles.get(owner_id(), {})
	if not profile.is_empty():
		BuildingSave.restore_slots(interaction.inventory, profile.get("slots", []))
		for data in profile.get("crafts", []):
			var recipe := crafting.recipe_for(StringName(data.id))
			if recipe and int(data.count) > 0:
				var job := CraftingQueue.Job.new()
				job.recipe = recipe
				job.count = int(data.count)
				job.progress = clampf(float(data.progress), 0.0, recipe.time)
				crafting.jobs.append(job)
		interaction.inventory.changed.emit()
		crafting.queue_changed.emit()
	interaction.inventory.changed.connect(mark_dirty)
	crafting.queue_changed.connect(mark_dirty)


func drop_packet(who: PlayerInteraction, index: int, quantity: int, extra: Dictionary) -> bool:
	if not supported() or who.player != _player or state.has("unreadable"):
		return false
	var cam := who.player.head.camera
	var direction := -who.player.global_basis.z
	var target := cam.global_position + direction * 0.9
	var space := world.get_world_3d().direct_space_state
	var reach := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam.global_position, target, 1, [_player.get_rid()]))
	if not reach.is_empty():
		target = reach.position - direction * 0.12
	var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(target, target - Vector3.UP * 3.0, 1, [_player.get_rid()]))
	if ground.is_empty():
		Game.toast("Stand near solid ground to drop the packet", null, Game.Note.WARN)
		return false
	var key := str(int(state.next_id))
	var record := {"position": BuildingSave.pack_position(ground.position + Vector3.UP * 0.061),
		"qty": quantity, "cigarettes": SmokingSession.remaining(extra)}
	var inventory := who.inventory
	var before := inventory.slots.duplicate(true)
	inventory.set_block_signals(true)
	inventory.take_from(index, quantity)
	inventory.set_block_signals(false)
	state.packet_pickups[key] = record
	state.next_id = int(key) + 1
	if not _save_state():
		inventory.slots = before
		state.packet_pickups.erase(key)
		state.next_id = int(key)
		return false
	_spawn_packet_pickup(key, record)
	inventory.changed.emit()
	Sfx.play("cloth", -6.0)
	return true


func _spawn_packet_pickup(key: String, record: Dictionary) -> void:
	var pickup := ResourcePickup.create(SmokingSession.PACK, int(record.qty),
		{"cigarettes": SmokingSession.remaining(record)})
	pickup.claim = _claim_packet.bind(key)
	pickup.freeze = true
	add_child(pickup)
	pickup.global_position = BuildingSave.unpack_position(record.position)


func _claim_packet(who: PlayerInteraction, quantity: int, extra: Dictionary, key: String) -> int:
	if not supported() or who.player != _player or state.has("unreadable"):
		return 0
	var camp := key == "camp"
	if (camp and state.get("taken_camp_packet", false)) or (not camp and not state.packet_pickups.has(key)):
		return 0
	var inv := who.inventory
	var original := inv.slots.duplicate(true)
	inv.set_block_signals(true)
	var left := inv.add_item(SmokingSession.PACK, quantity, extra)
	inv.set_block_signals(false)
	if left == quantity:
		Game.toast("Inventory full", null, Game.Note.WARN)
		return 0
	var pickup: Dictionary = {} if camp else state.packet_pickups[key].duplicate()
	if camp:
		state.taken_camp_packet = true
	elif left == 0:
		state.packet_pickups.erase(key)
	else:
		state.packet_pickups[key].qty = left
	if not _save_state():
		inv.slots = original
		if camp:
			state.erase("taken_camp_packet")
		else:
			state.packet_pickups[key] = pickup
		Game.toast("Couldn't save the pickup", null, Game.Note.WARN)
		return 0
	inv.changed.emit()
	Game.toast("+ Cigarette Packet", Items.get_item(SmokingSession.PACK).icon, Game.Note.GAIN)
	return quantity - left


func owner_id() -> String:
	return Game.player_name


func is_owner(piece: BuildingPiece, who: PlayerInteraction = null) -> bool:
	return supported() and piece.record.owner == owner_id() and (who == null or who.player == _player)


func personal_zone() -> Dictionary:
	return state.zones.get(owner_id(), {})


func door_for(frame_id: int) -> BuildingPiece:
	return doors.get(frame_id)


func _spawn(record: Dictionary) -> void:
	var piece := BuildingPiece.new()
	piece.setup(self, record)
	pieces[piece.id] = piece
	if piece.kind == BuildingData.DOOR:
		doors[int(record.frame)] = piece
	add_child(piece)
	match piece.kind:
		BuildingData.FOUNDATION:
			floors[_tile(piece.global_position)] = piece
			world.vegetation.set_foundation_cover(piece.global_position, BuildingData.GRID, true)
		BuildingData.ROOF: roofs[_tile(piece.global_position)] = piece
		BuildingData.WALL, BuildingData.FRAME: segments[_edge_key(piece.global_transform)] = piece
	world.streamer.register_construction(piece)


func _horizontal(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _footprint(xf: Transform3D, size: Vector2) -> Array[Vector3]:
	var x := xf.basis.x * size.x * 0.5
	var z := xf.basis.z * size.y * 0.5
	var p := xf.origin
	return [p, p + x, p - x, p + z, p - z, p + x + z, p + x - z, p - x + z, p - x - z]


func _footprint_rect(xf: Transform3D, size: Vector2) -> Rect2:
	var corners := _footprint(xf, size)
	var rect := Rect2(_horizontal(corners[0]), Vector2.ZERO)
	for point in corners:
		rect = rect.expand(_horizontal(point))
	return rect


func _zone_error(points: Array[Vector3], center: Vector3) -> String:
	var personal := personal_zone()
	for name in state.zones:
		if name == owner_id():
			continue
		var zone: Dictionary = state.zones[name]
		var other := _horizontal(BuildingSave.unpack_position(zone.center))
		var radius := float(zone.radius)
		for point in points:
			if other.distance_to(_horizontal(point)) < radius:
				return "Another player's building zone"
		if personal.is_empty() and other.distance_to(_horizontal(center)) < radius + BuildingData.RADIUS:
			return "Too close to another player's building zone"
	if not personal.is_empty():
		var anchor := _horizontal(BuildingSave.unpack_position(personal.center))
		for point in points:
			if anchor.distance_to(_horizontal(point)) > float(personal.radius) + 0.001:
				return "Outside your building zone"
	return ""


func _blocked(space: PhysicsDirectSpaceState3D, xf: Transform3D, size: Vector3, ignore: Array[RID]) -> bool:
	var shape := BoxShape3D.new()
	shape.size = size
	var query := PhysicsShapeQueryParameters3D.new()
	query.transform = xf
	query.shape = shape
	query.collision_mask = 1 | ResourcePickup.LAYER | 16
	query.exclude = ignore
	return not space.intersect_shape(query, 1).is_empty()


func _near_player(piece: BuildingPiece, who: PlayerInteraction) -> bool:
	return is_owner(piece, who) and Game.is_playing() and not who.player.stats.dead \
		and who.player.head.camera.global_position.distance_to(piece.global_position + Vector3.UP * 0.6) < 3.7


func _door_clear(xf: Transform3D, space: PhysicsDirectSpaceState3D, ignore: Array[RID]) -> bool:
	for i in range(6):
		var angle := BuildingData.DOOR_OPEN * i / 5.0
		var swing := Basis(Vector3.UP, angle)
		var at := xf * Transform3D(swing, BuildingData.DOOR_HINGE + swing * BuildingData.DOOR_CENTER)
		if _blocked(space, at, Vector3(1.055, 1.99, 0.19), ignore):
			return false
	return true


func _door_clearance(xf: Transform3D) -> Rect2:
	return _footprint_rect(xf.translated_local(Vector3(-0.01, 0, 0.58)), Vector2(1.15, 0.95))


## Resolve a preview against the terrain or an existing structural socket.
func candidate(kind: StringName, rotation_index: int, who: PlayerInteraction) -> Dictionary:
	var player := who.player
	var camera := player.head.camera
	var from := camera.global_position
	var aim := -camera.global_basis.z
	var space := player.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(from, from + aim * BuildingData.REACH, 1 | ResourcePickup.LAYER | 16, [player.get_rid()])
	var hit := space.intersect_ray(ray)
	var raw: Vector3 = hit.get("position", from + aim * 3.3)
	var collider := hit.get("collider") as Node3D
	var basis := Basis(Vector3.UP, posmod(rotation_index, 4) * PI * 0.5)
	var grid := BuildingData.STORAGE_GRID
	var p := Vector3(snappedf(raw.x, grid), raw.y, snappedf(raw.z, grid))
	var result := {"xf": Transform3D(basis, p), "reason": "", "frame": 0, "supports": []}
	match kind:
		BuildingData.FOUNDATION:
			_foundation(kind, result, raw, collider, space)
		BuildingData.WALL, BuildingData.FRAME:
			_segment(kind, result, raw, collider, rotation_index, space)
		BuildingData.DOOR:
			_door(result, collider, who, space)
		BuildingData.ROOF:
			_roof(result, raw, collider, space)
		BuildingData.STORAGE:
			_storage(result, collider, space)
	if result.reason == "":
		if hit.is_empty():
			result.reason = "Aim at nearby ground or construction"
		elif from.distance_to(result.xf.origin) > BuildingData.REACH + 0.65:
			result.reason = "Too far away"
	return _check_access(kind, who, result)


func _door(result: Dictionary, hit: Node3D, who: PlayerInteraction, space: PhysicsDirectSpaceState3D) -> void:
	var frame := hit as BuildingPiece
	if frame and frame.kind == BuildingData.DOOR:
		frame = pieces.get(int(frame.record.frame))
	if not frame or frame.kind != BuildingData.FRAME:
		var p: Vector3 = result.xf.origin
		result.xf.origin.y = world.map.height_at(p.x, p.z)
		result.reason = "Aim at an empty wooden doorway"
		return
	result.xf = frame.global_transform
	result.frame = frame.id
	result.supports = [frame.id]
	if not is_owner(frame, who):
		result.reason = "Another player's building zone"
	elif door_for(frame.id):
		result.reason = "This doorway already has a door"
	elif not _door_clear(frame.global_transform, space, [frame.get_rid()]):
		result.reason = "Door swing is blocked"


func _check_access(kind: StringName, who: PlayerInteraction, result: Dictionary) -> Dictionary:
	if result.reason != "":
		return result
	var xf: Transform3D = result.xf
	var points := _footprint(xf, BuildingData.PIECES[kind].footprint)
	result.reason = _zone_error(points, xf.origin)
	if not supported() or who.player != _player:
		result.reason = "Building is unavailable in this session"
	elif state.has("unreadable"):
		result.reason = "The building save could not be loaded"
	elif result.reason == "":
		var cost := BuildingData.cost(kind)
		if who.inventory.count(&"wood") < cost.wood or who.inventory.count(&"stone") < cost.stone:
			result.reason = "Not enough resources"
	return result


func _tile(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / BuildingData.TILE), roundi(p.z / BuildingData.TILE))


func _tile_center(tile: Vector2i, height: float) -> Vector3:
	return Vector3(tile.x * BuildingData.TILE, height, tile.y * BuildingData.TILE)


func _edge_key(xf: Transform3D) -> Vector3i:
	var p := xf.origin
	return Vector3i(roundi(p.x / BuildingData.GRID), roundi(p.z / BuildingData.GRID),
		int(absf(xf.basis.x.z) > 0.5))


func _edge_transform(floor_piece: BuildingPiece, direction: Vector2i, flipped: bool) -> Transform3D:
	var p := floor_piece.global_position + Vector3(direction.x, 0, direction.y) * BuildingData.GRID
	var yaw := atan2(-float(direction.x), -float(direction.y))
	return Transform3D(Basis(Vector3.UP, yaw + (PI if flipped else 0.0)), p)


func _neighbor_edge(raw: Vector3, tile: Vector2i) -> Vector2i:
	var delta := raw - _tile_center(tile, raw.y)
	if absf(delta.x) >= absf(delta.z):
		return Vector2i.RIGHT if delta.x >= 0 else Vector2i.LEFT
	return Vector2i.DOWN if delta.z >= 0 else Vector2i.UP


func _floor_neighbors(tile: Vector2i, owner: String) -> Array[BuildingPiece]:
	var adjacent: Array[BuildingPiece] = []
	for direction: Vector2i in BuildingData.NEIGHBORS:
		var piece: BuildingPiece = floors.get(tile + direction)
		if piece and piece.record.owner == owner:
			adjacent.append(piece)
	return adjacent


func _foundation(kind: StringName, result: Dictionary, raw: Vector3, hit: Node3D, space: PhysicsDirectSpaceState3D) -> void:
	var tile := _tile(raw)
	if hit is BuildingPiece and hit.kind == BuildingData.FOUNDATION:
		var tile_hit := _tile(hit.global_position)
		var edge := _neighbor_edge(raw, tile_hit)
		if _horizontal(raw - hit.global_position).dot(Vector2(edge)) >= BuildingData.GRID - 0.40:
			tile = tile_hit + edge
	var xf: Transform3D = result.xf
	xf.origin = _tile_center(tile, raw.y)
	var terrain := _terrain_bounds(xf, BuildingData.PIECES[kind].footprint)
	var top := float(terrain.hi) + BuildingData.FLOOR_CLEARANCE
	var adjacent := _floor_neighbors(tile, owner_id())
	if not adjacent.is_empty():
		top = adjacent[0].global_position.y
	xf.origin.y = top
	result.xf = xf
	if not _valid_ground(result, terrain):
		return
	if floors.has(tile):
		result.reason = "That foundation tile is occupied"
		return
	if adjacent.is_empty() and floors.values().any(func(p): return p.record.owner == owner_id()):
		result.reason = "Connect to an edge of your foundation"
		return
	for piece in adjacent:
		if absf(piece.global_position.y - top) > 0.005:
			result.reason = "These foundations have different heights"
			return
	if top - float(terrain.hi) < 0.055 or top - float(terrain.lo) > BuildingData.FOOTING_DEPTH:
		result.reason = "Ground cannot support this level foundation"
		return
	var ignore: Array[RID] = [world.terrain.get_node("TerrainCollider").get_rid()]
	# Shrink the test box by a small tolerance at shared seams. The actual decks meet exactly.
	if _blocked(space, xf.translated_local(Vector3.DOWN * 0.22),
			Vector3(BuildingData.TILE - 0.026, 0.42, BuildingData.TILE - 0.026), ignore):
		result.reason = "Blocked foundation placement"


func _segment(kind: StringName, result: Dictionary, raw: Vector3, hit: Node3D,
		rotation_index: int, space: PhysicsDirectSpaceState3D) -> void:
	var tile := _tile(raw)
	if hit is BuildingPiece and hit.kind == BuildingData.FOUNDATION:
		tile = _tile(hit.global_position)
	# Search both sides of a seam so an edge can also be selected by aiming at the adjacent ground.
	var closest := INF
	var floor_piece: BuildingPiece
	var direction := Vector2i.ZERO
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
		var floor_candidate: BuildingPiece = floors.get(tile + offset)
		if not floor_candidate:
			continue
		for side: Vector2i in BuildingData.NEIGHBORS:
			var edge := _edge_transform(floor_candidate, side, false)
			var delta := edge.affine_inverse() * raw
			var distance := Vector2(delta.z, maxf(absf(delta.x) - BuildingData.GRID, 0.0)).length()
			# Favor the original floor if two tiles share the same edge.
			if distance < closest - 0.001 and absf(delta.y) < 0.75:
				closest = distance
				floor_piece = floor_candidate
				direction = side
	if not floor_piece or closest > 0.76:
		result.xf.origin.y = world.map.height_at(raw.x, raw.z)
		result.reason = "Aim at an edge of a foundation"
		return
	var xf := _edge_transform(floor_piece, direction, posmod(rotation_index, 2) != 0)
	result.xf = xf
	result.supports = [floor_piece.id]
	if floor_piece.record.owner != owner_id():
		result.reason = "Another player's building zone"
	elif segments.has(_edge_key(xf)):
		result.reason = "That foundation edge is occupied"
	else:
		var clearance := Vector3(2.15, BuildingData.WALL_TOP - 0.036, 0.235)
		if _blocked(space, xf.translated_local(Vector3.UP * BuildingData.WALL_TOP * 0.5), clearance,
				[floor_piece.get_rid()]):
			result.reason = "Blocked wall placement"
		elif kind == BuildingData.FRAME and not _door_clear(xf, space, [floor_piece.get_rid()]):
			result.reason = "Keep the doorway swing clear"


func _roof(result: Dictionary, raw: Vector3, hit: Node3D, space: PhysicsDirectSpaceState3D) -> void:
	var tile := _tile(raw)
	if hit is BuildingPiece:
		if BuildingData.is_segment(hit.kind) and not hit.record.get("supports", []).is_empty():
			var anchor: BuildingPiece = pieces.get(int(hit.record.supports[0]))
			if anchor:
				tile = _tile(anchor.global_position)
		elif hit.kind == BuildingData.ROOF:
			var tile_hit := _tile(hit.global_position)
			var edge := _neighbor_edge(raw, tile_hit)
			if _horizontal(raw - hit.global_position).dot(Vector2(edge)) >= BuildingData.GRID - 0.4:
				tile = tile_hit + edge
	var floor_piece: BuildingPiece = floors.get(tile)
	var xf: Transform3D = result.xf
	xf.origin = _tile_center(tile, (floor_piece.global_position.y if floor_piece
		else world.map.height_at(raw.x, raw.z)) + BuildingData.WALL_TOP)
	result.xf = xf
	if not floor_piece:
		result.reason = "A roof needs a foundation and supporting walls"
		return
	if floor_piece.record.owner != owner_id():
		result.reason = "Another player's building zone"
		return
	if roofs.has(tile):
		result.reason = "That roof tile is occupied"
		return
	result.supports = [floor_piece.id]
	for side: Vector2i in BuildingData.NEIGHBORS:
		var wall: BuildingPiece = segments.get(_edge_key(_edge_transform(floor_piece, side, false)))
		if wall and wall.record.owner == owner_id() and wall.record.has("supports") \
				and absf(wall.global_position.y - floor_piece.global_position.y) < 0.005:
			result.supports.append(wall.id)
			break
	if result.supports.size() == 1:
		for side: Vector2i in BuildingData.NEIGHBORS:
			var neighbor: BuildingPiece = roofs.get(tile + side)
			if neighbor and neighbor.record.owner == owner_id() and absf(neighbor.global_position.y - xf.origin.y) < 0.005:
				result.supports.append(neighbor.id)
			if result.supports.size() == 3:
				break
		if result.supports.size() < 3:
			result.reason = "Support this roof with a wall or two roof edges"
			return
	if _blocked(space, xf.translated_local(Vector3.UP * 0.126), Vector3(2.375, 0.218, 2.375), []):
		result.reason = "Blocked roof placement"


func _storage(result: Dictionary, hit: Node3D, space: PhysicsDirectSpaceState3D) -> void:
	var xf: Transform3D = result.xf
	var size: Vector2 = BuildingData.PIECES[BuildingData.STORAGE].footprint
	var ignore: Array[RID] = [world.terrain.get_node("TerrainCollider").get_rid()]
	if hit is BuildingPiece and hit.kind == BuildingData.FOUNDATION:
		xf.origin.y = hit.global_position.y + 0.049
		result.xf = xf
		for point in _footprint(xf, size):
			var floor_piece: BuildingPiece = floors.get(_tile(point))
			if not floor_piece or absf(floor_piece.global_position.y - hit.global_position.y) > 0.005:
				result.reason = "Keep the box fully supported by the floor"
				return
			if floor_piece.record.owner != owner_id():
				result.reason = "Another player's building zone"
				return
			if not result.supports.has(floor_piece.id):
				result.supports.append(floor_piece.id)
				ignore.append(floor_piece.get_rid())
	else:
		var terrain := _terrain_bounds(xf, size)
		xf.origin.y = terrain.hi
		result.xf = xf
		if personal_zone().is_empty():
			result.reason = "Place a foundation to claim your building zone"
			return
		if not _valid_ground(result, terrain):
			return
		if terrain.hi - terrain.lo > 0.13:
			result.reason = "Ground is too uneven"
			return
		# Placement on terrain may not intersect a foundation even if the deck is above the box base.
		for point in _footprint(xf, size):
			if floors.has(_tile(point)):
				result.reason = "Aim at the foundation to place a box on it"
				return
	var extent := _footprint_rect(xf, size)
	for other: BuildingPiece in pieces.values():
		if absf(other.global_position.y - xf.origin.y) > 0.35:
			continue
		if other.kind == BuildingData.FRAME and extent.intersects(_door_clearance(other.global_transform)):
			result.reason = "Keep the doorway swing clear"
			return
		if other.kind == BuildingData.STORAGE and extent.intersects(
				_footprint_rect(other.global_transform, size)):
			result.reason = "That storage position is occupied"
			return
	if _blocked(space, xf.translated_local(Vector3.UP * 0.38), Vector3(size.x - 0.012, 0.82, size.y - 0.012), ignore):
		result.reason = "Blocked storage placement"


func _terrain_bounds(xf: Transform3D, size: Vector2) -> Dictionary:
	var lo := INF
	var hi := -INF
	var reason := ""
	var steps_x := ceili(size.x / 0.50)
	var steps_z := ceili(size.y / 0.50)
	for x in range(steps_x + 1):
		for z in range(steps_z + 1):
			var p := xf * Vector3(size.x * (float(x) / steps_x - 0.5), 0,
				size.y * (float(z) / steps_z - 0.5))
			var y := world.map.height_at(p.x, p.z)
			lo = minf(lo, y)
			hi = maxf(hi, y)
			if not world.map.is_inside(p.x, p.z, 3.0) or y < IslandMap.SEA_LEVEL + 0.35:
				reason = "Build on dry land"
			elif world.map.keep_clear(p.x, p.z, 5.0):
				reason = "Keep roads and landmarks clear"
			elif reason == "" and not _natural_sites.is_free(p, 0.28):
				reason = "Keep growing resources clear"
	return {"lo": lo, "hi": hi, "reason": reason, "padding": size.length() * 0.5}


func _valid_ground(result: Dictionary, terrain: Dictionary) -> bool:
	if terrain.reason != "":
		result.reason = terrain.reason
		return false
	var flat := _horizontal(result.xf.origin)
	for keep in _protected:
		if flat.distance_to(_horizontal(keep)) < float(terrain.padding) + 1.8:
			result.reason = "Keep the path to supplies and spawn points clear"
			return false
	return true


func place(kind: StringName, rotation_index: int, who: PlayerInteraction) -> String:
	if not BuildingData.PIECES.has(kind) or not Game.is_playing() or who.player.stats.dead \
			or not who.building_plan_active():
		return "Building is unavailable"
	var spot := candidate(kind, rotation_index, who)
	if spot.reason != "":
		return spot.reason
	var previous := who.inventory.slots.duplicate(true)
	var id := int(state.next_id)
	var key := str(id)
	var zone := personal_zone()
	var first := zone.is_empty()
	var xf: Transform3D = spot.xf
	if first:
		state.zones[owner_id()] = {"center": BuildingSave.pack_position(xf.origin), "radius": BuildingData.RADIUS}
	var record := {"id": id, "owner": owner_id(), "kind": String(kind), "position": BuildingSave.pack_position(xf.origin),
		"yaw": xf.basis.get_euler().y, "frame": spot.frame, "open": false, "supports": spot.supports}
	state.pieces[key] = record
	state.next_id = id + 1
	who.inventory.set_block_signals(true)
	var materials := BuildingData.cost(kind)
	for item in materials:
		who.inventory.remove_item(item, materials[item])
	who.inventory.set_block_signals(false)
	if not _save_state():
		who.inventory.slots = previous
		state.pieces.erase(key)
		state.next_id = id
		if first:
			state.zones.erase(owner_id())
		return "Couldn't save the building. Try again"
	_spawn(record)
	who.inventory.changed.emit()
	Sfx.play_at("axe_hit", xf.origin + Vector3.UP * 0.55, -6.0, 0.07)
	return ""


func door_prompt(door: BuildingPiece, aimed_piece: BuildingPiece) -> String:
	if not is_instance_valid(_player):
		return door.display_name
	var who: PlayerInteraction = _player.get_node("Interaction")
	if door.record.get("locked", false):
		if door.record.lock_owner != owner_id():
			return "This door is locked"
		return "Unlock door" if aimed_piece == door and door.lock_hit(who.aim_position) else "Aim at the lock to unlock"
	if not door.record.open and aimed_piece == door and door.lock_hit(who.aim_position) and door.record.lock_owner == owner_id():
		return "Lock door"
	if not door.record.has("lock_owner") and is_owner(door, who) and _lock_selected(who):
		return "Close door to install lock" if door.record.open else "Install door lock"
	return "Close wooden door" if door.record.open else "Open wooden door"


func _lock_selected(who: PlayerInteraction) -> bool:
	var slot = who.inventory.get_slot(who.active_slot)
	return slot != null and slot.id == BuildingData.LOCK and not who.building_plan_active()


func use_door(door: BuildingPiece, who: PlayerInteraction) -> void:
	if not supported() or who.player != _player or not Game.is_playing() or who.player.stats.dead \
			or pieces.get(door.id) != door:
		return
	var hit := who.aim_surface(PlayerInteraction.USE_REACH)
	var aimed := hit.get("collider") as BuildingPiece
	if not aimed or aimed.interaction_door() != door:
		return
	var lock_owner: String = door.record.get("lock_owner", "")
	if door.record.get("locked", false) and lock_owner != owner_id():
		Game.toast("This door is locked.", null, Game.Note.WARN)
		return
	if door.door_busy():
		return
	if not door.record.open and aimed == door and door.lock_hit(hit.position) and lock_owner == owner_id():
		_toggle_lock(door)
	elif not door.record.open and not door.record.has("lock_owner") and _lock_selected(who) and is_owner(door, who):
		_install_lock(door, who)
	elif door.record.get("locked", false):
		Game.toast("Aim at the lock to unlock this door.", null, Game.Note.WARN)
	else:
		_toggle_door(door)


func _install_lock(door: BuildingPiece, who: PlayerInteraction) -> void:
	var inventory := who.inventory
	var previous := inventory.slots.duplicate(true)
	inventory.set_block_signals(true)
	inventory.take_from(who.active_slot, 1)
	inventory.set_block_signals(false)
	door.record.lock_owner = owner_id()
	door.record.locked = true
	if not _save_state():
		door.record.erase("lock_owner")
		door.record.erase("locked")
		inventory.slots = previous
		Game.toast("Couldn't save the door lock.", null, Game.Note.WARN)
		return
	door.refresh_lock()
	inventory.changed.emit()
	Sfx.play_at("crate_open", door.global_position + Vector3.UP, -5.0)
	Game.toast("Door lock installed and locked.")


func _toggle_lock(door: BuildingPiece) -> void:
	door.record.locked = not door.record.locked
	if not _save_state():
		door.record.locked = not door.record.locked
		Game.toast("Couldn't save the door lock.", null, Game.Note.WARN)
		return
	Sfx.play_at("crate_open", door.global_position + Vector3.UP, -5.0)
	Game.toast("Door locked." if door.record.locked else "Door unlocked.")


func _toggle_door(piece: BuildingPiece) -> void:
	var frame: BuildingPiece = pieces.get(int(piece.record.frame))
	if not frame:
		return
	var space := piece.get_world_3d().direct_space_state
	if not _door_clear(frame.global_transform, space, [piece.get_rid(), frame.get_rid()]):
		Game.toast("Door swing is blocked", null, Game.Note.WARN)
		return
	piece.record.open = not piece.record.open
	if _save_state():
		piece.animate_door()
	else:
		piece.record.open = not piece.record.open
		Game.toast("Couldn't save the door", null, Game.Note.WARN)


func remove_piece(piece: BuildingPiece, who: PlayerInteraction) -> String:
	if not _near_player(piece, who):
		return "Only the owner can remove this construction"
	if piece.kind == BuildingData.FRAME and door_for(piece.id):
		return "Remove the door first"
	if raids.has_attachment(piece.id):
		return "Wait for the satchel charge to detonate"
	if not piece.is_empty():
		return "Empty the storage box first"
	for other: BuildingPiece in pieces.values():
		for support in other.record.get("supports", []):
			if int(support) == piece.id:
				return "Remove the %s it supports first" % other.display_name.to_lower()
	if piece.kind == BuildingData.FOUNDATION and not _remaining_floors_connect(piece):
		return "This foundation connects the rest of your floor"
	var key := str(piece.id)
	state.pieces.erase(key)
	if not _save_state():
		state.pieces[key] = piece.record
		return "Couldn't save the removal"
	_despawn(piece)
	return ""


func _despawn(piece: BuildingPiece, animate := false) -> void:
	if Game.container == piece:
		Game.set_state(Game.State.PLAYING)
	pieces.erase(piece.id)
	match piece.kind:
		BuildingData.DOOR: doors.erase(int(piece.record.frame))
		BuildingData.FOUNDATION:
			floors.erase(_tile(piece.global_position))
			world.vegetation.set_foundation_cover(piece.global_position, BuildingData.GRID, false)
		BuildingData.ROOF: roofs.erase(_tile(piece.global_position))
		BuildingData.WALL, BuildingData.FRAME:
			var edge := _edge_key(piece.global_transform)
			if segments.get(edge) == piece:
				segments.erase(edge)
	world.streamer.unregister_construction(piece)
	if animate:
		return
	piece.collision_layer = 0
	piece.hide()
	piece.queue_free()


func _remaining_floors_connect(removed: BuildingPiece) -> bool:
	var remaining := {}
	for tile in floors:
		var floor_piece: BuildingPiece = floors[tile]
		if floor_piece != removed and floor_piece.record.owner == removed.record.owner:
			remaining[tile] = true
	if remaining.is_empty():
		return true
	var first: Vector2i = remaining.keys()[0]
	var frontier: Array[Vector2i] = [first]
	remaining.erase(first)
	while not frontier.is_empty():
		var tile: Vector2i = frontier.pop_back()
		for side: Vector2i in BuildingData.NEIGHBORS:
			var next := tile + side
			if remaining.erase(next):
				frontier.append(next)
	return remaining.is_empty()


func mark_dirty() -> void:
	if state.has("unreadable"):
		return
	if personal_zone().is_empty() and not state.profiles.has(owner_id()):
		var crafting: CraftingQueue = _player.get_node("Crafting")
		var inventory := crafting.inventory()
		if inventory.count(BuildingData.SATCHEL) == 0 and inventory.count(BuildingData.LOCK) == 0 \
				and inventory.count(SmokingSession.PACK) == 0 \
				and not crafting.jobs.any(func(job): return job.recipe.output in [BuildingData.SATCHEL, BuildingData.LOCK]):
			return
	_dirty = true
	if not _queued_save:
		_queued_save = true
		_flush.call_deferred()


func _flush() -> void:
	_queued_save = false
	if _dirty and not _save_state():
		Game.toast("Couldn't save your base", null, Game.Note.WARN)


func _save_state() -> bool:
	if not supported() or state.has("unreadable") or not is_instance_valid(_player):
		return false
	var inventory: Inventory = _player.get_node("Interaction").inventory
	var crafting: CraftingQueue = _player.get_node("Crafting")
	var crafts: Array = []
	for job in crafting.jobs:
		if job.count > 0:
			crafts.append({"id": String(job.recipe.output), "count": job.count, "progress": job.progress})
	var owner := owner_id()
	var previous = state.profiles.get(owner)
	state.profiles[owner] = {"slots": inventory.slots.duplicate(true), "crafts": crafts}
	if BuildingSave.write(state) != OK:
		if previous == null:
			state.profiles.erase(owner)
		else:
			state.profiles[owner] = previous
		return false
	_dirty = false
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _dirty:
		_flush()
