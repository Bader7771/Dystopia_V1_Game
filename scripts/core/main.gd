extends Node3D
## Entry point: shows a loading screen, builds the world, then starts a new game with the wake-up intro
## (skipped with  -- --skip-intro).

@onready var world: World = $World
@onready var player: PlayerController = $Player
@onready var loading: Control = $UI/Loading

var wake: WakeUpSequence


func _ready() -> void:
	Game.set_state(Game.State.LOADING)
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().process_frame
	await get_tree().process_frame
	world.build()
	world.construction.bind_player(player)
	Graphics.apply()
	player.global_transform = world.spawn_transform()
	player.process_mode = Node.PROCESS_MODE_INHERIT
	await get_tree().process_frame
	if not Game.skip_intro:
		wake = WakeUpSequence.new()
		wake.name = "WakeUp"
		add_child(wake)
		wake.start(player, world.map)
	# let shaders compile / shadows settle for a moment behind the loading screen
	for i in 20:
		await get_tree().process_frame
	var tw := create_tween()
	tw.tween_property(loading, "modulate:a", 0.0, 1.8 if wake else 0.3).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(loading.queue_free)
	if wake:
		tw.tween_callback(wake.reveal)
	if not wake:
		Sfx.start_ambience()
		Game.set_state(Game.State.PLAYING)
	if "--grip-debug" in OS.get_cmdline_user_args():
		var editor := preload("res://scripts/player/grip_editor.gd").new()
		editor.vm = player.get_node("Body").viewmodel
		add_child(editor)
