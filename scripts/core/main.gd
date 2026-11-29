extends Node3D
## Entry point: shows a loading screen, builds the world, spawns the player, starts play.

@onready var world: World = $World
@onready var player: PlayerController = $Player
@onready var loading: Control = $UI/Loading


func _ready() -> void:
	Game.set_state(Game.State.LOADING)
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await get_tree().process_frame
	await get_tree().process_frame
	world.build()
	player.global_transform = world.spawn_transform()
	player.process_mode = Node.PROCESS_MODE_INHERIT
	# let shaders compile / shadows settle for a moment behind the loading screen
	for i in 20:
		await get_tree().process_frame
	loading.queue_free()
	Game.set_state(Game.State.PLAYING)
