extends RefCounted
## Runs against the main scene and an explicitly isolated test save.

var test: Node
var player: PlayerController
var construction: BuildingWorld
var who: PlayerInteraction


func run(driver: Node, local_player: PlayerController, mode: String) -> void:
	test = driver
	player = local_player
	construction = player.get_parent().get_node("World/Construction")
	who = player.get_node("Interaction")
	var path := BuildingSave.path()
	if not path.get_file().begins_with("husk-base-test-") or path == BuildingSave.DEFAULT_PATH:
		test._check(false, "provide an isolated --building-save with a husk-base-test- filename")
		return
	player.set_physics_process(false)
	if mode in ["base-4x4-build", "base-4x4-raid", "base-4x4-reload", "base-snap"]:
		await preload("res://scripts/core/base_four_by_four.gd").new().run(self, mode)
	elif mode == "base-lock":
		await _test_lock()
	elif mode == "base-lock-reload":
		await _test_lock_reload()
	elif mode in ["base-arm", "base-visual"]:
		await _test_arm()
		if mode == "base-visual":
			await _capture_blast_and_lock()
	elif mode == "base-raid":
		await _test_raid()
	elif mode == "base-raid-reload":
		await _test_raid_reload()
	elif mode == "base-support":
		await _test_support_loss()
	elif mode == "base-smoking":
		await _test_smoking()
	elif mode == "base-smoking-reload":
		await _test_smoking_reload()
	else:
		test._check(false, "unknown base playtest")


func _fixture(kind: StringName, pos: Vector3, supports: Array, frame := 0) -> BuildingPiece:
	var id := int(construction.state.next_id)
	construction.state.next_id = id + 1
	var record := {"id": id, "owner": construction.owner_id(), "kind": String(kind),
		"position": BuildingSave.pack_position(pos), "yaw": 0.0,
		"supports": supports, "frame": frame, "open": false}
	construction.state.pieces[str(id)] = record
	construction._spawn(record)
	return construction.pieces[id]


func _aim(target: Vector3) -> void:
	test._aim_at(player, target)
	for i in 3:
		await player.get_tree().physics_frame


func _equip(id: StringName) -> void:
	for i in who.inventory.storage_size:
		var slot = who.inventory.get_slot(i)
		if slot != null and slot.id == id:
			if i >= Inventory.HOTBAR_SIZE:
				who.inventory.move(i, Inventory.HOTBAR_SIZE - 1)
				i = Inventory.HOTBAR_SIZE - 1
			who.select_slot(i)
			return
	test._check(false, "available item %s" % id)


func _test_lock() -> void:
	if not construction.pieces.is_empty():
		test._check(false, "lock test requires a fresh isolated save")
		return
	var door := await _build_lock_fixture()
	if not door:
		return
	var pos := door.global_position
	player.global_position = pos + Vector3(0, 0.02, 2.05)
	var crafting: CraftingQueue = player.get_node("Crafting")
	who.inventory.add_item(&"metal", 30)
	who.inventory.add_item(&"wood", 10)
	test._check(crafting.enqueue(crafting.recipe_for(BuildingData.LOCK)), "door lock can be crafted from inventory")
	if crafting.jobs.is_empty():
		return
	crafting._process(crafting.jobs[0].recipe.time)
	_equip(BuildingData.LOCK)
	var handle := door.to_global(BuildingData.DOOR_HINGE + BuildingData.LOCK_MOUNT)
	await _aim(handle)
	test._check(who.target_interactable == door, "crosshair hits the door leaf")
	await test._tap(KEY_E)
	test._check(door.record.get("locked", false) and who.inventory.count(BuildingData.LOCK) == 0,
		"install consumes one lock and locks the door")
	if not door.record.get("locked", false):
		return
	test._check(door.record.lock_owner == Game.player_name and door.lock_hit(handle),
		"lock is mounted on the moving leaf next to the handle")
	var installer := Game.player_name
	Game.player_name = "Visitor"
	await test._tap(KEY_E)
	test._check(door.record.locked and not door.record.open, "visitor cannot unlock or open the locked door")
	Game.player_name = installer
	await test._tap(KEY_E)
	test._check(not door.record.locked, "owner unlocks by aiming at the lock")
	await _aim(pos + Vector3.UP * 1.2)
	await test._tap(KEY_E)
	test._check(door.record.open, "owner opens the unlocked door")
	await test._wait(0.45)
	await _aim(pos + Vector3(-0.84, 1.2, 0))
	await test._tap(KEY_E)
	await test._wait(0.45)
	test._check(not door.record.open, "door closes through its doorway interaction")
	await _aim(handle)
	await test._tap(KEY_E)
	test._check(door.record.locked and BuildingSave.read().pieces[str(door.id)].lock_owner == installer,
		"door owner and lock state are written together")
	await test._shot("door-lock")


