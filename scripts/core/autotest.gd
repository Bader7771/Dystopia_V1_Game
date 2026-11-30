extends Node
## Automated playtest. Inactive unless the game is launched with:  godot --path . -- --autotest[=mode]
## Drives the real game through Input events (keys, mouse motion), checks results, and saves screenshots
## to res://screenshots/. Modes: "full" (default), "intro", "shots" (visual pass only), "perf".
## The full run plays the first survival experience end to end: wake up, chop a tree, collect the wood, mine a
## stone deposit, collect the stone, loot a crate, wear the clothes, plus the original movement / UI checks.

var mode := ""
var results: Array[String] = []
var failures := 0
var out_dir := "res://screenshots/"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest"):
			mode = a.get_slice("=", 1) if a.contains("=") else "full"
	if mode == "":
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	_run.call_deferred()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := ProjectSettings.globalize_path(out_dir + name + ".png")
	img.save_png(p)
	print("[AutoTest] screenshot ", p)


func _check(cond: bool, what: String) -> void:
	var line := ("PASS  " if cond else "FAIL  ") + what
	if not cond:
		failures += 1
	results.append(line)
	print("[AutoTest] ", line)


func _key(keycode: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	ev.keycode = keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _tap(keycode: Key) -> void:
	_key(keycode, true)
	await _frames(2)
	_key(keycode, false)
	await _frames(2)


func _mouse_move(rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	ev.screen_relative = rel
	ev.position = get_viewport().get_visible_rect().size * 0.5
	Input.parse_input_event(ev)


func _fps_sample(sec: float) -> float:
	var f0 := Engine.get_frames_drawn()
	var t0 := Time.get_ticks_usec()
	await _wait(sec)
	return (Engine.get_frames_drawn() - f0) / ((Time.get_ticks_usec() - t0) / 1e6)


func _run() -> void:
	while Game.state == Game.State.LOADING:
		await _frames(1)
	var p: PlayerController = Game.player
	var cam: PlayerCamera = p.head
	if mode == "pose":
		await _pose_shots(p)
		_finish()
		return
	if Game.state == Game.State.INTRO:
		await _intro_test(p)
		if mode == "intro":
			_finish()
			return
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	await _wait(1.5)

	_check(get_tree().current_scene.get_node("World/Terrain").get_child_count() > 10, "terrain chunks exist")
	_check(get_tree().current_scene.get_node("World/Vegetation").get_child_count() > 50, "vegetation spawned")
	var fps := await _fps_sample(2.0)
	results.append("INFO  fps at spawn: %.1f" % fps)
	print("[AutoTest] fps at spawn ", fps)
	_check(p.is_on_floor(), "player stands on terrain at spawn")
	await _shot("05_awake_view")

	# look around (mouse motion through the input system)
	var yaw0 := p.rotation.y
	for i in 30:
		_mouse_move(Vector2(-14, 0))
		await _frames(1)
	_check(absf(angle_difference(yaw0, p.rotation.y)) > 0.3, "mouse yaw rotates the view (%.2f rad)" % absf(angle_difference(yaw0, p.rotation.y)))
	await _wait(0.3)
	await _shot("06_look_around")
	for i in 20:
		_mouse_move(Vector2(0, -8))
		await _frames(1)
	_check(cam.pitch > 0.15, "mouse pitch looks up (pitch %.2f rad)" % cam.pitch)
	await _shot("07_look_up")
	for i in 40:
		_mouse_move(Vector2(0, 12))
		await _frames(1)
	await _wait(0.3)
	await _shot("08_look_down_body")
	cam.look(0, -cam.pitch)

	if mode == "gather":
		var pos0w := p.global_position
		_key(KEY_W, true); await _wait(2.0); _key(KEY_W, false)
		print("[AutoTest] walked ", Vector2(p.global_position.x - pos0w.x, p.global_position.z - pos0w.z).length(), " vel ", p.velocity, " floor ", p.is_on_floor())
		await _survival_test(p)
		_finish()
		return
	if mode == "perf":
		await _perf()
		_finish()
		return
	if mode == "accum":
		# many motion events inside ONE frame (like a real high-rate mouse): Godot merges them
		var y0 := p.rotation.y
		for i in 10:
			_mouse_move(Vector2(-10, 0))
		await _frames(3)
		var got := absf(p.rotation.y - y0)
		var want: float = 100.0 * InputSetup.mouse_sensitivity
		_check(absf(got - want) < want * 0.1, "accumulated motion keeps full sensitivity (got %.3f, want %.3f rad)" % [got, want])
		_finish()
		return
	if mode == "torch":
		var w := get_tree().current_scene.get_node("World") as World
		for spec in [[0.0, "16_torch_meadow"], [PI, "17_torch_backlit"]]:
			p.global_position = Vector3(40, w.map.height_at(40, 20) + 0.3, 20)
			p.rotation.y = spec[0]
			await _tap(KEY_3)
			await _wait(1.5)
			await _shot(spec[1])
		var held := p.get_node("Body").held_root as Node3D
		for c in held.find_children("*", "GPUParticles3D", true, false):
			c.visible = false
		await _wait(0.5)
		await _shot("18_torch_light_only")
		for c in held.find_children("*", "GPUParticles3D", true, false):
			c.visible = true
			print("[AutoTest] particles ", c.name, " amount ", c.amount, " global_scale ", c.global_transform.basis.get_scale(), " pos ", c.global_position, " cam ", p.head.camera.global_position)
		for c in held.find_children("*", "OmniLight3D", true, false):
			c.visible = false
		await _wait(0.5)
		await _shot("19_torch_particles_only")
		_finish()
		return
	if mode == "shots":
		await _overview_shots(p)
		_finish()
		return

	# movement checks on the flat old camp clearing (the wake-up spot is on a sloping bank)
	p.global_transform = (get_tree().current_scene.get_node("World") as World).camp_transform()
	p.velocity = Vector3.ZERO
	await _wait(0.6)
	# walk forward with W
	var pos0 := p.global_position
	_key(KEY_W, true)
	await _wait(2.0)
	_key(KEY_W, false)
	var walked := Vector2(p.global_position.x - pos0.x, p.global_position.z - pos0.z).length()
	_check(walked > 5.0, "W walks forward (%.1f m in 2 s)" % walked)
	# strafe A / D, back S
	pos0 = p.global_position
	_key(KEY_A, true); await _wait(0.8); _key(KEY_A, false)
	_key(KEY_D, true); await _wait(0.4); _key(KEY_D, false)
	_key(KEY_S, true); await _wait(0.5); _key(KEY_S, false)
	_check(p.global_position.distance_to(pos0) > 1.0, "A/S/D strafe and back-pedal move the player")
	# sprint
	await _wait(0.5)
	pos0 = p.global_position
	_key(KEY_W, true); _key(KEY_SHIFT, true)
	await _wait(1.5)
	await _shot("09_sprinting")
	await _wait(0.5)
	_key(KEY_SHIFT, false); _key(KEY_W, false)
	var ran := Vector2(p.global_position.x - pos0.x, p.global_position.z - pos0.z).length()
	_check(ran > walked * 1.2, "sprint is faster than walking (%.1f m in 2 s)" % ran)
	# jump
	await _wait(0.6)
	var y0 := p.global_position.y
	var peak := y0
	_key(KEY_SPACE, true)
	for i in 40:
		await get_tree().physics_frame
		peak = maxf(peak, p.global_position.y)
	_key(KEY_SPACE, false)
	_check(peak - y0 > 0.6, "space jumps (peak %.2f m)" % (peak - y0))
	await _wait(1.2)
	_check(p.is_on_floor(), "gravity brings the player back to the ground")
	# collision: walk into the nearest tree trunk
	await _collision_test(p)

	# inventory
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "mouse captured while playing")
	await _tap(KEY_TAB)
	await _wait(0.6)
	_check(Game.state == Game.State.INVENTORY, "TAB opens the inventory")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "mouse cursor visible in inventory")
	var ui := get_tree().current_scene.get_node_or_null("UI/Inventory")
	_check(ui != null and ui.visible, "inventory panel visible")
	if ui and ui.has_method("debug_slot_count"):
		_check(ui.debug_slot_count() == 40, "inventory shows %d slots" % ui.debug_slot_count())
		_check(ui.debug_filled_count() == 3, "inventory shows the 3 starter tools (%d filled)" % ui.debug_filled_count())
	# moving the mouse in the inventory must NOT turn the camera
	var yaw1 := p.rotation.y
	for i in 10:
		_mouse_move(Vector2(20, 0))
		await _frames(1)
	_check(is_equal_approx(p.rotation.y, yaw1), "camera does not turn while inventory is open")
	if ui and ui.has_method("debug_hover_slot"):
		ui.debug_hover_slot(6)
		await _frames(3)
	await _shot("11_inventory_start")
	# W does not move while inventory open
	pos0 = p.global_position
	_key(KEY_W, true); await _wait(0.5); _key(KEY_W, false)
	_check(p.global_position.distance_to(pos0) < 0.3, "player does not walk while inventory is open")
	await _tap(KEY_TAB)
	await _wait(0.4)
	_check(Game.state == Game.State.PLAYING, "TAB closes the inventory")
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "mouse re-captured after closing")
	var yaw2 := p.rotation.y
	for i in 10:
		_mouse_move(Vector2(15, 0))
		await _frames(1)
	_check(absf(p.rotation.y - yaw2) > 0.1, "mouse look works again after closing")
	# pause menu
	await _tap(KEY_ESCAPE)
	await _wait(0.3)
	_check(Game.state == Game.State.PAUSED and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "ESC pauses and frees the mouse")
	await _shot("12_paused")
	await _tap(KEY_ESCAPE)
	await _wait(0.3)
	_check(Game.state == Game.State.PLAYING and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "ESC resumes and recaptures the mouse")
	# tool swing
	var body := p.get_node("Body") as PlayerBody
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(8)
	_check(body.animator.swing > 0.0, "left click swings the held tool")
	ev = ev.duplicate(); ev.pressed = false
	Input.parse_input_event(ev)
	await _wait(0.6)
	# hotbar selection
	await _tap(KEY_3)
	await _wait(0.2)
	_check(body.held_item() == &"torch", "key 3 equips the torch")
	await _tap(KEY_3)
	await _wait(0.5)
	await _shot("13_torch_selected")
	await _tap(KEY_1)
	await _wait(0.6)
	await _survival_test(p)
	await _overview_shots(p)
	_finish()


