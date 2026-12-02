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
		elif a.begins_with("--capture-dir="):
			out_dir = a.trim_prefix("--capture-dir=").trim_suffix("/") + "/"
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
	if DisplayServer.get_name() == "headless":
		return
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
	if mode == "basic-outfit":
		await _basic_outfit_test(p)
		_finish()
		return
	if mode == "ak-model":
		await _ak_model_test(p)
		_finish()
		return
	if mode == "double-barrel":
		await _double_barrel_test(p)
		_finish()
		return
	if mode == "monument-perf":
		await _monument_benchmark(p)
		_finish()
		return
	if mode == "character-pass":
		await _character_pass(p)
		_finish()
		return
	if mode == "m4-cache":
		await _m4_cache_pass(p)
		_finish()
		return
	if mode == "pose":
		await _pose_shots(p)
		_finish()
		return
	if mode == "wildlife":
		await _wildlife_shots(p)
		_finish()
		return
	if mode == "combat":
		await _combat_test(p)
		_finish()
		return
	if mode == "vm":
		await _viewmodel_shots(p)
		_finish()
		return
	if mode == "inventory":
		await _inventory_test(p)
		_finish()
		return
	if mode == "character":
		await _character_shots(p)
		_finish()
		return
	if mode == "soldierpose":
		while Game.state != Game.State.PLAYING:
			await _frames(1)
		var w := get_tree().current_scene.get_node("World") as World
		p.global_position = w.camp_transform().origin
		var g: Soldier = w.monument.soldiers[0]
		g.debug_freeze = true
		for st in [Soldier.State.GUARD, Soldier.State.COMBAT]:
			g.state = st
			g.aim_pitch = 0.0
			await _wait(2.0)
			var sk: Skeleton3D = g._skel
			var inv := sk.global_transform.affine_inverse()
			for b in ["upperarm_r", "lowerarm_r", "hand_r", "upperarm_l", "lowerarm_l", "hand_l"]:
				print("[Pose] %s %s skel=%s" % [Soldier.State.keys()[st], b, str((inv * (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b)).origin)).snapped(Vector3.ONE * 0.01))])
			print("[Pose] state=", g.state, " sleep=", g._sleeping, " dist=", g._player_dist, " gamestate=", Game.state)
			print("[Pose] gun origin skel=", (inv * g._gun_node.global_position).snapped(Vector3.ONE * 0.01), " muzzle skel=", (inv * g._muzzle.global_position).snapped(Vector3.ONE * 0.01))
			var c := Camera3D.new()
			get_tree().current_scene.add_child(c)
			for k in 3:
				var ang: float = g.rotation.y + [0.0, PI / 2, PI * 0.25][k]
				c.global_position = g.global_position + Vector3(-sin(ang), 0, -cos(ang)) * 2.6 + Vector3.UP * 1.3
				c.look_at(g.global_position + Vector3.UP * 1.1)
				c.current = true
				await _wait(0.15)
				await _shot("pose_%s_%d" % [Soldier.State.keys()[st], k])
			c.queue_free()
		_finish()
		return
	if mode == "soldiers":
		await _soldier_test(p)
		_finish()
		return
	if mode == "monument":
		await _monument_test(p)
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
		_check(ui.debug_slot_count() == Inventory.HOTBAR_SIZE + Inventory.MAIN_SIZE + Inventory.EQUIP_SIZE, "inventory shows %d slots" % ui.debug_slot_count())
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
	for id in [&"shirt", &"pants", &"boots", &"jacket"]:   # the jacket replaces the shirt (same torso slot)
		for i in inv.storage_size:
			var sl = inv.get_slot(i)
			if sl != null and sl.id == id:
				ui.debug_activate(inv, i)
				await _wait(0.2)
				break
		var d: ItemData = Items.get_item(id)
		_check(inv.get_slot(inv.equip_index(d.equip_slot)) != null and inv.get_slot(inv.equip_index(d.equip_slot)).id == id, "%s equipped in the %s slot" % [d.display_name, ItemData.SLOT_LABELS[d.equip_slot]])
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
func _third_person_shot(p: PlayerController, name: String, settle := 0.8) -> void:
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
	await _wait(settle)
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


# ================================================================= first-person viewmodel inspection

## Every holdable item: first-person idle + mid-attack, and a side camera to check the hands on the handles.
## Run with:  godot --path . -- --autotest=vm --skip-intro [--only=ak47]
func _viewmodel_shots(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var body := p.get_node("Body") as PlayerBody
	var vm := body.viewmodel
	(p.get_node("Weapons") as WeaponController).drive_viewmodel = false
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.get_slice("=", 1)
	p.global_transform = world.camp_transform()
	p.head.look(0, -0.05 - p.head.pitch)
	var inv := inter.inventory
	var give: Array = [&"ak47", &"bow", &"spear", &"m4"]
	if only != "":          # the hotbar holds 6: the item under test goes in first
		give.erase(StringName(only)); give.push_front(StringName(only))
	for id in give:
		inv.add_item(id, 1, {"ammo": 30} if id in [&"ak47", &"m4"] else {})
	inv.add_item(&"arrow", 20)
	inv.add_item(&"rifle_ammo", 60)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "vm"))
	await _wait(1.0)
	for slot in Inventory.HOTBAR_SIZE:
		var s = inv.get_slot(slot)
		if s == null:
			continue
		var id: StringName = s.id
		if only != "" and String(id) != only:
			continue
		inter.select_slot(slot)
		await _wait(0.9)
		await _shot("vm/%s_idle" % id)
		_vm_probe(p, vm)
		for side in ["r", "l"]:
			if vm.profile.grips.has(side) or (side == "l" and id == &"spear"):
				await _hand_shot(p, vm, side, "vm/%s_hand_%s" % [id, side])
		await _side_shot(p, "vm/%s_side" % id)
		for clip in ["attack", "reload", "inspect"]:
			if vm.play(clip):
				var L := vm.clip_length(clip)
				for f in ([0.3, 0.75] if clip == "inspect" else [0.3, 0.55]):
					while vm.clip_name == clip and vm.clip_t < L * f:
						await _frames(1)
					await _shot("vm/%s_%s_%02d" % [id, clip, int(f * 100)])
				while vm.clip_name != "":
					await _frames(1)
		if id in [&"ak47", &"m4"]:
			vm.aim_want = true
			await _wait(0.5)
			await _shot("vm/%s_ads" % id)
			vm.aim_want = false
		if id == &"m4":        # the held mesh doubles as the dropped pickup for third person
			var pk := ResourcePickup.create(&"m4", 1, {"ammo": 0})
			get_tree().current_scene.add_child(pk)
			pk.global_position = p.global_position - p.global_basis.z * 1.3 + Vector3(0, 0.4, 0)
			pk.rotation = Vector3(0, 0.6, 0)
			p.head.look(0, -0.75 - p.head.pitch)
			await _wait(2.0)
			await _shot("vm/m4_dropped")
			_check(is_instance_valid(pk) and pk.global_position.y < p.global_position.y + 0.3, "dropped M4 rests on the ground")
			pk.queue_free()
			p.head.look(0, -0.05 - p.head.pitch)
		if id == &"bow":
			vm.draw_want = true
			await _wait(1.0)
			await _shot("vm/bow_drawn")
			await _side_shot(p, "vm/bow_drawn_side")
			vm.draw_want = false
		if id == &"spear":
			vm.throw_want = true
			await _wait(0.6)
			await _shot("vm/spear_throw_ready")
			vm.throw_want = false
		await _wait(0.3)


func _vm_probe(p: PlayerController, vm: Viewmodel) -> void:
	var cam := p.head.camera
	var inv_cam := cam.global_transform.affine_inverse()
	var sk := vm.skel
	print("[VM] skel basis (cam space): ", (inv_cam * sk.global_transform).basis)
	for b in ["upperarm_r", "lowerarm_r", "hand_r", "upperarm_l", "hand_l", "head"]:
		var i := sk.find_bone(b)
		print("[VM] %s at %s" % [b, inv_cam * (sk.global_transform * sk.get_bone_global_pose(i).origin)])
	print("[VM] item at ", inv_cam * vm.item_root.global_position, " basis ", (inv_cam * vm.item_root.global_transform).basis)
	print("[VM] pose ", vm.profile.pose.origin, " reached r ", vm.rig.sides["r"].reached, " l ", vm.rig.sides["l"].reached, " reach ", vm.rig.sides["l"].len_a + vm.rig.sides["l"].len_b, " palm-wrist ", vm.rig.sides["l"].palm_local.origin.length())
	# finger curl check: fingertip in the palm frame (y = palm normal, toward the gripped object)
	for side in ["r", "l"]:
		var palm := vm.rig.palm_xf(side)
		for f in ["index", "middle", "thumb"]:
			var b := sk.find_bone("%s_03_%s" % [f, side])
			var tip := sk.get_bone_global_pose(b) * Vector3(0, 0.02, 0)
			var lp := palm.affine_inverse() * tip
			print("[VM] %s %s tip in palm %s  pose_rot %s" % [side, f, lp, sk.get_bone_pose_rotation(b)])


## Close-up of one first-person hand (from outside, above and in front) to judge the grip and finger curls.
func _hand_shot(p: PlayerController, vm: Viewmodel, side: String, name: String) -> void:
	var cam := p.head.camera
	var hand := vm.skel.global_transform * vm.skel.get_bone_global_pose(vm.skel.find_bone("hand_" + side)).origin
	var out := 1.0 if side == "r" else -1.0
	var c := Camera3D.new()
	get_tree().current_scene.add_child(c)
	c.global_position = hand + cam.global_basis * Vector3(0.16 * out, 0.1, -0.12)
	c.look_at(hand + cam.global_basis * Vector3(-0.02 * out, 0.0, -0.04))
	c.fov = 50
	c.near = 0.01
	c.current = true
	await _wait(0.12)
	await _shot(name)
	cam.current = true
	c.queue_free()
	await _frames(2)


## Look at the first-person arms from the right side of the head.
func _side_shot(p: PlayerController, name: String) -> void:
	var c := Camera3D.new()
	get_tree().current_scene.add_child(c)
	var cam := p.head.camera
	c.global_position = cam.global_position + cam.global_basis * Vector3(0.75, 0.05, -0.3)
	c.look_at(cam.global_position + cam.global_basis * Vector3(0.05, -0.15, -0.35))
	c.fov = 60
	c.near = 0.02
	c.current = true
	await _wait(0.15)
	await _shot(name)
	cam.current = true
	c.queue_free()
	await _frames(2)


# ================================================================= weapons & wildlife

