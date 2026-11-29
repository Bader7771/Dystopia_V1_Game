extends Node
## Automated playtest. Inactive unless the game is launched with:  godot --path . -- --autotest[=mode]
## Drives the real game through Input events (keys, mouse motion), checks results, and saves screenshots
## to res://screenshots/. Modes: "full" (default), "shots" (visual pass only).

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
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	await _wait(1.5)
	var p: PlayerController = Game.player
	var cam: PlayerCamera = p.head

	_check(get_tree().current_scene.get_node("World/Terrain").get_child_count() > 10, "terrain chunks exist")
	_check(get_tree().current_scene.get_node("World/Vegetation").get_child_count() > 50, "vegetation spawned")
	var fps := await _fps_sample(2.0)
	results.append("INFO  fps at spawn: %.1f" % fps)
	print("[AutoTest] fps at spawn ", fps)
	_check(p.is_on_floor(), "player stands on terrain at spawn")
	await _shot("01_spawn_view")

	# look around (mouse motion through the input system)
	var yaw0 := p.rotation.y
	for i in 30:
		_mouse_move(Vector2(-14, 0))
		await _frames(1)
	_check(absf(p.rotation.y - yaw0) > 0.3, "mouse yaw rotates the view")
	await _wait(0.3)
	await _shot("02_look_left")
	for i in 20:
		_mouse_move(Vector2(0, -8))
		await _frames(1)
	_check(cam.pitch > 0.15, "mouse pitch looks up (pitch %.2f rad)" % cam.pitch)
	await _shot("03_look_up_trees")
	for i in 40:
		_mouse_move(Vector2(0, 12))
		await _frames(1)
	await _wait(0.3)
	await _shot("04_look_down_body")
	cam.look(0, -cam.pitch)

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
	await _shot("05_sprinting")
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
		_check(ui.debug_slot_count() >= 36, "inventory shows %d slots" % ui.debug_slot_count())
		_check(ui.debug_filled_count() == 7, "inventory shows the 7 starter items (%d filled)" % ui.debug_filled_count())
	# moving the mouse in the inventory must NOT turn the camera
	var yaw1 := p.rotation.y
	for i in 10:
		_mouse_move(Vector2(20, 0))
		await _frames(1)
	_check(is_equal_approx(p.rotation.y, yaw1), "camera does not turn while inventory is open")
	if ui and ui.has_method("debug_hover_slot"):
		ui.debug_hover_slot(6)
		await _frames(3)
	await _shot("06_inventory")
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
	await _shot("06b_paused")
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
	await _shot("07_torch_selected")
	await _tap(KEY_1)
	await _wait(0.6)
	await _shot("08_hatchet_selected")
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
	await _shot("09_tree_collision")


func _overview_shots(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var spots := [
		["10_forest_floor", Vector3(-20, 0, 20), -0.05, 2.2],
		["11_meadow_mountain", Vector3(120, 0, 10), 0.06, 1.0],
		["12_beach", Vector3(0, 0, 175), 0.0, 3.14],
		["14_mountain_view", Vector3(40, 0, -5), 0.14, 0.83],
		["15_mountain_slope", Vector3(-20, 0, -55), 0.25, 0.9],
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
	await _shot("13_aerial")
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