func _perf() -> void:
	var scene := get_tree().current_scene
	var env: Environment = (scene.get_node("Environment") as SkyEnvironment).world_env.environment
	var sun: DirectionalLight3D = (scene.get_node("Environment") as SkyEnvironment).sun
	var veg := scene.get_node("World/Vegetation")
	var props := scene.get_node("World/Props")
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	var report := func(label: String) -> void:
		await _wait(0.5)
		var f := await _fps_sample(2.0)
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		var cpu := RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
		var proc := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		var phys := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prim := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var line := "PERF  %-22s %5.1f fps | gpu %5.1f ms | render-cpu %5.1f ms | process %5.1f ms | physics %5.1f ms | draws %d | prims %dk" % [label, f, gpu, cpu, proc, phys, dc, prim / 1000]
		results.append(line)
		print("[AutoTest] ", line)
	await report.call("baseline")
	var fire := scene.get_node("World/Props/Campfire")
	fire.visible = false
	for l in fire.find_children("*", "OmniLight3D", true, false): l.visible = false
	await report.call("- campfire")
	env.volumetric_fog_enabled = false
	await report.call("- volumetric fog")
	env.ssao_enabled = false
	await report.call("- ssao")
	get_viewport().use_taa = false
	await report.call("- taa")
	sun.shadow_enabled = false
	await report.call("- sun shadows")
	for c in veg.get_children():
		if c.name.begins_with("Grass"): c.visible = false
	await report.call("- grass")
	for c in veg.get_children():
		if c.name.begins_with("Ferns"): c.visible = false
	await report.call("- ferns")
	for c in veg.get_children():
		if c.name.begins_with("Trees") or c.name.begins_with("Saplings"): c.visible = false
	await report.call("- trees")
	props.visible = false
	await report.call("- props")
	scene.get_node("Player/Body").visible = false
	await report.call("- player body")
	scene.get_node("World/Sea").visible = false
	await report.call("- sea")
	scene.get_node("World/Terrain").visible = false
	await report.call("- terrain")
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	await report.call("- sky")
	results.append("INFO  window %s, render size %s" % [str(DisplayServer.window_get_size()), str(get_viewport().get_visible_rect().size)])


