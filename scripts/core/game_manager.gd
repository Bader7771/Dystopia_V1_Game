extends Node
## Global game state: intro / play / inventory / map / paused, mouse capture ownership, the open loot container,
## and the per-session world seed used by randomised scatter (rocks, loot).

signal state_changed(new_state: int)
signal notify(text: String, icon: Texture2D, kind: int)   ## HUD toast ("+20 Wood", "Inventory full", ...)

enum State { LOADING, INTRO, PLAYING, INVENTORY, PAUSED, DEAD, MAP, RESPAWN }
enum Note { GAIN, INFO, WARN, HARVEST }   ## HARVEST: per-hit gathering gains ("+14 Wood"), never merged

var state: int = State.LOADING
var player: Node = null
var container: Node = null          ## LootContainer currently open in the inventory screen (or null)
var session_seed := 0               ## random per new game; fixed with  -- --seed=N
var skip_intro := false             ## -- --skip-intro (development / some automated tests)
var player_name := "Survivor"       ## -- --name=X ; owner of placed sleeping bags (kept across reconnections)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	randomize()
	session_seed = randi() % 1000000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			session_seed = int(a.get_slice("=", 1))
		elif a.begins_with("--name="):
			player_name = a.get_slice("=", 1).strip_edges().left(24)
		elif a == "--skip-intro":
			skip_intro = true
	var construction := BuildingSave.read()
	if construction.has("seed"):
		session_seed = int(construction.seed)
	print("[Game] session seed ", session_seed)


func set_state(s: int) -> void:
	if s == state:
		return
	state = s
	if s != State.INVENTORY and container:
		var c := container
		container = null
		if c.has_method("on_closed"):
			c.on_closed()
	match s:
		State.PLAYING:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		State.INTRO:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		State.INVENTORY, State.PAUSED, State.LOADING, State.MAP, State.RESPAWN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		State.DEAD:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	state_changed.emit(s)


func is_playing() -> bool:
	return state == State.PLAYING


## Open a loot container next to the player's inventory.
func open_container(c: Node) -> void:
	if state != State.PLAYING:
		return
	container = c
	set_state(State.INVENTORY)


func toast(text: String, icon: Texture2D = null, kind: int = Note.INFO) -> void:
	notify.emit(text, icon, kind)


func _unhandled_input(event: InputEvent) -> void:
	if state == State.INTRO or state == State.LOADING or state == State.DEAD or state == State.RESPAWN:
		return
	if event.is_action_pressed("map"):
		if state == State.PLAYING or state == State.INVENTORY:
			set_state(State.MAP)
		elif state == State.MAP:
			set_state(State.PLAYING)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		if state == State.PLAYING or state == State.MAP:
			set_state(State.INVENTORY)
		elif state == State.INVENTORY:
			set_state(State.PLAYING)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		if state == State.INVENTORY or state == State.PAUSED or state == State.MAP:
			set_state(State.PLAYING)
		elif state == State.PLAYING:
			set_state(State.PAUSED)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("screenshot"):
		save_screenshot("user://screenshot_%d.png" % Time.get_unix_time_from_system())
	elif event is InputEventMouseButton and event.pressed and state == State.PAUSED:
		set_state(State.PLAYING)


func save_screenshot(path: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[Game] screenshot saved: ", ProjectSettings.globalize_path(path))
