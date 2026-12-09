extends RefCounted
## Focused playtest using the live player, inventory, input, camera and rigs.

var driver: Node
var player: PlayerController
var who: PlayerInteraction
var vm: Viewmodel
var blender_frames := {}


func run(test: Node, local_player: PlayerController) -> void:
	driver = test
	player = local_player
	who = player.get_node("Interaction")
	vm = who.body.viewmodel
	var save := BuildingSave.path()
	if not save.get_file().begins_with("husk-base-test-"):
		driver._check(false, "Grip playtest requires an isolated building save")
		return
	var world := player.get_parent().get_node("World") as World
	player.global_transform = world.camp_transform()
	await driver._wait(0.8)
	var checked := true
	for id in Items.all_ids():
		var data: ItemData = Items.get_item(id)
		if data.is_holdable() and data.held_model:
			checked = checked and HoldProfiles.has_profile(id)
	driver._check(checked, "every equipable model has its own grip profile")
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",", false)
	var items: Array[StringName] = [BuildingData.PLAN, SmokingSession.PACK, &"revolver", &"rock",
		&"stone_hatchet", &"stone_pickaxe"]
	for id in Items.all_ids():
		var data: ItemData = Items.get_item(id)
		if data.is_holdable() and data.held_model and id != SmokingSession.CIGARETTE and not items.has(id):
			items.append(id)
	for id in items:
		if not only.is_empty() and not only.has(String(id)) and not (
				id == SmokingSession.PACK and only.has(String(SmokingSession.CIGARETTE))):
			continue
		player.global_transform = world.camp_transform()
		player.velocity = Vector3.ZERO
		player.head.look(0, -0.06 - player.head.pitch)
		await _equip(id)
		await _inspect(id)
		match id:
			BuildingData.PLAN:
				driver._check((player.get_node("Building") as BuildingController).active(), "the held plan activates building")
			SmokingSession.PACK:
				await _smoke()
			&"revolver", &"ak47", &"m4", &"shotgun":
				await _firearm(id)
			&"rock", &"stone_hatchet", &"stone_pickaxe":
				await _gather(world, id)
			&"bow":
				await _draw_bow()
			&"spear":
				await _use()
				await driver._shot("spear-thrust")
				await _wait_until(func() -> bool: return not vm.is_busy())
				Input.action_press("aim")
				await driver._wait(0.48)
				await driver._shot("spear-throw-ready")
				Input.action_release("aim")
			_:
				await _use()
				await driver._wait(0.32)

	if "--grip-render-data" in OS.get_cmdline_user_args():
		var file := FileAccess.open(driver.out_dir + "blender-poses.json", FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(blender_frames))
	if "--grip-debug" in OS.get_cmdline_user_args():
		await _test_editor()


func _equip(id: StringName) -> void:
	if who.building_plan_active():
		who.put_away_plan()
	if id == BuildingData.PLAN:
		await driver._tap(KEY_H)
		return
	var weapon: WeaponData = Items.get_item(id).weapon
	if id == &"bow" and who.inventory.count(&"arrow") == 0:
		who.inventory.add_item(&"arrow", 3)
	if who.inventory.count(id) == 0:
		who.inventory.add_item(id, 1, {"ammo": 2} if weapon and weapon.kind == WeaponData.Kind.FIREARM else {})
	for slot in who.inventory.storage_size:
		var item = who.inventory.get_slot(slot)
		if item != null and item.id == id:
			if slot >= Inventory.HOTBAR_SIZE:
				who.inventory.move(slot, Inventory.HOTBAR_SIZE - 1)
				slot = Inventory.HOTBAR_SIZE - 1
			who.select_slot(slot)
			break
	await _wait_until(func() -> bool: return vm.item_id == id and vm.is_ready())


func _inspect(id: StringName) -> void:
	await driver._wait(0.18)
	driver._check(vm.is_ready() and vm.item_id == id and vm.item != null, "%s equips through the hotbar" % id)
	if vm.item == null:
		return
	var root := String(id)
	_record_blender(root)
	await driver._shot(root + "-idle")
	if DisplayServer.get_name() != "headless":
		await _front(root + "-front")
		await driver._side_shot(player, root + "-side")
	var stable := _attached()
	_contact_probe(id)
	player.head.look(0.34, -0.71)
	await driver._wait(0.15)
	await driver._shot(root + "-down-left")
	stable = stable and _attached()
	player.head.look(-0.68, 1.14)
	await driver._wait(0.15)
	await driver._shot(root + "-up-right")
	stable = stable and _attached()
	player.head.look(0.34, -0.06 - player.head.pitch)
	driver._key(KEY_W, true)
	await driver._wait(0.23)
	await driver._shot(root + "-walk")
	stable = stable and _attached()
	driver._key(KEY_SHIFT, true)
	await driver._wait(0.25)
	await driver._shot(root + "-run")
	stable = stable and _attached()
	driver._key(KEY_SHIFT, false)
	driver._key(KEY_W, false)
	driver._key(KEY_CTRL, true)
	await driver._wait(0.22)
	await driver._shot(root + "-crouch")
	stable = stable and _attached()
	driver._key(KEY_CTRL, false)
	await driver._wait(0.12)
	await driver._tap(KEY_SPACE)
	await driver._shot(root + "-jump")
	stable = stable and _attached()
	await driver._wait(0.52)
	driver._check(stable, "%s keeps its grip through view and movement changes" % id)


