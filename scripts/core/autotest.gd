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
	if mode in ["equipment-rework", "equipment-returning"]:
		await preload("res://scripts/core/equipment_playtest.gd").new().run(self, p, mode == "equipment-returning")
		_finish()
		return
	if mode == "grips":
		await preload("res://scripts/core/grip_playtest.gd").new().run(self, p)
		_finish()
		return
	if mode.begins_with("base-"):
		await preload("res://scripts/core/base_playtest.gd").new().run(self, p, mode)
		_finish()
		return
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
	if mode == "stream-shots":
		await _stream_shots(p)
		_finish()
		return
	if mode == "stream-persist":
		await _stream_persist(p)
		_finish()
		return
	if mode == "stream-bench":
		await _stream_bench(p)
		_finish()
		return
	if mode == "bush-view":
		var bs := get_tree().get_nodes_in_group("cloth_bushes")
		var b: ClothBush = bs[0]
		for x in bs:
			if (x as Node3D).global_position.distance_to(p.global_position) < b.global_position.distance_to(p.global_position):
				b = x
		await _stand_near(p, b.global_position, 2.2)
		_aim_at(p, b.global_position + Vector3(0, 0.25, 0))
		await _wait(1.0)
		await _shot("gather/bush_view")
		b._set_ready(false)
		await _wait(0.3)
		await _shot("gather/bush_view_picked")
		_finish()
		return
	if mode == "gather":
		await _gather_test(p)
		_finish()
		return
	if mode == "collider-at":
		await _collider_at(p)
		_finish()
		return
	if mode == "stuck-diag":
		await _stuck_diag(p)
		_finish()
		return
	if mode == "island-walk":
		await _island_walk(p)
		_finish()
		return
	if mode == "island-bench":
		await _island_bench(p)
		_finish()
		return
	if mode == "look-bench":
		await _look_bench(p)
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
	if mode == "death-respawn":
		await _death_respawn_test(p)
		_finish()
		return
	if mode == "mil-crate":
		await _mil_crate_test(p)
		_finish()
		return
	if mode == "bag-persist":
		await _bag_persist_test(p)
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
	if mode == "ual":
		await _ual_shots(p)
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
			g.velocity = Vector3.ZERO   # frozen: stand still (otherwise he keeps his last walking speed)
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
	if mode == "exclusion":
		await _exclusion_test(p)
		_finish()
		return
	if mode == "hazmat":
		await _hazmat_test(p)
		_finish()
		return
	if mode == "street-clothing":
		await _street_clothing_test(p)
		_finish()
		return
	if mode == "hockey-mask":
		await _hockey_mask_test(p)
		_finish()
		return
	if mode == "exclusion-bench":
		await _exclusion_bench(p)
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
	# the castaway starts with only a rock (slot 1); this test uses crafted tools: hatchet in slot 2, pickaxe in slot 3
	inv.add_item(&"stone_hatchet", 1)
	inv.add_item(&"stone_pickaxe", 1)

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
	await _tap(KEY_3)
	await _wait(0.7)
	var h0 := tree.health
	_click(true); await _wait(0.5); _click(false)
	await _wait(0.6)
	_check(is_equal_approx(tree.health, h0), "pickaxe does not damage trees (needs the hatchet)")
	# out of reach: no damage from 3.5 m
	await _tap(KEY_2)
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
	await _wait(2.5)
	_check(_pickups_of(&"wood", tree.rec.pos, 25.0).is_empty(), "felled tree drops no wood pickups")
	_check(inv.count(&"wood") == tree.total_for(&"stone_hatchet") and inv.count(&"wood") >= 70 and inv.count(&"wood") <= 80,
		"hatchet harvest put all wood straight in the inventory: %d (tree total %d)" % [inv.count(&"wood"), tree.total_for(&"stone_hatchet")])
	await _shot("24_wood_collected")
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
	await _tap(KEY_3)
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
	_check(_pickups_of(&"stone", dep.world_position(), 8.0).is_empty(), "broken deposit drops no stone pickups")
	_check(inv.count(&"stone") == dep.total_for(&"stone_pickaxe") and inv.count(&"stone") >= 45 and inv.count(&"stone") <= 50,
		"pickaxe harvest put all stone straight in the inventory: %d (deposit total %d)" % [inv.count(&"stone"), dep.total_for(&"stone_pickaxe")])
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
func _third_person_shot(p: PlayerController, name: String, settle := 0.8, close := false) -> void:
	var body := p.get_node("Body") as PlayerBody
	var c := Camera3D.new()
	get_tree().current_scene.add_child(c)
	var fwd := -p.global_basis.z
	c.global_position = p.global_position + fwd * (1.2 if close else 2.6) + Vector3(0, 1.45, 0) + p.global_basis.x * 0.8
	c.look_at(p.global_position + Vector3(0, 1.52 if close else 1.0, 0))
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
		inv.add_item(id, 1, {"ammo": 30} if id in [&"ak47", &"m4"] else ({"ammo": 6} if id == &"revolver" else {}))
	inv.add_item(&"arrow", 20)
	inv.add_item(&"pistol_ammo", 30)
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
		if id in [&"ak47", &"m4", &"revolver"]:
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
	_check(ui.debug_slot_count() == Inventory.HOTBAR_SIZE + Inventory.MAIN_SIZE + Inventory.EQUIP_SIZE, "%d slots including %d equipment slots" % [ui.debug_slot_count(), Inventory.EQUIP_SIZE])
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
	_check(inv.count(&"leather_helmet") == 2 and inv.count(&"hide_vest") == 1 and inv.count(&"leather_gloves") == 1, "crafted 2 face guards, 1 chest armor, 1 pair of gloves")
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
	await _wait(PlayerController.DEATH_SEQUENCE)
	_check(Game.state == Game.State.RESPAWN, "the respawn map opens after the fall")
	(get_tree().current_scene.get_node("UI").map_ui as MapUI).confirm_respawn()
	await _wait(0.3)
	_check(Game.state == Game.State.PLAYING and p.stats.health > 0.0, "respawned on the beach (%.0f hp)" % p.stats.health)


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
		["soldier", [&"military_helmet", &"kevlar_vest", &"military_jacket", &"camo_pants", &"combat_gloves", &"combat_boots"]]]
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