func _build_lock_fixture() -> BuildingPiece:
	var start := construction._tile(player.global_position)
	var ready := false
	var center := Vector3.ZERO
	for x in range(-7, 8):
		for z in range(-7, 8):
			var point := construction._tile_center(start + Vector2i(x, z), 0.0)
			var xf := Transform3D(Basis.IDENTITY, point)
			var bounds := construction._terrain_bounds(xf, Vector2.ONE * BuildingData.TILE)
			if float(bounds.hi) - float(bounds.lo) > 0.31 or not construction._valid_ground({"xf": xf}, bounds):
				continue
			center = point + Vector3.UP * float(bounds.hi)
			ready = true
			break
		if ready:
			break
	test._check(ready, "nearby dry terrain can support a foundation")
	if not ready:
		return null
	player.global_position = center + Vector3.BACK * 3.25
	await test._wait(0.65)
	who.inventory.add_item(&"wood", 220)
	who.inventory.add_item(&"stone", 60)
	await test._tap(KEY_H)
	var controller: BuildingController = player.get_node("Building")
	var floor_target := center
	floor_target.y = construction.world.map.height_at(center.x, center.z)
	await _build_piece(controller, BuildingData.FOUNDATION, floor_target)
	var floor_piece: BuildingPiece = construction.pieces.get(1)
	if not floor_piece:
		return null
	var edge := floor_piece.global_position + Vector3.BACK * BuildingData.GRID
	player.global_position = edge + Vector3.BACK * 2.05
	await _build_piece(controller, BuildingData.FRAME, edge + Vector3(0.0, -0.05, -0.12))
	var frame: BuildingPiece = construction.pieces.get(2)
	if not frame:
		return null
	await _build_piece(controller, BuildingData.DOOR, frame.global_position + Vector3(0.84, 1.15, 0))
	await test._tap(KEY_H)
	return construction.pieces.get(3)


func _build_piece(controller: BuildingController, kind: StringName, target: Vector3) -> void:
	controller.selected = BuildingData.ORDER.find(kind)
	await _aim(target)
	await test._wait(0.15)
	var preview: String = controller.preview.get("reason", "no preview")
	test._click(true)
	await test._wait(0.12)
	test._click(false)
	test._check(construction.pieces.values().any(func(piece): return piece.kind == kind),
		"building plan places %s (%s)" % [kind, preview])


func _test_lock_reload() -> void:
	var door: BuildingPiece = construction.pieces.get(3)
	test._check(door != null, "door loads from the saved world")
	if not door:
		return
	test._check(door.record.get("locked", false) and door.record.get("lock_owner") == Game.player_name,
		"lock ownership and state survive a new game process")
	test._check(who.inventory.count(BuildingData.LOCK) == 0, "consumed lock stays consumed on reload")
	player.global_position = door.global_position + Vector3(0, 0.02, 2.05)
	await _aim(door.to_global(BuildingData.DOOR_HINGE + BuildingData.LOCK_MOUNT))
	await test._wait(0.65)
	await test._tap(KEY_E)
	test._check(not door.record.get("locked", true), "returning owner can use the saved lock")
	await test._tap(KEY_E)
	player.stats.damage(500.0, player.global_position + Vector3.FORWARD, {"kind": "fall"})
	await test._wait(PlayerController.DEATH_SEQUENCE + 0.35)
	construction.world.respawn.request_respawn(player.death_id, 0)
	await test._wait(0.5)
	test._check(not player.stats.dead and door.record.locked and door.record.lock_owner == Game.player_name,
		"death and respawn preserve the installed lock and its owner")
	player.global_position = door.global_position + Vector3(0, 0.02, 2.05)
	await _aim(door.to_global(BuildingData.DOOR_HINGE + BuildingData.LOCK_MOUNT))
	await test._wait(0.65)
	await test._tap(KEY_E)
	test._check(not door.record.locked, "the owner can unlock after respawning")