func _attached() -> bool:
	if not vm.active_sockets.has(vm.profile.anchor):
		return false
	for side: String in vm.active_sockets:
		var expected: Transform3D = vm.active_sockets[side]
		var skin := vm.skel.get_bone_global_pose(vm.skel.find_bone("hand_" + side))
		skin *= vm.rig.sides[side].palm_local
		if skin.origin.distance_to(expected.origin) > 0.009 or (
				skin.basis.get_rotation_quaternion().angle_to(expected.basis.get_rotation_quaternion()) > deg_to_rad(8)):
			return false
	return true


func _contact_probe(id: StringName) -> void:
	var skel_to_item := vm.item_root.global_transform.affine_inverse() * vm.skel.global_transform
	for side: String in vm.profile.grips:
		if side not in ["r", "l"]:
			continue
		var pads: Array[Vector3] = []
		for finger in ["thumb", "index", "middle", "ring", "pinky"]:
			var joint := vm.skel.find_bone("%s_03_%s" % [finger, side])
			pads.append(skel_to_item * vm.skel.get_bone_global_pose(joint) * Vector3(0, 0.014, 0))
		print("[Grip] ", id, " ", side, " pads in item space ", pads)
		var socket: Transform3D = vm.profile.grips[side]
		var palm: Transform3D = skel_to_item * vm.rig.palm_xf(side)
		print("[Grip] ", id, " ", side, " socket error mm/deg ",
			1000.0 * palm.origin.distance_to(socket.origin), " / ",
			rad_to_deg(palm.basis.get_rotation_quaternion().angle_to(socket.basis.get_rotation_quaternion())),
			" wrist ", rad_to_deg(vm.rig.sides[side].wrist_angle))


func _record_blender(label: String) -> void:
	if not "--grip-render-data" in OS.get_cmdline_user_args():
		return
	var bones := {}
	for index in vm.skel.get_bone_count():
		bones[vm.skel.get_bone_name(index)] = [
			_columns(vm.skel.get_bone_global_rest(index)),
			_columns(vm.skel.get_bone_global_pose(index))]
	var view := vm.global_transform.affine_inverse()
	var sockets := {}
	var hands := {}
	for side in ["l", "r"]:
		if vm.profile.grips.has(side):
			sockets[side] = _columns(vm.profile.grips[side])
			var arm: ArmRig.ArmSide = vm.rig.sides[side]
			var axes := {}
			var style := HandPoses.get_pose(vm.hand_style(side))
			var weights := vm.profile.curls.get(side, []) as Array
			for digit in ArmRig.FINGERS.size():
				var name: String = ArmRig.FINGERS[digit]
				var chain: Array = arm.fingers[name]
				axes[name] = []
				for joint in 3:
					var axis: Vector3 = arm.axes[chain[joint]]
					var flex: float = float(style.flex[digit][joint]) * (weights[digit] if digit < weights.size() else 1.0)
					axes[name].append([[axis.x, axis.y, axis.z], flex])
			var palm := vm.rig.palm_xf(side)
			var thumb_base: int = arm.fingers["thumb"][0]
			var spread: Vector3 = arm.spread_axes[thumb_base]
			var roll := arm.thumb_axis * arm.thumb_roll_sign
			hands[side] = {"axes": axes, "palm": _columns(palm),
				"thumb_spread": [spread.x, spread.y, spread.z], "thumb_roll": [roll.x, roll.y, roll.z]}
	blender_frames[label] = {
		"id": vm.item_id, "model": vm.item.scene_file_path.trim_prefix("res://"),
		"item": _columns(view * vm.item_root.global_transform),
		"skeleton": _columns(view * vm.skel.global_transform),
		"sockets": sockets, "bones": bones, "hands": hands,
	}


func _columns(xf: Transform3D) -> Array:
	var values := []
	for v: Vector3 in [xf.basis.x, xf.basis.y, xf.basis.z, xf.origin]:
		values.append([v.x, v.y, v.z])
	return values