## Universal Animation Library retarget check: the library's own mannequin (AnimationPlayer) beside the survivor and
## the hazmat soldier driven by UalLibrary, same clip and time.  --autotest=ual [--clips=Idle,Walk]
func _ual_shots(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	p.global_position = world.camp_transform().origin + Vector3(0, 0, 30)
	p.get_node("Body").visible = false
	var spot := world.camp_transform().origin + Vector3(4, 0, 4)
	spot.y = world.map.height_at(spot.x, spot.z)
	var clips := ["Idle", "Walk", "Jog_Fwd", "Crouch_Idle", "Death01"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clips="):
			clips = a.get_slice("=", 1).split(",")
	var lib := (load(UalLibrary.PATH) as PackedScene).instantiate() as Node3D
	var surv := (load(PlayerBody.MODEL) as PackedScene).instantiate() as Node3D
	var sold := (load(Soldier.MODEL) as PackedScene).instantiate() as Node3D
	var x := 0.0
	for n in [lib, surv, sold]:
		get_tree().current_scene.add_child(n)
		n.global_position = spot + Vector3(x, 0, 0)
		x -= 1.1
	Outfit.prepare(surv, 0, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	Outfit.apply(surv, [])
	var rts := []
	for n in [surv, sold]:
		var rt := UalLibrary.Retarget.new()
		rt.setup(PlayerBody.find_skeleton(n))
		rts.append(rt)
	var ap := lib.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var cam := Camera3D.new()
	get_tree().current_scene.add_child(cam)
	cam.fov = 45.0
	cam.make_current()
	for clip in clips:
		var t := UalLibrary.clip_length(StringName(clip)) * (0.95 if clip == "Death01" else 0.3)
		ap.play(clip)
		ap.seek(t, true)
		ap.pause()
		for rt in rts:
			rt.apply(UalLibrary.sample(StringName(clip), t))
			var sk: Skeleton3D = rt.skel
			print("[UAL] %s head=%s pelvis=%s" % [clip, sk.get_bone_global_pose(sk.find_bone("head")).origin.snapped(Vector3.ONE * 0.01),
				sk.get_bone_global_pose(sk.find_bone("pelvis")).origin.snapped(Vector3.ONE * 0.01)])
		for view in [["front", Vector3(0, 0, 1)], ["quarter", Vector3(0.75, 0, 0.66)]]:
			var mid := spot + Vector3(-1.1, 0.9, 0)
			cam.global_position = mid + (view[1] as Vector3) * 5.2 + Vector3.UP * 0.3
			cam.look_at(mid)
			await _wait(0.3)
			await _shot("ual_%s_%s" % [clip, view[0]])
	cam.queue_free()
	for n in [lib, surv, sold]:
		n.queue_free()
	# the live player body (locomotion from the library, arms from the hold rig when something is held)
	if "--player" in OS.get_cmdline_user_args():
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		p.global_transform = world.camp_transform()
		p.get_node("Body").visible = true
		await _wait(0.5)
		await _third_person_shot(p, "ualp_idle_empty")
		var inter := p.get_node("Interaction") as PlayerInteraction
		inter.select_slot(0)
		await _wait(0.6)
		await _third_person_shot(p, "ualp_idle_hatchet")
		inter.select_slot(5)
		await _wait(0.4)
		for mv in [["walk", ["move_forward"]], ["run", ["move_forward", "sprint"]], ["strafe", ["move_right"]]]:
			for act in mv[1]:
				Input.action_press(act)
			await _wait(1.0)
			await _third_person_shot(p, "ualp_%s" % mv[0], 0.03)
			for act in mv[1]:
				Input.action_release(act)
			await _wait(0.6)
		Input.action_press("crouch")
		await _third_person_shot(p, "ualp_crouch", 0.8)
		Input.action_release("crouch")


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
	for slot in Inventory.HOTBAR_SIZE:
		var stack = inter.inventory.get_slot(slot)
		if stack != null and stack.id == &"shotgun":
			inter.select_slot(slot)
			break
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


# ================================================================= look / performance benchmark

## Same four camera spots for every run, so screenshots compare 1:1 and numbers are repeatable:
##   godot --path . -- --skip-intro --seed=11 --autotest=look-bench --look=original --quality=original [--breakdown]
## quiet (beach / open grass), forest, monument (frozen soldiers), combat (soldiers awake and shooting at the player).
## --breakdown also measures the cost of single features at each spot (with them switched off one at a time).
func _look_bench(p: PlayerController) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "the look benchmark requires a rendered window")
		return
	var scene := get_tree().current_scene
	var world := scene.get_node("World") as World
	var map := world.map
	var tag := "%s_%s" % [Graphics.look, Graphics.quality]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.get_slice("=", 1)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	p.stats.health = 100000.0
	results.append("INFO  look %s, quality %s, window %s px, 3D render %s px (%s x%.2f)" % [Graphics.look, Graphics.quality,
		str(DisplayServer.window_get_size()), str(Vector2i(Vector2(get_viewport().size) * get_viewport().scaling_3d_scale)),
		["bilinear", "FSR1", "FSR2", "MetalFX spatial", "MetalFX temporal"][get_viewport().scaling_3d_mode], get_viewport().scaling_3d_scale])
	var soldiers: Array = world.monument.soldiers.filter(func(s): return s != null)
	var set_soldiers := func(active: bool) -> void:
		for s: Soldier in soldiers:
			s.debug_freeze = not active
	# forest spot: densest forest within reach of the camp, away from the monument
	var forest := Vector2.ZERO
	var best := -1.0
	for gz in range(-200, 200, 6):
		for gx in range(-200, 200, 6):
			if map.height_at(gx, gz) < 6.0 or map.near_monument(gx, gz, 30.0) or map.normal_at(gx, gz).y < 0.9:
				continue
			var f := map.forest_at(gx, gz) - Vector2(gx, gz).distance_to(IslandMap.SPAWN) * 0.0004
			if f > best:
				best = f
				forest = Vector2(gx, gz)
	var inland := -map.wake_sea_dir
	var quiet_dir := inland.rotated(deg_to_rad(65.0))
	var spots := [
		["quiet", map.wake_spot, atan2(-quiet_dir.x, -quiet_dir.y), -0.04],
		["forest", forest, 0.7, -0.02],
		["monument", IslandMap.MONUMENT + Vector2(-35.0, 2.0), -PI / 2.0, -0.06],
		["combat", IslandMap.MONUMENT + Vector2(-22.0, 2.0), -PI / 2.0, 0.0],
	]
	for spot in spots:
		var name: String = spot[0]
		var at: Vector2 = spot[1]
		set_soldiers.call(name == "combat")
		world.wildlife.process_mode = Node.PROCESS_MODE_INHERIT if name == "combat" else Node.PROCESS_MODE_DISABLED
		p.global_position = Vector3(at.x, map.height_at(at.x, at.y) + 0.1, at.y)
		p.velocity = Vector3.ZERO
		p.rotation.y = spot[2]
		p.head.look(0.0, spot[3] - p.head.pitch)
		await _wait(1.6)
		if name == "combat":
			var inter := p.get_node("Interaction") as PlayerInteraction
			inter.inventory.slots[3] = {"id": &"ak47", "qty": 1, "ammo": 30}
			inter.select_slot(3)
			await _wait(0.6)
			var target: Soldier = soldiers[0]
			for s: Soldier in soldiers:
				if not s.is_dead() and s.global_position.distance_to(p.global_position) < target.global_position.distance_to(p.global_position):
					target = s
			_aim_at(p, target.global_position + Vector3.UP * 1.35)
			await _shot("look_%s_%s" % [tag, name])
			Input.action_press("use")
			await _wait(0.3)
		else:
			await _shot("look_%s_%s" % [tag, name])
		Soldier.benchmark_enabled = true
		await _bench_sample(vp, name, soldiers, world)
		if "--breakdown" in OS.get_cmdline_user_args():
			await _bench_breakdown(vp, name, soldiers, world)
		Soldier.benchmark_enabled = false
		if name == "combat":
			Input.action_release("use")
	set_soldiers.call(false)
	await _look_switch_check(world)


## F7 / F8 really switch at runtime, and going back to original/original restores the old settings exactly.
func _look_switch_check(world: World) -> void:
	var sky := get_tree().current_scene.get_node("Environment") as SkyEnvironment
	var env := sky.world_env.environment
	var start_look := Graphics.look
	var start_quality := Graphics.quality
	var snap := func() -> Array:
		var grass := world.vegetation.get_children().filter(func(c): return String(c.name).begins_with("Grass_"))[0] as MultiMeshInstance3D
		return [sky.sun.light_color, sky.sun.light_energy, sky.sun.directional_shadow_mode, sky.sun.directional_shadow_max_distance,
			sky.sun.directional_shadow_split_1, env.ambient_light_sky_contribution, env.fog_light_color, env.fog_depth_begin,
			env.adjustment_contrast, env.adjustment_saturation, env.adjustment_color_correction, env.ssao_enabled,
			env.volumetric_fog_enabled, env.glow_enabled, get_viewport().scaling_3d_mode, get_viewport().scaling_3d_scale,
			get_viewport().screen_space_aa, grass.visibility_range_end]
	var expected := [Color(1.0, 0.93, 0.82), 1.55, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, 110.0, 0.06, 1.0,
		Color(0.68, 0.74, 0.8), 70.0, 1.06, 1.05, null, true, true, true, Viewport.SCALING_3D_MODE_FSR2, 0.8,
		Viewport.SCREEN_SPACE_AA_DISABLED, 56.0]
	Game.set_state(Game.State.PLAYING)
	if Graphics.look != "original":
		await _tap(KEY_F7)
	_check(Graphics.look == "original", "F7 switches the look")
	Graphics.set_quality("original")
	var orig: Array = snap.call()
	var same := true
	for i in expected.size():
		if not (orig[i] == expected[i] or (orig[i] is float and is_equal_approx(orig[i], expected[i]))):
			same = false
			results.append("INFO  original setting %d is %s, expected %s" % [i, str(orig[i]), str(expected[i])])
	_check(same, "look=original + quality=original restores every original setting")
	await _tap(KEY_F7)
	_check(Graphics.look == "legacy" and env.adjustment_color_correction != null, "F7 switches back to the legacy look (LUT on)")
	Graphics.set_quality("low")
	await _tap(KEY_F8)
	_check(Graphics.quality == "balanced" and sky.sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "F8 cycles low -> balanced")
	await _tap(KEY_F8)
	_check(Graphics.quality == "high" and env.ssao_enabled, "F8 cycles balanced -> high")
	Graphics.set_look("original")
	Graphics.set_quality("original")
	_check(snap.call() == orig, "switching back again gives the identical original settings")
	Graphics.set_look(start_look)
	Graphics.set_quality(start_quality)


func _bench_sample(vp: RID, label: String, soldiers: Array, world: World, sec := 3.0) -> float:
	Soldier.benchmark_usec = 0
	var frame_ms: Array[float] = []
	var render_cpu := 0.0
	var gpu := 0.0
	var proc := 0.0
	var phys := 0.0
	var draws := 0.0
	var prims := 0.0
	var began := Time.get_ticks_usec()
	var previous := began
	while previous - began < int(sec * 1000000.0):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frame_ms.append((now - previous) / 1000.0)
		previous = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var n := float(frame_ms.size())
	var avg := (previous - began) / (n * 1000.0)
	frame_ms.sort()
	var awake := 0
	for s: Soldier in soldiers:
		if not s.is_dead() and not s.debug_freeze and not s._sleeping:
			awake += 1
	var animals := 0
	for c in world.wildlife.get_children():
		if c is Animal and not (c as Animal).is_dead():
			animals += 1
	var rss := []
	OS.execute("ps", ["-o", "rss=", "-p", str(OS.get_process_id())], rss)
	var line := "PERF  %-28s %5.1f fps | frame %5.2f ms avg / %5.2f p95 / %5.1f worst, %d hitches >33ms | GPU %s | render-CPU %4.2f ms | physics %4.2f ms | soldier AI %4.2f ms | %4.0f draws | %4.0fk tris | NPC %d soldiers awake, %d animals%s | RAM %d MiB RSS, %d MiB static, %d MiB video" % [
		label, n * 1000.0 / ((previous - began) / 1000.0), avg, frame_ms[int((n - 1) * 0.95)], frame_ms[-1], frame_ms.filter(func(x): return x > 33.3).size(),
		("%.2f ms" % (gpu / n)) if gpu > 0.0 else "n/a", render_cpu / n, phys / n,
		Soldier.benchmark_usec / (1000.0 * n), draws / n, prims / n / 1000.0, awake, animals,
		"" if world.wildlife.process_mode != Node.PROCESS_MODE_DISABLED else " (frozen)",
		int(String(rss[0]).strip_edges()) / 1024 if rss.size() > 0 else -1,
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0]
	print("[AutoTest] ", line)
	results.append(line)
	return avg


## Cost of single features at this spot: each is switched off alone, measured, and switched back on.
func _bench_breakdown(vp: RID, label: String, soldiers: Array, world: World) -> void:
	var sky := get_tree().current_scene.get_node("Environment") as SkyEnvironment
	var env := sky.world_env.environment
	var v := get_viewport()
	var groups := func(prefix: String) -> Array:
		return world.vegetation.get_children().filter(func(c): return String(c.name).begins_with(prefix))
	var toggles := [
		["sun shadows", func(on): sky.sun.shadow_enabled = on],
		["ssao", func(on): env.ssao_enabled = on and Graphics.quality in ["original", "high"]],
		["volumetric fog", func(on): env.volumetric_fog_enabled = on and Graphics.quality == "original"],
		["glow", func(on): env.glow_enabled = on and Graphics.quality != "low"],
		["upscaler->bilinear", func(on): v.scaling_3d_mode = (Graphics.PRESETS.get(Graphics.quality, {}).get("scaler", Viewport.SCALING_3D_MODE_FSR2) if on else Viewport.SCALING_3D_MODE_BILINEAR)],
		["grass", func(on): for c in groups.call("Grass_"): c.visible = on],
		["ferns+saplings", func(on): for c in groups.call("Ferns_") + groups.call("Saplings_"): c.visible = on],
		["trees", func(on): for c in groups.call("Trees") : c.visible = on],
		["monument", func(on): world.monument.visible = on],
		["soldier models", func(on): for s in soldiers: s.visible = on],
	]
	for t in toggles:
		t[1].call(false)
		await _wait(0.3)
		await _bench_sample(vp, "%s - %s" % [label, t[0]], soldiers, world, 2.0)
		t[1].call(true)
	await _wait(0.3)


# ================================================================= world streaming benchmark

## Targeted streaming / memory benchmark (`--autotest=stream-bench`): four fixed spots (quiet beach, dense forest,
## monument approach, monument yard), then a fast drive through several chunks, entering and leaving the monument.
## Every line lists frame time, rendering, memory, nodes and physics so before / after runs compare directly.
func _stream_bench(p: PlayerController) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "the streaming benchmark requires a rendered window")
		return
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	p.stats.health = 100000.0
	results.append("INFO  look %s, quality %s, streaming %s" % [Graphics.look, Graphics.quality,
		"on" if world.get("streamer") != null and world.get("streamer").enabled else "off"])
	var soldiers: Array = world.monument.soldiers.filter(func(s): return s != null)
	for s: Soldier in soldiers:
		s.debug_freeze = true      # keep the measurement free of a gunfight
	var forest := Vector2.ZERO
	var best := -1.0
	for gz in range(-200, 200, 6):
		for gx in range(-200, 200, 6):
			if map.height_at(gx, gz) < 6.0 or map.near_monument(gx, gz, 30.0) or map.normal_at(gx, gz).y < 0.9:
				continue
			var f := map.forest_at(gx, gz) - Vector2(gx, gz).distance_to(IslandMap.SPAWN) * 0.0004
			if f > best:
				best = f
				forest = Vector2(gx, gz)
	var quiet_dir := (-map.wake_sea_dir).rotated(deg_to_rad(65.0))
	var spots := [
		["quiet", map.wake_spot, atan2(-quiet_dir.x, -quiet_dir.y), -0.04],
		["forest", forest, 0.7, -0.02],
		["monument-approach", IslandMap.MONUMENT + Vector2(-35.0, 2.0), -PI / 2.0, -0.06],
		["monument-yard", IslandMap.MONUMENT + Vector2(2.0, 0.5), -PI / 2.0, -0.04],
	]
	# a ground-level spot ~300 m from the monument with a clear line of sight to it (FarProxy territory)
	var mc := Vector3(IslandMap.MONUMENT.x, map.monument_height + 9.0, IslandMap.MONUMENT.y)
	for k in 216:
		var a := deg_to_rad((k % 72) * 5.0)
		var rad: float = [300.0, 280.0, 320.0][k / 72]
		var q := Vector2(mc.x + cos(a) * rad, mc.z + sin(a) * rad)
		var h := map.height_at(q.x, q.y)
		if h < 3.0:
			continue
		var eye := Vector3(q.x, h + 1.7, q.y)
		var clear := true
		for i in range(1, 60):
			var r := eye.lerp(mc, i / 60.0)
			if map.height_at(r.x, r.z) > r.y - 0.5:
				clear = false
				break
		if clear:
			var d := Vector2(mc.x - q.x, mc.z - q.y).normalized()
			spots.append(["monument-%dm" % int(rad), q, atan2(-d.x, -d.y), 0.0])
			break
	if "--texdump" in OS.get_cmdline_user_args():
		_texture_dump()
	for spot in spots:
		var at: Vector2 = spot[1]
		# re-placed every frame: stray mouse input over the window must not turn the view mid-measurement
		_hold = func() -> void: _bench_place(p, map, at, spot[2], spot[3])
		_hold.call()
		for i in 150:
			await get_tree().process_frame
			_hold.call()
		await _shot("stream_%s" % spot[0])
		await _stream_sample(vp, spot[0], world, 3.0)
		_hold = Callable()
	# fast drive (25 m/s, about a car) through many chunks: quiet -> forest -> monument yard -> far west -> back
	var path: Array[Vector2] = [map.wake_spot, forest, IslandMap.MONUMENT + Vector2(-60, 2), IslandMap.MONUMENT,
		IslandMap.MONUMENT + Vector2(-60, 2), Vector2(-150, -40), Vector2(-60, 140), map.wake_spot]
	await _stream_drive(p, map, vp, world, path, 25.0)
	await _stream_drive(p, map, vp, world, path, 25.0)      # second lap: first-time costs (shaders, uploads) gone
	for s: Soldier in soldiers:
		if is_instance_valid(s):
			s.debug_freeze = false


var _hold := Callable()


func _bench_place(p: PlayerController, map: IslandMap, at: Vector2, yaw: float, pitch: float) -> void:
	p.global_position = Vector3(at.x, map.height_at(at.x, at.y) + 0.1, at.y)
	p.velocity = Vector3.ZERO
	p.rotation.y = yaw
	p.head.look(0.0, pitch - p.head.pitch)


func _stream_drive(p: PlayerController, map: IslandMap, vp: RID, world: World, path: Array[Vector2], speed: float) -> void:
	var frame_ms: Array[float] = []
	var t0 := Time.get_ticks_usec()
	var prev := t0
	var worst_at := Vector2.ZERO
	var worst := 0.0
	for i in path.size() - 1:
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var d := a.distance_to(b)
		var dir := (b - a).normalized()
		var yaw := atan2(-dir.x, -dir.y)
		var travelled := 0.0
		while travelled < d:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			var dt := (now - prev) / 1000.0
			prev = now
			frame_ms.append(dt)
			if dt > 50.0:
				var st = world.get("streamer")
				var what: String = ", ".join(st.frame_log) if st != null and st.enabled else "-"
				print("[AutoTest] HITCH %.0f ms at %s, streamer: %s, process %.1f ms, physics %.1f ms" % [dt, str((a + dir * travelled).round()),
					what, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
			if dt > worst:
				worst = dt
				worst_at = a + dir * travelled
			travelled += speed * minf(dt / 1000.0, 0.05)
			var q := a + dir * minf(travelled, d)
			_bench_place(p, map, q, yaw, -0.03)
	var n := float(frame_ms.size())
	var total := (prev - t0) / 1000.0
	frame_ms.sort()
	var line := "DRIVE %d m at %.0f m/s: %5.1f fps | frame %5.2f avg / %5.2f p95 / %5.2f p99 / %5.1f worst (at %s) | %d hitches >33ms, %d >50ms" % [
		int(total / 1000.0 * speed), speed, n * 1000.0 / total, total / n, frame_ms[int((n - 1) * 0.95)], frame_ms[int((n - 1) * 0.99)],
		frame_ms[-1], str(worst_at.round()), frame_ms.filter(func(x): return x > 33.3).size(), frame_ms.filter(func(x): return x > 50.0).size()]
	print("[AutoTest] ", line)
	results.append(line)
	await _wait(1.5)
	await _stream_sample(vp, "after-drive", world, 2.0)


## Counts what the world tree holds right now (nodes, colliders that the physics server sees, visible meshes).
func _world_census(world: World) -> Dictionary:
	var c := {"shapes": 0, "bodies": 0, "meshes": 0, "mmi": 0, "mm_instances": 0}
	var stack: Array = [world]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CollisionShape3D:
			var owner := n.get_parent() as CollisionObject3D
			# a body whose processing is disabled (DISABLE_MODE_REMOVE) is out of the physics space
			if not (n as CollisionShape3D).disabled and owner and (owner.can_process() or owner.disable_mode == CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE):
				c.shapes += 1
		elif n is CollisionObject3D:
			if (n as Node).can_process() or (n as CollisionObject3D).disable_mode == CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE:
				c.bodies += 1
		elif n is MultiMeshInstance3D:
			if (n as MultiMeshInstance3D).is_visible_in_tree():
				c.mmi += 1
				var mm := (n as MultiMeshInstance3D).multimesh
				c.mm_instances += mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		elif n is MeshInstance3D:
			if (n as MeshInstance3D).is_visible_in_tree():
				c.meshes += 1
		stack.append_array(n.get_children())
	return c


func _stream_sample(vp: RID, label: String, world: World, sec: float) -> void:
	var frame_ms: Array[float] = []
	var render_cpu := 0.0
	var phys := 0.0
	var draws := 0.0
	var prims := 0.0
	var objs := 0.0
	var began := Time.get_ticks_usec()
	var previous := began
	while previous - began < int(sec * 1000000.0):
		await RenderingServer.frame_post_draw
		if _hold.is_valid():
			_hold.call()
		var now := Time.get_ticks_usec()
		frame_ms.append((now - previous) / 1000.0)
		previous = now
		render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		objs += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	var n := float(frame_ms.size())
	frame_ms.sort()
	var c := _world_census(world)
	var rss := []
	OS.execute("ps", ["-o", "rss=", "-p", str(OS.get_process_id())], rss)
	var foot := _footprint_mib()
	var awake := 0
	for s in get_tree().get_nodes_in_group("soldiers"):
		if not (s as Soldier).is_dead() and not (s as Soldier)._sleeping:
			awake += 1
	var animals_active := 0
	for a in get_tree().get_nodes_in_group("animals"):
		if (a as Node).can_process() and not (a as Animal).is_dead():
			animals_active += 1
	var chunks := "-"
	var st = world.get("streamer")
	if st != null and st.enabled:
		chunks = st.stats_text()
	var line := "STREAM %-18s %5.1f fps | frame %5.2f avg / %5.2f p95 / %5.1f worst | render-CPU %4.2f | physics %4.2f ms | %4.0f draws, %4.0fk tris, %4.0f objects drawn | RAM %d MiB footprint, %d MiB RSS, %d MiB static, %d MiB video (%d tex, %d buf) | nodes %d, objects %d | colliders %d shapes / %d bodies, physics active %d, pairs %d | meshes %d, multimeshes %d (%dk inst) | soldiers awake %d, animals active %d | chunks %s" % [
		label, n * 1000.0 / ((previous - began) / 1000.0), (previous - began) / (n * 1000.0), frame_ms[int((n - 1) * 0.95)], frame_ms[-1],
		render_cpu / n, phys / n, draws / n, prims / n / 1000.0, objs / n, foot,
		int(String(rss[0]).strip_edges()) / 1024 if rss.size() > 0 else -1,
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		c.shapes, c.bodies, Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), c.meshes, c.mmi, c.mm_instances / 1000, awake, animals_active, chunks]
	print("[AutoTest] ", line)
	results.append(line)


## Textures referenced by the world's materials (and the player / soldiers): size each and total per folder.
func _texture_dump() -> void:
	var seen := {}
	var mats: Array = []
	var stack: Array = [get_tree().current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if not (n is GeometryInstance3D):
			continue
		var g := n as GeometryInstance3D
		mats.append(g.material_override)
		mats.append(g.material_overlay)
		var mesh: Mesh = null
		if n is MeshInstance3D:
			mesh = (n as MeshInstance3D).mesh
			for k in (n as MeshInstance3D).get_surface_override_material_count():
				mats.append((n as MeshInstance3D).get_surface_override_material(k))
		elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh:
			mesh = (n as MultiMeshInstance3D).multimesh.mesh
		if mesh:
			for k in mesh.get_surface_count():
				mats.append(mesh.surface_get_material(k))
	var texs := {}
	for m in mats:
		if m == null or seen.has(m):
			continue
		seen[m] = true
		var props: Array = []
		if m is ShaderMaterial and (m as ShaderMaterial).shader:
			for u in (m as ShaderMaterial).shader.get_shader_uniform_list():
				var v = (m as ShaderMaterial).get_shader_parameter(u.name)
				if v is Texture2D:
					texs[v] = true
		else:
			for pr in m.get_property_list():
				if String(pr.name).ends_with("_texture"):
					var v = m.get(pr.name)
					if v is Texture2D:
						texs[v] = true
		if m.next_pass:
			mats.append(m.next_pass)
	var rows: Array = []
	var total := 0
	for t: Texture2D in texs:
		var img := t.get_image()
		if img == null:
			continue
		var bytes := img.get_data_size()
		total += bytes
		rows.append([bytes, t.get_width(), t.get_height(), img.get_format(), t.resource_path if t.resource_path != "" else t.get_class()])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var per := {}
	for r in rows:
		var key: String = String(r[4]).get_base_dir().trim_prefix("res://")
		if key.contains("::"):
			key = key.get_slice("::", 0)
		per[key] = per.get(key, 0) + r[0]
	print("[TexDump] %d textures in world materials, %.1f MiB" % [rows.size(), total / 1048576.0])
	for i in mini(30, rows.size()):
		print("[TexDump] %6.1f MiB %4dx%-4d fmt %2d %s" % [rows[i][0] / 1048576.0, rows[i][1], rows[i][2], rows[i][3], rows[i][4]])
	var keys := per.keys()
	keys.sort_custom(func(a, b): return per[a] > per[b])
	for k in keys.slice(0, 20):
		print("[TexDump] folder %6.1f MiB  %s" % [per[k] / 1048576.0, k])


# ================================================================= world streaming: persistence / multiplayer

## `--autotest=stream-persist`: change the world (loot a crate, kill a soldier, fell a tree, mine a deposit), stream the
## monument and the chunks out and back in several times, and check nothing was reset or duplicated. A second
## "player" standing at the monument must keep it loaded while the local player is far away.
func _stream_persist(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	var mon := world.monument
	var st := world.streamer
	_check(st != null and st.enabled, "world streamer is running")
	p.stats.health = 100000.0
	world.wildlife.process_mode = Node.PROCESS_MODE_DISABLED
	var centre := Vector2(IslandMap.MONUMENT.x, IslandMap.MONUMENT.y)
	var vp := get_viewport().get_viewport_rid()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(vp, true)
	# --- at the monument
	_bench_place(p, map, centre + Vector2(-20.0, 1.5), -PI / 2.0, -0.05)
	await _wait(2.0)
	_check(mon.detail_state == MilitaryMonument.Detail.READY and mon._detail.visible and not mon.proxy.visible, "monument detail is loaded and drawn in the yard")
	var pieces := _detail_counts(mon)
	var see_through := MilitaryMonument.see_through.size()
	results.append("INFO  detail layer: %s pieces, %d see-through fence bodies" % [str(pieces), see_through])
	for s: Soldier in world.monument.soldiers:
		if s:
			s.debug_freeze = true
	# loot: take the first stack out of crate 0
	var crate: MilitaryCrate = mon.crates[0]
	var taken := ""
	for i in crate.inventory.size():
		if crate.inventory.get_slot(i) != null:
			taken = str(crate.inventory.get_slot(i))
			crate.inventory.take_from(i, 999)
			break
	_check(taken != "", "took a stack out of a monument crate (%s)" % taken)
	# kill the patrolling soldier
	var victim: Soldier = mon.soldiers[2]
	victim.take_damage(1000.0, p.global_position, victim.global_position + Vector3.UP)
	await _wait(1.0)
	_check(victim.is_dead(), "a soldier was killed")
	# fell the tree nearest to the monument and mine the nearest deposit
	var tree: TreeResourceNode = null
	for t in world.resources.trees:
		if t.alive and (tree == null or _flat_to(t.world_position(), centre) < _flat_to(tree.world_position(), centre)):
			tree = t
	tree.hit(10000.0, tree.world_position() + Vector3.UP, Vector3.UP, tree.world_position() + Vector3(2, 1.6, 0))
	var dep: RockResourceNode = null
	for d in world.resources.deposits:
		if d.alive and (dep == null or _flat_to(d.world_position(), centre) < _flat_to(dep.world_position(), centre)):
			dep = d
	dep.hit(10000.0, dep.world_position() + Vector3.UP, Vector3.UP, dep.world_position() + Vector3(2, 1.6, 0))
	# the stone drops at once; the logs only once the tree has fallen and settled
	await _wait_for(func(): return get_tree().get_nodes_in_group("pickups").filter(func(pk): return pk.item_id == &"wood").size() >= 3, 12.0)
	await _wait(3.0)
	var before := _world_snapshot(world)
	results.append("INFO  snapshot: %s" % _snapshot_summary(before))
	var tex_near := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0
	var buf_near := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0
	var foot_near := _footprint_mib()
	# --- far away: the farthest dry land from the monument
	var far := centre
	for gz in range(-240, 240, 8):
		for gx in range(-240, 240, 8):
			if map.height_at(gx, gz) > 2.5 and Vector2(gx, gz).distance_to(centre) > far.distance_to(centre):
				far = Vector2(gx, gz)
	results.append("INFO  farthest land from the monument: %s, %.0f m" % [str(far), far.distance_to(centre)])
	_bench_place(p, map, far, 0.0, -0.05)
	var unloaded := await _wait_for(func(): return mon.detail_state == MilitaryMonument.Detail.UNLOADED, 15.0)
	_check(unloaded, "monument detail unloads when everybody is far away")
	await _wait(1.0)
	var tex_far := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0
	var buf_far := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0
	await _wait(2.0)
	results.append("INFO  process footprint at the monument %d MiB, far away (detail unloaded) %d MiB" % [foot_near, _footprint_mib()])
	results.append("INFO  GPU texture memory at the monument %.1f MiB, far away %.1f MiB (%.1f MiB freed); buffers %.1f -> %.1f MiB" % [
		tex_near, tex_far, tex_near - tex_far, buf_near, buf_far])
	_check(tex_far < tex_near - 20.0, "unloading the monument detail frees its textures (>20 MiB)")
	var mchunk: WorldStreamer.Chunk = st.chunk_at(mon.global_position)
	_check(not mchunk.colliders_on, "the monument chunk's colliders are off while nobody is near")
	_check(MilitaryMonument.see_through.is_empty(), "fence see-through list cleared with the detail layer")
	# --- multiplayer: another player stands in the yard while this one stays far away
	var ghost := CharacterBody3D.new()
	ghost.name = "RemotePlayerStandIn"
	ghost.add_to_group("players")
	get_tree().current_scene.add_child(ghost)
	ghost.global_position = Vector3(centre.x, map.height_at(centre.x, centre.y) + 0.1, centre.y)
	var loaded := await _wait_for(func(): return mon.detail_state == MilitaryMonument.Detail.READY, 10.0)
	_check(loaded, "a second player at the monument makes the server load its detail layer")
	await _wait(0.5)
	_check(mchunk.colliders_on, "the monument chunk's colliders are on for the second player")
	_check(not mon._detail.visible, "this peer's camera is far away: the detail layer is not drawn here")
	await _wait(8.0)
	_check(mon.detail_state == MilitaryMonument.Detail.READY, "the far player does not unload what the second player needs")
	ghost.free()
	unloaded = await _wait_for(func(): return mon.detail_state == MilitaryMonument.Detail.UNLOADED, 15.0)
	_check(unloaded, "detail unloads again once the second player has left")
	# --- drive back in, out and in again (25 m/s): streamed in ahead of the player, never synchronously
	var sync0 := mon.detail_sync_builds
	var path: Array[Vector2] = [far, centre + Vector2(-35.0, 2.0), centre + Vector2(-20.0, 1.5)]
	await _stream_drive(p, map, vp, world, path, 25.0)
	_check(mon.detail_state == MilitaryMonument.Detail.READY and mon._detail.visible, "detail streamed back in on the way to the monument")
	_check(mon.detail_sync_builds == sync0, "no synchronous (hitching) detail build was needed at 25 m/s")
	for k in 2:
		await _stream_drive(p, map, vp, world, [centre + Vector2(-20.0, 1.5), far] as Array[Vector2], 40.0)
		await _wait_for(func(): return mon.detail_state == MilitaryMonument.Detail.UNLOADED, 10.0)
		await _stream_drive(p, map, vp, world, [far, centre + Vector2(-20.0, 1.5)] as Array[Vector2], 40.0)
	await _wait(1.5)
	results.append("INFO  monument detail loads %d, unloads %d, synchronous builds %d" % [mon.detail_loads, mon.detail_unloads, mon.detail_sync_builds])
	_check(mon.detail_unloads >= 4 and mon.detail_loads >= 4, "monument streamed out and in repeatedly")
	# --- everything as it was, nothing doubled
	var after := _world_snapshot(world)
	for key in before:
		_check(str(before[key]) == str(after[key]), "unchanged after streaming: %s" % key)
		if str(before[key]) != str(after[key]):
			results.append("INFO    before %s" % str(before[key]).left(300))
			results.append("INFO    after  %s" % str(after[key]).left(300))
	_check(_detail_counts(mon) == pieces, "detail layer rebuilt with the same pieces (no duplicates)")
	_check(MilitaryMonument.see_through.size() == see_through, "fence see-through bodies rebuilt once (%d)" % MilitaryMonument.see_through.size())
	_check(mon.get_children().filter(func(c): return String(c.name).begins_with("Detail")).size() == 1, "exactly one detail layer under the monument")
	# collision of the streamed-in buildings: a ray down onto the hangar roof hits the hangar, not the terrain
	var hangar := Vector3(centre.x - 13.0, 40.0, centre.y - 14.2)
	var hit := p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(hangar, hangar + Vector3.DOWN * 60.0))
	_check(not hit.is_empty() and hit.position.y > map.monument_height + 2.0, "streamed-in hangar has collision (ray hits its roof at y %.1f)" % (hit.position.y if hit else -1.0))
	_bench_place(p, map, centre + Vector2(-20.0, 1.5), -PI / 2.0, -0.05)
	await _wait(1.0)
	_check(p.is_on_floor(), "player stands in the yard after the detail reloaded")
	await _shot("stream_monument_reloaded")
	# FarProxy look: just outside and just inside the swap distance, facing the monument
	for d in [MilitaryMonument.SWAP_OUT + 15.0, MilitaryMonument.SWAP_IN - 15.0]:
		var at := centre + Vector2(-d, 6.0)
		_bench_place(p, map, at, -PI / 2.0, 0.0)
		await _wait(1.5)
		_check(mon.proxy.visible == (d > MilitaryMonument.SWAP_OUT), "%s drawn at %.0f m" % ["FarProxy" if d > MilitaryMonument.SWAP_OUT else "detail", d])
		await _shot("stream_monument_%dm" % int(d))


func _wait_for(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await _wait(0.1)
		t += 0.1
	return cond.call()


func _flat_to(p: Vector3, c: Vector2) -> float:
	return Vector2(p.x, p.z).distance_to(c)


func _detail_counts(mon: MilitaryMonument) -> Array:
	if mon._detail == null:
		return []
	return ["Structures", "Perimeter", "Props"].map(func(g): return mon._detail.get_node(g).get_child_count())


## Everything that must survive streaming: crate contents, soldiers, trees, deposits, pickups, animals, group sizes.
func _world_snapshot(world: World) -> Dictionary:
	var crates := []
	for c in get_tree().get_nodes_in_group("loot"):
		crates.append([String(c.name), str((c as LootContainer).inventory.slots)])
	crates.sort()
	var soldiers := []
	for s in get_tree().get_nodes_in_group("soldiers"):
		var so := s as Soldier
		soldiers.append([String(so.name), so.state, so.health, so.global_position.snapped(Vector3.ONE * 0.05), str(so.inventory.slots) if so.is_dead() else ""])
	soldiers.sort()
	var trees_alive := world.resources.trees.filter(func(t): return t.alive).size()
	var felled := []
	for t in world.resources.trees:
		if not t.alive:
			felled.append(t.world_position().snapped(Vector3.ONE * 0.1))
	var pickups := []
	for pk in get_tree().get_nodes_in_group("pickups"):
		pickups.append([String((pk as ResourcePickup).item_id), (pk as ResourcePickup).amount])
	pickups.sort()
	var animals := []
	for a in get_tree().get_nodes_in_group("animals"):
		animals.append([String(a.name), (a as Animal).health, (a as Animal).is_dead()])
	animals.sort()
	return {
		"crates": crates, "soldiers": soldiers, "trees alive": trees_alive, "felled trees": felled,
		"deposits alive": world.resources.deposits.filter(func(d): return d.alive).size(),
		"deposit bodies": world.resources.get_node("StoneDeposits").get_child_count(),
		"pickups": pickups, "animals": animals,
		"group sizes": [get_tree().get_nodes_in_group("soldiers").size(), get_tree().get_nodes_in_group("military_crate").size(),
			get_tree().get_nodes_in_group("loot").size(), get_tree().get_nodes_in_group("animals").size()],
		"tree colliders": world.vegetation.find_children("*", "CollisionShape3D", true, false).filter(func(c): return not c.disabled).size(),
	}


func _snapshot_summary(s: Dictionary) -> String:
	return "%d crates, %d soldiers (%d dead), %d trees alive, %d deposits alive, %d pickups, %d animals" % [s.crates.size(), s.soldiers.size(),
		s.soldiers.filter(func(x): return x[1] == Soldier.State.DEAD).size(), s["trees alive"], s["deposits alive"], s.pickups.size(), s.animals.size()]


## `--autotest=stream-shots`: the same view of the monument at the swap distance with the detail layer and with FarProxy
## (popping check), and low views over far terrain where LOD 1/2 chunks meet (crack check).
func _stream_shots(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	var mon := world.monument
	world.streamer.enabled = false        # hold the layers exactly as set below
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for s: Soldier in mon.soldiers:
		if s:
			s.debug_freeze = true
	var centre := Vector3(IslandMap.MONUMENT.x, map.monument_height, IslandMap.MONUMENT.y)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 1500.0
	get_tree().current_scene.add_child(cam)
	cam.current = true
	# viewpoints 240 m out with a clear line of sight over the heightmap to the yard
	var dirs: Array = []
	for k in 36:
		var a := deg_to_rad(k * 10.0)
		var at := centre + Vector3(cos(a), 0, sin(a)) * 240.0
		at.y = maxf(map.height_at(at.x, at.z), 0.0) + 45.0
		var clear := true
		for i in range(1, 40):
			var q := at.lerp(centre + Vector3.UP * 3.0, i / 40.0)
			if map.height_at(q.x, q.z) > q.y - 1.0:
				clear = false
				break
		if clear and (dirs.is_empty() or absf(angle_difference(deg_to_rad(dirs[-1]), a)) > 0.7):
			dirs.append(k * 10.0)
	results.append("INFO  clear viewpoints at 240 m: %s" % str(dirs))
	for dir_deg in dirs.slice(0, 3):
		var dir := Vector3(cos(deg_to_rad(dir_deg)), 0, sin(deg_to_rad(dir_deg)))
		var at := centre + dir * 240.0
		at.y = maxf(map.height_at(at.x, at.z), 0.0) + 45.0
		cam.global_position = at
		cam.look_at(centre + Vector3.UP * 4.0)
		p.global_position = at + Vector3(0, -28.0, 0)
		for layer in ["detail", "proxy"]:
			mon._detail.visible = layer == "detail"
			mon.proxy.visible = layer == "proxy"
			await _wait(0.6)
			await _shot("swap_%d_%s" % [int(dir_deg), layer])
			await _stream_sample(get_viewport().get_viewport_rid(), "view%d-%s" % [int(dir_deg), layer], world, 2.0)
	mon._detail.visible = true
	mon.proxy.visible = false
	# terrain: look across the island from low down on the west hills and from the beach, LOD 0 / 1 / 2 all in view
	var views := [[Vector2(-150, -40), Vector2(60, 40), 3.0], [map.wake_spot, Vector2(-100, -60), 2.0], [Vector2(0, 0), Vector2(-200, 150), 60.0]]
	for i in views.size():
		var v: Array = views[i]
		var a: Vector2 = v[0]
		var b: Vector2 = v[1]
		cam.global_position = Vector3(a.x, maxf(map.height_at(a.x, a.y), 0.0) + v[2], a.y)
		cam.look_at(Vector3(b.x, map.height_at(b.x, b.y), b.y))
		p.global_position = Vector3(a.x, map.height_at(a.x, a.y) + 0.1, a.y)
		await _wait(0.8)
		await _shot("terrain_lod_%d" % i)
	cam.queue_free()


## macOS phys_footprint (what Activity Monitor shows as Memory; on Apple Silicon it includes GPU allocations).
func _footprint_mib() -> int:
	var out := []
	if OS.get_name() != "macOS" or OS.execute("footprint", ["-p", str(OS.get_process_id())], out) != 0 or out.is_empty():
		return -1
	var txt := String(out[0])
	var i := txt.find("Footprint:")
	if i < 0:
		return -1
	var parts := txt.substr(i + 10).strip_edges().split(" ")
	var v := float(parts[0])
	match parts[1]:
		"KB": return int(v / 1024.0)
		"MB": return int(v)
		"GB": return int(v * 1024.0)
	return -1


# ================================================================= death, backpack, beach respawn, sleeping bags
# Targeted: only the death / respawn feature. Uses its own save file (--save=user://saves/autotest_bags.json).

func _count_all(inv: Inventory) -> Dictionary:
	var c := {}
	for s in inv.slots:
		if s != null:
			c[s.id] = c.get(s.id, 0) + int(s.qty)
	return c


func _flat_spot_near(world: World, around: Vector3) -> Vector3:
	for r: float in [0.0, 6.0, 12.0, 18.0, 26.0, 34.0]:
		for k in 12:
			var d := Vector3(cos(k * TAU / 12.0), 0, sin(k * TAU / 12.0)) * r
			var p := around + d
			p.y = world.map.height_at(p.x, p.z)
			var ahead := p + Vector3(0, 0, -2.8)
			ahead.y = world.map.height_at(ahead.x, ahead.z)
			var xf := Transform3D(Basis.IDENTITY, ahead)
			if SleepingBag.check_spot(world, xf, world.get_world_3d().direct_space_state) == "" and p.y > 1.0:
				return p
	return around


func _death_respawn_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	var rs := world.respawn
	var map_ui: MapUI = get_tree().current_scene.get_node("UI").map_ui
	var inter := p.get_node("Interaction") as PlayerInteraction
	var inv := inter.inventory
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "death"))
	results.append("INFO  save file: %s" % rs.save_path)
	_check(rs.save_path.contains("autotest"), "test uses its own save file (never the player's world)")
	for id in rs.bags.keys():
		rs.server_remove_bag(id)
	await _frames(2)

	# ---- beach spawn points
	var pts := rs.beach.points
	results.append("INFO  beach spawn points: %d" % pts.size())
	_check(pts.size() >= 8, "a set of beach spawn points exists (%d)" % pts.size())
	var bad := 0
	var dirs := {}
	for xf in pts:
		var o := xf.origin
		var h := world.map.height_at(o.x, o.z)
		if h < 0.6 or h > 2.6 or world.map.monument_dist(o.x, o.z) < BeachSpawns.MONUMENT_CLEAR:
			bad += 1
		dirs[int((atan2(o.z, o.x) + PI) / (TAU / 4.0)) % 4] = true
	_check(bad == 0, "every beach point is on sand, out of the water and away from the monument")
	_check(dirs.size() == 4, "beach points spread round the island (%d of 4 quarters)" % dirs.size())

	# ---- craft a sleeping bag (existing crafting queue, 12 cloth)
	var crafting := p.get_node("Crafting") as CraftingQueue
	var recipe := crafting.recipe_for(&"sleeping_bag")
	_check(recipe != null and recipe.cost.get(&"cloth", 0) == 12, "sleeping bag recipe: 12 cloth")
	inv.add_item(&"cloth", 12)
	var cloth0 := inv.count(&"cloth")
	_check(crafting.enqueue(recipe, 1), "sleeping bag queued")
	var t := 0.0
	while inv.count(&"sleeping_bag") == 0 and t < 15.0:
		await _wait(0.25)
		t += 0.25
	_check(inv.count(&"sleeping_bag") == 1 and inv.count(&"cloth") == cloth0 - 12, "sleeping bag crafted from cloth")

	# ---- placement: preview, invalid spots, place
	var spot := _flat_spot_near(world, world.camp_transform().origin + Vector3(-14, 0, 6))
	p.global_transform = Transform3D(Basis.IDENTITY, spot + Vector3(0, 0.1, 0))
	p.velocity = Vector3.ZERO
	p.head.look(0, deg_to_rad(-38.0) - p.head.pitch)
	var bag_slot := -1
	for i in Inventory.HOTBAR_SIZE:
		var s = inv.get_slot(i)
		if s != null and s.id == &"sleeping_bag":
			bag_slot = i
	if bag_slot < 0:
		bag_slot = 5
		var from := -1
		for i in inv.size():
			var s = inv.get_slot(i)
			if s != null and s.id == &"sleeping_bag":
				from = i
		inv.move(from, bag_slot)
	inter.select_slot(bag_slot)
	await _wait(0.6)
	var pc := p.get_node("Placement") as PlacementController
	_check(pc.active_item() == &"sleeping_bag", "placement mode on with the bag selected")
	_check(pc.is_valid(), "preview is valid on flat open ground (%s)" % pc._reason)
	await _shot("death/01_bag_preview")
	await _tap(KEY_R)
	await _wait(0.2)
	_check(absf(pc._rot - PI / 4.0) < 0.01, "R rotates the preview 45 degrees")
	pc._rot = 0.0
	# blocked spots (checked by the same rule the server uses)
	var sea := Vector3(240, 0, 0)
	_check(SleepingBag.check_spot(world, Transform3D(Basis.IDENTITY, sea), world.get_world_3d().direct_space_state) != "",
		"water is refused")
	var mon := Vector3(IslandMap.MONUMENT.x, 0, IslandMap.MONUMENT.y)
	mon.y = world.map.height_at(mon.x, mon.z)
	_check(SleepingBag.check_spot(world, Transform3D(Basis.IDENTITY, mon), world.get_world_3d().direct_space_state) != "",
		"the military station is refused")
	var rock_e = null
	for e in world.props.placed:
		if e[1] > 1.5 and (e[0] as Vector3).distance_to(spot) < 120.0:
			rock_e = e
			break
	if rock_e != null:
		var rp: Vector3 = rock_e[0]
		p.global_position = rp + Vector3(0, 30, 0)        # pull the streamed colliders in around the rock
		await _wait(0.8)
		rp.y = world.map.height_at(rp.x, rp.z)
		var why := SleepingBag.check_spot(world, Transform3D(Basis.IDENTITY, rp), world.get_world_3d().direct_space_state)
		_check(why != "", "a rock is refused (%s)" % why)
		p.global_transform = Transform3D(Basis.IDENTITY, spot + Vector3(0, 0.1, 0))
		p.velocity = Vector3.ZERO
		await _wait(0.6)
	# place with LMB
	_click(true)
	await _frames(3)
	_click(false)
	await _wait(0.4)
	_check(rs.bags.size() == 1 and inv.count(&"sleeping_bag") == 0, "LMB places the bag (bags: %d)" % rs.bags.size())
	var bag: SleepingBag = rs.bags.values()[0] if rs.bags.size() > 0 else null
	if bag == null:
		return
	_check(bag.owner_key == Game.player_name, "the bag belongs to the player")
	_check(bag.get_node("Model") != null and bag.get_node("Model").find_children("*", "MeshInstance3D", true, false).size() > 0,
		"the bag shows the supplied model")
	var on_ground := absf(bag.global_position.y - world.map.height_at(bag.global_position.x, bag.global_position.z))
	_check(on_ground < 0.1, "the bag lies on the terrain (%.2f m)" % on_ground)
	var saved := FileAccess.get_file_as_string(rs.save_path)
	_check(saved.contains("\"owner\": \"%s\"" % Game.player_name), "the bag is written to the world save")
	var dup_xf := bag.global_transform
	_check(SleepingBag.check_spot(world, dup_xf, world.get_world_3d().direct_space_state) != "", "a second bag on top is refused")
	await _third_person_shot(p, "death/02_bag_placed", 0.4)
	var bc := Camera3D.new()
	get_tree().current_scene.add_child(bc)
	bc.global_position = bag.global_position + bag.global_basis.x * 2.2 + Vector3(0, 1.6, 0) + bag.global_basis.z * 1.2
	bc.look_at(bag.global_position + Vector3(0, 0.1, 0))
	bc.fov = 55
	bc.current = true
	await _wait(0.3)
	await _shot("death/02b_bag_closeup")
	p.head.camera.current = true
	bc.queue_free()
	results.append("INFO  bag at %s" % bag.global_position)

	# ---- kit for the death: weapon + ammo + armour worn + tools
	inv.add_item(&"ak47", 1, {"ammo": 17})
	inv.add_item(&"rifle_ammo", 45)
	inv.add_item(&"bandage", 3)
	inv.add_item(&"leather_helmet", 1)
	inv.add_item(&"hide_vest", 1)
	for i in inv.size():
		var s = inv.get_slot(i)
		if s != null and (s.id == &"leather_helmet" or s.id == &"hide_vest") and not inv.is_equip_slot(i):
			inv.toggle_equip(i)
	await _wait(0.3)
	_check(inv.equipped().size() == 2, "helmet and vest worn before death")
	var before := _count_all(inv)
	results.append("INFO  carried before death: %s" % str(before))

	# ---- death by a wolf, 12 m from the bag
	var dspot := _flat_spot_near(world, bag.global_position + Vector3(12, 0, 4))
	p.global_transform = Transform3D(Basis(Vector3.UP, 0.6), dspot + Vector3(0, 0.05, 0))
	p.velocity = Vector3.ZERO
	await _wait(0.5)
	var death_pos := p.global_position
	p.stats.damage(500.0, p.global_position + Vector3.FORWARD, {"kind": "wolf", "name": "Wolf"})
	await _frames(2)
	_check(Game.state == Game.State.DEAD, "player is dead")
	_check(_count_all(inv).is_empty(), "the inventory (and worn armour) is empty after death")
	var packs := get_tree().get_nodes_in_group("death_backpack")
	_check(packs.size() == 1, "one backpack dropped (%d)" % packs.size())
	var pack: DeathBackpack = packs[0] if packs.size() > 0 else null
	if pack:
		_check(Vector2(pack.global_position.x - death_pos.x, pack.global_position.z - death_pos.z).length() < 0.2,
			"backpack at the exact death spot")
		_check(_count_all(pack.inventory) == before, "backpack holds every item carried and worn (no loss, no extras)")
	await _wait(0.7)
	await _shot("death/03_falling")
	await _wait(1.2)
	await _shot("death/04_on_ground")
	_check(rs.server_player_died(1, death_pos, 0.0, [{"id": &"ak47", "qty": 1}], {}) == 0,
		"a second death report for the same death is refused (no second drop)")
	_check(get_tree().get_nodes_in_group("death_backpack").size() == 1, "still exactly one backpack")
	_check(not map_ui.visible, "no screen covers the death fall")
	await _wait(PlayerController.DEATH_SEQUENCE - 1.9 + 0.3)
	_check(Game.state == Game.State.RESPAWN and map_ui.visible, "the map opens as the respawn screen after the fall")
	_check(map_ui._cause_label.text == "Killed by a wolf", "cause shown: '%s'" % map_ui._cause_label.text)
	_check(map_ui.respawn_info.get("bags", []).size() == 1, "the player's bag is offered on the map")
	_check(map_ui._choice_buttons.has(0) and map_ui._choice_buttons.size() == 2, "choices: random beach + the bag")
	await _shot("death/05_respawn_map")

	# ---- respawn at the bag (click it on the map)
	var bp := bag.global_position
	var bag_view := map_ui.world_to_view(Vector2(bp.x, bp.z))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = bag_view
	map_ui._on_view_input(click)
	click = click.duplicate()
	click.pressed = false
	map_ui._on_view_input(click)
	_check(map_ui.respawn_choice == bag.bag_id, "clicking the bag on the map selects it")
	await _shot("death/06_bag_selected")
	var did := p.death_id
	map_ui.confirm_respawn()
	await _wait(0.3)
	_check(Game.state == Game.State.PLAYING and not p.stats.dead, "respawned")
	var d_bag := Vector2(p.global_position.x - bp.x, p.global_position.z - bp.z).length()
	_check(d_bag < 2.2 and d_bag > 0.7, "woke up beside the sleeping bag (%.2f m)" % d_bag)
	_check(p.global_position.y > world.map.height_at(p.global_position.x, p.global_position.z) - 0.05, "standing on the ground")
	_check(_count_all(inv).keys().size() == PlayerController.RESPAWN_KIT.size() and inv.count(&"ak47") == 0,
		"fresh castaway kit, old inventory not given back")
	var pos_after := p.global_position
	rs.request_respawn(did, 0)
	await _frames(3)
	_check(p.global_position.distance_to(pos_after) < 0.01, "the same death cannot be used to respawn twice")
	await _wait(0.6)
	await _third_person_shot(p, "death/07_woke_at_bag", 0.3)

	# ---- loot the backpack back (it stayed after the respawn)
	_check(is_instance_valid(pack), "backpack still there after respawning")
	if is_instance_valid(pack):
		_stand_near(p, pack.global_position, 1.6)
		_aim_at(p, pack.global_position + Vector3(0, 0.1, 0))
		await _wait(0.4)
		_check(inter.target_interactable == pack, "aiming at the backpack (prompt: %s)" %
			(inter.target_interactable.interact_prompt() if inter.target_interactable else "none"))
		await _shot("death/08_backpack")
		await _tap(KEY_E)
		await _wait(0.3)
		_check(Game.state == Game.State.INVENTORY and Game.container == pack, "E opens the backpack in the loot screen")
		await _shot("death/09_backpack_open")
		var ui: InventoryUI = get_tree().current_scene.get_node("UI").inventory_ui
		ui.take_all()
		await _wait(0.2)
		ui.take_all()
		await _wait(0.2)
		var after := _count_all(inv)
		var ok := true
		for id in before:
			if after.get(id, 0) < before[id]:
				ok = false
		_check(ok, "every item came back from the backpack")
		_check(after.get(&"ak47", 0) == 1 and after.get(&"rifle_ammo", 0) == before[&"rifle_ammo"], "no duplication (1 AK, %d ammo)" % after.get(&"rifle_ammo", 0))
		_check(pack.is_empty(), "backpack empty")
		Game.set_state(Game.State.PLAYING)
		await _frames(4)
		_check(not is_instance_valid(pack) or pack.is_queued_for_deletion(), "the empty backpack disappears")

	# ---- beach respawns (fall death, unknown cause), never the same spot twice in a row
	rs.server_remove_bag(bag.bag_id)
	await _frames(2)
	_check(rs.bags.is_empty() and not FileAccess.get_file_as_string(rs.save_path).contains("\"owner\""), "picked-up bag removed and unsaved")
	var beach_hits: Array[Vector3] = []
	for k in 3:
		if k == 0:
			# a real fall: 30 m above flat ground
			var fp := _flat_spot_near(world, world.camp_transform().origin + Vector3(10, 0, -10))
			p.global_transform = Transform3D(Basis.IDENTITY, fp + Vector3(0, 30.0, 0))
			p.velocity = Vector3.ZERO
			var tt := 0.0
			while Game.state == Game.State.PLAYING and tt < 5.0:
				await _frames(1)
				tt += get_process_delta_time()
			_check(p.stats.dead and p.stats.death_cause.get("kind", "") == "fall", "a 30 m fall kills (fall damage)")
		else:
			p.stats.damage(999.0, p.global_position)
		await _wait(PlayerController.DEATH_SEQUENCE + 0.3)
		_check(Game.state == Game.State.RESPAWN, "respawn map %d open" % (k + 1))
		var want := "Died from a fall" if k == 0 else "Cause of death unknown"
		_check(map_ui._cause_label.text == want, "cause: '%s'" % map_ui._cause_label.text)
		_check(map_ui.respawn_info.get("bags", []).is_empty() and map_ui._choice_buttons.size() == 1, "removed bag not offered")
		if k == 1:
			# a stale bag id is refused by the server, the map stays open with a message
			var stale_death := p.death_id
			rs.request_respawn(stale_death, bag.bag_id if is_instance_valid(bag) else 99)
			await _frames(3)
			_check(Game.state == Game.State.RESPAWN and map_ui._error_label.text != "", "a missing bag is refused (%s)" % map_ui._error_label.text)
		if k == 0:
			await _shot("death/10_respawn_map_fall")
		map_ui.confirm_respawn()
		await _wait(0.4)
		_check(Game.state == Game.State.PLAYING, "beach respawn %d" % (k + 1))
		var here := p.global_position
		var near := 1e9
		for xf in rs.beach.points:
			near = minf(near, xf.origin.distance_to(here))
		_check(near < 0.5, "on a beach spawn point (%.2f m)" % near)
		_check(world.map.height_at(here.x, here.z) > 0.5, "out of the water (h %.2f)" % world.map.height_at(here.x, here.z))
		beach_hits.append(here)
		if k == 0:
			await _wait(0.8)
			await _third_person_shot(p, "death/11_beach_respawn", 0.3)
	_check(beach_hits[0].distance_to(beach_hits[1]) > 5.0 and beach_hits[1].distance_to(beach_hits[2]) > 5.0
		and beach_hits[0].distance_to(beach_hits[2]) > 5.0, "three different beaches")
	results.append("INFO  beaches: %s" % str(beach_hits))
	_check(get_tree().get_nodes_in_group("death_backpack").size() == 3, "each beach death left its own backpack (%d)" % get_tree().get_nodes_in_group("death_backpack").size())

	# ---- leave one bag in the save for the persistence run
	inv.add_item(&"sleeping_bag", 1)
	var xf := Transform3D(Basis(Vector3.UP, 0.4), _flat_spot_near(world, world.camp_transform().origin + Vector3(-14, 0, 6)) + Vector3(0, 0, -2.8))
	xf.origin.y = world.map.height_at(xf.origin.x, xf.origin.z)
	rs.request_place(xf)
	await _frames(2)
	_check(rs.bags.size() == 1, "bag placed for the persistence run")
	results.append("INFO  persisted bag at %s" % xf.origin)


## Second run with the same save file: the bag placed by death-respawn is back, still a respawn point.
func _bag_persist_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	var rs := world.respawn
	_check(rs.bags.size() == 1, "the saved bag is loaded with the world (%d)" % rs.bags.size())
	if rs.bags.is_empty():
		return
	var bag: SleepingBag = rs.bags.values()[0]
	_check(bag.owner_key == Game.player_name, "ownership kept across restarts")
	results.append("INFO  loaded bag at %s" % bag.global_position)
	p.stats.damage(999.0, p.global_position)
	await _wait(PlayerController.DEATH_SEQUENCE + 0.3)
	var map_ui: MapUI = get_tree().current_scene.get_node("UI").map_ui
	_check(map_ui.respawn_info.get("bags", []).size() == 1, "the loaded bag is offered on the respawn map")
	map_ui._select_choice(bag.bag_id)
	map_ui.confirm_respawn()
	await _wait(0.3)
	var d := Vector2(p.global_position.x - bag.global_position.x, p.global_position.z - bag.global_position.z).length()
	_check(Game.state == Game.State.PLAYING and d < 2.2, "respawned at the loaded bag (%.2f m)" % d)
	rs.server_remove_bag(bag.bag_id)


## The military crates use the user's box model (no lid / effects), still loot normally and disappear when emptied.
func _mil_crate_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "death"))
	var crates := get_tree().get_nodes_in_group("military_crate")
	_check(crates.size() > 0, "military crates exist (%d)" % crates.size())
	var all_box := true
	for c: MilitaryCrate in crates:
		var m := c.get_node_or_null("Model")
		if m == null or m.find_child("MilitaryBox*", true, false) == null or c._lid != null:
			all_box = false
	_check(all_box, "every crate (all kinds) shows the supplied military box, no lid part")
	var crate: MilitaryCrate = null
	for c: MilitaryCrate in crates:
		if not c.is_empty():
			crate = c
			break
	if crate == null:
		return
	_stand_near(p, crate.global_position, 1.7)
	await _wait(0.6)
	_aim_at(p, crate.global_position + Vector3(0, 0.15, 0))
	await _wait(0.4)
	await _shot("death/20_mil_box")
	var inter := p.get_node("Interaction") as PlayerInteraction
	_check(inter.target_interactable == crate, "aiming at the box: %s" % (crate.interact_prompt()))
	var before := _count_all(inter.inventory)
	var inside := _count_all(crate.inventory)
	await _tap(KEY_E)
	await _wait(0.3)
	_check(Game.state == Game.State.INVENTORY and Game.container == crate, "E opens the loot screen")
	await _shot("death/21_mil_box_open")
	var ui: InventoryUI = get_tree().current_scene.get_node("UI").inventory_ui
	ui.take_all()
	await _wait(0.2)
	var after := _count_all(inter.inventory)
	var ok := true
	for id in inside:
		if after.get(id, 0) - before.get(id, 0) != inside[id]:
			ok = false
	_check(ok and crate.is_empty(), "all loot taken exactly once (%s)" % str(inside))
	_check(crate.visible, "box still there while the loot screen is open")
	Game.set_state(Game.State.PLAYING)
	await _frames(4)
	_check(not crate.visible and not crate.present, "the emptied box disappears")
	await _wait(0.2)
	_check(inter.target_interactable != crate, "a vanished box cannot be interacted with")
	await _shot("death/22_mil_box_gone")
	crate.refill()
	await _frames(3)
	_check(crate.visible and crate.present and not crate.is_empty(), "the box comes back when it refills")


# ================================================================= island-wide performance survey

## `--autotest=island-bench [--tag=before]`: the same spots over the WHOLE island every run (every land cell of a
## 64 m grid, plus the wake-up beach, the densest forest and the monument), camera at eye height looking toward the
## island centre, current graphics settings, soldiers and wildlife running normally (they are part of the cost).
## Each spot: settle 1.5 s, sample 2 s. One STREAM line per spot (frame time, draws, objects, memory, nodes,
## physics, NPCs) and a summary of the slowest spots, so before / after runs compare 1:1.
func _island_bench(p: PlayerController) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "the island benchmark requires a rendered window")
		return
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	var tag := "run"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.get_slice("=", 1)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	p.stats.health = 1.0e9
	p.stats.food = 100.0
	p.stats.water = 100.0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir + "island"))
	results.append("INFO  tag %s, look %s, quality %s, window %s" % [tag, Graphics.look, Graphics.quality, str(DisplayServer.window_get_size())])
	var spots: Array = [["beach", map.wake_spot]]
	var forest := Vector2.ZERO
	var best := -1.0
	for gz in range(-200, 200, 6):
		for gx in range(-200, 200, 6):
			if map.height_at(gx, gz) < 6.0 or map.near_monument(gx, gz, 30.0) or map.normal_at(gx, gz).y < 0.9:
				continue
			var f := map.forest_at(gx, gz)
			if f > best:
				best = f
				forest = Vector2(gx, gz)
	spots.append(["forest", forest])
	spots.append(["monument", IslandMap.MONUMENT + Vector2(-35.0, 2.0)])
	for j in 8:
		for i in 8:
			var c := Vector2(-IslandMap.HALF + (i + 0.5) * 64.0, -IslandMap.HALF + (j + 0.5) * 64.0)
			# nearest dry, walkable point in the cell
			var found := Vector2.INF
			for k in 25:
				var q := c + Vector2((k % 5 - 2) * 10.0, (k / 5 - 2) * 10.0)
				if map.height_at(q.x, q.y) > 2.0 and map.normal_at(q.x, q.y).y > 0.8 and map.is_inside(q.x, q.y, 10.0):
					if found == Vector2.INF or q.distance_to(c) < found.distance_to(c):
						found = q
			if found != Vector2.INF:
				spots.append([MapUI.grid_name(found), found])
	var fps_by := []
	for spot in spots:
		var at: Vector2 = spot[1]
		var to_c := -at.normalized() if at.length() > 1.0 else Vector2(0, -1)
		var yaw := atan2(-to_c.x, -to_c.y)
		_hold = func() -> void: _bench_place(p, map, at, yaw, -0.03)
		_hold.call()
		var t := 0.0
		while t < 1.5:
			await get_tree().process_frame
			_hold.call()
			t += get_process_delta_time()
		if spot[0] in ["beach", "forest", "monument"] or spot[0] in ["A4", "B2", "C6", "D2", "E3", "F2", "G4", "B5", "D7"]:
			await _shot("island/%s_%s" % [tag, spot[0]])
		var t0 := Time.get_ticks_usec()
		var f0 := Engine.get_frames_drawn()
		await _stream_sample(vp, "%s (%d,%d)" % [spot[0], roundi(at.x), roundi(at.y)], world, 2.0)
		var fps := (Engine.get_frames_drawn() - f0) / ((Time.get_ticks_usec() - t0) / 1e6)
		fps_by.append([fps, spot[0], at])
		_hold = Callable()
	fps_by.sort_custom(func(a, b): return a[0] < b[0])
	var total := 0.0
	for e in fps_by:
		total += e[0]
	results.append("SUMMARY %s: %d spots, mean %.1f fps, slowest: %s" % [tag, fps_by.size(), total / fps_by.size(),
		", ".join(fps_by.slice(0, 8).map(func(e): return "%s %.1f" % [e[1], e[0]]))])