func _rclick(pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = pressed
	ev.position = get_viewport().get_visible_rect().size * 0.5
	Input.parse_input_event(ev)


func _spawn_animal(sp: AnimalSpecies, at: Vector3) -> Animal:
	var world := get_tree().current_scene.get_node("World") as World
	at.y = world.map.height_at(at.x, at.z) + 0.3
	var a := Animal.create(sp, world.map, at, at, randi())
	world.wildlife.add_child(a)
	return a


## Third-person view of an animal from its side.
func _animal_shot(a: Node3D, name: String, dist := 4.0, side := 1.0, height := 1.2) -> void:
	var c := Camera3D.new()
	get_tree().current_scene.add_child(c)
	var fwd := -a.global_basis.z
	var right := a.global_basis.x
	var target := a.global_position + Vector3(0, 0.55, 0)
	c.global_position = target + (right * side * 0.85 + fwd * 0.55).normalized() * dist + Vector3(0, height, 0)
	c.look_at(target)
	c.fov = 55
	c.current = true
	var vm := (Game.player as PlayerController).get_node("Body").viewmodel as Viewmodel
	vm.visible = false
	await _wait(0.08)
	await _shot(name)
	vm.visible = true
	p_cam_restore()
	c.queue_free()
	await _frames(1)


func p_cam_restore() -> void:
	(Game.player as PlayerController).head.camera.current = true


## Real mouse drag from one control to another (press, move past the drag threshold, release).
func _mouse_drag(from: Vector2, to: Vector2) -> void:
	var b := InputEventMouseButton.new()
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = true
	b.position = from
	b.global_position = from
	Input.parse_input_event(b)
	await _frames(2)
	for k in 12:
		var m := InputEventMouseMotion.new()
		m.position = from.lerp(to, (k + 1) / 12.0)
		m.global_position = m.position
		m.relative = (to - from) / 12.0
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(m)
		await _frames(1)
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_LEFT
	r.pressed = false
	r.position = to
	r.global_position = to
	Input.parse_input_event(r)
	await _frames(3)


func _slot_ui(ui: InventoryUI, inv: Inventory, i: int) -> SlotUI:
	for s in ui.find_children("*", "SlotUI", true, false):
		if s.inventory == inv and s.index == i:
			return s
	return null


func _inventory_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	await _wait(1.0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "inventory"))
	var inter := p.get_node("Interaction") as PlayerInteraction
	var inv := inter.inventory
	var crafting := p.get_node("Crafting") as CraftingQueue
	var stats := p.get_node("Stats") as PlayerStats
	var body := p.get_node("Body") as PlayerBody
	var ui := get_tree().current_scene.get_node("UI/Inventory") as InventoryUI
	_check(crafting != null and crafting.recipes.size() >= 10, "crafting queue with %d recipes" % crafting.recipes.size())
	for r in crafting.recipes:
		_check(Items.get_item(r.output) != null and r.cost.keys().all(func(id): return Items.get_item(id) != null), "recipe %s uses known items" % r.output)

	# --- open over the live world
	inter.give(&"wood", 220)
	inter.give(&"stone", 120)
	inter.give(&"cloth", 40)
	inter.give(&"animal_hide", 25)
	inter.give(&"bandage", 3)
	await _wait(0.5)
	await _shot("inventory/00_world_before")
	await _tap(KEY_TAB)
	await _wait(0.6)
	_check(Game.state == Game.State.INVENTORY and ui.visible, "TAB opens the inventory")
	var bg := ui.get_child(0) as ColorRect
	_check(bg.material is ShaderMaterial and (bg.material as ShaderMaterial).shader.resource_path.ends_with("ui_blur.gdshader"), "world behind the inventory is blurred (not a solid panel)")
	_check(ui.debug_slot_count() == Inventory.HOTBAR_SIZE + Inventory.MAIN_SIZE + Inventory.EQUIP_SIZE, "%d slots incl. 6 equipment slots" % ui.debug_slot_count())
	await _shot("inventory/01_open")

	# --- crafting: requirements, queue, output, cancel + refund
	ui.select_recipe(&"leather_helmet")
	await _frames(2)
	_check(ui.debug_craft_enabled(), "helmet craftable with hide + cloth")
	var hide0 := inv.count(&"animal_hide")
	var cloth0 := inv.count(&"cloth")
	ui.debug_set_amount(2)
	_check(ui.craft_selected(), "queue 2 leather helmets")
	_check(inv.count(&"animal_hide") == hide0 - 8 and inv.count(&"cloth") == cloth0 - 8, "materials taken when queued (hide %d -> %d)" % [hide0, inv.count(&"animal_hide")])
	ui.select_recipe(&"hide_vest")
	_check(ui.craft_selected(), "queue hide chest armour")
	ui.select_recipe(&"leather_gloves")
	_check(ui.craft_selected(), "queue leather gloves")
	ui.select_recipe(&"arrow")
	ui.debug_set_amount(3)
	var wood0 := inv.count(&"wood")
	_check(ui.craft_selected(), "queue 3 × arrows (makes 12)")
	await _wait(1.0)
	await _shot("inventory/02_crafting_queue")
	_check(crafting.jobs.size() == 4 and crafting.current_progress() > 0.05, "queue has 4 jobs and the first is progressing (%.0f%%)" % (crafting.current_progress() * 100.0))
	crafting.cancel(3)
	_check(inv.count(&"wood") == wood0, "cancelling the arrows refunds the wood (%d)" % inv.count(&"wood"))
	ui.select_recipe(&"hide_vest")
	ui.debug_set_amount(5)
	_check(not ui.debug_craft_enabled(), "cannot craft 5 vests without the hide")
	_check(not crafting.enqueue(crafting.recipe_for(&"hide_vest"), 5), "enqueue refuses missing materials")
	ui.debug_set_amount(1)
	# crafting continues with the inventory closed
	await _tap(KEY_TAB)
	var t0 := Time.get_ticks_msec()
	while not crafting.jobs.is_empty() and Time.get_ticks_msec() - t0 < 60000:
		await _wait(0.5)
	_check(crafting.jobs.is_empty(), "queue finished with the inventory closed")
	_check(inv.count(&"leather_helmet") == 2 and inv.count(&"hide_vest") == 1 and inv.count(&"leather_gloves") == 1, "crafted 2 helmets, 1 vest, 1 pair of gloves")
	await _tap(KEY_TAB)
	await _wait(0.4)

	# --- equipment: six slots, the character updates
	var hp_hit := func() -> float:
		stats.health = 100.0
		stats.damage(20.0, p.global_position)
		return 100.0 - stats.health
	var bare_dmg: float = hp_hit.call()
	for id in [&"leather_helmet", &"hide_vest", &"leather_gloves", &"jacket", &"pants", &"boots"]:
		if inv.count(id) == 0:
			inter.give(id, 1)
		for i in inv.storage_size:
			var sl = inv.get_slot(i)
			if sl != null and sl.id == id:
				ui.debug_activate(inv, i)
				await _frames(2)
				break
		var d: ItemData = Items.get_item(id)
		var e = inv.get_slot(inv.equip_index(d.equip_slot))
		_check(e != null and e.id == id, "%s worn in the %s slot" % [d.display_name, ItemData.SLOT_LABELS[d.equip_slot]])
	await _wait(0.8)
	var vis := {}
	for mi in body.shadow_root.find_children("*", "MeshInstance3D", true, false):
		vis[String(mi.name)] = mi.visible
	_check(vis.get("Outfit_helmet", false) and vis.get("Outfit_vest", false) and vis.get("Outfit_gloves", false), "world body shows helmet, chest armour and gloves")
	var pvis := {}
	if ui._preview:
		for mi in ui._preview.find_children("*", "MeshInstance3D", true, false):
			pvis[String(mi.name)] = mi.visible
	_check(pvis.get("Outfit_helmet", false) and pvis.get("Outfit_jacket", false) and not pvis.get("Outfit_shorts", true), "inventory character wears the same outfit")
	var armored_dmg: float = hp_hit.call()
	stats.health = 100.0
	_check(armored_dmg < bare_dmg * 0.75, "armour reduces damage (%.1f -> %.1f)" % [bare_dmg, armored_dmg])
	await _shot("inventory/03_fully_equipped")
	# the shirt replaces the jacket in the shared torso slot
	inter.give(&"shirt", 1)
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"shirt":
			ui.debug_activate(inv, i)
			break
	await _frames(2)
	var torso = inv.get_slot(inv.equip_index(ItemData.Slot.TORSO))
	_check(torso != null and torso.id == &"shirt" and inv.count(&"jacket") == 1, "shirt swaps with the jacket (jacket back in the backpack)")

	# --- selection + tooltip
	var bslot := -1
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"wood":
			bslot = i
	ui.debug_select(inv, bslot)
	await _wait(0.3)
	await _shot("inventory/04_selected_tooltip")

	# --- split (right-click) + drag a stack into an empty slot with the real mouse
	var w_before := inv.count(&"wood")
	var q0: int = inv.get_slot(bslot).qty
	inv.split(bslot)
	var halves := 0
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"wood" and i != bslot:
			halves += 1
	_check(inv.count(&"wood") == w_before and inv.get_slot(bslot).qty == q0 - q0 / 2 and halves >= 1, "split halves the stack, total unchanged")
	var empty := -1
	for i in range(Inventory.HOTBAR_SIZE, inv.storage_size):
		if inv.get_slot(i) == null:
			empty = i
			break
	var src_ui := _slot_ui(ui, inv, bslot)
	var dst_ui := _slot_ui(ui, inv, empty)
	var moved_qty: int = inv.get_slot(bslot).qty
	await _mouse_drag(src_ui.get_global_rect().get_center(), dst_ui.get_global_rect().get_center())
	_check(inv.get_slot(bslot) == null and inv.get_slot(empty) != null and inv.get_slot(empty).qty == moved_qty, "mouse drag moves a stack to an empty slot")
	# drag onto another wood stack: merges
	var other := -1
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"wood" and i != empty:
			other = i
			break
	await _mouse_drag(_slot_ui(ui, inv, empty).get_global_rect().get_center(), _slot_ui(ui, inv, other).get_global_rect().get_center())
	_check(inv.count(&"wood") == w_before and inv.get_slot(empty) == null, "dragging onto the same item merges the stacks")
	# drag clothing onto the wrong equipment slot: refused
	var jslot := -1
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"jacket":
			jslot = i
	await _mouse_drag(_slot_ui(ui, inv, jslot).get_global_rect().get_center(), _slot_ui(ui, inv, inv.equip_index(ItemData.Slot.FEET)).get_global_rect().get_center())
	_check(inv.get_slot(jslot) != null and inv.get_slot(jslot).id == &"jacket", "equipment slot refuses the wrong item (jacket on feet)")
	# drag the jacket onto the torso slot: worn again
	await _mouse_drag(_slot_ui(ui, inv, jslot).get_global_rect().get_center(), _slot_ui(ui, inv, inv.equip_index(ItemData.Slot.TORSO)).get_global_rect().get_center())
	torso = inv.get_slot(inv.equip_index(ItemData.Slot.TORSO))
	_check(torso != null and torso.id == &"jacket", "dragging the jacket onto the torso slot wears it")

	# --- drop: drag out of the panels onto the world
	var ban := -1
	for i in inv.storage_size:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"bandage":
			ban = i
	var vp := get_viewport().get_visible_rect().size
	await _mouse_drag(_slot_ui(ui, inv, ban).get_global_rect().get_center(), Vector2(vp.x * 0.5, vp.y - 12))
	await _wait(0.8)
	var dropped := get_tree().get_nodes_in_group("pickups").filter(func(n): return n.item_id == &"bandage" and n.global_position.distance_to(p.global_position) < 4.0)
	_check(inv.count(&"bandage") == 0 and dropped.size() == 1 and dropped[0].amount == 3, "dragging out of the window drops the stack in the world")
	await _tap(KEY_TAB)
	await _wait(1.2)
	await _shot("inventory/05_dropped_bandages")
	if dropped.size() > 0:
		dropped[0].interact(inter)
	_check(inv.count(&"bandage") == 3, "dropped stack picked up again")
	await _third_person_shot(p, "inventory/06_survivor_geared_world")
	# close-up of the inventory character
	await _tap(KEY_TAB)
	await _wait(1.0)
	await _shot("inventory/07_reopen")
	await _tap(KEY_TAB)
	await _wait(0.3)
	_check(Game.state == Game.State.PLAYING and not ui.visible, "TAB closes the inventory")