func _collision_test(p: PlayerController) -> void:
	var veg := get_tree().current_scene.get_node("World/Vegetation") as Vegetation
	var best := Vector3.ZERO
	var bd := 1e9
	for t in veg.tree_positions:
		var d := Vector2(t.x - p.global_position.x, t.z - p.global_position.z).length()
		if d < bd and d > 3.0:
			bd = d; best = t
	# stand 4 m from the tree and face it
	var dir := Vector3(best.x - p.global_position.x, 0, best.z - p.global_position.z).normalized()
	var start := Vector3(best.x, 0, best.z) - dir * 4.0
	start.y = (get_tree().current_scene.get_node("World") as World).map.height_at(start.x, start.z) + 0.3
	p.global_position = start
	p.velocity = Vector3.ZERO
	p.rotation.y = atan2(-dir.x, -dir.z)
	await _wait(0.5)
	_key(KEY_W, true)
	await _wait(2.5)
	_key(KEY_W, false)
	var dist := Vector2(best.x - p.global_position.x, best.z - p.global_position.z).length()
	_check(dist > 0.45, "tree trunk blocks the player (stopped %.2f m from trunk centre)" % dist)
	await _shot("10_tree_collision")


func _overview_shots(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var spots := [
		["50_forest_floor", Vector3(-20, 0, 20), -0.12, 2.2],
		["51_meadow_mountain", Vector3(120, 0, 10), -0.02, 1.0],
		["52_beach", Vector3(0, 0, 175), -0.1, 3.14],
		["53_mountain_view", Vector3(40, 0, -5), 0.1, 0.83],
		["54_mountain_slope", Vector3(-20, 0, -55), 0.1, 0.9],
	]
	for s in spots:
		var pos: Vector3 = s[1]
		pos.y = world.map.height_at(pos.x, pos.z) + 0.3
		p.global_position = pos
		p.velocity = Vector3.ZERO
		p.rotation.y = s[3]
		p.head.look(0, s[2] - p.head.pitch)
		await _wait(1.2)
		await _shot(s[0])
	# aerial overview with a temporary camera
	var c := Camera3D.new()
	c.far = 2000
	get_tree().current_scene.add_child(c)
	c.global_position = Vector3(160, 95, 230)
	c.look_at(Vector3(-10, 10, 0))
	c.current = true
	await _wait(1.0)
	await _shot("55_aerial")
	c.queue_free()


func _finish() -> void:
	print("[AutoTest] ===== RESULTS =====")
	for r in results:
		print("[AutoTest] ", r)
	print("[AutoTest] failures: ", failures)
	var f := FileAccess.open(ProjectSettings.globalize_path(out_dir + "results.txt"), FileAccess.WRITE)
	f.store_string("\n".join(results) + "\nfailures: %d\n" % failures)
	f.close()
	await _wait(0.2)
	get_tree().quit(1 if failures > 0 else 0)


# ================================================================= first survival experience

func _intro_test(p: PlayerController) -> void:
	var wake := get_tree().current_scene.get_node_or_null("WakeUp") as WakeUpSequence
	_check(wake != null, "new game starts with the wake-up sequence")
	while get_tree().current_scene.get_node_or_null("UI/Loading") != null:
		await _frames(1)
	await _wait(2.5)
	_check(Game.state == Game.State.INTRO, "intro: game is in the INTRO state")
	_check(wake.waiting, "intro: 'PRESS SPACE TO WAKE UP' prompt is shown")
	var body := p.get_node("Body") as PlayerBody
	_check(body.cinematic and body.shadow_root.transform.basis.get_euler().x < -1.0, "intro: survivor lies on the ground")
	_check(get_viewport().get_camera_3d() == wake.cam, "intro: cinematic camera is active")
	await _shot("01_sleeping_on_beach")
	# W / mouse must not move the sleeper
	var pos0 := p.global_position
	_key(KEY_W, true); await _wait(0.4); _key(KEY_W, false)
	_check(p.global_position.distance_to(pos0) < 0.05, "intro: no movement before waking")
	await _tap(KEY_SPACE)
	await _frames(3)
	_check(wake.waking, "SPACE starts waking up")
	for spec in [[0.3, "02_waking_up"], [0.5, "03_sitting_up"], [0.66, "03b_getting_up"], [0.8, "04_standing_up"]]:
		while wake.waking and wake.progress < spec[0]:
			await _frames(1)
		await _shot(spec[1])
	var t := 0.0
	while Game.state != Game.State.PLAYING and t < 8.0:
		await _wait(0.1)
		t += 0.1
	_check(Game.state == Game.State.PLAYING, "wake-up ends in normal play")
	_check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "mouse captured after waking up")
	_check(get_viewport().get_camera_3d() == p.head.camera, "first-person camera active after waking up")
	_check(not body.cinematic, "body back to first-person mode")
	await _frames(2)
	_check(get_tree().current_scene.get_node_or_null("WakeUp/IntroCamera") == null, "intro camera removed")