## `--autotest=island-walk [--tag=X]`: really walks (sprint input, real physics, NPCs live) from the wake-up beach
## across the island to the far north side and back along the east, like a player travelling. Logs every second:
## fps, worst frame, physics steps actually run per second (below ~60 = the game runs in slow motion), metres
## covered, nodes, awake NPCs. Steers toward waypoints, jumps when stuck.
func _island_walk(p: PlayerController) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "the island walk requires a rendered window")
		return
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	var tag := "run"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.get_slice("=", 1)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	p.stats.health = 1.0e9
	var route: Array[Vector2] = [map.wake_spot, Vector2(20, 100), Vector2(-30, 30), Vector2(-40, -60), Vector2(10, -150),
		Vector2(90, -150), Vector2(160, -80), Vector2(170, 20), Vector2(100, 120), map.wake_spot]
	var wp := 1
	var sec_t0 := Time.get_ticks_usec()
	var f0 := Engine.get_frames_drawn()
	var ph0 := Engine.get_physics_frames()
	var worst := 0.0
	var prev := sec_t0
	var dist := 0.0
	var last_pos := p.global_position
	var stuck_t := 0.0
	var secs: Array = []
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var started := Time.get_ticks_msec()
	var limit := 240000
	var unstick := "--unstick" in OS.get_cmdline_user_args()
	var stuck_long := 0.0
	var strafe_t := 0.0
	var strafe_dir := 1
	for a in OS.get_cmdline_user_args():
		if a == "--prof-animals":
			Animal.profile = true
		if a.begins_with("--off="):
			var off := a.get_slice("=", 1).split(",")
			for g in ["animals", "soldiers"]:
				if g in off:
					for n in get_tree().get_nodes_in_group(g):
						n.process_mode = Node.PROCESS_MODE_DISABLED
			for path in off:
				var n := get_tree().current_scene.get_node_or_null(path)
				if n:
					n.process_mode = Node.PROCESS_MODE_DISABLED
					print("[AutoTest] disabled ", path)
		if a.begins_with("--secs="):
			limit = int(a.get_slice("=", 1)) * 1000
	while wp < route.size() and Time.get_ticks_msec() - started < limit:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - prev) / 1000.0)
		prev = now
		var target: Vector2 = route[wp]
		var here := Vector2(p.global_position.x, p.global_position.z)
		var to := target - here
		if to.length() < 6.0:
			wp += 1
			continue
		p.rotation.y = atan2(-to.x, -to.y)
		p.stats.stamina = 100.0
		var moved := Vector2(p.global_position.x - last_pos.x, p.global_position.z - last_pos.z).length()
		dist += moved
		last_pos = p.global_position
		stuck_t = stuck_t + get_process_delta_time() if moved < 0.01 else 0.0
		var probe_phase := -1
		if "--probe" in OS.get_cmdline_user_args() and secs.size() >= 50:
			probe_phase = ((secs.size() - 50) / 4) % 6
			var names := ["all on", "animals off", "soldiers off", "player physics off", "no jumping", "world chunks off"]
			probe_label = names[probe_phase]
			for a in get_tree().get_nodes_in_group("animals"):
				a.set_physics_process(probe_phase != 1)
			for s2 in get_tree().get_nodes_in_group("soldiers"):
				s2.set_physics_process(probe_phase != 2)
			p.set_physics_process(probe_phase != 3)
		if moved < 0.01:
			stuck_long += get_process_delta_time()
		elif strafe_t <= 0.0:
			stuck_long = 0.0
		if unstick and stuck_long > 2.5 and strafe_t <= 0.0:
			strafe_t = 1.6
			strafe_dir = -strafe_dir
			stuck_long = 0.0
		if strafe_t > 0.0:
			strafe_t -= get_process_delta_time()
			Input.action_press("move_right" if strafe_dir > 0 else "move_left")
			Input.action_release("move_forward")
			if strafe_t <= 0.0:
				Input.action_release("move_right")
				Input.action_release("move_left")
				Input.action_press("move_forward")
		if stuck_t > 0.4 and p.is_on_floor() and probe_phase != 4:
			p.velocity.y = p.jump_velocity
			stuck_t = 0.0
		if now - sec_t0 >= 1000000:
			var el := (now - sec_t0) / 1e6
			var awake := get_tree().get_nodes_in_group("soldiers").filter(func(s): return not s.is_dead() and not s._sleeping).size()
			var anim := get_tree().get_nodes_in_group("animals").filter(func(a): return a.can_process() and not a.is_dead()).size()
			var line := "WALK %s t=%3d s at %-4s (%4d,%4d) | %5.1f fps | worst %6.1f ms | physics %3d steps/s | %4.1f m/s | nodes %d | soldiers awake %d, animals active %d | phys %4.1f ms" % [
				tag, secs.size(), MapUI.grid_name(here), roundi(here.x), roundi(here.y), (Engine.get_frames_drawn() - f0) / el, worst,
				roundi((Engine.get_physics_frames() - ph0) / el), dist / el, Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				awake, anim, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0]
			line += " | proc %4.1f ms | objects %d | pairs %d active %d | %s" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
				Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), _near_npcs(p)]
			var vpr := get_viewport().get_viewport_rid()
			line += " | render-CPU %.1f ms, %d draws, %dk tris, %d objs | cam y %.2f above ground, pitch %.2f, hp %.0f" % [
				RenderingServer.viewport_get_measured_render_time_cpu(vpr) + RenderingServer.get_frame_setup_time_cpu(),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				p.head.camera.global_position.y - map.height_at(p.head.camera.global_position.x, p.head.camera.global_position.z),
				p.head.pitch, p.stats.health]
			if (Engine.get_frames_drawn() - f0) / el < 15.0 and not _slow_shot:
				_slow_shot = true
				await _shot("island/slow_view")
				await _third_person_shot(p, "island/slow_3p", 0.1)
			if Animal.profile:
				var keys := Animal.prof.keys()
				keys.sort_custom(func(x, y): return Animal.prof[x] > Animal.prof[y])
				var top := []
				for k in keys.slice(0, 3):
					top.append("%s %.1f ms" % [k, Animal.prof[k] / 1000.0])
				line += " | ANIMALS " + ", ".join(top)
				Animal.prof.clear()
			if probe_label != "":
				line += " | PROBE " + probe_label
			secs.append([(Engine.get_frames_drawn() - f0) / el, worst, (Engine.get_physics_frames() - ph0) / el, dist / el, MapUI.grid_name(here)])
			results.append(line)
			print("[AutoTest] ", line)
			sec_t0 = now
			f0 = Engine.get_frames_drawn()
			ph0 = Engine.get_physics_frames()
			worst = 0.0
			dist = 0.0
	Input.action_release("move_forward")
	Input.action_release("sprint")
	var n := float(secs.size())
	var fps := 0.0
	var slow := 0
	var hitch := 0
	var low: Array = []
	for e in secs:
		fps += e[0]
		if e[2] < 55.0:
			slow += 1
		if e[1] > 50.0:
			hitch += 1
		low.append(e)
	low.sort_custom(func(a, b): return a[0] < b[0])
	results.append("SUMMARY walk %s: %d s, reached waypoint %d/%d, mean %.1f fps, %d s with slow-motion physics (<55 steps/s), %d s with a >50 ms hitch, slowest seconds: %s" % [
		tag, secs.size(), wp, route.size() - 1, fps / maxf(n, 1.0), slow, hitch,
		", ".join(low.slice(0, 6).map(func(e): return "%s %.0f fps/%.0f ms/%.0f steps" % [e[4], e[0], e[1], e[2]]))])