func _combat_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	await _wait(1.0)
	var world := get_tree().current_scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var wc := p.get_node("Weapons") as WeaponController
	var inv := inter.inventory
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "combat"))

	# --- world setup checks
	var animals := get_tree().get_nodes_in_group("animals")
	var wolves := animals.filter(func(a): return a.species.id == &"wolf")
	var bears := animals.filter(func(a): return a.species.id == &"bear")
	_check(wolves.size() >= 6 and bears.size() >= 1, "wildlife spawned (%d wolves, %d bears)" % [wolves.size(), bears.size()])
	var min_wake := 1e9
	for a in animals:
		min_wake = minf(min_wake, world.map.wake_dist(a.global_position.x, a.global_position.z))
	_check(min_wake > 60.0, "no animals near the wake-up beach (closest %.0f m)" % min_wake)
	var found := {}
	for c in world.loot.crates:
		for id in [&"ak47", &"bow", &"spear", &"arrow", &"rifle_ammo"]:
			found[id] = found.get(id, 0) + c.inventory.count(id)
	_check(found.get(&"ak47", 0) >= 1 and found.get(&"bow", 0) >= 1 and found.get(&"spear", 0) >= 1 and found.get(&"rifle_ammo", 0) > 0,
		"weapons in loot crates: %s" % str(found))
	var stash_ak := 0
	for c in world.loot.crates:
		for i in c.inventory.slots.size():
			var s = c.inventory.get_slot(i)
			if s != null and s.id == &"ak47":
				stash_ak = int(s.get("ammo", -1))
	_check(stash_ak >= 0, "looted rifle carries its magazine (%d rounds)" % stash_ak)

	# open ground near the old camp
	p.global_transform = world.camp_transform()
	await _wait(0.5)
	for id in [&"ak47", &"bow", &"spear"]:
		inv.add_item(id, 1, {"ammo": 30} if id == &"ak47" else {})
	inv.add_item(&"arrow", 10)
	inv.add_item(&"rifle_ammo", 45)
	var slot_of := func(id: StringName) -> int:
		for i in Inventory.HOTBAR_SIZE:
			var s = inv.get_slot(i)
			if s != null and s.id == id:
				return i
		return -1
	_check(slot_of.call(&"ak47") >= 0 and slot_of.call(&"bow") >= 0 and slot_of.call(&"spear") >= 0, "weapons land in the hotbar")

	# --- wolf: notices the player, chases and bites
	var fwd := -p.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var wolf := _spawn_animal(AnimalSpecies.wolf(), p.global_position + fwd * 16.0)
	await _wait(0.3)
	wolf.look_at(Vector3(p.global_position.x, wolf.global_position.y, p.global_position.z))
	await _animal_shot(wolf, "combat/wolf_idle", 3.2)
	var hp0 := p.stats.health
	var saw := {}
	var t := 0.0
	while t < 12.0 and p.stats.health >= hp0:
		saw[wolf.state] = true
		if wolf.state == Animal.State.CHASE and not saw.has("shot_chase") and wolf.global_position.distance_to(p.global_position) < 10.0:
			saw["shot_chase"] = true
			await _animal_shot(wolf, "combat/wolf_run", 4.0, -1.0, 0.8)
		if wolf.state == Animal.State.ATTACK and not saw.has("shot_attack"):
			saw["shot_attack"] = true
			await _wait(0.2)
			await _animal_shot(wolf, "combat/wolf_attack", 3.0, 1.0, 0.6)
		await _frames(1)
		t += get_process_delta_time()
	_check(saw.has(Animal.State.ALERT) or saw.has(Animal.State.CHASE), "wolf noticed the player")
	_check(saw.has(Animal.State.CHASE), "wolf chased the player")
	_check(p.stats.health < hp0, "wolf bite hurts the player (%.0f -> %.0f)" % [hp0, p.stats.health])

	# --- AK-47: shoot the wolf
	inter.select_slot(slot_of.call(&"ak47"))
	await _wait(0.7)
	var ammo0 := wc.loaded()
	var whp0 := wolf.health
	var tries := 0
	while not wolf.is_dead() and tries < 40:
		_aim_at(p, wolf.global_position + Vector3(0, 0.55, 0))
		_click(true)
		await _frames(3)
		tries += 1
	_click(false)
	await _wait(0.2)
	_check(wc.loaded() < ammo0, "rifle uses ammo (%d -> %d)" % [ammo0, wc.loaded()])
	_check(wolf.health < whp0, "rifle bullets damage the wolf")
	_check(wolf.is_dead(), "wolf killed with the rifle")
	await _shot("combat/rifle_kill")
	await _wait(1.2)
	await _animal_shot(wolf, "combat/wolf_dead", 3.0)

	# --- harvest the carcass
	var meat0 := inv.count(&"raw_meat")
	var hide0 := inv.count(&"animal_hide")
	await _stand_near(p, wolf.global_position, 1.6)
	_aim_at(p, wolf.global_position + Vector3(0, 0.25, 0))
	await _frames(4)
	_check(inter.target_interactable == wolf, "carcass can be targeted (%s)" % str(inter.target_interactable))
	await _shot("combat/harvest_prompt")
	await _tap(KEY_E)
	await _wait(0.4)
	_check(inv.count(&"raw_meat") > meat0 and inv.count(&"animal_hide") > hide0,
		"harvest gives meat and hide (%d meat, %d hide)" % [inv.count(&"raw_meat"), inv.count(&"animal_hide")])
	await _shot("combat/harvest_notice")

	# --- reload
	inter.select_slot(slot_of.call(&"ak47"))
	await _wait(0.5)
	var loaded0 := wc.loaded()
	var reserve0 := wc.reserve()
	await _tap(KEY_R)
	await _wait(0.9)
	await _shot("combat/ak_reload")
	await _wait(2.2)
	_check(wc.loaded() == mini(30, loaded0 + reserve0), "reload fills the magazine (%d -> %d)" % [loaded0, wc.loaded()])
	_check(wc.reserve() == reserve0 - (wc.loaded() - loaded0), "reload takes rounds from the inventory (%d -> %d)" % [reserve0, wc.reserve()])

	# --- no firing with the inventory open
	await _tap(KEY_TAB)
	await _wait(0.3)
	var l1 := wc.loaded()
	_click(true)
	await _wait(0.4)
	_click(false)
	_check(wc.loaded() == l1, "rifle does not fire while the inventory is open")
	await _tap(KEY_TAB)
	await _wait(0.3)

	# --- ADS and firing screenshots
	p.global_transform = world.camp_transform()
	await _wait(0.3)
	_rclick(true)
	await _wait(0.5)
	await _shot("combat/ak_ads")
	_click(true)
	await _frames(2)
	await _shot("combat/ak_fire_ads")
	_click(false)
	_rclick(false)
	await _wait(0.3)
	_click(true)
	await _frames(2)
	await _shot("combat/ak_fire_hip")
	_click(false)
	await _wait(0.5)

	# --- inspection (F): plays, and pulling the trigger interrupts it and fires
	var vmi := p.head.camera.get_node("ViewModel") as Viewmodel
	await _tap(KEY_F)
	await _frames(3)
	_check(vmi.clip_name == "inspect", "F inspects the rifle")
	await _wait(0.8)
	await _shot("combat/ak_inspect")
	var l_ins := wc.loaded()
	_click(true)
	await _wait(0.25)
	_click(false)
	_check(vmi.clip_name != "inspect" and wc.loaded() < l_ins, "shooting interrupts the inspection (%d -> %d rounds)" % [l_ins, wc.loaded()])
	await _wait(0.4)

	# --- empty magazine: dry fire, no shot
	inv.remove_item(&"rifle_ammo", 999)
	var s = inv.get_slot(inter.active_slot)
	s["ammo"] = 0
	_click(true)
	await _wait(0.3)
	_click(false)
	_check(wc.loaded() == 0, "rifle cannot fire without ammo")
	_check(not wc.reload(), "no reload without rifle ammo in the inventory")

	# --- bow: shoot an arrow into a tree, collect it again
	var tree_pos := Vector3.INF
	var best := 1e9
	for tp in world.vegetation.tree_positions:
		var d: float = Vector2(tp.x - p.global_position.x, tp.z - p.global_position.z).length()
		if d > 8.0 and d < best:
			best = d
			tree_pos = tp
	await _stand_near(p, tree_pos, 7.0)
	inter.select_slot(slot_of.call(&"bow"))
	await _wait(0.8)
	_aim_at(p, tree_pos + Vector3(0, 1.4, 0))
	var arrows0 := inv.count(&"arrow")
	_click(true)
	await _wait(1.1)
	await _shot("combat/bow_full_draw")
	var seen_arrow: Array = (p.head.camera.get_node("ViewModel") as Viewmodel).nocked_arrow_world()
	if seen_arrow.size() == 2:
		var tip_px := p.head.camera.unproject_position(seen_arrow[0])
		var mid := get_viewport().get_visible_rect().size * 0.5
		_check(tip_px.distance_to(mid) < 30.0, "drawn arrow tip sits on the crosshair (%.0f px off, %s)" % [tip_px.distance_to(mid), tip_px - mid])
	_aim_at(p, tree_pos + Vector3(0, 1.4, 0))
	_click(false)
	await _frames(3)
	_check(inv.count(&"arrow") == arrows0 - 1, "bow uses an arrow (%d -> %d)" % [arrows0, inv.count(&"arrow")])
	_check(get_tree().get_nodes_in_group("projectiles").size() > 0, "arrow flies as a projectile")
	# the real arrow must leave from the drawn arrow and fly at the crosshair
	var bcam := p.head.camera
	var o_cs := bcam.global_transform.affine_inverse() * wc.last_arrow_origin
	_check(o_cs.z < 0.0 and o_cs.length() < 0.8, "arrow leaves from the nocked arrow in front of the camera (cam-space %s)" % o_cs)
	var aimp := wc.aim_point(bcam)
	var miss := (wc.last_arrow_origin + wc.last_arrow_dir * wc.last_arrow_origin.distance_to(aimp)).distance_to(aimp)
	_check(miss < 0.3, "arrow flies at the crosshair (%.2f m off at %.1f m)" % [miss, bcam.global_position.distance_to(aimp)])
	await _wait(1.0)
	var stuck := _pickups_of(&"arrow", tree_pos + Vector3(0, 1.4, 0), 3.5)
	_check(stuck.size() > 0, "arrow sticks where it hit and can be picked up")
	if stuck.size() > 0:
		var tip: Vector3 = (stuck[0] as Node3D).global_transform * Vector3(0, 0, -0.76)
		_check(tip.distance_to(aimp) < 0.6, "arrow hit next to the crosshair point (%.2f m)" % tip.distance_to(aimp))
	await _shot("combat/arrow_in_tree")
	if stuck.size() > 0:
		var before := inv.count(&"arrow")
		await _collect(p, stuck[0])
		_check(inv.count(&"arrow") == before + 1, "arrow collected again")

	# --- spear: thrust a bear, then throw (back on the open meadow by the camp)
	p.global_transform = world.camp_transform()
	p.rotation.y += PI * 0.5
	await _wait(0.4)
	inter.select_slot(slot_of.call(&"spear"))
	await _wait(0.8)
	fwd = -p.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var bear := _spawn_animal(AnimalSpecies.bear(), p.global_position + fwd * 2.3)
	await _wait(0.2)
	await _animal_shot(bear, "combat/bear_idle", 4.5)
	var bhp0 := bear.health
	for k in 3:
		_aim_at(p, bear.global_position + Vector3(0, 0.75, 0))
		_click(true)
		await _frames(2)
		_click(false)
		await _wait(0.65)
	_check(bear.health < bhp0, "spear thrust damages the bear (%.0f -> %.0f)" % [bhp0, bear.health])
	_check(bear.state in [Animal.State.CHASE, Animal.State.ATTACK], "hurt bear turns aggressive")
	var bt := 0.0
	while bt < 4.0 and bear.state != Animal.State.ATTACK:
		await _frames(1)
		bt += get_process_delta_time()
	await _wait(0.45)
	await _animal_shot(bear, "combat/bear_attack", 4.5, 1.0, 0.9)
	# throw the spear at it
	p.stats.health = 100.0
	_aim_at(p, bear.global_position + Vector3(0, 0.75, 0))
	_rclick(true)
	await _wait(0.6)
	await _shot("combat/spear_throw_stance")
	_aim_at(p, bear.global_position + Vector3(0, 0.75, 0))
	_click(true)
	await _frames(2)
	_click(false)
	await _wait(0.6)
	_rclick(false)
	_check(inv.count(&"spear") == 0, "thrown spear leaves the hands")
	await _wait(1.0)
	_check(_pickups_of(&"spear", bear.global_position, 12.0).size() > 0, "thrown spear can be picked up again")
	# finish the bear with the rifle
	inv.add_item(&"rifle_ammo", 30)
	inter.select_slot(slot_of.call(&"ak47"))
	await _wait(0.6)
	await _tap(KEY_R)
	await _wait(2.9)
	tries = 0
	while not bear.is_dead() and tries < 80:
		_aim_at(p, bear.global_position + Vector3(0, 0.75, 0))
		_click(true)
		await _frames(3)
		tries += 1
		if wc.loaded() == 0:
			break
	_click(false)
	_check(bear.is_dead(), "bear killed")
	await _wait(1.3)
	await _animal_shot(bear, "combat/bear_dead", 4.5)
	await _shot("combat/final_view")
	results.append("INFO  player health at end: %.0f" % p.stats.health)

	# --- death and waking up again on the beach
	p.stats.damage(500.0, p.global_position + Vector3.FORWARD)
	await _wait(1.6)
	_check(Game.state == Game.State.DEAD, "player dies at 0 health")
	await _shot("combat/death_screen")
	var l2 := wc.loaded()
	_click(true)
	await _wait(0.3)
	_click(false)
	_check(wc.loaded() == l2, "no shooting while dead")
	await _wait(4.5)
	_check(Game.state == Game.State.PLAYING and p.stats.health > 0.0, "respawned on the beach (%.0f hp)" % p.stats.health)
	var spawn := world.spawn_transform().origin
	_check(p.global_position.distance_to(spawn) < 3.0, "respawn position is the wake-up spot")


