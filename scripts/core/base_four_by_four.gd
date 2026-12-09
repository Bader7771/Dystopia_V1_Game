extends RefCounted
## Build through the plan controls, then raid the saved base from a second local profile.

const WIDTH := 4
var width := WIDTH
var driver: RefCounted
var test: Node
var player: PlayerController
var system: BuildingWorld
var who: PlayerInteraction
var plan: BuildingController


func run(playtest: RefCounted, mode: String) -> void:
	driver = playtest
	test = driver.test
	player = driver.player
	system = driver.construction
	who = driver.who
	plan = player.get_node("Building")
	match mode:
		"base-4x4-build": await _build()
		"base-snap":
			width = 2
			await _build()
		"base-4x4-raid": await _raid()
		"base-4x4-reload": await _reload()


func _site() -> Dictionary:
	var candidates: Array[Vector2i] = []
	for x in range(-85, 85):
		for z in range(-85, 85):
			candidates.append(Vector2i(x, z))
	var wake := system._tile(player.global_position)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i): return (a - wake).length_squared() < (b - wake).length_squared())
	var map := system.world.map
	var bounds_cache := {}
	var ground_matches := 0
	var space := player.get_world_3d().direct_space_state
	var terrain: StaticBody3D = system.world.terrain.get_node("TerrainCollider")
	for first in candidates:
		var center := system._tile_center(first, 0.0)
		if map.height_at(center.x, center.z) < IslandMap.SEA_LEVEL + 0.48:
			continue
		var cheap_lo := INF
		var cheap_hi := -INF
		for x in [-1.5, 0.0, float(width) - 1.5]:
			for z in [-1.5, 0.0, float(width) - 1.5]:
				var h := map.height_at(center.x + x * BuildingData.TILE, center.z + z * BuildingData.TILE)
				cheap_lo = minf(cheap_lo, h)
				cheap_hi = maxf(cheap_hi, h)
		if cheap_hi - cheap_lo > BuildingData.FOOTING_DEPTH - 0.055:
			continue
		var base := first - Vector2i.ONE
		var lower := -INF
		var upper := INF
		for x in width:
			for z in width:
				var b := _ground(base + Vector2i(x, z), bounds_cache)
				if not b.valid:
					lower = INF
					break
				lower = maxf(lower, float(b.hi) + 0.055)
				upper = minf(upper, float(b.lo) + BuildingData.FOOTING_DEPTH)
			if lower > upper:
				break
		if lower > upper:
			continue
		var inner := 0 if width == 2 else 1
		for interior in [Vector2i(inner, inner), Vector2i(inner, inner + 1),
				Vector2i(inner + 1, inner), Vector2i(inner + 1, inner + 1)]:
			var top := float(_ground(base + interior, bounds_cache).hi) + BuildingData.FLOOR_CLEARANCE
			if top < lower or top > upper:
				continue
			ground_matches += 1
			player.global_position = center + Vector3.UP * (top + 5.0)
			await test._wait(0.34)
			var blocked := false
			for x in width:
				for z in width:
					var tile := system._tile_center(base + Vector2i(x, z), top)
					var ignore: Array[RID] = [terrain.get_rid(), player.get_rid()]
					if system._blocked(space, Transform3D(Basis.IDENTITY, tile + Vector3.DOWN * 0.22),
							Vector3(2.374, 0.42, 2.374), ignore):
						blocked = true
						break
					for side: Vector2i in BuildingData.NEIGHBORS:
						var there := Vector2i(x, z) + side
						if there.x >= 0 and there.x < width and there.y >= 0 and there.y < width:
							continue
						var out := Vector3(side.x, 0, side.y)
						var wall := Transform3D(Basis(Vector3.UP, atan2(-out.x, -out.z)),
							tile + out * BuildingData.GRID + Vector3.UP * (BuildingData.WALL_TOP * 0.5))
						if system._blocked(space, wall, Vector3(2.15, BuildingData.WALL_TOP - 0.036, 0.235), [player.get_rid()]):
							blocked = true
							break
					if blocked:
						break
				if blocked:
					break
			if not blocked:
				return {"base": base, "height": top, "interior": interior}
	print("[4x4] full terrain matches checked: ", ground_matches)
	return {}


func _ground(tile: Vector2i, cache: Dictionary) -> Dictionary:
	if not cache.has(tile):
		var xf := Transform3D(Basis.IDENTITY, system._tile_center(tile, 0.0))
		var bounds := system._terrain_bounds(xf, Vector2.ONE * BuildingData.TILE)
		bounds.valid = system._valid_ground({"xf": xf}, bounds)
		cache[tile] = bounds
	return cache[tile]