## Diagnostic for the slow-down seen at (-36,-36) in island-walk: walk into the spot, keep pushing, and print
## what grows over time.
func _stuck_diag(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	p.stats.health = 1.0e9
	var start := Vector2(-34, -10)
	p.global_position = Vector3(start.x, map.height_at(start.x, start.y) + 0.2, start.y)
	var target := Vector2(-40, -60)
	Input.action_press("move_forward")
	var jumping := "--jump" in OS.get_cmdline_user_args()
	if jumping:
		Input.action_press("sprint")
	var stuck_t := 0.0
	var last := p.global_position
	var t0 := Time.get_ticks_msec()
	var f0 := Engine.get_frames_drawn()
	var shot := false
	while Time.get_ticks_msec() - t0 < 100000:
		await get_tree().process_frame
		var here := Vector2(p.global_position.x, p.global_position.z)
		var to := target - here
		p.rotation.y = atan2(-to.x, -to.y)
		if jumping:
			p.stats.stamina = 100.0
			var mv := p.global_position.distance_to(last)
			last = p.global_position
			stuck_t = stuck_t + get_process_delta_time() if mv < 0.01 else 0.0
			if stuck_t > 0.4 and p.is_on_floor():
				p.velocity.y = p.jump_velocity
				stuck_t = 0.0
		if Engine.get_frames_drawn() - f0 >= 1 and (Time.get_ticks_msec() - t0) % 5000 < 20:
			var near := []
			for a in get_tree().get_nodes_in_group("animals"):
				var d: float = (a as Node3D).global_position.distance_to(p.global_position)
				if d < 40.0:
					near.append("%s %.0fm st%d" % [a.species.id, d, a.state])
			for s in get_tree().get_nodes_in_group("soldiers"):
				var d2: float = (s as Node3D).global_position.distance_to(p.global_position)
				if not s._sleeping:
					near.append("soldier %.0fm st%d" % [d2, s.state])
			var line := "DIAG t=%2ds pos (%.1f,%.1f,%.1f) floor %s vel %.2f | fps %.0f | phys %.1f ms | objects %d, resources %d, nodes %d, orphans %d | phys3d active %d pairs %d islands %d | near: %s" % [
				(Time.get_ticks_msec() - t0) / 1000, p.global_position.x, p.global_position.y, p.global_position.z, p.is_on_floor(), p.velocity.length(),
				Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
				Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
				Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT), ", ".join(near)]
			print("[AutoTest] ", line)
			results.append(line)
			if not shot and Time.get_ticks_msec() - t0 > 20000:
				shot = true
				await _shot("stuck_diag")
				await _third_person_shot(p, "stuck_diag_3p", 0.1)
			await get_tree().create_timer(0.05).timeout
	Input.action_release("move_forward")