## Animation showcase: AI frozen, each pose driven directly, framed from the side.
func _wildlife_shots(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "wildlife"))
	p.global_transform = world.camp_transform()
	p.rotation.y += PI * 0.5
	await _wait(0.5)
	var fwd := -p.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	for sp in [AnimalSpecies.wolf(), AnimalSpecies.bear()]:
		print("[AutoTest] state before %s: %s" % [sp.id, Game.State.keys()[Game.state]])
		var a := _spawn_animal(sp, p.global_position + fwd * 9.0)
		await _wait(0.6)
		a.set_physics_process(false)
		a._player_dist = 5.0
		a.state = Animal.State.IDLE
		a.rotation.y = p.rotation.y + PI * 0.5
		var dist := 2.3 if sp.id == &"wolf" else 3.3
		var nm := String(sp.id)
		for pose in [["idle", 0.0], ["walk", sp.walk_speed], ["trot", sp.trot_speed], ["run", sp.run_speed]]:
			a.velocity = -a.global_basis.z * pose[1]
			await _wait(0.55 if pose[1] > 0 else 1.0)
			print("[AutoTest] state %s" % Game.State.keys()[Game.state])
			await _animal_shot(a, "wildlife/%s_%s" % [nm, pose[0]], dist, 1.0, 1.0)
		a.velocity = Vector3.ZERO
		a.state = Animal.State.ATTACK
		for k in [0.3, 0.5]:
			a._attack_t = sp.attack_interval * k
			await _wait(0.1)
			await _animal_shot(a, "wildlife/%s_attack_%d" % [nm, int(k * 100)], dist, 1.0, 1.0)
		a._attack_t = -1.0
		a.state = Animal.State.ALERT
		await _wait(0.6)
		await _animal_shot(a, "wildlife/%s_alert_front" % nm, dist * 0.9, 0.0, 0.25)
		a._die()
		a.set_physics_process(true)
		await _wait(1.5)
		await _animal_shot(a, "wildlife/%s_dead" % nm, dist, 1.0, 0.8)
		a.queue_free()
		await _wait(0.2)


# ================================================================= military monument, its crates and the map (M)
## Targeted: only the monument, the military crates and the island map.  -- --skip-intro --autotest=monument

func _monument_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	var mon := world.monument
	var M := IslandMap.MONUMENT
	var base := world.map.monument_height
	_check(mon != null and mon.crates.size() == 10, "monument built with 10 military crates")
	for so in mon.soldiers:               # structures / crates / map only: soldiers are covered by --autotest=soldiers
		if so is Soldier:
			(so as Soldier).debug_freeze = true
	# --- loot tables: rarity over many server rolls (pure function, no world needed)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for tier in [false, true]:
		var guns := {}
		var n := 4000
		for i in n:
			for e in MilitaryLoot.roll(MilitaryLoot.Kind.WEAPON, tier, rng):
				if Items.get_item(e[0]).weapon != null:
					guns[e[0]] = guns.get(e[0], 0) + 1
		var line := "weapon crate %s: " % ("ELITE" if tier else "standard")
		for g in [&"ak47", &"m4", &"shotgun", &"revolver"]:
			line += "%s %.1f%%  " % [g, 100.0 * guns.get(g, 0) / n]
		results.append("INFO  " + line)
		print("[AutoTest] ", line)
		_check(float(guns.get(&"ak47", 0)) / n < (0.18 if tier else 0.06), "AK-47 stays rare in %s weapon crates" % ("elite" if tier else "standard"))
	var all_ok := true
	for kind in [MilitaryLoot.Kind.ARMOR, MilitaryLoot.Kind.MEDICAL]:
		for i in 300:
			for e in MilitaryLoot.roll(kind, i % 2 == 0, rng):
				if Items.get_item(e[0]) == null or e[1] < 1:
					all_ok = false
	_check(all_ok, "armour / medical rolls only produce valid items")
	# --- every crate filled, resting on a surface (not floating / buried)
	var filled := 0
	var grounded := 0
	var space := p.get_world_3d().direct_space_state
	for c in mon.crates:
		if not c.is_empty():
			filled += 1
		var q := PhysicsRayQueryParameters3D.create(c.global_position + Vector3(0, 0.05, 0), c.global_position + Vector3(0, -0.6, 0))
		q.exclude = [c.get_rid()]
		var hit := space.intersect_ray(q)
		var gap: float = c.global_position.y - (hit.position as Vector3).y if not hit.is_empty() else 9.0
		if absf(gap) < 0.08:
			grounded += 1
		else:
			print("[AutoTest] crate %s gap to surface %.2f" % [c.name, gap])
	_check(filled == 10, "all military crates rolled loot on the server (%d/10)" % filled)
	_check(grounded == 10, "all crates rest on the ground / floor / deck (%d/10)" % grounded)
	# --- trees / rocks kept out of the yard
	var intruders := 0
	for t in world.vegetation.tree_positions:
		if world.map.monument_dist(t.x, t.z) < 1.0:
			intruders += 1
	_check(intruders == 0, "no trees inside the monument yard")
	# --- buildings have collision (ray from the yard into the hangar's side shell)
	var hq := PhysicsRayQueryParameters3D.create(Vector3(M.x - 2.0, base + 1.0, M.y - 14.0), Vector3(M.x - 13.0, base + 1.0, M.y - 14.0))
	_check(not space.intersect_ray(hq).is_empty(), "hangar shell has collision")
	# --- screenshots
	var c3 := Camera3D.new()
	c3.far = 2000
	get_tree().current_scene.add_child(c3)
	c3.global_position = Vector3(M.x - 52.0, base + 34.0, M.y + 46.0)
	c3.look_at(Vector3(M.x + 2.0, base, M.y))
	c3.current = true
	await _wait(1.5)
	await _shot("60_monument_aerial")
	c3.global_position = Vector3(M.x + 40.0, base + 22.0, M.y - 40.0)
	c3.look_at(Vector3(M.x, base + 2.0, M.y + 4.0))
	await _wait(0.8)
	await _shot("61_monument_aerial_ne")
	c3.queue_free()
	# walk-in view from the road at the west gate
	p.global_position = Vector3(M.x - 40.0, world.map.height_at(M.x - 40.0, M.y + 1.5) + 0.2, M.y + 1.5)
	p.velocity = Vector3.ZERO
	_aim_at(p, Vector3(M.x - 6.0, base + 3.0, M.y))
	await _wait(1.2)
	await _shot("62_monument_gate")
	_check(world.map.road_at(M.x - 40.0, M.y + 1.5) > 0.3 or world.map.road_at(M.x - 34.0, M.y + 1.5) > 0.3, "road reaches the west gate")
	# walk through the gate: the opening must be passable
	p.global_position = Vector3(M.x - 33.0, world.map.height_at(M.x - 33.0, M.y + 1.5) + 0.2, M.y + 1.5)
	p.rotation.y = -PI / 2.0
	_key(KEY_W, true)
	await _wait(2.2)
	_key(KEY_W, false)
	_check(p.global_position.x > M.x - 27.0, "walked through the west gate into the yard (x %.1f)" % (p.global_position.x - M.x))
	# chimney stairs: walk up onto the platform deck
	p.global_position = Vector3(M.x + 16.1, base + 0.2, M.y - 4.6)
	p.velocity = Vector3.ZERO
	p.rotation.y = 0.0     # face -z (up the stairs)
	await _wait(0.3)
	_key(KEY_W, true)
	await _wait(1.6)
	_key(KEY_W, false)
	await _wait(0.3)
	_check(p.global_position.y > base + 1.2, "climbed the chimney stairs onto the deck (h %.2f)" % (p.global_position.y - base))
	_aim_at(p, Vector3(M.x + 20.0, base + 3.0, M.y - 14.0))
	await _wait(0.6)
	await _shot("63_chimney_deck")
	# --- open a weapon crate in the hangar
	var crate: MilitaryCrate = mon.crates[0]
	p.global_position = crate.global_position + Vector3(0.0, 0.1, 1.6)
	p.velocity = Vector3.ZERO
	await _wait(0.3)
	_aim_at(p, crate.global_position + Vector3(0, 0.25, 0))
	await _wait(0.5)
	var inter: PlayerInteraction = p.get_node("Interaction")
	_check(inter.target_interactable == crate, "aiming at the hangar weapon crate targets it")
	await _shot("64_mil_crate_prompt")
	var before := crate.inventory.slots.filter(func(x): return x != null).size()
	await _tap(KEY_E)
	await _wait(0.8)
	_check(Game.state == Game.State.INVENTORY and Game.container == crate, "E opens the crate into the loot inventory")
	_check(crate.opened, "crate marked opened on the server")
	var ui: InventoryUI = get_tree().current_scene.get_node("UI").inventory_ui
	_check(ui.debug_loot_visible(), "loot panel shows the crate's %d slots" % crate.inventory.size())
	await _shot("65_mil_crate_open")
	# take everything
	for i in crate.inventory.size():
		if crate.inventory.get_slot(i) != null:
			(p.get_node("Interaction") as PlayerInteraction).inventory.quick_add_from(crate.inventory, i)
	_check(crate.is_empty() and before > 0, "took all %d stacks from the crate" % before)
	await _tap(KEY_ESCAPE)
	await _wait(0.3)
	# respawn: shorten the timer and let it run
	crate.respawn_left = 0.5
	await _wait(1.2)
	_check(not crate.is_empty() and not crate.opened, "empty crate respawned fresh loot and closed its lid")
	# --- island map
	p.global_position = Vector3(M.x - 20.0, base + 0.2, M.y + 1.5)
	p.rotation.y = 0.6
	await _wait(0.3)
	await _tap(KEY_M)
	await _wait(0.5)
	var map_ui: MapUI = get_tree().current_scene.get_node("UI").map_ui
	_check(Game.state == Game.State.MAP and map_ui.visible, "M opens the island map")
	var marker := map_ui.view_to_world(map_ui.world_to_view(Vector2(p.global_position.x, p.global_position.z)))
	_check(marker.distance_to(Vector2(p.global_position.x, p.global_position.z)) < 0.01, "map marker maps back to the player's world position")
	var pv := map_ui.world_to_view(Vector2(p.global_position.x, p.global_position.z))
	_check(Rect2(Vector2.ZERO, map_ui._view.size).has_point(pv), "player marker is inside the visible map")
	var corner := map_ui.world_to_view(Vector2(-IslandMap.HALF, -IslandMap.HALF))
	_check(corner.x >= -0.5 and corner.y >= -0.5, "map opens showing the whole island")
	_check(MapUI.grid_name(Vector2(p.global_position.x, p.global_position.z)) != "", "grid reference shown (%s)" % MapUI.grid_name(Vector2(p.global_position.x, p.global_position.z)))
	await _shot("66_map")
	var z0 := map_ui._zoom
	for i in 6:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.position = map_ui._view.size * 0.5
		map_ui._on_view_input(ev)
	_check(map_ui._zoom > z0 * 1.5, "mouse wheel zooms in (%.2f -> %.2f px/m)" % [z0, map_ui._zoom])
	var o0 := map_ui._origin
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	map_ui._on_view_input(press)
	var mv := InputEventMouseMotion.new()
	mv.relative = Vector2(-60, 30)
	map_ui._on_view_input(mv)
	press = press.duplicate()
	press.pressed = false
	map_ui._on_view_input(press)
	_check(map_ui._origin != o0, "dragging pans the map")
	await _wait(0.2)
	await _shot("67_map_zoomed")
	await _tap(KEY_M)
	await _wait(0.3)
	_check(Game.state == Game.State.PLAYING and not map_ui.visible, "M closes the map")