func _place_charge(point: Vector3) -> void:
	player.global_position = point + Vector3(0, -1.25, 2.0)
	await _aim(point)
	await test._wait(0.25)
	test._click(true)
	await test._wait(0.10)
	test._click(false)
	await test._frames(2)


func _wait_for_detonation() -> void:
	var limit := Time.get_ticks_msec() + int((BuildingData.SATCHEL_FUSE + 2.0) * 1000)
	while not construction.state.charges.is_empty() and Time.get_ticks_msec() < limit:
		await player.get_tree().physics_frame
	test._check(construction.state.charges.is_empty(), "armed charge detonates and is removed")
	await test._wait(BuildingBreakFX.BREAK_TIME + 0.03)


func _test_arm() -> void:
	if not construction.pieces.is_empty():
		test._check(false, "arming test requires a fresh isolated save")
		return
	var pos := player.global_position.snapped(Vector3(BuildingData.TILE, 0, BuildingData.TILE)) + Vector3.UP * 2.8
	var raider := Game.player_name
	Game.player_name = "Base owner"
	var floor_piece := _fixture(BuildingData.FOUNDATION, pos - Vector3.BACK * BuildingData.GRID, [])
	var wall := _fixture(BuildingData.WALL, pos, [floor_piece.id])
	_fixture(BuildingData.ROOF, floor_piece.global_position + Vector3.UP * BuildingData.WALL_TOP, [floor_piece.id, wall.id])
	var door_pos := pos + Vector3.RIGHT * 7.2
	var second_floor := _fixture(BuildingData.FOUNDATION, door_pos - Vector3.BACK * BuildingData.GRID, [])
	var frame := _fixture(BuildingData.FRAME, door_pos, [second_floor.id])
	var door := _fixture(BuildingData.DOOR, door_pos, [frame.id], frame.id)
	door.record.lock_owner = Game.player_name
	door.record.locked = true
	door.refresh_lock()
	Game.player_name = raider

	var crafting: CraftingQueue = player.get_node("Crafting")
	var recipe := crafting.recipe_for(BuildingData.SATCHEL)
	for material in recipe.cost:
		who.inventory.add_item(material, int(recipe.cost[material]) * 5)
	test._check(crafting.enqueue(recipe, 5), "satchels craft using existing resources")
	if crafting.jobs.is_empty():
		return
	for i in 5:
		crafting._process(recipe.time)
	_equip(BuildingData.SATCHEL)
	var point := wall.global_position + Vector3(0.0, 1.3, 0.11)
	player.global_position = point + Vector3(0, -1.25, 2.0)
	await _aim(point)
	await test._wait(1.25)
	test._check(who.body.viewmodel.is_ready() and who.body.viewmodel.item != null,
		"supplied satchel model is equipped in the first-person rig")
	await test._shot("satchel-equipped")
	await _place_charge(point)
	test._check(who.inventory.count(BuildingData.SATCHEL) == 4 and construction.state.charges.size() == 1,
		"one charge attaches to the enemy structure and consumes one inventory item")
	test._check(is_equal_approx(wall.health(), 270.0), "wall health is unchanged while the fuse burns")
	var live := BuildingSave.read()
	test._check(live.charges.size() == 1 and int(live.charges.values()[0].target) == wall.id,
		"armed fuse and its target are saved")
	await test._shot("satchel-armed")