var _slow_shot := false
var probe_label := ""


func _near_npcs(p: PlayerController) -> String:
	var near := []
	for a in get_tree().get_nodes_in_group("animals"):
		var d: float = (a as Node3D).global_position.distance_to(p.global_position)
		if d < 60.0 and a.can_process():
			near.append("%s %.0fm st%d" % [a.species.id, d, a.state])
	for s in get_tree().get_nodes_in_group("soldiers"):
		if not s._sleeping and not s.is_dead():
			near.append("soldier %.0fm st%d" % [(s as Node3D).global_position.distance_to(p.global_position), s.state])
	return ", ".join(near)


## Lists what is solid around a spot (default the island-walk stuck spot) and how costly its shapes are.
func _collider_at(p: PlayerController) -> void:
	var world := get_tree().current_scene.get_node("World") as World
	var at := Vector2(-36, -35)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--at="):
			var v := a.get_slice("=", 1).split(",")
			at = Vector2(float(v[0]), float(v[1]))
	p.global_position = Vector3(at.x, world.map.height_at(at.x, at.y) + 30.0, at.y)
	for i in 30:
		await get_tree().physics_frame
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 4.0
	q.shape = sph
	q.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, world.map.height_at(at.x, at.y) + 1.0, at.y))
	q.collision_mask = 0xFFFFFFFF
	q.exclude = [p.get_rid()]
	for hit in p.get_world_3d().direct_space_state.intersect_shape(q, 64):
		var c: Object = hit.collider
		var desc := "%s (%s)" % [c.get_class(), (c as Node).get_path() if c is Node else ""]
		var owner_id: int = c.shape_find_owner(hit.shape) if c is CollisionObject3D else -1
		var shp: Shape3D = c.shape_owner_get_shape(owner_id, 0) if owner_id >= 0 else null
		var info := ""
		if shp is ConcavePolygonShape3D:
			info = "concave %d tris" % ((shp as ConcavePolygonShape3D).get_faces().size() / 3)
		elif shp is ConvexPolygonShape3D:
			info = "convex %d pts" % (shp as ConvexPolygonShape3D).points.size()
		elif shp is HeightMapShape3D:
			info = "heightmap %dx%d" % [(shp as HeightMapShape3D).map_width, (shp as HeightMapShape3D).map_depth]
		elif shp:
			info = shp.get_class()
		var line := "COLLIDER at %s: %s shape %d: %s, layer %d" % [at, desc, hit.shape, info, c.collision_layer if c is CollisionObject3D else -1]
		print("[AutoTest] ", line)
		results.append(line)