func _aim_at(p: PlayerController, target: Vector3) -> void:
	var eye := p.head.camera.global_position
	var d := target - eye
	p.rotation.y = atan2(-d.x, -d.z)
	var want := atan2(d.y, Vector2(d.x, d.z).length())
	p.head.look(0, want - p.head.pitch)


func _stand_near(p: PlayerController, target: Vector3, dist: float) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var dir := Vector3(p.global_position.x - target.x, 0, p.global_position.z - target.z)
	if dir.length() < 0.1:
		dir = Vector3.BACK
	dir = dir.normalized()
	var best := Vector3.ZERO
	# try a few directions so we stand on open ground
	for k in 8:
		var d := dir.rotated(Vector3.UP, k * TAU / 8.0)
		var pos := target + d * dist
		pos.y = world.map.height_at(pos.x, pos.z) + 0.15
		var q := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new(); cap.radius = 0.32; cap.height = 1.6
		q.shape = cap
		q.transform = Transform3D(Basis(), pos + Vector3(0, 0.95, 0))
		q.exclude = [p.get_rid()]
		if p.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			best = pos
			break
	if best == Vector3.ZERO:
		best = target + dir * dist
		best.y = world.map.height_at(best.x, best.z) + 0.15
	p.global_position = best
	p.velocity = Vector3.ZERO
	await _wait(0.4)