# ================================================================= monument soldiers, their bodies, the special M4 cache
## Targeted: only the soldiers and the special crate.  -- --skip-intro --autotest=soldiers

func _soldier_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	var mon := world.monument
	var M := IslandMap.MONUMENT
	var inter: PlayerInteraction = p.get_node("Interaction")
	var sols: Array = mon.soldiers.duplicate()
	for a in get_tree().get_nodes_in_group("animals"):   # wildlife wandering into the gunfight would skew the checks
		if (a as Node3D).global_position.distance_to(Vector3(M.x, 0, M.y)) < 140.0:
			a.queue_free()
	_check(sols.size() == 5 and sols.all(func(s): return s is Soldier), "5 soldiers spawned at the monument")
	_check_m4_loot()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bad := 0
	for i in 2000:
		for e in MilitaryLoot.roll(MilitaryLoot.Kind.SOLDIER, false, rng):
			var d: ItemData = Items.get_item(e[0])
			if d.weapon != null or d.category == ItemData.Category.CLOTHING or e[1] > 15:
				bad += 1
	_check(bad == 0, "soldier drops: no guns, no armour, small quantities")
	var specials := mon.crates.filter(func(c): return c.kind == MilitaryLoot.Kind.SPECIAL)
	_check(specials.size() == 1, "exactly one special M4 cache in the monument")
	# --- soldiers stand on the ground and patrol (player at the campfire, ~95 m away)
	p.global_position = world.camp_transform().origin
	p.velocity = Vector3.ZERO
	await _wait(1.5)
	var patrol: Soldier = sols[4]
	var p0 := patrol.global_position
	await _wait(3.0)
	_check(sols.all(func(s): return (s as Soldier).is_on_floor()), "all soldiers stand on the ground / deck")
	_check(patrol.global_position.distance_to(p0) > 2.0 and patrol.state == Soldier.State.PATROL, "patrol walks its route (%.1f m in 3 s)" % patrol.global_position.distance_to(p0))
	_check((sols[0] as Soldier).state == Soldier.State.GUARD and (sols[1] as Soldier).state == Soldier.State.GUARD, "gate and deck guards hold their posts")
	await _animal_shot(patrol, "70_soldier_patrol", 3.2, 1.0, 1.4)
	# --- performance: everyone asleep when nobody is near
	p.global_position = Vector3(-150, world.map.height_at(-150, -60) + 0.3, -60)
	await _wait(0.5)
	_check(sols.all(func(s): return (s as Soldier)._sleeping), "soldiers sleep (no AI / animation) with no player within 170 m")
	# --- detection: stand in the open on the road in front of the gate guard
	var guard: Soldier = sols[0]
	var spot := Vector3(M.x - 42.0, 0, M.y + 0.5)
	spot.y = world.map.height_at(spot.x, spot.z) + 0.2
	p.global_position = spot
	p.velocity = Vector3.ZERO
	_aim_at(p, guard.global_position + Vector3.UP * 1.5)
	p.stats.health = 100.0
	var t := 0.0
	while t < 5.0 and guard.state != Soldier.State.COMBAT:
		await _frames(1)
		t += get_process_delta_time()
	_check(guard.state == Soldier.State.COMBAT, "gate guard spots the player at %.0f m (%.1f s)" % [guard.global_position.distance_to(p.global_position), t])
	t = 0.0
	while t < 8.0 and p.stats.health >= 100.0:
		await _frames(1)
		t += get_process_delta_time()
	_check(p.stats.health < 100.0, "guard shoots and hits (health %.0f after %.1f s)" % [p.stats.health, t])
	for so in sols:
		if so != guard:
			(so as Soldier).debug_freeze = true
	var t_hits := 0.0
	var hp_start := p.stats.health
	var f0 := guard.shots_fired
	var h0 := guard.shots_hit
	while t_hits < 6.0:
		await _frames(1)
		t_hits += get_process_delta_time()
	var dps := (hp_start - p.stats.health) / t_hits
	results.append("INFO  rifleman accuracy: %d hits / %d shots in %.0f s" % [guard.shots_hit - h0, guard.shots_fired - f0, t_hits])
	results.append("INFO  one rifleman at 16 m, standing target: %.1f damage/s (%.0f s to kill from full health)" % [dps, 100.0 / maxf(dps, 0.01)])
	_check(dps > 2.0 and dps < 15.0, "rifleman damage output is fair (%.1f dps)" % dps)
	for so in sols:
		(so as Soldier).debug_freeze = false
	await _shot("71_soldier_shooting_pov")
	await _animal_shot(guard, "72_soldier_aiming", 3.0, 1.0, 1.3)
	var squad: Soldier = sols[2]
	_check(squad.state in [Soldier.State.ALERT, Soldier.State.COMBAT, Soldier.State.SEARCH], "squad mate within 40 m reacts to the radio call (%s)" % Soldier.State.keys()[squad.state])
	# --- escape: run off to the campfire, out of sight range
	p.global_position = world.camp_transform().origin
	p.velocity = Vector3.ZERO
	p.stats.health = 100.0
	t = 0.0
	while t < 5.0 and guard.state == Soldier.State.COMBAT:
		await _frames(1)
		t += get_process_delta_time()
	_check(guard.state == Soldier.State.SEARCH, "lost sight -> searches the last known position (%.1f s)" % t)
	t = 0.0
	while t < 14.0 and guard.state != Soldier.State.GUARD:
		await _frames(1)
		t += get_process_delta_time()
	_check(guard.state == Soldier.State.GUARD, "search over -> back to guarding (%.1f s)" % t)
	# --- kill the gate guard with the AK-47 through the real weapon path
	var inv := inter.inventory
	inv.add_item(&"ak47", 1, {"ammo": 30})
	inv.add_item(&"rifle_ammo", 60)
	var ak_slot := -1
	for i in Inventory.HOTBAR_SIZE:
		var sl = inv.get_slot(i)
		if sl != null and sl.id == &"ak47":
			ak_slot = i
	inter.select_slot(ak_slot)
	p.global_position = Vector3(M.x - 36.0, world.map.height_at(M.x - 36.0, M.y + 0.5) + 0.2, M.y + 0.5)
	p.velocity = Vector3.ZERO
	await _wait(0.8)
	var tries := 0
	while not guard.is_dead() and tries < 60:
		p.stats.health = 100.0
		_aim_at(p, guard.global_position + Vector3(0, 1.2, 0))
		_click(true)
		await _frames(3)
		tries += 1
	_click(false)
	_check(guard.is_dead(), "AK-47 kills the soldier (%d frames of fire)" % (tries * 3))
	for so in sols:                       # the rest of this test is about the body and the crate
		if is_instance_valid(so):
			(so as Soldier).debug_freeze = true
	p.stats.health = 100.0
	await _wait(1.6)
	await _animal_shot(guard, "73_soldier_dead", 3.0, 1.0, 1.6)
	_check(guard.collision_layer != 0 and guard.can_interact(), "body stays on the ground and can be searched")
	var body_items := guard.inventory.slots.filter(func(x): return x != null).map(func(x): return String(x.id))
	_check(body_items.size() >= 2, "body holds modest loot: %s" % ", ".join(body_items))
	# --- anti-duplication: a body (or crate) held by one peer refuses another
	guard.looter = 1
	_check(not guard._try_lock(7), "a body being searched by one player is locked for others")
	guard.looter = 0
	# --- search the body with E
	p.global_position = guard.global_position + guard.global_basis.x * -1.4 + Vector3.UP * 0.1
	p.velocity = Vector3.ZERO
	await _wait(0.4)
	_aim_at(p, guard.global_position + guard.global_basis.z * 0.6 + Vector3.UP * 0.2)
	await _wait(0.4)
	_check(inter.target_interactable == guard, "aiming at the body targets it")
	await _tap(KEY_E)
	await _wait(0.5)
	_check(Game.state == Game.State.INVENTORY and Game.container == guard, "E opens the body in the loot window")
	await _shot("74_soldier_body_loot")
	for i in guard.inventory.size():
		if guard.inventory.get_slot(i) != null:
			inv.quick_add_from(guard.inventory, i)
	_check(guard._is_empty(), "took everything from the body")
	await _tap(KEY_ESCAPE)
	await _wait(0.3)
	_check(guard.looter == 0, "closing the window releases the body")
	# --- the special cache (soldiers frozen: this step checks the crate, not combat)
	for so in sols:
		if is_instance_valid(so):
			(so as Soldier).debug_freeze = true
	var sc: MilitaryCrate = specials[0]
	var c := Camera3D.new()
	get_tree().current_scene.add_child(c)
	c.global_position = sc.global_position + Vector3(-1.2, 1.1, 1.6)
	c.look_at(sc.global_position + Vector3.UP * 0.2)
	c.current = true
	await _wait(0.6)
	await _shot("75_special_cache")
	c.queue_free()
	await _frames(1)
	p_cam_restore()
	p.stats.health = 100.0
	p.global_position = sc.global_position + Vector3(-0.35, 0.10, 1.45)
	p.velocity = Vector3.ZERO
	await _wait(0.4)
	_aim_at(p, sc.global_position + Vector3.UP * 0.25)
	await _wait(0.4)
	_check(inter.target_interactable == sc, "special cache is interactable")
	await _tap(KEY_E)
	await _wait(0.6)
	_check(Game.container == sc and sc.display_name == "Special Forces Weapon Cache", "special cache opens in the loot window")
	await _shot("76_special_cache_open")
	await _tap(KEY_ESCAPE)