## Targeted test of the Rust-Legacy gathering rules: rock-only start, per-hit yield straight into the inventory with
## one small notice per hit, rock vs hatchet / pickaxe totals, nothing dropped, depleted nodes can't be hit again,
## cloth bushes (+10 Cloth, picked state, regrowth). Run: --autotest=gather
func _gather_test(p: PlayerController) -> void:
	var scene := get_tree().current_scene
	var world := scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var inv := inter.inventory
	for s in get_tree().get_nodes_in_group("soldiers"):
		s.debug_freeze = true
	for a in get_tree().get_nodes_in_group("animals"):
		a.queue_free()
	p.stats.health = 1.0e6

	# ---------------- start kit
	var ids := []
	for i in inv.size():
		var sl = inv.get_slot(i)
		if sl != null:
			ids.append([i, sl.id, sl.qty])
	_check(ids.size() == 1 and ids[0][1] == &"rock" and ids[0][2] == 1 and ids[0][0] == 0,
		"new player starts with only one rock in slot 1 (%s)" % [ids])
	_check(inter.body.held_item() == &"rock", "the rock is in the hands")
	_check(PlayerController.RESPAWN_KIT == [[&"rock", 1]], "respawn kit is the same single rock")

	# notices: count HARVEST toasts
	var notes := []
	var on_note := func(text: String, _icon: Texture2D, kind: int) -> void:
		if kind == Game.Note.HARVEST:
			notes.append(text)
	Game.notify.connect(on_note)

	# ---------------- tree with the rock
	var used := {}
	var tree := _nearest_tree(world, p.global_position, used)
	used[tree] = true
	var got := await _harvest(p, inter, tree.rec.pos, tree.rec.pos + Vector3(0, 1.3, 0), tree, &"wood", "rock_tree")
	var rock_wood: int = inv.count(&"wood")
	_check(rock_wood >= 50 and rock_wood <= 60 and rock_wood == tree.total_for(&"rock"),
		"rock fells a tree for %d wood (rule 50-60, node total %d)" % [rock_wood, tree.total_for(&"rock")])
	_check(got.size() >= 4, "wood came in %d hits: %s" % [got.size(), got])
	_check(got.all(func(n): return n > 0 and n < 25), "each hit gives a small amount (%s)" % [got])
	var distinct := {}
	for n in got:
		distinct[n] = true
	_check(distinct.size() >= 2, "per-hit amounts vary (%s)" % [got])
	_check(notes.size() == got.size() and notes.all(func(t): return t.ends_with(" Wood")),
		"one '+N Wood' notice per hit, not merged (%d notices for %d hits: %s)" % [notes.size(), got.size(), notes])
	await _wait(3.0)
	_check(_pickups_of(&"wood", tree.rec.pos, 25.0).is_empty(), "no wood pieces dropped on the ground")
	# depleted: the felled tree can't be hit again
	var before := inv.count(&"wood")
	_aim_at(p, tree.rec.pos + Vector3(0, 0.6, 0))
	_click(true); await _wait(1.0); _click(false)
	await _wait(0.4)
	_check(inv.count(&"wood") == before and not tree.alive, "a felled tree gives nothing more")

	# ---------------- stone with the rock
	var dep := _nearest_deposit(world, p.global_position, used)
	used[dep] = true
	var c := dep.world_position() + Vector3(0, 0.35, 0)
	notes.clear()
	got = await _harvest(p, inter, dep.world_position(), c, dep, &"stone", "rock_stone")
	var rock_stone: int = inv.count(&"stone")
	_check(rock_stone >= 30 and rock_stone <= 40 and rock_stone == dep.total_for(&"rock"),
		"rock breaks a deposit for %d stone (rule 30-40)" % rock_stone)
	_check(notes.size() == got.size(), "one notice per stone hit (%s)" % [notes])
	await _wait(1.5)
	_check(_pickups_of(&"stone", dep.world_position(), 8.0).is_empty(), "no loose stones dropped")
	_check(not is_instance_valid(dep.body) or dep.body.is_queued_for_deletion() or not dep.alive, "the deposit is gone")

	# ---------------- crafted tools do better
	inv.add_item(&"stone_hatchet", 1)
	inv.add_item(&"stone_pickaxe", 1)
	var tree2 := _nearest_tree(world, p.global_position, used)
	used[tree2] = true
	await _tap(KEY_2)
	await _wait(0.7)
	var w0 := inv.count(&"wood")
	got = await _harvest(p, inter, tree2.rec.pos, tree2.rec.pos + Vector3(0, 1.3, 0), tree2, &"wood", "hatchet_tree")
	var hatchet_wood := inv.count(&"wood") - w0
	_check(hatchet_wood >= 70 and hatchet_wood <= 80, "hatchet fells a tree for %d wood (rule 70-80)" % hatchet_wood)
	_check(hatchet_wood > rock_wood and got.size() < 99, "hatchet beats the rock (%d vs %d wood)" % [hatchet_wood, rock_wood])
	var dep2 := _nearest_deposit(world, p.global_position, used)
	await _tap(KEY_3)
	await _wait(0.7)
	var s0 := inv.count(&"stone")
	got = await _harvest(p, inter, dep2.world_position(), dep2.world_position() + Vector3(0, 0.35, 0), dep2, &"stone", "pickaxe_stone")
	var pick_stone := inv.count(&"stone") - s0
	_check(pick_stone >= 45 and pick_stone <= 50 and pick_stone > rock_stone, "pickaxe breaks a deposit for %d stone (rule ~45-50, rock %d)" % [pick_stone, rock_stone])

	# ---------------- cloth bush
	var bushes := get_tree().get_nodes_in_group("cloth_bushes")
	_check(bushes.size() >= 40, "cloth bushes placed round the island (%d)" % bushes.size())
	var bush: ClothBush = null
	var bd := 1e9
	for b in bushes:
		var d: float = (b as Node3D).global_position.distance_to(p.global_position)
		if d < bd:
			bd = d; bush = b
	await _stand_near(p, bush.global_position, 1.6)
	_aim_at(p, bush.global_position + Vector3(0, 0.35, 0))
	await _frames(4)
	await _shot("gather/cloth_bush_ready")
	_check(inter.target_interactable == bush, "aiming at a cloth bush shows its prompt (%s)" % bush.interact_prompt())
	notes.clear()
	var cl0 := inv.count(&"cloth")
	await _tap(KEY_E)
	await _wait(0.4)
	_check(inv.count(&"cloth") - cl0 == 10, "E gathers 10 cloth into the inventory (%d)" % (inv.count(&"cloth") - cl0))
	_check(notes == ["+10 Cloth"], "'+10 Cloth' notice (%s)" % [notes])
	_check(not bush.ready_to_pick and not bush._cotton.any(func(m): return m.visible), "picked bush shows no cotton")
	await _shot("gather/cloth_bush_picked")
	await _third_person_shot(p, "gather/cloth_bush_picked_3p", 0.3)
	await _tap(KEY_E)
	await _wait(0.3)
	_check(inv.count(&"cloth") - cl0 == 10, "a picked bush gives nothing more")
	bush.regrow_left = 0.05
	await _wait(0.4)
	_check(bush.ready_to_pick and bush._cotton.all(func(m): return m.visible), "the bush regrows its cotton after its timer")
	Game.notify.disconnect(on_note)


func _nearest_tree(world: World, from: Vector3, used: Dictionary) -> TreeResourceNode:
	var best: TreeResourceNode = null
	var bd := 1e9
	for t in world.resources.trees:
		var d := Vector2(t.rec.pos.x - from.x, t.rec.pos.z - from.z).length()
		if t.alive and not used.has(t) and d < bd and d > 4.0 and t.rec.is_pine:
			bd = d; best = t
	return best


func _nearest_deposit(world: World, from: Vector3, used: Dictionary) -> RockResourceNode:
	var best: RockResourceNode = null
	var bd := 1e9
	for d in world.resources.deposits:
		var dd := d.world_position().distance_to(from)
		if d.alive and not used.has(d) and dd < bd:
			bd = dd; best = d
	return best


## Walk up to a resource node, hold the attack button until it is depleted; returns the per-hit inventory gains.
func _harvest(p: PlayerController, inter: PlayerInteraction, base: Vector3, aim: Vector3, node: ResourceNode, item: StringName, tag: String) -> Array:
	await _stand_near(p, base, 1.6 if node is TreeResourceNode else 2.0)
	_aim_at(p, aim)
	await _frames(4)
	var gains := []
	var last := inter.inventory.count(item)
	var t := 0.0
	var shot := false
	_click(true)
	while node.alive and t < 30.0:
		await _wait(0.05)
		t += 0.05
		var n := inter.inventory.count(item)
		if n != last:
			gains.append(n - last)
			last = n
			if gains.size() == 2 and not shot:
				shot = true
				await _shot("gather/%s_hit" % tag)
	_click(false)
	await _wait(0.3)
	var n2 := inter.inventory.count(item)
	if n2 != last:
		gains.append(n2 - last)
	print("[AutoTest] %s: %d hits, gains %s, %.1f s" % [tag, gains.size(), gains, t])
	return gains


# ================================================================= exclusion zone, radiation, hazmat suit
#   godot --path . -- --skip-intro --autotest=exclusion        (placement, loot, radiation, protection, HUD)
#   godot --path . -- --skip-intro --autotest=hazmat           (suit pieces on the rig, poses, first person)
#   godot --path . -- --skip-intro --autotest=exclusion-bench  (frame time at / around the zone, road drive)

func _zone_world(lx: float, lz: float, y_off := 0.1) -> Vector3:
	var world := get_tree().current_scene.get_node("World") as World
	var x := IslandMap.ZONE.x + lx
	var z := IslandMap.ZONE.y + lz
	return Vector3(x, world.map.height_at(x, z) + y_off, z)