func _click(pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = get_viewport().get_visible_rect().size * 0.5
	Input.parse_input_event(ev)


func _pickups_of(id: StringName, near: Vector3, radius: float) -> Array:
	var out := []
	for n in get_tree().get_nodes_in_group("pickups"):
		var pk := n as ResourcePickup
		if pk and not pk.is_queued_for_deletion() and pk.item_id == id and pk.global_position.distance_to(near) < radius:
			out.append(pk)
	return out


func _collect(p: PlayerController, pk: ResourcePickup) -> bool:
	if not is_instance_valid(pk):
		return false
	await _stand_near(p, pk.global_position, 1.4)
	_aim_at(p, pk.global_position + Vector3(0, 0.05, 0))
	await _frames(4)
	var inter := p.get_node("Interaction") as PlayerInteraction
	if inter.target_interactable != pk:
		print("[AutoTest] pickup not targeted: ", inter.target_interactable)
		return false
	await _tap(KEY_E)
	await _wait(0.3)
	return true


func _survival_test(p: PlayerController) -> void:
	var scene := get_tree().current_scene
	var world := scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var body := p.get_node("Body") as PlayerBody
	var ui := scene.get_node("UI/Inventory")
	var inv := inter.inventory
	_check(inv.count(&"wood") == 0 and inv.count(&"stone") == 0, "castaway starts without resources")

	# ---------------- tree: pick a healthy tree near the wake-up beach
	var tree: TreeResourceNode = null
	var bd := 1e9
	var ws := Vector3(world.map.wake_spot.x, 0, world.map.wake_spot.y)
	for t in world.resources.trees:
		var d := Vector2(t.rec.pos.x - ws.x, t.rec.pos.z - ws.z).length()
		if t.alive and t.rec.is_pine and d < bd and d > 12.0:
			bd = d; tree = t
	_check(tree != null, "found a tree %.0f m from the wake-up spot" % bd)
	var trunk: Vector3 = tree.rec.pos + Vector3(0, 1.3, 0)
	await _stand_near(p, tree.rec.pos, 1.55)
	_aim_at(p, trunk)
	await _frames(4)
	_check(inter.target_resource == tree, "aiming at the tree targets it (%s)" % tree.display_name)
	await _shot("20_tree_targeted")
	# wrong tool: pickaxe does nothing to trees
	await _tap(KEY_2)
	await _wait(0.7)
	var h0 := tree.health
	_click(true); await _wait(0.5); _click(false)
	await _wait(0.6)
	_check(is_equal_approx(tree.health, h0), "pickaxe does not damage trees (needs the hatchet)")
	# out of reach: no damage from 3.5 m
	await _tap(KEY_1)
	await _wait(0.7)
	# chop with the hatchet: hold the mouse button
	var hits := 0
	var last := tree.health
	_click(true)
	var t0 := 0.0
	var shot_hit := false
	while tree.alive and t0 < 15.0:
		await _wait(0.05)
		t0 += 0.05
		if tree.health < last:
			hits += 1
			last = tree.health
			if hits == 2 and not shot_hit:
				shot_hit = true
				await _shot("21_chopping_tree")
	_click(false)
	_check(hits >= 3, "tree takes several hatchet hits (%d hits, %.0f hp)" % [hits, tree.max_health])
	_check(not tree.alive, "tree is felled")
	p.head.look(0, 0.12 - p.head.pitch)
	await _wait(2.4)
	await _shot("22_tree_falling")
	_check((tree.rec.shape as CollisionShape3D).disabled, "felled tree no longer blocks")
	var woods := []
	var wt := 0.0
	while woods.size() < 3 and wt < 10.0:
		await _wait(0.25)
		wt += 0.25
		woods = _pickups_of(&"wood", tree.rec.pos, 25.0)
	_check(woods.size() >= 2, "felled tree drops wood pickups (%d)" % woods.size())
	await _wait(1.0)
	if woods.size() > 0:
		await _stand_near(p, woods[0].global_position, 1.6)
		_aim_at(p, woods[0].global_position)
		await _frames(4)
		await _shot("23_wood_pickup_prompt")
	# pickup distance: from 4 m E does nothing
	if woods.size() > 0:
		var w0: ResourcePickup = woods[0]
		await _stand_near(p, w0.global_position, 4.2)
		_aim_at(p, w0.global_position)
		await _frames(4)
		await _tap(KEY_E)
		await _wait(0.2)
		_check(inv.count(&"wood") == 0 and is_instance_valid(w0) and not w0.is_queued_for_deletion(), "pickups can't be collected from 4 m away")
	var expected := 0
	for w in woods:
		expected += (w as ResourcePickup).amount
	for w in woods:
		await _collect(p, w)
	await _wait(0.4)
	await _shot("24_wood_collected")
	_check(inv.count(&"wood") == expected and expected == tree.yield_amount, "collected all wood: %d in inventory (tree yield %d)" % [inv.count(&"wood"), tree.yield_amount])
	var wood_slots := 0
	for i in inv.size():
		if inv.get_slot(i) != null and inv.get_slot(i).id == &"wood":
			wood_slots += 1
	_check(wood_slots == 1, "wood stacks into one slot")
	await _tap(KEY_TAB)
	await _wait(0.5)
	await _shot("25_inventory_wood")
	await _tap(KEY_TAB)
	await _wait(0.3)

	# ---------------- stone deposit
	var dep: RockResourceNode = null
	bd = 1e9
	for d in world.resources.deposits:
		var dd := d.world_position().distance_to(p.global_position)
		if d.alive and dd < bd:
			bd = dd; dep = d
	_check(dep != null, "found a stone deposit %.0f m away" % bd)
	var rock_c := dep.world_position() + Vector3(0, 0.35, 0)
	await _stand_near(p, dep.world_position(), 2.0)
	_aim_at(p, rock_c)
	await _frames(4)
	_check(inter.target_resource == dep, "aiming at the deposit targets it")
	await _shot("30_deposit_targeted")
	# hatchet does nothing to stone
	var r0 := dep.health
	_click(true); await _wait(0.5); _click(false)
	await _wait(0.6)
	_check(is_equal_approx(dep.health, r0), "hatchet does not mine stone (needs the pickaxe)")
	# walking into the deposit is blocked
	var before := p.global_position
	_key(KEY_W, true); await _wait(1.2); _key(KEY_W, false)
	var flat_d := Vector2(p.global_position.x - dep.world_position().x, p.global_position.z - dep.world_position().z).length()
	_check(flat_d > 0.5, "deposit collision blocks the player (%.2f m from centre)" % flat_d)
	await _stand_near(p, dep.world_position(), 2.0)
	_aim_at(p, rock_c)
	await _tap(KEY_2)
	await _wait(0.7)
	hits = 0
	last = dep.health
	_click(true)
	t0 = 0.0
	shot_hit = false
	while dep.alive and t0 < 15.0:
		await _wait(0.05)
		t0 += 0.05
		if dep.health < last:
			hits += 1
			last = dep.health
			if hits == 2 and not shot_hit:
				shot_hit = true
				await _shot("31_mining")
	_click(false)
	_check(hits >= 3 and not dep.alive, "deposit mined in %d pickaxe hits" % hits)
	await _wait(0.5)
	await _shot("32_deposit_broken")
	await _wait(2.0)
	var stones := _pickups_of(&"stone", dep.world_position(), 8.0)
	await _shot("32b_stone_pickups")
	_check(stones.size() >= 2, "broken deposit drops stone pickups (%d)" % stones.size())
	var st_exp := 0
	for s in stones:
		st_exp += (s as ResourcePickup).amount
	for s in stones:
		await _collect(p, s)
	await _wait(0.3)
	_check(inv.count(&"stone") == st_exp and st_exp == dep.yield_amount, "collected all stone: %d (deposit yield %d)" % [inv.count(&"stone"), dep.yield_amount])
	await _shot("33_stone_collected")
	await _tap(KEY_TAB)
	await _wait(0.5)
	await _shot("34_inventory_wood_stone")
	await _tap(KEY_TAB)
	await _wait(0.3)

	# ---------------- loot crate
	var crate: LootContainer = null
	bd = 1e9
	for c in world.loot.crates:
		var dd := world.map.wake_dist(c.global_position.x, c.global_position.z)
		var has_cloth := false
		for sl in c.inventory.slots:
			if sl != null and Items.get_item(sl.id).category == ItemData.Category.CLOTHING:
				has_cloth = true
		if has_cloth and dd < bd:
			bd = dd; crate = c
	_check(crate != null, "a crate with clothing exists (%s, %.0f m from wake spot)" % [crate.location_kind if crate else "-", bd])
	await _stand_near(p, crate.global_position, 1.7)
	await _wait(0.3)
	_aim_at(p, crate.global_position + Vector3(0, 0.3, 0))
	await _frames(4)
	_check(inter.target_interactable == crate, "aiming at the crate shows its prompt")
	await _shot("40_crate_prompt")
	await _tap(KEY_E)
	await _wait(0.8)
	_check(Game.state == Game.State.INVENTORY and Game.container == crate, "E opens the crate")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "cursor free while looting")
	_check(ui.debug_loot_visible(), "loot panel shown next to the inventory")
	await _shot("41_crate_open")
	var loot_ids := []
	for sl in crate.inventory.slots:
		if sl != null:
			loot_ids.append(sl.id)
	ui.take_all()
	await _wait(0.3)
	_check(crate.is_empty(), "TAKE ALL empties the crate")
	var clothes := []
	for id in loot_ids:
		_check(inv.count(id) > 0, "looted %s is in the inventory" % Items.get_item(id).display_name)
		if Items.get_item(id).category == ItemData.Category.CLOTHING:
			clothes.append(id)
	await _tap(KEY_TAB)
	await _wait(0.4)
	_check(Game.state == Game.State.PLAYING and Game.container == null, "closing returns to play")
	# make sure we try on every kind of clothing: add any missing pieces from other crates' contents
	for id in [&"shirt", &"jacket", &"pants", &"boots"]:
		if inv.count(id) == 0:
			for c in world.loot.crates:
				for i in c.inventory.size():
					var sl = c.inventory.get_slot(i)
					if sl != null and sl.id == id and inv.count(id) == 0:
						inv.add_item(id, 1)
						c.inventory.take_from(i, 1)
	# equip by double-click in the inventory screen
	await _tap(KEY_TAB)
	await _wait(0.4)
	var shadow := body.shadow_root
	for id in [&"shirt", &"pants", &"boots", &"jacket"]:
		for i in inv.storage_size:
			var sl = inv.get_slot(i)
			if sl != null and sl.id == id:
				ui.debug_activate(inv, i)
				await _wait(0.2)
				break
		var d: ItemData = Items.get_item(id)
		_check(inv.get_slot(inv.equip_index(d.equip_slot)) != null and inv.get_slot(inv.equip_index(d.equip_slot)).id == id, "%s equipped in the %s slot" % [d.display_name, ItemData.SLOT_NAMES[d.equip_slot]])
		if id == &"shirt":
			await _wait(0.5)
			await _shot("42_wearing_shirt")
	await _wait(0.8)
	await _shot("43_fully_dressed_inventory")
	var vis := {}
	for mi in shadow.find_children("*", "MeshInstance3D", true, false):
		vis[String(mi.name)] = mi.visible
	_check(vis.get("Outfit_jacket", false) and vis.get("Outfit_pants", false) and vis.get("Outfit_boots", false), "world body shows jacket, jeans and boots")
	_check(not vis.get("Outfit_shorts", true), "underwear hidden under the jeans")
	await _tap(KEY_TAB)
	await _wait(0.4)
	await _shot("44_first_person_jacket_sleeves")
	await _third_person_shot(p, "45_dressed_in_world")
	# unequip pants: shorts must show again
	await _tap(KEY_TAB)
	await _wait(0.3)
	ui.debug_activate(inv, inv.equip_index(ItemData.Slot.LEGS))
	await _wait(0.3)
	vis.clear()
	for mi in shadow.find_children("*", "MeshInstance3D", true, false):
		vis[String(mi.name)] = mi.visible
	_check(vis.get("Outfit_shorts", false) and not vis.get("Outfit_pants", true), "taking off the jeans shows the underwear again")
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"pants":
			ui.debug_activate(inv, i)
			break
	await _tap(KEY_TAB)
	await _wait(0.3)

	# ---------------- stacking + full inventory
	var w_before := inv.count(&"wood")
	inter.give(&"wood", 5)
	_check(inv.count(&"wood") == w_before + 5, "more wood stacks onto the existing stack")
	# fill every free storage slot, then try to pick up stone
	var filler := 0
	for i in inv.storage_size:
		if inv.get_slot(i) == null:
			inv.slots[i] = {"id": &"torch", "qty": 1}
			filler += 1
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"stone":
			sl.qty = Items.get_item(&"stone").max_stack
	inv.changed.emit()
	var pk: ResourcePickup = world.resources._spawn_one(&"stone", 25, p.global_position - p.global_basis.z * 1.3 + Vector3(0, 0.6, 0), Vector3.ZERO)
	await _wait(1.5)
	var s_before := inv.count(&"stone")
	await _collect(p, pk)
	_check(inv.count(&"stone") == s_before and is_instance_valid(pk) and pk.amount == 25, "full inventory: pickup stays in the world, nothing deleted")
	await _shot("46_inventory_full")
	# restore
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"torch" and filler > 0 and i != 2:
			inv.slots[i] = null
			filler -= 1
	inv.changed.emit()
	await _collect(p, pk)
	_check(not is_instance_valid(pk) or pk.is_queued_for_deletion() or pk.amount < 25, "after freeing space the pickup can be collected")


