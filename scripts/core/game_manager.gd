extends Node
## Global game state: play / inventory / paused, and mouse capture ownership.

signal state_changed(new_state: int)

enum State { LOADING, PLAYING, INVENTORY, PAUSED }

var state: int = State.LOADING
var player: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func set_state(s: int) -> void:
	if s == state:
		return
	state = s
	match s:
		State.PLAYING:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		State.INVENTORY, State.PAUSED, State.LOADING:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	state_changed.emit(s)


func is_playing() -> bool:
	return state == State.PLAYING


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory"):
		if state == State.PLAYING:
			set_state(State.INVENTORY)
		elif state == State.INVENTORY:
			set_state(State.PLAYING)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		if state == State.INVENTORY or state == State.PAUSED:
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