func _wait_until(condition: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 7000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await driver.get_tree().process_frame


func _front(name: String) -> void:
	var c := Camera3D.new()
	player.get_parent().add_child(c)
	var xf := player.head.camera.global_transform
	c.global_position = xf * Vector3(0.07, 0.04, -1.03)
	c.look_at(xf * Vector3(0, -0.12, -0.31))
	c.fov = 53
	c.near = 0.02
	c.current = true
	await driver._wait(0.08)
	await driver._shot(name)
	player.head.camera.current = true
	c.queue_free()


func _use() -> void:
	driver._click(true)
	await driver._wait(0.08)
	driver._click(false)


func _smoke() -> void:
	await _use()
	await driver._wait(0.56)
	await driver._shot("cigarette-extraction")
	await driver._wait(0.20)
	await driver._shot("cigarette-lift")
	await _wait_until(func() -> bool: return who.smoking.stage == SmokingSession.Stage.HOLD)
	driver._check(who.smoking.stage == SmokingSession.Stage.HOLD, "the pack hands off a single cigarette")
	await _inspect(SmokingSession.CIGARETTE)
	await _use()
	await driver._wait(0.92)
	await driver._shot("cigarette-lighting")
	await driver._wait(1.66)
	await driver._shot("cigarette-puff")
	driver._check(who.smoking.stage == SmokingSession.Stage.SMOKE and _attached(), "the cigarette stays attached during smoking")
	who.select_slot(0)


func _firearm(id: StringName) -> void:
	var weapon: WeaponData = Items.get_item(id).weapon
	who.inventory.add_item(weapon.ammo_item, weapon.mag_size * 2)
	var weapons: WeaponController = player.get_node("Weapons")
	var name := String(id)
	Input.action_press("aim")
	await driver._wait(0.38)
	await driver._shot(name + "-aim")
	Input.action_release("aim")
	await driver._frames(3)
	var rounds := weapons.loaded()
	Input.action_press("use")
	await _wait_until(func() -> bool: return weapons.loaded() < rounds)
	Input.action_release("use")
	await driver._shot(name + "-shot")
	driver._check(rounds > weapons.loaded(), "%s fires from the equipped grip" % id)
	await driver._wait(0.62)
	await driver._tap(KEY_R)
	await driver._wait(0.63)
	await driver._shot(name + "-reload")
	await _wait_until(func() -> bool: return vm.clip_name != "reload")
	driver._check(weapons.loaded() == weapon.mag_size and _attached(), "%s reloads and returns to the grip" % id)


func _draw_bow() -> void:
	await _wait_until(func() -> bool: return vm.arrow_nocked)
	var before := who.inventory.count(&"arrow")
	driver._click(true)
	await driver._wait(0.88)
	await driver._shot("bow-drawn")
	driver._click(false)
	await driver._wait(0.2)
	driver._check(who.inventory.count(&"arrow") == before - 1, "the bow draws and releases an arrow")


func _gather(world: World, id: StringName) -> void:
	var candidates: Array = world.resources.deposits if id == &"stone_pickaxe" else world.resources.trees
	var nearest: ResourceNode
	var best := INF
	for resource: ResourceNode in candidates:
		var distance := player.global_position.distance_squared_to(resource.world_position())
		if resource.alive and distance < best:
			nearest = resource
			best = distance
	if nearest == null:
		driver._check(false, "%s has a live gathering target" % id)
		return
	var target := nearest.world_position()
	await driver._stand_near(player, target, 1.55)
	var point := target + Vector3.UP * (0.24 if id == &"stone_pickaxe" else 1.06)
	driver._aim_at(player, point)
	await driver._wait(0.25)
	var count := who.inventory.count(nearest.yield_item)
	await _use()
	var impact: float = vm.profile.contact[0]
	await _wait_until(func() -> bool: return vm.clip_t >= impact or vm.clip_name != "attack")
	await driver._shot(String(id) + "-gather")
	driver._check(vm.clip_name == "attack" and _attached(), "%s keeps its grip at the impact pose" % id)
	await driver._wait(0.35)
	driver._check(who.inventory.count(nearest.yield_item) > count, "%s gathers through its live swing" % id)



func _test_editor() -> void:
	var editor = player.get_parent().get_node_or_null("GripEditor")
	var path := HoldProfiles.calibration_path()
	if not editor or path == HoldProfiles.CALIBRATION_PATH:
		driver._check(false, "the grip editor test requires a separate --grip-profile-save path")
		return
	var before := vm.wanted_id
	await driver._tap(KEY_F7)
	driver._check(editor._panel.visible and driver.get_tree().paused, "F7 opens the grip editor without advancing gameplay")
	var index: int = editor._ids.find(&"revolver")
	editor._item_list.select(index)
	editor._item_list.item_selected.emit(index)
	var field := editor._form.get_child(0).get_child(1) as SpinBox
	field.value = 0.014
	editor._target.select(1)
	editor._rebuild()
	var joint := editor._form.get_child(3).get_child(1) as SpinBox
	joint.value = 7.0
	editor._view(3)
	await driver._wait(0.25)
	await driver._shot("grip-editor")
	editor._save()
	var written := ConfigFile.new()
	var result := written.load(path)
	var saved: Dictionary = written.get_value("revolver", "adjustments", {}) if result == OK else {}
	driver._check(result == OK and is_equal_approx(saved.get("item", {}).get("position", Vector3.ZERO).x, 0.014),
		"the grip editor saves the chosen item transform")
	var saved_joints: Array = saved.get("r", {}).get("joints", [])
	driver._check(not saved_joints.is_empty() and is_equal_approx(saved_joints[0][0], 7.0),
		"the grip editor saves individual joint angles")
	await driver._tap(KEY_F7)
	driver._check(not driver.get_tree().paused and vm.wanted_id == before, "closing the editor restores the equipped item")