func _test_raid() -> void:
	var wall: BuildingPiece = construction.pieces.get(2)
	test._check(wall != null, "wall survives the first satchel across a restart")
	if not wall:
		return
	var initial_wall_health := float(BuildingData.PIECES[BuildingData.WALL].health)
	var point := wall.global_position + Vector3(0.0, 1.3, 0.11)
	player.global_position = point + Vector3(0, -1.25, 2.0)
	await _wait_for_detonation()
	test._check(wall.health() > 0.0 and wall.health() < initial_wall_health, "first explosion applies partial damage")
	test._check(who.inventory.count(BuildingData.SATCHEL) == 4, "restarting does not refund a placed charge")
	_equip(BuildingData.SATCHEL)
	await _place_charge(point)
	await _wait_for_detonation()
	test._check(is_instance_valid(wall) and wall.health() > 0.0, "second charge deals additional damage without destroying a wall")
	await _place_charge(point)
	await _wait_for_detonation()
	test._check(not construction.pieces.has(2) and not construction.pieces.has(3) and construction.pieces.has(1),
		"third charge destroys the wall and its unsupported roof while the foundation survives")
	await _aim(point)
	test._check(not who.aim_surface(PlayerInteraction.USE_REACH).get("collider") is BuildingPiece,
		"the opening is free of surviving wall collision")
	if DisplayServer.get_name() != "headless":
		test._check(player.get_tree().get_node_count_in_group(BuildingBreakFX.DEBRIS_GROUP) > 0,
			"broken wall and roof produce physical timber debris")
		await test._shot("wall-breach")
		print("[Raid] Timber breakup at %d FPS with %d active debris bodies" % [
			Engine.get_frames_per_second(), player.get_tree().get_node_count_in_group(BuildingBreakFX.DEBRIS_GROUP)])
	var wall_entry := Transform3D(Basis.IDENTITY, point - Vector3.UP * 1.225 + Vector3.BACK * 0.85)
	test._check(not player.test_move(wall_entry, Vector3.FORWARD * 1.65), "the player capsule can cross the damaged wall opening")

	var door: BuildingPiece = construction.pieces.get(6)
	test._check(door != null and door.record.get("locked", false), "another base's locked door survives the wall raid")
	if not door:
		return
	var leaf := door.global_position + Vector3(-0.16, 1.22, 0.08)
	await _place_charge(leaf)
	await _wait_for_detonation()
	test._check(construction.pieces.has(6) and door.record.locked, "damaging a locked door leaves its lock in place")
	await _place_charge(leaf)
	await _wait_for_detonation()
	test._check(not construction.pieces.has(6) and construction.pieces.has(5),
		"second door hit destroys the locked leaf and leaves its doorway")
	var door_entry := Transform3D(Basis.IDENTITY, leaf - Vector3.UP * 1.15 + Vector3.BACK * 0.85)
	test._check(not player.test_move(door_entry, Vector3.FORWARD * 1.65), "the player capsule can cross the empty doorway")
	if DisplayServer.get_name() != "headless":
		var lock_debris := construction.raids.get_children().any(func(child):
			return child is RigidBody3D and child.get_child_count() > 1 \
				and child.get_child(1).scene_file_path.ends_with("door_lock.glb"))
		test._check(lock_debris, "the installed lock appears in the door debris")
		await test._shot("door-breach")
	test._check(who.inventory.count(BuildingData.SATCHEL) == 0, "all five placed charges remain spent")
	await test._wait(2.5)
	test._check(construction.raids.get_child_count() == 0, "expired blast effects are cleaned up")


func _test_raid_reload() -> void:
	test._check(construction.pieces.has(1) and construction.pieces.has(5), "surviving structures reload")
	test._check(not construction.pieces.has(2) and not construction.pieces.has(3) and not construction.pieces.has(6),
		"wall, collapsed roof, and locked door remain destroyed after restart")
	test._check(construction.state.charges.is_empty() and who.inventory.count(BuildingData.SATCHEL) == 0,
		"restart creates no free charges or inventory refunds")
	var floor_piece: BuildingPiece = construction.pieces.get(1)
	if floor_piece:
		var entry := Transform3D(Basis.IDENTITY, floor_piece.global_position + Vector3(0.0, 0.065, 2.15))
		player.global_transform = entry
		await test._wait(0.7)
		test._check(not player.test_move(entry, Vector3.FORWARD * 1.65),
			"the player's collision capsule can enter through the saved breach")