func _build() -> void:
	if not system.pieces.is_empty():
		test._check(false, "the base snap test needs a fresh test save")
		return
	var site := await _site()
	test._check(not site.is_empty(), "found dry ground for the connected foundation layout")
	if site.is_empty():
		return
	var base: Vector2i = site.base
	var height: float = site.height
	var order: Array[Vector2i] = []
	for x in width:
		for z in width:
			order.append(Vector2i(x, z))
	var interior: Vector2i = site.interior
	order.sort_custom(func(a: Vector2i, b: Vector2i):
		return (a - interior).length_squared() < (b - interior).length_squared())
	who.inventory.add_item(&"wood", 3950)
	who.inventory.add_item(&"stone", 1250)
	who.inventory.add_item(&"metal", 30)
	var start := system._tile_center(base + interior, height)
	player.global_position = start + Vector3(0, 1.2, 0.42)
	await test._wait(0.65)
	await test._tap(KEY_H)
	for tile in order:
		var center := system._tile_center(base + tile, height)
		var ground := center
		ground.y = system.world.map.height_at(center.x, center.z)
		if not await _place(BuildingData.FOUNDATION, ground, center + Vector3(0, 1.2, 0.42)):
			return
	test._check(system.floors.size() == width * width, "placed all connected foundations through the building plan")

	var front := Vector3.ZERO
	for tile in order:
		var center := system._tile_center(base + tile, height)
		for side: Vector2i in BuildingData.NEIGHBORS:
			var neighbor := tile + side
			if neighbor.x >= 0 and neighbor.x < width and neighbor.y >= 0 and neighbor.y < width:
				continue
			var out := Vector3(side.x, 0, side.y)
			var edge := center + out * BuildingData.GRID
			var is_door := tile == Vector2i(1, width - 1) and side == Vector2i.DOWN
			if is_door:
				front = edge
			var kind := BuildingData.FRAME if is_door else BuildingData.WALL
			if not await _place(kind, edge - out * 0.12 - Vector3.UP * 0.05, edge + out * 2.05):
				return
	if not await _place(BuildingData.DOOR, front + Vector3(0.83, 1.15, 0), front + Vector3(0, 0, 2.05)):
		return
	test._check(system.segments.size() == 4 * width and system.doors.size() == 1,
		"snapped the perimeter walls, doorway, and door together")

	for perimeter in [true, false]:
		for tile in order:
			var edge := tile.x in [0, width - 1] or tile.y in [0, width - 1]
			if edge != perimeter:
				continue
			var center := system._tile_center(base + tile, height)
			if not await _place(BuildingData.ROOF, center, center + Vector3(0, 0.04, 0.42)):
				return
	test._check(system.roofs.size() == width * width, "snapped roof pieces over every foundation tile")
	var storage_point := system._tile_center(base + interior, height) + Vector3.UP * 0.05
	if not await _place(BuildingData.STORAGE, storage_point, storage_point + Vector3(0, 0, 1.30)):
		return
	test._check(system.pieces.values().any(func(piece): return piece.kind == BuildingData.STORAGE),
		"placed large storage inside the completed walls and roof")
	await test._tap(KEY_H)
	var crafting: CraftingQueue = player.get_node("Crafting")
	test._check(crafting.enqueue(crafting.recipe_for(BuildingData.LOCK)), "crafted the lock for the only door")
	if crafting.jobs.is_empty():
		return
	crafting._process(crafting.jobs[0].recipe.time)
	driver._equip(BuildingData.LOCK)
	var door: BuildingPiece = system.doors.values()[0]
	player.global_position = front + Vector3(0, 0.05, 2.05)
	await driver._aim(door.to_global(BuildingData.DOOR_HINGE + BuildingData.LOCK_MOUNT))
	await test._tap(KEY_E)
	test._check(door.record.get("locked", false) and door.record.get("lock_owner") == Game.player_name,
		"installed and saved the owner's lock on the only door")
	await _overview("01-built-%dx%d" % [width, width], start)


func _place(kind: StringName, point: Vector3, stand: Vector3) -> bool:
	player.global_position = stand
	plan.selected = BuildingData.ORDER.find(kind)
	await driver._aim(point)
	await test._wait(0.10)
	var preview: String = plan.preview.get("reason", "no preview")
	var id := int(system.state.next_id)
	await driver._press_use()
	var piece: BuildingPiece = system.pieces.get(id)
	if not piece or piece.kind != kind:
		test._check(false, "could not place %s at %s (%s)" % [kind, point, preview])
		return false
	return true