func _find_hud() -> HUD:
	var stack: Array[Node] = [get_tree().current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is HUD:
			return n
		stack.append_array(n.get_children())
	return null


func _wear(inter: PlayerInteraction, ids: Array) -> void:
	for id in ids:
		var have := false
		for i in range(Inventory.EQUIP_START, inter.inventory.slots.size()):
			var sl = inter.inventory.slots[i]
			if sl and sl.id == id:
				have = true
		if have:
			continue
		inter.inventory.add_item(id, 1)
		for i in inter.inventory.storage_size:
			var sl = inter.inventory.get_slot(i)
			if sl and sl.id == id:
				inter.inventory.toggle_equip(i)
				break


func _strip(inter: PlayerInteraction) -> void:
	for i in range(Inventory.EQUIP_START, inter.inventory.slots.size()):
		if inter.inventory.slots[i] != null:
			inter.inventory.slots[i] = null
	inter.inventory.changed.emit()


func _exclusion_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	var inter := p.get_node("Interaction") as PlayerInteraction
	var ez := world.exclusion
	var rad := world.radiation
	_strip(inter)
	# ---- placement / island
	_check(ez != null and rad != null, "the exclusion zone and the radiation system exist")
	_check(world.monument != null and world.monument.global_position == Vector3(IslandMap.MONUMENT.x, 0, IslandMap.MONUMENT.y),
		"the military monument is still where it was")
	var opp := Vector2(IslandMap.ZONE - Vector2.ZERO).normalized().dot(IslandMap.MONUMENT.normalized())
	_check(opp < -0.75, "the zone lies across the island from the military station (direction dot %.2f)" % opp)
	var flat := true
	for c in [Vector2(-20, -15), Vector2(20, -15), Vector2(-20, 15), Vector2(20, 15), Vector2.ZERO]:
		flat = flat and absf(map.height_at(IslandMap.ZONE.x + c.x, IslandMap.ZONE.y + c.y) - map.zone_height) < 0.05
	_check(flat, "the yard is levelled (%.2f m) and above the sea" % map.zone_height)
	var road_ok := true
	for q: Vector2 in IslandMap.ZONE_ROAD:
		road_ok = road_ok and map.road_at(q.x, q.y) > 0.5 and map.height_at(q.x, q.y) > 1.0
	_check(road_ok, "the road from the camp reaches the zone on dry land")
	var mid: Vector2 = IslandMap.ZONE_ROAD[4]
	_check(map.forest_at(-60, 20) >= 0.0 and map.keep_clear(mid.x, mid.y, 3.0) and map.keep_clear(IslandMap.ZONE.x, IslandMap.ZONE.y),
		"scatter keeps clear of the yard and the new road")
	_check(ez.crates.size() == 9 and get_tree().get_nodes_in_group("industrial_crate").size() == 9, "9 industrial crates / lockers placed")
	_check(ez.detail_state == MonumentSite.Detail.READY, "zone detail layer built")
	# every crate stands on something (ray down hits within 0.3 m)
	var grounded := 0
	var space := p.get_world_3d().direct_space_state
	for c: IndustrialCrate in ez.crates:
		var q := PhysicsRayQueryParameters3D.create(c.global_position + Vector3.UP * 0.3, c.global_position + Vector3.DOWN * 0.4)
		q.exclude = [c.get_rid()]
		if not space.intersect_ray(q).is_empty():
			grounded += 1
	_check(grounded == ez.crates.size(), "every crate rests on a floor / ground (%d/%d)" % [grounded, ez.crates.size()])

	# ---- loot: 3000 rolls per table, nothing military-grade
	var forbidden := [&"m4", &"ak47", &"rifle_ammo", &"kevlar_vest", &"military_helmet", &"military_jacket", &"camo_pants",
		&"combat_gloves", &"combat_boots", &"revolver", &"shotgun", &"large_medkit"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var seen := {}
	var bad := 0
	var locker_ok := true
	var gp := 0
	var suits := [0, 0]
	for kind in [IndustrialLoot.Kind.SUPPLY, IndustrialLoot.Kind.LOCKER]:
		for elite in [false, true]:
			for i in 3000:
				var r := IndustrialLoot.roll(kind, elite, rng)
				var pieces := 0
				for e in r:
					seen[e[0]] = true
					if e[0] in forbidden or Items.get_item(e[0]) == null:
						bad += 1
					if String(e[0]).begins_with("hazmat_"):
						pieces += 1
						if e[0] != &"hazmat_suit":
							bad += 1
					if e[0] == &"gunpowder" and kind == IndustrialLoot.Kind.SUPPLY and not elite:
						gp += 1
				if pieces > 1 or (kind == IndustrialLoot.Kind.SUPPLY and pieces > 0) or (kind == IndustrialLoot.Kind.LOCKER and elite and pieces != 1):
					locker_ok = false
				if kind == IndustrialLoot.Kind.LOCKER:
					suits[int(elite)] += pieces
	_check(bad == 0, "no guns, rifle ammo, military armour or unknown items in 12000 rolls")
	_check(locker_ok and absf(suits[0] / 3000.0 - IndustrialLoot.SUIT_CHANCE) < 0.04,
		"the complete hazmat suit: always in the elite locker, %.0f%% of the other lockers, never in supply crates" % (suits[0] / 30.0))
	_check(seen.has(&"gunpowder") and seen.has(&"metal") and seen.has(&"metal_pipe") and seen.has(&"gun_spring") and seen.has(&"weapon_parts"),
		"supply crates yield gunpowder, metal fragments, pipes, springs and (rarely) weapon parts")
	results.append("INFO  standard supply crate: gunpowder in %.0f%% of fills" % (gp / 30.0))
	var filled := 0
	for c: IndustrialCrate in ez.crates:
		if not c.is_empty():
			filled += 1
	_check(filled == ez.crates.size(), "the server filled every crate at start")
	var craft := p.get_node("Crafting") as CraftingQueue
	_check(craft.recipe_for(&"revolver") != null and craft.recipe_for(&"pistol_ammo") != null and craft.recipe_for(&"revolver").cost.has(&"gun_spring"),
		"zone materials craft into the revolver / ammunition (existing crafting)")
	_check(craft.recipe_for(&"m4") == null and craft.recipe_for(&"ak47") == null, "no recipe for the military rifles")

	# open a crate through the normal interaction
	var safe_crate: IndustrialCrate = ez.crates[4]
	await _stand_near(p, safe_crate.global_position, 1.4)
	_aim_at(p, safe_crate.global_position + Vector3.UP * 0.3)
	await _frames(5)
	await _tap(KEY_E)
	await _frames(3)
	_check(Game.container == safe_crate, "an industrial crate opens with E (normal loot UI)")
	await _shot("ez_crate_open")
	Game.set_state(Game.State.PLAYING)
	await _frames(3)

	# ---- radiation field
	var at := func(lx: float, lz: float) -> float: return rad.rate_at(Vector3(IslandMap.ZONE.x + lx, 0, IslandMap.ZONE.y + lz))
	_check(is_equal_approx(at.call(-11.0, -7.0), 5.0) and is_equal_approx(at.call(-3.0, 11.0), 5.0), "hall and waste basin are hot (5 rad/s)")
	_check(at.call(20.0, 4.0) == 0.0 and at.call(13.0, -10.0) == 0.0 and at.call(8.0, 15.0) == 0.0,
		"gate, decontamination block and container are free of radiation")
	_check(rad.rate_at(Vector3(IslandMap.MONUMENT.x, 0, IslandMap.MONUMENT.y)) == 0.0 and rad.rate_at(Vector3(IslandMap.SPAWN.x, 0, IslandMap.SPAWN.y)) == 0.0,
		"no radiation at the military station or the camp")
	var hit := 0
	var tot := 0
	for gx in range(-21, 22):
		for gz in range(-16, 17):
			tot += 1
			if at.call(gx, gz) > 0.0:
				hit += 1
	_check(hit < tot * 0.5, "radiation covers only part of the yard (%d%%)" % int(100.0 * hit / tot))

	# ---- dose model (pure server step; same code the live tick runs)
	var st := p.stats
	var sim := func(raw: float, prot: float, secs: float) -> void:
		for i in int(secs / Radiation.TICK):
			Radiation.step(st, raw, prot, Radiation.TICK)
	st.health = 100.0
	st.radiation = 0.0
	sim.call(5.0, 0.0, 5.0)
	_check(st.health == 100.0 and st.radiation > 20.0, "5 s unprotected in the hottest spot: exposure %.0f, no damage yet" % st.radiation)
	var t_dead := 5.0
	var worst_step := 0.0
	while st.health > 0.0 and t_dead < 600.0:
		var h0 := st.health
		Radiation.step(st, 5.0, 0.0, Radiation.TICK)
		worst_step = maxf(worst_step, h0 - st.health)
		t_dead += Radiation.TICK
	_check(t_dead > 60.0, "standing unprotected in the hottest spot takes %.0f s to kill (never instant)" % t_dead)
	_check(worst_step <= Radiation.MAX_DAMAGE * Radiation.TICK + 0.001, "radiation damage is gradual (max %.2f hp per tick)" % worst_step)
	_check(st.dead and RespawnSystem.describe_cause(st.death_cause) == "Died of radiation poisoning", "death cause reads 'Died of radiation poisoning'")
	st.revive(100.0)
	_check(st.radiation == 0.0, "respawn clears the exposure")
	# protection
	_wear(inter, [&"military_helmet", &"jacket", &"camo_pants"])
	var other := Radiation.protection(inter.inventory.equipped())
	_wear(inter, [&"hazmat_suit"])
	var full := Radiation.protection(inter.inventory.equipped())
	var worn := inter.inventory.equipped()
	_check(other == 0.0 and absf(full - 0.95) < 0.001, "protection: ordinary clothes 0%%, the one-piece hazmat suit %d%%" % int(full * 100))
	_check(worn.size() == 1 and worn[0] == &"hazmat_suit" and inter.inventory.count(&"jacket") == 1,
		"putting the suit on moves the other worn clothes to the backpack (worn: %s)" % str(worn))
	var hb := -1
	for i in inter.inventory.storage_size:
		var sl = inter.inventory.get_slot(i)
		if sl and sl.id == &"military_helmet":
			hb = i
	inter.inventory.toggle_equip(hb)
	_check(inter.inventory.equipped() == [&"military_helmet"] and inter.inventory.count(&"hazmat_suit") == 1,
		"putting anything else on takes the suit off first: never worn together (worn: %s)" % str(inter.inventory.equipped()))
	_strip(inter)
	_wear(inter, [&"hazmat_suit"])
	var partial := 0.0
	st.health = 100.0
	sim.call(5.0, full, 60.0)
	_check(st.radiation < Radiation.THRESHOLD and st.health == 100.0, "full suit: a minute in the hottest spot stays below the sickness threshold (%.0f)" % st.radiation)
	st.radiation = 0.0
	sim.call(5.0, partial, 30.0)
	var partial_dose := st.radiation
	_check(partial_dose > Radiation.THRESHOLD, "without the suit: 30 s in the hottest spot reaches %.0f" % partial_dose)
	sim.call(0.0, partial, 20.0)
	_check(st.radiation < partial_dose - 25.0, "exposure decays after leaving (%.0f -> %.0f in 20 s)" % [partial_dose, st.radiation])
	st.radiation = 0.0
	st.health = 100.0

	# ---- live: the server tick measures the real player position and the worn suit
	_strip(inter)
	p.global_position = _zone_world(-11.4, -6.0)
	p.velocity = Vector3.ZERO
	await _wait(2.0)
	_check(st.in_rad_zone and st.radiation > 3.0 and is_equal_approx(st.rad_rate, 5.0), "live: entering the hall starts exposure (%.1f, +%.1f/s)" % [st.radiation, st.rad_rate])
	var hud := _find_hud()
	_check(hud != null and hud._rad.visible, "the HUD shows the radiation indicator")
	await _shot("ez_hud_hall")
	st.rad_protection = 0.95                   # a client claiming protection it does not wear changes nothing
	var t0 := rad.ticks
	var waited := 0.0
	while rad.ticks < t0 + 2 and waited < 5.0:
		await _wait(0.1)
		waited += 0.1
	results.append("INFO  spoof check after %d server ticks (%.1f s)" % [rad.ticks - t0, waited])
	_check(is_equal_approx(st.rad_rate, 5.0) and st.rad_protection == 0.0, "protection comes from the server's view of the worn items, not from the client (rate %.2f, prot %.2f, pos %s)" % [st.rad_rate, st.rad_protection, str((p.global_position - Vector3(IslandMap.ZONE.x, 0, IslandMap.ZONE.y)).snapped(Vector3.ONE * 0.1))])
	_wear(inter, [&"hazmat_suit"])
	await _wait(0.6)
	_check(absf(st.rad_rate - 0.25) < 0.01, "live: the suit cuts the hall to +%.2f/s" % st.rad_rate)
	var idx := -1
	for i in range(Inventory.EQUIP_START, inter.inventory.slots.size()):
		var sl = inter.inventory.slots[i]
		if sl and sl.id == &"hazmat_suit":
			idx = i
	inter.inventory.toggle_equip(idx)
	await _wait(0.6)
	_check(is_equal_approx(st.rad_rate, 5.0), "live: taking the suit off removes all protection (+%.2f/s)" % st.rad_rate)
	_strip(inter)
	p.global_position = _zone_world(19.0, 4.0)
	st.radiation = 40.0
	await _wait(2.0)
	_check(not st.in_rad_zone and st.radiation < 40.0, "live: at the gate the dose falls (%.1f)" % st.radiation)
	await _shot("ez_hud_fading")
	st.radiation = 0.0

	# ---- screenshots: approach, yard, hall, basin, decon block, map
	var views := [["ez_approach", Vector2(52, 6), Vector2(-3, -3), 5.0], ["ez_yard_gate", Vector2(19, 4), Vector2(-8, -2), 1.7],
		["ez_hall_inside", Vector2(-4, -3.5), Vector2(-12, -9), 1.7], ["ez_basin", Vector2(4, 6), Vector2(-4, 12), 1.7],
		["ez_decon", Vector2(13, -2), Vector2(13, -10), 1.7], ["ez_stack", Vector2(-6, 14), Vector2(-17, 9), 1.7]]
	for v in views:
		var from := _zone_world(v[1].x, v[1].y, 0.1)
		p.global_position = from
		p.velocity = Vector3.ZERO
		await _wait(0.6)
		_aim_at(p, _zone_world(v[2].x, v[2].y, v[3]))
		await _wait(1.2)
		await _shot(v[0])
	st.radiation = 0.0
	p.global_position = _zone_world(19.0, 4.0)
	await _wait(0.5)
	Game.set_state(Game.State.MAP)
	await _wait(0.8)
	await _shot("ez_map")
	Game.set_state(Game.State.PLAYING)


func _hazmat_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var world := get_tree().current_scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var body := p.get_node("Body") as PlayerBody
	_strip(inter)
	var suit := [&"hazmat_suit"]
	var sd := Items.get_item(&"hazmat_suit")
	_check(sd != null and sd.icon != null and sd.full_body and Items.get_item(&"hazmat_hood") == null and Items.get_item(&"hazmat_jacket") == null,
		"ONE hazmat suit item (with icon); no separate hood / jacket / trousers / gloves / boots items")
	p.global_transform = world.camp_transform()
	p.head.look(0.0, -p.head.pitch)
	inter.select_slot(5)
	await _wait(0.5)
	_wear(inter, suit)
	await _wait(0.4)
	_check(inter.inventory.equipped() == [&"hazmat_suit"], "the suit is worn as one item")
	var suit_meshes := 0
	for mi: MeshInstance3D in body.shadow_skel.find_children("Outfit_hazmat*", "MeshInstance3D", true, false):
		if mi.visible:
			suit_meshes += 1
	_check(suit_meshes == 1, "and drawn as one mesh (%d hazmat meshes visible)" % suit_meshes)
	var ok := true
	for id in suit:
		var mi := body.shadow_skel.get_node_or_null(NodePath(Items.get_item(id).outfit_mesh)) as MeshInstance3D
		ok = ok and mi != null and mi.visible and mi.skin != null and mi.skeleton == NodePath("..")
	_check(ok, "the suit is skinned to the survivor's live skeleton")
	var arms := body.viewmodel.skel
	var fp := arms.get_node_or_null(NodePath(Outfit.HAZ_SUIT)) as MeshInstance3D
	_check(fp != null and fp.visible and ((fp.get_surface_override_material(0) as ShaderMaterial).get_shader_parameter("arm_only")),
		"first-person arms draw only the suit's sleeves and gloves")
	var regions := -1
	var hair_hidden := true
	for mi: MeshInstance3D in body.shadow_skel.find_children("*", "MeshInstance3D", true, false):
		if mi.get_meta("is_body", false):
			var m := mi.get_surface_override_material(0) as ShaderMaterial
			regions = m.get_shader_parameter("hide_regions")
		else:
			var nm := String(mi.name).to_lower()
			for h in Outfit.UNDER_HOOD:
				if nm.contains(h) and mi.visible:
					hair_hidden = false
	_check(regions == 7, "head, neck and hand skin are hidden under the suit's hood and gloves (hide_regions %d)" % regions)
	_check(hair_hidden, "hair, brows and eyes are hidden under the hood")
	var visor := false
	var hood := body.shadow_skel.get_node(NodePath(Outfit.HAZ_SUIT)) as MeshInstance3D
	for si in hood.mesh.get_surface_count():
		var m := hood.get_surface_override_material(si)
		if m is StandardMaterial3D and (m as StandardMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
			visor = true
	_check(visor, "the visor is transparent glass")
	# poses: idle / walk / run / crouch / jump / aim, front and back
	await _third_person_shot(p, "hz_idle")
	if "--hz-debug" in OS.get_cmdline_user_args():
		for mi: MeshInstance3D in body.shadow_skel.find_children("*", "MeshInstance3D", true, false):
			if not String(mi.name).begins_with("Outfit_hazmat"):
				mi.visible = false
		await _third_person_shot(p, "hz_idle_suit_only")
		Outfit.apply(body.shadow_root, inter.inventory.equipped())
	var back := func(nm: String) -> void:
		p.rotation.y += PI
		await _third_person_shot(p, nm)
		p.rotation.y -= PI
	await back.call("hz_idle_back")
	Input.action_press("move_forward")
	await _wait(0.7)
	await _third_person_shot(p, "hz_walk", 0.05)
	Input.action_press("sprint")
	await _wait(0.6)
	await _third_person_shot(p, "hz_run", 0.05)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await _wait(0.5)
	Input.action_press("crouch")
	await _wait(0.5)
	_check(p.is_crouching, "the suited survivor crouches")
	await _third_person_shot(p, "hz_crouch")
	await back.call("hz_crouch_back")
	Input.action_release("crouch")
	await _wait(0.5)
	Input.action_press("jump")
	await _wait(0.18)
	Input.action_release("jump")
	await _third_person_shot(p, "hz_jump", 0.05)
	await _wait(1.0)
	inter.inventory.add_item(&"revolver", 1, {"ammo": 6})
	for i in Inventory.HOTBAR_SIZE:
		var sl = inter.inventory.get_slot(i)
		if sl and sl.id == &"revolver":
			inter.select_slot(i)
	await _wait(0.8)
	Input.action_press("aim")
	await _wait(0.5)
	await _third_person_shot(p, "hz_aim")
	await back.call("hz_aim_back")
	await _shot("hz_fp_aim")
	Input.action_release("aim")
	await _wait(0.4)
	await _shot("hz_fp_revolver")
	inter.select_slot(5)
	await _wait(0.6)
	p.head.look(0.0, -0.6 - p.head.pitch)
	await _wait(0.4)
	await _shot("hz_fp_hands")
	# taking the suit off restores the bare survivor
	_strip(inter)
	await _wait(0.4)
	var off := true
	for id in suit:
		var mi := body.shadow_skel.get_node_or_null(NodePath(Items.get_item(id).outfit_mesh)) as MeshInstance3D
		off = off and (mi == null or not mi.visible)
	_check(off, "removing the suit hides it completely")
	_check(Radiation.protection(inter.inventory.equipped()) == 0.0, "and removes the protection")


## Hockey-style face mask (tools/blender/make_hockey_mask.py -> hockey_mask.glb): worn by both face items, rigid on
## the head bone, close shots from four sides, then on the move (walk, sprint, crouch, jump, aim) and first person.
## Run with:  godot --path . -- --skip-intro --autotest=hockey-mask --capture-dir=res://review/hockey_mask/game
func _hockey_mask_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var world := get_tree().current_scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var body := p.get_node("Body") as PlayerBody
	_strip(inter)
	for id in [&"military_helmet", &"leather_helmet"]:
		var it := Items.get_item(id)
		_check(it.outfit_mesh == Outfit.FACE_GUARD and it.equip_slot == ItemData.Slot.FACE and it.icon != null,
			"%s wears the hockey mask in the face slot with an icon" % id)
	_check(Outfit.FACE_GUARD in Outfit.PACKS[Outfit.HOCKEY_PACK] and not Outfit.FACE_GUARD in Outfit.PACKS[Outfit.ARMOR_PACK],
		"the face guard comes from hockey_mask.glb, not the old armour pack")
	p.global_transform = world.camp_transform()
	p.head.look(0.0, -p.head.pitch)
	inter.select_slot(5)
	await _wait(0.5)
	_wear(inter, [&"military_helmet"])
	await _wait(0.4)
	var skel := body.shadow_skel
	var mi := skel.get_node_or_null(NodePath(Outfit.FACE_GUARD)) as MeshInstance3D
	_check(mi != null and mi.visible and mi.skin != null and mi.skeleton == NodePath(".."), "the mask is skinned to the survivor's live skeleton")
	if mi == null:
		return
	var binds: Array[String] = []
	for b in mi.skin.get_bind_count():
		binds.append(String(mi.skin.get_bind_name(b)))
	var mats := mi.mesh.get_surface_count()
	_check(mats == 3, "shell, strap and hardware surfaces (%d)" % mats)
	var aabb := mi.get_aabb()
	_check(aabb.size.x < 0.25 and aabb.size.y < 0.32 and aabb.size.z < 0.28, "head-sized, not oversized (%s)" % aabb.size)
	var head_bone := skel.find_bone("head")
	# rigid on the skull: every vertex weight goes to the head bind, so no animation can bend or slide it
	var off_head := 0
	var weighted := 0
	for sf in mats:
		var arr := mi.mesh.surface_get_arrays(sf)
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		for k in bones.size():
			if wts[k] > 0.001:
				weighted += 1
				var bn := mi.skin.get_bind_name(bones[k])
				if bn == &"" and mi.skin.get_bind_bone(bones[k]) >= 0:
					bn = skel.get_bone_name(mi.skin.get_bind_bone(bones[k]))
				if String(bn) != "head":
					off_head += 1
	_check(weighted > 0 and off_head == 0, "all %d vertex weights are on the head bone (%d elsewhere)" % [weighted, off_head])
	var head_cam := func(nm: String, dir: Vector3, dist := 0.62) -> void:
		var c := Camera3D.new()
		p.add_child(c)        # rides with the player while it moves
		var hp := skel.global_transform * skel.get_bone_global_pose(head_bone)
		var centre := hp.origin + Vector3(0, 0.03, 0)
		var d := (p.global_basis * dir).normalized()
		c.global_position = centre + d * dist
		c.look_at(centre)
		c.fov = 30
		c.current = true
		Outfit.set_shadow(body.shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		var vm := p.head.camera.get_node("ViewModel") as Node3D
		vm.visible = false
		await _wait(0.5)
		await _shot(nm)
		Outfit.set_shadow(body.shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
		vm.visible = true
		p.head.camera.current = true
		c.queue_free()
		await _wait(0.15)
	await head_cam.call("hm_front", Vector3(0, 0.05, -1))
	await head_cam.call("hm_three_quarter", Vector3(0.75, 0.12, -1))
	await head_cam.call("hm_side", Vector3(1, 0.05, 0))
	await head_cam.call("hm_back", Vector3(0.3, 0.25, 1))
	Input.action_press("move_forward")
	await _wait(0.6)
	await _third_person_shot(p, "hm_walk", 0.3, true)
	Input.action_press("sprint")
	await _wait(0.5)
	await head_cam.call("hm_sprint_side", Vector3(1, 0.1, -0.3), 0.9)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	Input.action_press("crouch")
	await _wait(0.5)
	await head_cam.call("hm_crouch", Vector3(0.7, 0.2, -1), 0.9)
	Input.action_release("crouch")
	await _wait(0.4)
	Input.action_press("jump")
	await _frames(8)
	Input.action_release("jump")
	await _third_person_shot(p, "hm_jump", 0.1, true)
	await _wait(0.8)
	p.head.look(0.0, 0.7)
	await _wait(0.3)
	await head_cam.call("hm_look_down", Vector3(0.8, 0.1, -1), 0.8)
	p.head.look(0.0, -1.2)
	await _wait(0.3)
	await head_cam.call("hm_look_up", Vector3(0.8, 0.1, -1), 0.8)
	p.head.look(0.0, 0.5)
	inter.inventory.add_item(&"revolver", 1, {"ammo": 2})
	for i in inter.inventory.storage_size:
		var sl = inter.inventory.get_slot(i)
		if sl and sl.id == &"revolver" and i < Inventory.HOTBAR_SIZE:
			inter.select_slot(i)
	await _wait(0.6)
	Input.action_press("aim")
	await _wait(0.4)
	await _third_person_shot(p, "hm_aim", 0.3)
	Input.action_release("aim")
	await _wait(0.3)
	await _shot("hm_first_person")
	_check(not body.viewmodel.skel.has_node(NodePath(Outfit.FACE_GUARD)), "the mask is never drawn on the first-person arms / camera")


## The user's heavy jacket (replaces the old green jacket model, black) and the cheap craftable balaclava.
## Run with:  godot --path . -- --skip-intro --autotest=street-clothing --capture-dir=res://review/street_clothing/game
func _street_clothing_test(p: PlayerController) -> void:
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var world := get_tree().current_scene.get_node("World") as World
	var inter := p.get_node("Interaction") as PlayerInteraction
	var body := p.get_node("Body") as PlayerBody
	_strip(inter)
	var jk := Items.get_item(&"jacket")
	var mj := Items.get_item(&"military_jacket")
	var bc := Items.get_item(&"balaclava")
	_check(jk.outfit_mesh == Outfit.HEAVY_JACKET and mj.outfit_mesh == Outfit.HEAVY_JACKET and jk.display_name == "Black Jacket" and bc.display_name == "Face Mask",
		"both jacket items wear the new heavy jacket (the old green Outfit_jacket model is no longer used)")
	_check(mj.outfit_tint == Color(1, 1, 1), "no green recolour on the jacket")
	_check(bc != null and bc.equip_slot == ItemData.Slot.HEAD and bc.icon != null and jk.icon != null, "balaclava: a head item with an icon")
	_check(Items.get_item(&"cloth_facewrap") != null, "the old cloth hood is kept")
	var rec: Recipe = null
	for r: Recipe in Recipe.all():
		if r.output == &"balaclava":
			rec = r
	_check(rec != null and rec.cost.size() == 1 and int(rec.cost.get(&"cloth", 0)) <= 3, "balaclava is a cheap cloth recipe (%s)" % (str(rec.cost) if rec else "none"))
	p.global_transform = world.camp_transform()
	p.head.look(0.0, -p.head.pitch)
	inter.select_slot(5)
	await _wait(0.5)
	_wear(inter, [&"jacket", &"balaclava"])
	await _wait(0.4)
	var ok := true
	for id in [&"jacket", &"balaclava"]:
		var mi := body.shadow_skel.get_node_or_null(NodePath(Items.get_item(id).outfit_mesh)) as MeshInstance3D
		ok = ok and mi != null and mi.visible and mi.skin != null and mi.skeleton == NodePath("..")
	_check(ok, "jacket and balaclava are skinned to the survivor's live skeleton")
	var old := body.shadow_skel.get_node_or_null("Outfit_jacket") as MeshInstance3D
	_check(old == null or not old.visible, "the old green jacket is not drawn")
	var regions := -1
	var brows := false
	for mi: MeshInstance3D in body.shadow_skel.find_children("*", "MeshInstance3D", true, false):
		if mi.get_meta("is_body", false):
			regions = (mi.get_surface_override_material(0) as ShaderMaterial).get_shader_parameter("hide_regions")
		elif String(mi.name).to_lower().contains("eyebrow"):
			brows = mi.visible
	_check(regions == Outfit.REGION_ARMS, "only the arm skin under the sleeves is hidden: the chest shows through the open front (hide_regions %d)" % regions)
	_check(brows, "eyes and brows stay visible through the balaclava's eye holes")
	var arms := body.viewmodel.skel
	_check(arms.has_node(NodePath(Outfit.HEAVY_JACKET)) and not arms.has_node(NodePath(Outfit.BALACLAVA)),
		"first-person arms wear the sleeves; the balaclava stays off the camera")
	var fp_regions := -1
	for mi: MeshInstance3D in arms.find_children("*", "MeshInstance3D", true, false):
		if mi.get_meta("is_body", false):
			fp_regions = (mi.get_surface_override_material(0) as ShaderMaterial).get_shader_parameter("hide_regions")
	_check(fp_regions == 0, "first person keeps the arm inside the sleeve (no hollow sleeve at the view cut; hide_regions %d)" % fp_regions)
	var back := func(nm: String) -> void:
		p.rotation.y += PI
		await _third_person_shot(p, nm)
		p.rotation.y -= PI
	await _third_person_shot(p, "sc_idle")
	await back.call("sc_idle_back")
	Input.action_press("move_forward")
	await _wait(0.7)
	await _third_person_shot(p, "sc_walk", 0.05)
	Input.action_press("sprint")
	await _wait(0.6)
	await _third_person_shot(p, "sc_run", 0.05)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await _wait(0.5)
	Input.action_press("crouch")
	await _wait(0.5)
	await _third_person_shot(p, "sc_crouch")
	await back.call("sc_crouch_back")
	Input.action_release("crouch")
	await _wait(0.5)
	Input.action_press("jump")
	await _wait(0.18)
	Input.action_release("jump")
	await _third_person_shot(p, "sc_jump", 0.05)
	await _wait(1.0)
	inter.inventory.add_item(&"revolver", 1, {"ammo": 6})
	for i in Inventory.HOTBAR_SIZE:
		var sl = inter.inventory.get_slot(i)
		if sl and sl.id == &"revolver":
			inter.select_slot(i)
	await _wait(0.8)
	Input.action_press("aim")
	await _wait(0.5)
	await _third_person_shot(p, "sc_aim")
	await back.call("sc_aim_back")
	await _shot("sc_fp_aim")
	Input.action_release("aim")
	await _wait(0.4)
	await _shot("sc_fp_revolver")
	inter.inventory.add_item(&"bow", 1)
	inter.inventory.add_item(&"arrow", 10)
	for i in Inventory.HOTBAR_SIZE:
		var sl = inter.inventory.get_slot(i)
		if sl and sl.id == &"bow":
			inter.select_slot(i)
	await _wait(1.0)
	await _shot("sc_fp_bow")
	body.viewmodel.draw_want = true
	await _wait(1.0)
	await _shot("sc_fp_bow_drawn")
	body.viewmodel.draw_want = false
	await _wait(0.4)
	# kevlar vest worn under the open jacket, a shirt under it, the old cloth hood instead of the balaclava
	_wear(inter, [&"kevlar_vest"])
	await _wait(0.4)
	await _third_person_shot(p, "sc_vest_under_jacket")
	_strip(inter)
	_wear(inter, [&"canvas_shirt", &"jacket", &"cloth_facewrap"])
	await _wait(0.4)
	await _third_person_shot(p, "sc_shirt_jacket_hood")
	_strip(inter)
	_wear(inter, [&"balaclava"])
	await _wait(0.4)
	await _third_person_shot(p, "sc_balaclava_only")
	_strip(inter)
	await _wait(0.4)
	var off := true
	for id in [&"jacket", &"balaclava"]:
		var mi := body.shadow_skel.get_node_or_null(NodePath(Items.get_item(id).outfit_mesh)) as MeshInstance3D
		off = off and (mi == null or not mi.visible)
	_check(off, "taking them off hides both pieces")


func _exclusion_bench(p: PlayerController) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "the benchmark requires a rendered window")
		return
	while Game.state != Game.State.PLAYING:
		await _frames(1)
	var world := get_tree().current_scene.get_node("World") as World
	var map := world.map
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	p.stats.health = 100000.0
	results.append("INFO  look %s, quality %s" % [Graphics.look, Graphics.quality])
	var Z := IslandMap.ZONE
	var spots := [
		["camp", IslandMap.SPAWN + Vector2(-8, 2), PI / 2.0, -0.03],
		["zone-approach", Z + Vector2(45, 6), -PI / 2.0 + 0.1, -0.04],
		["zone-gate", Z + Vector2(19, 4), PI / 2.0 - 0.15, -0.04],
		["zone-yard", Z + Vector2(4, 4), PI / 2.0 + 0.3, -0.03],
		["zone-hall", Z + Vector2(-4, -3.5), 1.0, -0.05],
		["zone-far", Z + Vector2(150, 18), PI / 2.0, 0.0],
		["military-yard", IslandMap.MONUMENT + Vector2(2.0, 0.5), -PI / 2.0, -0.04],
	]
	for spot in spots:
		var at: Vector2 = spot[1]
		_hold = func() -> void: _bench_place(p, map, at, spot[2], spot[3])
		_hold.call()
		for i in 150:
			await get_tree().process_frame
			_hold.call()
		p.stats.radiation = 0.0
		await _shot("ezb_%s" % spot[0])
		await _stream_sample(vp, spot[0], world, 3.0)
		_hold = Callable()
	results.append("INFO  zone detail %s, loads %d, unloads %d, sync builds %d" % [MonumentSite.Detail.keys()[world.exclusion.detail_state],
		world.exclusion.detail_loads, world.exclusion.detail_unloads, world.exclusion.detail_sync_builds])
	# walk-speed... no: car-speed drive along the new road, camp -> zone -> camp (streams the zone in and out)
	var path: Array[Vector2] = [IslandMap.SPAWN + Vector2(-8, 2)]
	var rr: Array = IslandMap.ZONE_ROAD.duplicate()
	rr.reverse()
	for q in rr:
		path.append(q)
	path.append(Z)
	path.append(Z + Vector2(200, 30))
	await _stream_drive(p, map, vp, world, path, 12.0)
	await _stream_drive(p, map, vp, world, path, 12.0)