func _test_support_loss() -> void:
	if not construction.pieces.is_empty():
		test._check(false, "support test requires a fresh isolated save")
		return
	var pos := player.global_position.snapped(Vector3(BuildingData.TILE, 0, BuildingData.TILE)) + Vector3.UP * 4.0
	player.global_position = pos + Vector3(0, 0.35, 0.1)
	var floor_piece := _fixture(BuildingData.FOUNDATION, pos, [])
	floor_piece.record.health = 20.0
	var frame := _fixture(BuildingData.FRAME, pos + Vector3.FORWARD * BuildingData.GRID, [floor_piece.id])
	var door := _fixture(BuildingData.DOOR, frame.global_position, [frame.id], frame.id)
	_fixture(BuildingData.ROOF, pos + Vector3.UP * BuildingData.WALL_TOP, [floor_piece.id, frame.id])
	door.record.lock_owner = Game.player_name
	door.record.locked = true
	door.refresh_lock()
	who.inventory.add_item(BuildingData.SATCHEL, 2)
	_equip(BuildingData.SATCHEL)
	await _aim(pos)
	await test._wait(0.18)
	var placement: PlacementController = player.get_node("Placement")
	test._check(placement.is_valid(), "foundation top fits the charge (%s)" % placement._reason)
	test._click(true)
	await test._wait(0.10)
	test._click(false)
	test._check(construction.state.charges.size() == 1, "left click arms a charge on the foundation")
	await _place_charge(door.global_position + Vector3(-0.18, 1.28, 0.08))
	var charges: Dictionary = construction.state.charges
	test._check(charges.size() == 2, "a foundation and its door both accept charges")
	if charges.size() != 2:
		return
	var floor_charge: String = charges.keys()[0]
	var door_charge: String = charges.keys()[1]
	var door_model: Node3D = construction.raids._models[door_charge]
	var world_position := door_model.global_position
	var chunk := construction.world.streamer.chunk_at(pos)
	player.global_position = Vector3(-pos.x, pos.y, -pos.z)
	await test._wait(1.1)
	test._check(not chunk.colliders_on, "fixture colliders unload when the player moves away")
	charges[floor_charge].fuse_end = Time.get_unix_time_from_system() - 1.0
	for i in 3:
		await player.get_tree().physics_frame
	test._check(construction.pieces.is_empty(), "a lost foundation collapses its roof, doorway, door, and lock")
	var surviving: Dictionary = construction.state.charges.get(door_charge, {})
	test._check(surviving.get("target", -1) == 0 and is_instance_valid(door_model)
		and door_model.global_position.is_equal_approx(world_position),
		"live attached charge preserves its position and fuse when the door is destroyed")
	await _wait_for_detonation()


func _capture_blast_and_lock() -> void:
	who.select_slot(0)
	await _wait_for_detonation()
	await test._wait(0.18)
	await test._shot("satchel-blast")
	await test._wait(2.5)
	test._check(construction.raids.get_child_count() == 0, "rendered blast effects expire")
	var door: BuildingPiece = construction.pieces.get(6)
	if door:
		player.global_position = door.global_position + Vector3(0.32, -0.05, 1.55)
		await _aim(door.to_global(BuildingData.DOOR_HINGE + BuildingData.LOCK_MOUNT))
		await test._wait(0.3)
		await test._shot("door-lock")