func _raid() -> void:
	test._check(system.floors.size() == 16 and system.roofs.size() == 16 and system.doors.size() == 1,
		"the raider loaded the actual completed 4×4 base")
	if system.doors.size() != 1:
		return
	var door: BuildingPiece = system.doors.values()[0]
	test._check(door.record.get("lock_owner") != Game.player_name and door.record.get("locked", false),
		"the raider uses a different profile from the owner")
	var front := door.global_position
	var back := front - Vector3.BACK * BuildingData.TILE * WIDTH
	var rear := _rear_wall(back)
	test._check(rear != null, "the opposite wall is available for a separate breach")
	if not rear:
		return
	var door_id := door.id
	var wall_id := rear.id
	await _overview("01-built-4x4", front - Vector3.BACK * 3.6)
	player.global_position = front + Vector3(0, 0.06, 2.0)
	await test._wait(0.65)
	await driver._aim(front + Vector3.UP * 1.22)
	await test._tap(KEY_E)
	test._check(door.record.get("locked", false) and not door.record.open, "the raider cannot operate the locked door")
	var craft: CraftingQueue = player.get_node("Crafting")
	var recipe := craft.recipe_for(BuildingData.SATCHEL)
	for item in recipe.cost:
		who.inventory.add_item(item, int(recipe.cost[item]) * 5)
	test._check(craft.enqueue(recipe, 5), "crafted five charges using the existing recipe")
	if craft.jobs.is_empty():
		return
	for i in 5:
		craft._process(recipe.time)
	driver._equip(BuildingData.SATCHEL)
	if not await _breach(door, Vector3.BACK, 2, "locked door"):
		return
	test._check(not system.pieces.has(door_id) and system.segments.size() == 16, "destroyed the door and lock while keeping the frame")
	await _cross(front, Vector3.BACK, "doorway")
	if not await _breach(rear, Vector3.FORWARD, 3, "rear wall"):
		return
	test._check(not system.pieces.has(wall_id) and system.segments.size() == 15, "opened a separate wall breach")
	await _cross(back, Vector3.FORWARD, "wall breach")
	test._check(who.inventory.count(BuildingData.SATCHEL) == 0 and system.state.charges.is_empty(),
		"five charges were spent and all expired charges were cleaned up")
	test._check(system.floors.size() == 16 and system.roofs.size() < 16,
		"the raid removed an unsupported roof section while the 16 foundations survived")
	await _overview("02-raided-4x4", front - Vector3.BACK * 3.6)


func _rear_wall(at: Vector3) -> BuildingPiece:
	for piece: BuildingPiece in system.segments.values():
		if piece.kind == BuildingData.WALL and piece.global_position.distance_to(at) < 0.04:
			return piece
	return null


func _breach(piece: BuildingPiece, out: Vector3, hits: int, label: String) -> bool:
	var id := piece.id
	var contact := piece.global_position + out * (0.08 if piece.kind == BuildingData.DOOR else 0.11) + Vector3.UP * 1.25
	player.global_position = piece.global_position + out * 2.0 + Vector3.UP * 0.06
	for n in hits:
		await driver._aim(contact)
		await test._wait(0.16)
		await driver._press_use()
		var armed: bool = not system.state.charges.is_empty()
		test._check(armed, "attached charge %d to the %s" % [n + 1, label])
		if not armed:
			return false
		await driver._wait_for_detonation()
		var survives := system.pieces.has(id)
		test._check(survives == (n < hits - 1), "%s is %s after hit %d" % [label, "damaged but standing" if survives else "destroyed", n + 1])
		if survives != (n < hits - 1):
			return false
	return true


func _cross(at: Vector3, out: Vector3, label: String) -> void:
	var outside := Transform3D(Basis.IDENTITY, at + out * 0.9 + Vector3.UP * 0.075)
	player.global_transform = outside
	await driver._aim(at + Vector3.UP * 1.30)
	if DisplayServer.get_name() != "headless":
		await test._shot(label.replace(" ", "-"))
	var motion := -out * 1.8
	var blocked := player.test_move(outside, motion)
	test._check(not blocked, "the player capsule can enter the 4×4 through the %s" % label)
	if not blocked:
		player.move_and_collide(motion)


func _reload() -> void:
	test._check(system.floors.size() == 16 and system.segments.size() == 15 and system.doors.is_empty(),
		"after restarting, the 4×4 remains with both breaches and no restored door or lock")
	test._check(system.state.charges.is_empty() and who.inventory.count(BuildingData.SATCHEL) == 0,
		"after restarting, spent charges are still gone")
	var frame: BuildingPiece
	for piece: BuildingPiece in system.segments.values():
		if piece.kind == BuildingData.FRAME:
			frame = piece
			break
	if frame:
		var front := frame.global_position
		player.global_position = front + Vector3(0, 0.05, 2.0)
		await test._wait(0.65)
		await _cross(front, Vector3.BACK, "saved doorway")
		await _cross(front - Vector3.BACK * BuildingData.TILE * WIDTH, Vector3.FORWARD, "saved wall breach")


func _overview(name: String, at: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var camera := Camera3D.new()
	player.get_parent().add_child(camera)
	camera.global_position = at + Vector3(12, 10, 14)
	camera.look_at(at)
	camera.make_current()
	await test._wait(0.35)
	await test._shot(name)
	camera.queue_free()
	player.head.camera.make_current()