# ================================================================= character model review (targeted)

## The survivor model in the game's own shader and light: the reference framing (head + torso), the face, the full
## body, a geared variant and the soldier outfit. Run with:  godot --path . -- --skip-intro --autotest=character
func _character_shots(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	p.global_position = world.camp_transform().origin + Vector3(0, 0, 30)
	p.get_node("Body").visible = false
	var sun: DirectionalLight3D = null
	for l in get_tree().current_scene.find_children("*", "DirectionalLight3D", true, false):
		if (l as DirectionalLight3D).visible:
			sun = l
			break
	var to_sun := sun.global_basis.z if sun else Vector3(0, 0.5, 1).normalized()
	var flat := Vector3(to_sun.x, 0, to_sun.z).normalized()
	var spot := world.camp_transform().origin + Vector3(4, 0, 4)
	spot.y = world.map.height_at(spot.x, spot.z)
	var looks := [["bare", []], ["geared", [&"leather_helmet", &"jacket", &"pants", &"boots", &"leather_gloves"]],
		["soldier", Soldier.OUTFIT]]
	var cam := Camera3D.new()
	get_tree().current_scene.add_child(cam)
	cam.fov = 40.0
	cam.make_current()
	for look in looks:
		var root := (load(PlayerBody.MODEL) as PackedScene).instantiate() as Node3D
		get_tree().current_scene.add_child(root)
		root.global_position = spot
		# face the sun a little from the side (the model faces +Z)
		var face := flat.rotated(Vector3.UP, 0.5)
		root.global_basis = Basis.looking_at(-face, Vector3.UP)
		Outfit.prepare(root, 0, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		var ids: Array = []
		for id in look[1]:
			if Items.get_item(id) != null:
				ids.append(id)
		Outfit.apply(root, ids)
		await _wait(0.5)
		var shots := [["portrait", 1.45, 1.6, 1.0], ["full", 0.95, 4.6, 0.0]]
		if look[0] != "soldier":
			shots.append(["face", 1.66, 0.75, 0.25])
		for sh in shots:
			var target := spot + Vector3.UP * float(sh[1])
			var dir := face.rotated(Vector3.UP, -0.35 * float(sh[3]) - 0.15)
			cam.global_position = target + dir * float(sh[2]) + Vector3.UP * 0.05
			cam.look_at(target)
			await _wait(0.3)
			await _shot("character_%s_%s" % [look[0], sh[0]])
		root.queue_free()
		await _frames(2)
	cam.queue_free()


func _wait_for_pose(predicate: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 3000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


## Run the changed movement and handling through live input and the normal game scene.
func _character_pass(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var body := p.get_node("Body") as PlayerBody
	var inter := p.get_node("Interaction") as PlayerInteraction
	var weapons := p.get_node("Weapons") as WeaponController
	var vm := body.viewmodel
	var sk := body.shadow_skel
	var pelvis := sk.find_bone("pelvis")
	var head := sk.find_bone("head")
	p.global_transform = world.camp_transform()
	await _wait(0.85)
	_check(p.is_on_floor(), "player settles to a grounded idle")
	var eye_y := p.head.position.y
	var idle_hip := sk.get_bone_global_pose(pelvis).origin
	var idle_head := sk.get_bone_global_pose(head).basis
	p.head.look(0.0, -1.44)
	await _wait(0.4)
	var down_hip := sk.get_bone_global_pose(pelvis).origin
	var head_turn := idle_head.get_rotation_quaternion().angle_to(sk.get_bone_global_pose(head).basis.get_rotation_quaternion())
	_check(head_turn > 0.7 and head_turn < 1.5 and idle_hip.distance_to(down_hip) < 0.07
		and is_equal_approx(p.head.position.y, eye_y), "downward gaze uses the neck and torso with steady hips and eye height")
	await _third_person_shot(p, "01_ground_look")
	await _shot("02_first_person_ground_look")
	p.head.look(0.0, 2.35)
	await _wait(0.38)
	var up_head := sk.get_bone_global_pose(head).basis
	_check(idle_head.get_rotation_quaternion().angle_to(up_head.get_rotation_quaternion()) > 0.5,
		"the neck and head follow upward gaze")
	p.head.look(0.0, -p.head.pitch)
	await _wait(0.2)

	Input.action_press("move_forward")
	await _wait(0.68)
	_check(p.get_real_velocity().length() > p.walk_speed * 0.7, "walk reaches its ground speed")
	var walk_phase := body.animator.phase
	await _wait(0.12)
	_check(not is_equal_approx(walk_phase, body.animator.phase), "walk advances the foot cycle")
	await _third_person_shot(p, "03_walk", 0.03)
	Input.action_press("sprint")
	await _wait(0.66)
	_check(p.is_sprinting and p.get_real_velocity().length() > p.walk_speed + 1.0, "running transitions into a sprint")
	await _third_person_shot(p, "03_sprint", 0.03)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	Input.action_press("move_right")
	p.head.look(0.65, 0.0)
	await _wait(0.45)
	var right := p.get_real_velocity().dot(p.global_basis.x)
	_check(right > p.walk_speed * 0.65 and absf(p.get_real_velocity().dot(p.global_basis.z)) < 0.6,
		"turning into a strafe transfers movement to the new direction")
	Input.action_release("move_right")
	await _wait(0.37)
	_check(p.get_real_velocity().length() < 0.15, "release settles back to idle")

	await _tap(KEY_SPACE)
	await _wait(0.10)
	_check(not p.is_on_floor() and p.velocity.y > 0.0, "jump lifts off into the rise pose")
	await _third_person_shot(p, "03_jump", 0.03)
	await _wait(0.75)
	_check(p.is_on_floor(), "jump returns to the grounded stance")
	Input.action_press("crouch")
	p.head.look(0.0, -0.75)
	await _wait(0.45)
	_check(p.is_crouching and p.head.position.y < eye_y - 0.40
		and sk.get_bone_global_pose(pelvis).origin.y < idle_hip.y - 0.35, "crouching lowers the body and camera together")
	await _third_person_shot(p, "03_crouch")
	var ceiling := StaticBody3D.new()
	var panel := CollisionShape3D.new()
	var ceiling_shape := BoxShape3D.new()
	ceiling_shape.size = Vector3(1.4, 0.2, 1.4)
	panel.shape = ceiling_shape
	ceiling.add_child(panel)
	get_tree().current_scene.add_child(ceiling)
	ceiling.global_position = p.global_position + Vector3.UP * 1.48
	await _frames(4)
	Input.action_release("crouch")
	await _wait(0.32)
	_check(p.is_crouching, "crouch remains under low clearance after releasing the key")
	ceiling.queue_free()
	await _wait(0.5)
	_check(not p.is_crouching and absf(p.head.position.y - eye_y) < 0.02, "standing restores the capsule and camera")

	# Check both tools on real resource colliders and inspect the two-handed pick at impact.
	var tree: TreeResourceNode = world.resources.trees[0]
	for candidate in world.resources.trees:
		if candidate.world_position().distance_to(p.global_position) < tree.world_position().distance_to(p.global_position):
			tree = candidate
	var rock: RockResourceNode = world.resources.deposits[0]
	for candidate in world.resources.deposits:
		if candidate.world_position().distance_to(p.global_position) < rock.world_position().distance_to(p.global_position):
			rock = candidate
	var resources: Array[ResourceNode] = [tree, rock]
	for i in resources.size():
		var resource := resources[i]
		await _stand_near(p, resource.world_position(), 1.65)
		_aim_at(p, resource.world_position() + Vector3.UP * (1.0 if i == 0 else 0.28))
		inter.select_slot(i)
		await _wait(0.55)
		var health := resource.health
		Input.action_press("use")
		await _wait(0.14)
		Input.action_release("use")
		_check(is_equal_approx(resource.health, health), "%s wind-up keeps resource health intact" % vm.item_id)
		while vm.clip_name == "attack" and vm.attack_progress < 0.51:
			await _frames(1)
		await _shot("04_%s_contact" % vm.item_id)
		await _wait(0.28)
		_check(resource.health < health, "%s damages the aimed resource at contact" % vm.item_id)
		if vm.item_id == &"stone_pickaxe":
			await _shot("04_stone_pickaxe_idle")

	p.global_transform = world.camp_transform()
	p.velocity = Vector3.ZERO
	p.head.look(0.0, -0.04 - p.head.pitch)
	var counts := {"shell": 0, "cylinder_open": 0, "cylinder_close": 0}
	vm.clip_event.connect(func(event: String): if counts.has(event): counts[event] += 1)
	var slot := 3
	for id: StringName in [&"ak47", &"m4", &"revolver", &"shotgun", &"bow", &"spear", &"torch"]:
		inter.inventory.take_from(slot, 1)
		if id == &"torch":
			inter.select_slot(2)
		else:
			inter.inventory.slots[slot] = {"id": id, "qty": 1, "ammo": 2}
			inter.select_slot(slot)
			var weapon: WeaponData = Items.get_item(id).weapon
			if weapon.ammo_item != &"":
				inter.inventory.add_item(weapon.ammo_item, 40)
		await _wait_for_pose(func(): return vm.is_ready())
		_check(vm.is_ready() and vm.item_id == id, "%s raises and becomes usable" % id)
		await _shot("05_%s_idle" % id)
		var item_space := vm.skel.global_transform.affine_inverse() * vm.item_root.global_transform
		for side in vm.profile.grips:
			if side not in ["r", "l"]:
				continue
			var expected: Transform3D = item_space * vm.profile.grips[side]
			_check(vm.rig.palm_xf(side).origin.distance_to(expected.origin) < 0.035, "%s %s palm reaches its grip" % [id, side])
		if id in [&"ak47", &"m4", &"revolver", &"shotgun"]:
			Input.action_press("aim")
			await _wait_for_pose(func(): return vm.aim > 0.95)
			_check(vm.aim > 0.9, "%s raises to its sights" % id)
			await _shot("06_%s_ads" % id)
			Input.action_press("use")
			await _frames(2)
			Input.action_release("use")
			await _wait(0.11)
			_check(weapons.loaded() == 1 and vm.body_weapon_motion() > 0.01, "%s fires with visible recoil" % id)
			Input.action_release("aim")
			await _wait(0.6)
			_check(weapons.reload(), "%s starts its reload" % id)
			await _wait(0.64)
			await _shot("07_%s_reload" % id)
			await _wait_for_pose(func(): return vm.clip_name == "")
			_check(weapons.loaded() == Items.get_item(id).weapon.mag_size, "%s reload seats its ammunition" % id)
		elif id == &"bow":
			var arrows := inter.inventory.count(&"arrow")
			Input.action_press("use")
			await _wait_for_pose(func(): return vm.draw > 0.90)
			_check(vm.draw > 0.84 and vm.arrow_nocked, "bowstring and nocked arrow move through full draw")
			await _shot("06_bow_drawn")
			Input.action_release("use")
			await _wait(0.26)
			_check(inter.inventory.count(&"arrow") == arrows - 1, "bow releases the nocked arrow")
	_check(counts.shell == 1 and counts.cylinder_open == 1 and counts.cylinder_close == 1,
		"shotgun tops up one shell and revolver performs both cylinder events")


func _check_m4_loot() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ordinary_m4 := 0
	for kind in [MilitaryLoot.Kind.WEAPON, MilitaryLoot.Kind.ARMOR, MilitaryLoot.Kind.MEDICAL, MilitaryLoot.Kind.SOLDIER]:
		for i in 3000:
			for entry in MilitaryLoot.roll(kind, i % 2 == 0, rng):
				if entry[0] == &"m4":
					ordinary_m4 += 1
	_check(ordinary_m4 == 0, "no M4 from ordinary crates or soldiers in 12,000 rolls")
	var special_m4 := 0
	for i in 4000:
		for entry in MilitaryLoot.roll(MilitaryLoot.Kind.SPECIAL, false, rng):
			if entry[0] == &"m4":
				special_m4 += 1
	_check(special_m4 > 270 and special_m4 < 450, "special cache M4 rate is rare (%.1f%% in 4,000 rolls)" % (special_m4 / 40.0))


func _m4_cache_pass(p: PlayerController) -> void:
	_check_m4_loot()
	var world := get_tree().current_scene.get_node("World") as World
	var mon := world.monument
	var specials := mon.crates.filter(func(crate): return crate.kind == MilitaryLoot.Kind.SPECIAL)
	_check(specials.size() == 1, "monument places one special cache")
	if specials.size() != 1:
		return
	for guard in mon.soldiers:
		guard.debug_freeze = true
	var crate: MilitaryCrate = specials[0]
	var deck_guard := false
	for guard in mon.soldiers:
		if guard.state == Soldier.State.GUARD and guard.global_position.distance_to(crate.global_position) < 14.0:
			deck_guard = true
	_check(deck_guard, "a soldier guards the cache's deck")
	p.global_position = crate.global_position + Vector3(-0.35, 0.10, 1.45)
	p.velocity = Vector3.ZERO
	await _wait(0.5)
	_aim_at(p, crate.global_position + Vector3.UP * 0.25)
	await _wait(0.45)
	var inter := p.get_node("Interaction") as PlayerInteraction
	_check(inter.target_interactable == crate, "targeting the marked cache shows its interaction")
	await _shot("08_special_cache")
	await _tap(KEY_E)
	await _wait(0.55)
	_check(Game.container == crate and crate.opened, "E opens the unique cache")
	await _shot("09_special_cache_open")
	var index := 0
	while index < crate.inventory.size() and crate.inventory.get_slot(index) == null:
		index += 1
	_check(index < crate.inventory.size(), "fresh cache has randomized supplies")
	if index < crate.inventory.size():
		var slot = crate.inventory.get_slot(index).duplicate(true)
		var request := [[index, slot.id, slot.qty]]
		_check(crate._server_take(2, request).is_empty(), "peer without the loot lock cannot withdraw")
		var taken := crate._server_take(1, request)
		_check(taken.size() == 1 and crate._server_take(1, request).is_empty(), "host removes a stack once even if a request is repeated")
	await _tap(KEY_ESCAPE)
	_check(crate.looter == 0, "closing the cache releases its loot lock")


## Repeatable, rendered benchmark. Use the same resolution and --seed for both runs.
func _monument_benchmark(p: PlayerController) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "the monument FPS benchmark requires a rendered window")
		return
	var world := get_tree().current_scene.get_node("World") as World
	var start := Vector3(IslandMap.MONUMENT.x - 35.0, 0, IslandMap.MONUMENT.y + 2.0)
	p.global_position = start + Vector3.UP * (world.map.height_at(start.x, start.z) + 0.2)
	p.rotation.y = -PI / 2.0
	p.head.look(0.0, -p.head.pitch - 0.06)
	p.stats.health = 10000.0
	var inter := p.get_node("Interaction") as PlayerInteraction
	inter.inventory.slots[3] = {"id": &"ak47", "qty": 1, "ammo": 30}
	inter.select_slot(3)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	Soldier.benchmark_enabled = true
	await _wait(1.5)
	var report := func(label: String) -> void:
		Soldier.benchmark_usec = 0
		var frame_ms: Array[float] = []
		var gpu := 0.0
		var render_cpu := 0.0
		var draws := 0.0
		var began := Time.get_ticks_usec()
		var previous := began
		while previous - began < 3200000:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frame_ms.append((now - previous) / 1000.0)
			previous = now
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var n := float(frame_ms.size())
		frame_ms.sort()
		var mem := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
		var vram := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
		var gpu_time := "%.2f ms" % (gpu / n) if gpu > 0.0 else "unavailable"
		var line := "PERF %s | %.1f fps | %.2f ms avg / %.2f ms p95 | GPU %s | render CPU %.2f ms | NPC CPU %.3f ms/frame | %.0f total draws | %.0f MiB tracked RAM / %.0f MiB tracked video" % [
			label, n * 1000000.0 / (previous - began), (previous - began) / (n * 1000.0),
			frame_ms[int((n - 1) * 0.95)], gpu_time, render_cpu / n,
			Soldier.benchmark_usec / (1000.0 * n), draws / n, mem, vram]
		print("[AutoTest] ", line)
		results.append(line)
	Input.action_press("move_forward")
	await report.call("gate approach")
	await report.call("yard traversal")
	Input.action_release("move_forward")
	await _wait(0.30)
	var guard: Soldier = world.monument.soldiers[0]
	_aim_at(p, guard.global_position + Vector3.UP * 1.35)
	var hp := p.stats.health
	Input.action_press("use")
	await report.call("combat")
	Input.action_release("use")
	_check(p.stats.health < hp or guard.health < Soldier.MAX_HEALTH, "combat route exchanged damage")
	if "--render-diagnostics" in OS.get_cmdline_user_args():
		for npc in world.monument.soldiers:
			npc.debug_freeze = true
		await _wait(0.8)
		await report.call("diagnostic control")
		var sun := (get_tree().current_scene.get_node("Environment") as SkyEnvironment).sun
		sun.shadow_enabled = false
		await report.call("diagnostic sun shadows off")
		sun.shadow_enabled = true
		world.vegetation.hide()
		await report.call("diagnostic vegetation off")
		world.vegetation.show()
		world.monument.hide()
		await report.call("diagnostic monument off")
		world.monument.show()
	Soldier.benchmark_enabled = false
	await _shot("monument_combat_view")


func _double_barrel_test(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	p.global_transform = world.camp_transform()
	p.head.look(0.0, -p.head.pitch - 0.05)
	var inter := p.get_node("Interaction") as PlayerInteraction
	var gun := p.get_node("Weapons") as WeaponController
	var vm := gun.vm
	var events: Array[String] = []
	var barrels: Array[String] = []
	vm.clip_event.connect(func(n: String): events.append(n))
	gun.fired.connect(func(): barrels.append(vm._muzzle_part))
	inter.inventory.add_item(&"shotgun", 1)
	inter.inventory.add_item(&"shotgun_shells", 3)
	inter.select_slot(3)
	await _wait_for_pose(func(): return vm.is_ready())
	_check(gun.loaded() == 2 and gun.reserve() == 3, "picking up the shotgun starts with two shells chambered")
	var hud := get_tree().current_scene.get_node("UI/HUD") as HUD
	_check(hud._weapon_hud._ammo_sub.text == "3 shotgun shells", "the HUD labels the reserve as shotgun shells")
	_check(Items.get_item(&"revolver").held_model != null, "the revolver is still registered")
	var named := ["Receiver", "BreakAction", "BarrelAssembly", "MuzzleL", "MuzzleR", "ChamberL", "ChamberR", "SightFront", "SightRear"]
	var fitted := named.all(func(part): return vm.parts.has(part))
	_check(fitted, "the supplied model has the receiver, hinge, barrels, chambers, and sights")
	if not fitted:
		return
	var hinge: Node3D = vm.parts.BreakAction
	_check(vm.parts.BarrelAssembly.get_parent() == hinge and vm.parts.ChamberL.get_parent() == hinge
		and vm.parts.MuzzleR.get_parent() == hinge, "the barrel assembly and its sockets move with the hinge")
	var item_space := vm.skel.global_transform.affine_inverse() * vm.item_root.global_transform
	var grips_reached := true
	for side in ["l", "r"]:
		var grip: Transform3D = item_space * vm.profile.grips[side]
		grips_reached = grips_reached and vm.rig.palm_xf(side).origin.distance_to(grip.origin) < 0.045
	_check(grips_reached, "both palms reach the fitted stock and fore-end")
	await _shot("shotgun_idle")
	Input.action_press("aim")
	await _wait_for_pose(func(): return vm.aim > 0.99)
	var camera := p.head.camera
	var center := get_viewport().get_visible_rect().size * 0.5
	var front := camera.unproject_position(vm.apparent_world(vm.parts.SightFront.global_position))
	var rear := camera.unproject_position(vm.apparent_world(vm.parts.SightRear.global_position))
	_check(front.distance_to(center) < 14.0 and rear.distance_to(center) < 14.0, "the new front and rear sights line up with the crosshair")
	await _shot("shotgun_aim")
	Input.action_release("aim")
	await _wait(0.24)
	Input.action_press("use")
	await _wait_for_pose(func(): return barrels.size() >= 1)
	await _shot("shotgun_left_shot")
	await _wait(0.56)
	_check(gun.loaded() == 1 and barrels == ["MuzzleL"], "holding the first click fires only the left barrel")
	_check(is_zero_approx(vm._flash_light.light_energy), "muzzle light turns off after the flash")
	Input.action_release("use")
	await _frames(3)
	Input.action_press("use")
	await _wait_for_pose(func(): return barrels.size() >= 2)
	await _shot("shotgun_right_shot")
	Input.action_release("use")
	await _wait(0.54)
	_check(gun.loaded() == 0 and barrels == ["MuzzleL", "MuzzleR"], "second click fires the right barrel and empties the shotgun")
	Input.action_press("use")
	await _wait(0.36)
	Input.action_release("use")
	_check(barrels.size() == 2, "an empty chamber does not fire")
	_check(gun.reload(), "empty shotgun starts its break-action reload")
	await _wait_for_pose(func(): return vm.clip_t > 0.8)
	await _shot("shotgun_open_reload")
	_check(vm.parts.BreakAction.rotation.x < -0.40, "the barrel assembly hinges open")
	await _wait_for_pose(func(): return vm.clip_name == "")
	_check(gun.loaded() == 2 and gun.reserve() == 1 and events.count("shell") == 2
		and events.count("extract") == 1, "reload extracts both empties and consumes exactly two fresh shells")
	_check(is_zero_approx(vm.parts.BreakAction.rotation.x), "the action closes after reloading")
	for i in 2:
		Input.action_press("use")
		await _wait_for_pose(func(): return gun.loaded() == 1 - i)
		Input.action_release("use")
		await _wait(0.5)
	events.clear()
	_check(gun.reload(), "shotgun can reload with one reserve shell")
	await _wait_for_pose(func(): return vm.clip_name == "")
	_check(gun.loaded() == 1 and gun.reserve() == 0 and events.count("shell") == 1,
		"partial reload seats one shell and the HUD count stays correct")


func _ak_model_test(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	p.global_transform = world.camp_transform()
	p.head.look(0.0, -p.head.pitch - 0.04)
	var inter := p.get_node("Interaction") as PlayerInteraction
	var gun := p.get_node("Weapons") as WeaponController
	var vm := gun.vm
	inter.inventory.add_item(&"ak47", 1, {"ammo": 4})
	inter.inventory.add_item(&"rifle_ammo", 50)
	inter.select_slot(3)
	await _wait_for_pose(func(): return vm.is_ready())
	var required := ["Rifle", "Magazine", "Bolt", "Muzzle", "Ejection", "SightFront", "SightRear"]
	_check(required.all(func(part): return vm.parts.has(part)), "the new model has its rifle, magazine, bolt and effect sockets")
	if not required.all(func(part): return vm.parts.has(part)):
		return
	var mag: Node3D = vm.parts.Magazine
	var bolt: Node3D = vm.parts.Bolt
	var seated_mag := mag.transform
	var seated_bolt := bolt.transform
	var item_space := vm.skel.global_transform.affine_inverse() * vm.item_root.global_transform
	var reached := true
	for side in ["l", "r"]:
		var grip: Transform3D = item_space * vm.profile.grips[side]
		reached = reached and vm.rig.palm_xf(side).origin.distance_to(grip.origin) < 0.036
	_check(reached, "both palms reach the new wooden grips")
	await _shot("01_ak_idle")

	Input.action_press("aim")
	await _wait_for_pose(func(): return vm.aim > 0.99)
	var camera := p.head.camera
	var center := get_viewport().get_visible_rect().size * 0.5
	var front := camera.unproject_position(vm.apparent_world(vm.parts.SightFront.global_position))
	var rear := camera.unproject_position(vm.apparent_world(vm.parts.SightRear.global_position))
	_check(front.distance_to(center) < 14.0 and rear.distance_to(center) < 14.0, "front and rear sights align near the crosshair")
	await _shot("02_ak_aim")
	Input.action_release("aim")
	await _wait(0.22)

	Input.action_press("use")
	await _wait_for_pose(func(): return gun.loaded() < 4)
	Input.action_release("use")
	await _wait_for_pose(func(): return bolt.position.z > seated_bolt.origin.z + 0.02)
	_check(gun.loaded() == 3 and vm._flash.visible and not vm._casings.is_empty(), "a shot consumes one round and plays muzzle and ejection effects")
	_check(bolt.position.z > seated_bolt.origin.z + 0.02, "the charging handle moves on the shot")
	await _shot("03_ak_shot")
	await _wait(0.25)
	_check(bolt.transform.is_equal_approx(seated_bolt), "the handle returns after the shot")

	var ammo_before := gun.loaded()
	var reserve_before := gun.reserve()
	var events: Array[String] = []
	vm.clip_event.connect(func(event: String): events.append(event))
	_check(gun.reload(), "reload starts on the new rifle")
	await _wait_for_pose(func(): return vm.mag_state == 1 and mag.position.distance_to(seated_mag.origin) > 0.05)
	_check(mag.visible and mag.position.distance_to(seated_mag.origin) > 0.05, "the taped magazine detaches and follows the support hand")
	await _shot("04_ak_mag_out")
	await _wait_for_pose(func(): return vm.clip_t >= 1.98)
	await _shot("05_ak_charge")
	await _wait_for_pose(func(): return vm.clip_name == "")
	_check(mag.transform.is_equal_approx(seated_mag) and mag.visible and events.has("bolt"), "reload seats the magazine and racks the bolt")
	_check(gun.loaded() == 30 and gun.reserve() == reserve_before - (30 - ammo_before), "reload updates the magazine and reserve counts")
	_check(gun.inspect(), "the rifle can be inspected with F")
	await _wait_for_pose(func(): return vm.clip_t > 0.6)
	await _shot("06_ak_inspect")
	await _wait_for_pose(func(): return vm.clip_name == "")
	_check(inter.drop(inter.inventory, 3), "dropping the AK creates its world pickup")
	await _wait_for_pose(func(): return vm.item_id == &"")
	var pickup := _pickups_of(&"ak47", p.global_position, 4.0)
	_check(not pickup.is_empty(), "the new rifle is available as a world pickup")


func _basic_outfit_test(p: PlayerController) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var world := get_tree().current_scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var body := p.get_node("Body") as PlayerBody
	var kit := LootManager.BASIC_CLOTH_SET
	var by_dist := world.loot.crates.duplicate()
	by_dist.sort_custom(func(a, b): return world.map.wake_dist(a.global_position.x, a.global_position.z) < world.map.wake_dist(b.global_position.x, b.global_position.z))
	var crate := by_dist[0] as LootContainer
	_check(kit.all(func(id): return crate.inventory.count(id) == 1), "the nearest supply crate contains all four pieces")
	_check(kit.all(func(id): return Items.get_item(id).icon != null), "all four items have rendered inventory icons")
	await _stand_near(p, crate.global_position, 1.5)
	_aim_at(p, crate.global_position + Vector3.UP * 0.20)
	await _frames(5)
	await _tap(KEY_E)
	_check(Game.container == crate, "the gear is available through the normal loot interaction")
	for i in crate.inventory.size():
		var slot = crate.inventory.get_slot(i)
		if slot and slot.id in kit:
			inter.inventory.quick_add_from(crate.inventory, i)
	for i in inter.inventory.storage_size:
		var slot = inter.inventory.get_slot(i)
		if slot and slot.id in kit:
			inter.inventory.toggle_equip(i)
	await _frames(4)
	_check(kit.all(func(id): return id in inter.inventory.equipped()), "each piece equips in its own slot")
	_check(is_equal_approx(p.stats.armor_fraction(), 0.07), "wearing the full cloth set gives 7 percent armour")
	var valid := true
	for id in kit:
		var path := NodePath(Items.get_item(id).outfit_mesh)
		var mesh := body.shadow_skel.get_node_or_null(path) as MeshInstance3D
		valid = valid and mesh != null and mesh.visible and mesh.skin != null and mesh.skeleton == NodePath("..")
	_check(valid, "the dressed meshes render on the survivor's live skeleton")
	var arm_skeleton := body.viewmodel.skel
	_check(arm_skeleton.has_node(NodePath(Outfit.BASIC_SHIRT)) and not arm_skeleton.has_node(NodePath(Outfit.BASIC_WRAP)),
		"the shirt sleeves render in first person while the scarf stays clear of the lens")
	await _shot("field_outfit_inventory")
	Game.set_state(Game.State.PLAYING)
	p.global_transform = world.camp_transform()
	p.head.look(0.0, -p.head.pitch)
	inter.select_slot(5)
	await _wait(0.75)
	await _third_person_shot(p, "field_outfit_standing")
	Input.action_press("crouch")
	await _wait(0.36)
	_check(p.is_crouching, "the equipped survivor can crouch")
	await _third_person_shot(p, "field_outfit_crouch")
	Input.action_release("crouch")

	var craft := p.get_node("Crafting") as CraftingQueue
	_check(kit.all(func(id): return craft.recipe_for(id) != null), "each cloth piece has a crafting recipe")
	var scrap := craft.recipe_for(&"cloth_facewrap")
	var old_amount := inter.inventory.count(&"cloth_facewrap")
	var old_cloth := inter.inventory.count(&"cloth")
	inter.inventory.add_item(&"cloth", 4)
	_check(craft.enqueue(scrap), "a face wrap can be queued with four cloth")
	await _wait(4.7)
	_check(inter.inventory.count(&"cloth_facewrap") == old_amount + 1
		and inter.inventory.count(&"cloth") == old_cloth, "the recipe consumes cloth and delivers a face wrap")
	var wraps := inter.inventory.equip_index(ItemData.Slot.HEAD)
	inter.inventory.toggle_equip(wraps)
	_check(not body.shadow_skel.get_node(NodePath(Outfit.BASIC_WRAP)).visible, "removing the face wrap hides its mesh")