func _test_smoking() -> void:
	var resource: ResourcePickup
	for pickup in player.get_tree().get_nodes_in_group("pickups"):
		if pickup.item_id == SmokingSession.PACK:
			resource = pickup
			break
	test._check(resource != null, "the camp supply contains the supplied cigarette packet")
	if not resource:
		return
	player.global_position = resource.global_position + Vector3(0, -0.54, 1.65)
	await _aim(resource.global_position)
	await test._tap(KEY_E)
	test._check(who.inventory.count(SmokingSession.PACK) == 1 and construction.state.taken_camp_packet,
		"the real pickup is collected and is saved as taken")
	_equip(SmokingSession.PACK)
	player.head.look(0, -player.head.pitch)
	await test._wait(0.55)
	await test._shot("01-packet-equipped")
	var session := who.smoking
	player.stats.food = 50.0
	player.stats.water = 50.0
	player.stats.health = 60.0
	test._click(true)
	await test._wait(0.04)
	test._click(false)
	await test._wait(0.65)
	test._check(session.stage == SmokingSession.Stage.EXTRACT, "left-click starts cigarette extraction")
	await test._shot("02-extract")
	await test._wait(0.76)
	test._check(session.stage == SmokingSession.Stage.HOLD
		and who.body.viewmodel.item_id == SmokingSession.CIGARETTE
		and SmokingSession.remaining(who.inventory.get_slot(who.active_slot)) == 19,
		"extraction removes one and leaves the supplied cigarette in hand")
	test._check(is_equal_approx(player.stats.health, 60.0), "unlit cigarette provides no healing")
	await test._shot("03-cigarette-held")
	await _press_use()
	await test._wait(0.92)
	await test._shot("04-light")
	await test._wait(0.69)
	var early := player.stats.health
	await test._wait(1.0)
	test._check(session.stage == SmokingSession.Stage.SMOKE and player.stats.health > early
		and player.stats.health < 60.0 + session.health_per_cigarette and session.burn_fraction() > 0.0,
		"smoking gradually restores health and shortens the paper")
	await test._shot("05-smoking")
	await test._third_person_shot(player, "06-world-puff", 0.09, true)
	while session.stage == SmokingSession.Stage.SMOKE:
		await player.get_tree().process_frame
	await test._shot("07-finish")
	await test._wait(0.67)
	test._check(session.stage == SmokingSession.Stage.IDLE and who.body.held_item() == SmokingSession.PACK
		and is_equal_approx(player.stats.health, 60.0 + session.health_per_cigarette),
		"the session removes its cigarette and grants only the configured total")
	var final_health := player.stats.health
	await test._wait(0.30)
	test._check(is_equal_approx(final_health, player.stats.health), "healing stops when the cigarette is finished")

	who.inventory.add_item(SmokingSession.PACK, 2, {"cigarettes": 0})
	var empty := _packet_slot(0)
	test._check(empty >= 0 and who.inventory.get_slot(empty).qty == 2, "equal-count packets stack without merging with the opened pack")
	who.inventory.split(empty)
	test._check(who.inventory.count(SmokingSession.PACK) == 3 and _packet_slot(19) >= 0,
		"splitting the empty stack preserves its contents and the opened packet")
	who.inventory.move(empty, who.active_slot)
	await test._wait(0.4)
	await _press_use()
	test._check(session.stage == SmokingSession.Stage.IDLE, "an empty packet cannot produce a cigarette")
	var opened := _packet_slot(19)
	test._check(who.drop(who.inventory, opened), "the opened packet can be dropped through the inventory")
	var drops: Dictionary = construction.state.packet_pickups
	test._check(drops.size() == 1 and SmokingSession.remaining(drops.values()[0]) == 19,
		"dropping persists the count and removes the source copy")


func _packet_slot(count: int) -> int:
	for i in who.inventory.storage_size:
		var slot = who.inventory.get_slot(i)
		if slot != null and slot.id == SmokingSession.PACK and SmokingSession.remaining(slot) == count:
			return i
	return -1


func _test_smoking_reload() -> void:
	test._check(_packet_slot(19) == -1 and who.inventory.count(SmokingSession.PACK) == 2,
		"restart restores only the two carried empty packets")
	var drops: Dictionary = construction.state.packet_pickups
	test._check(construction.state.taken_camp_packet and drops.size() == 1, "restart preserves the drop and the camp pickup stays spent")
	for pickup in player.get_tree().get_nodes_in_group("pickups"):
		if pickup.item_id != SmokingSession.PACK:
			continue
		player.global_position = pickup.global_position + Vector3(0, -0.40, 1.6)
		await _aim(pickup.global_position)
		await test._tap(KEY_E)
		break
	test._check(_packet_slot(19) >= 0 and construction.state.packet_pickups.is_empty(),
		"reclaiming the dropped packet restores exactly 19 cigarettes and clears the saved drop")

	var opened := _packet_slot(19)
	if opened < 0:
		return
	var belt := Inventory.HOTBAR_SIZE - 1
	if opened != belt:
		who.inventory.move(opened, belt)
	who.select_slot(belt)
	await test._wait(0.48)
	await _press_use()
	who.select_slot(0)
	await test._wait(0.48)
	test._check(who.smoking.stage == SmokingSession.Stage.IDLE and who.body.held_item() == &"rock"
		and _packet_slot(18) >= 0, "switching equipment interrupts extraction without refunding the cigarette")
	who.select_slot(belt)
	await test._wait(0.48)
	await _press_use()
	await test._wait(SmokingSession.EXTRACT_TIME)
	player.stats.food = 50.0
	player.stats.water = 50.0
	player.stats.health = player.stats.max_health - 0.1
	who.smoking.duration = 2.0
	await _press_use()
	await test._wait(SmokingSession.LIGHT_TIME + who.smoking.duration + SmokingSession.FINISH_TIME)
	test._check(is_equal_approx(player.stats.health, player.stats.max_health) and _packet_slot(17) >= 0,
		"healing caps at max health and the second cigarette stays spent")

func _press_use() -> void:
	test._click(true)
	await test._wait(0.10)
	test._click(false)
	await test._frames(2)