## Temporary third-person camera on the player, body rendered visibly.
func _third_person_shot(p: PlayerController, name: String) -> void:
	var body := p.get_node("Body") as PlayerBody
	var c := Camera3D.new()
	get_tree().current_scene.add_child(c)
	var fwd := -p.global_basis.z
	c.global_position = p.global_position + fwd * 2.6 + Vector3(0, 1.45, 0) + p.global_basis.x * 0.8
	c.look_at(p.global_position + Vector3(0, 1.0, 0))
	c.fov = 50
	c.current = true
	Outfit.set_shadow(body.shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	var vm := p.head.camera.get_node("ViewModel") as Node3D
	vm.visible = false
	await _wait(0.8)
	await _shot(name)
	Outfit.set_shadow(body.shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	vm.visible = true
	p.head.camera.current = true
	c.queue_free()
	await _wait(0.2)


## Debug: every wake-up key pose seen from the side and from the front.
func _pose_shots(p: PlayerController) -> void:
	var wake := get_tree().current_scene.get_node_or_null("WakeUp") as WakeUpSequence
	while get_tree().current_scene.get_node_or_null("UI/Loading") != null:
		await _frames(1)
	wake.set_process(false)
	var b := p.global_basis
	for t in [0.0, 0.18, 0.4, 0.62, 0.8, 1.0]:
		wake._apply_pose(t, 0.0)
		for side in [["side", b.x * 3.2 + Vector3.UP * 0.6], ["front", -b.z * 3.4 + Vector3.UP * 1.0]]:
			wake.cam.global_position = p.global_position + side[1] + b.z * 0.3
			wake.cam.look_at(p.global_position + Vector3.UP * 0.5 + b.z * 0.3)
			await _wait(0.25)
			await _shot("pose_%s_%02d" % [side[0], int(t * 100)])
