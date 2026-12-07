class_name PlayerCamera
extends Node3D
## Mouse look (yaw on the body, pitch on the head), head bob, sprint FOV, crouch height and landing dip.

@export var eye_height := 1.64
@export var crouch_eye_height := 1.08
@export var base_fov := 75.0
@export var sprint_fov := 82.0
@export var bob_amount := 0.026

@onready var camera: Camera3D = $Camera
@onready var player: PlayerController = get_parent()

var pitch := 0.0
var zoom := 1.0          ## FOV multiplier (aiming down sights)
var sens_scale := 1.0    ## mouse sensitivity multiplier (aiming down sights)
var _bob_weight := 0.0
var _dip := 0.0
var _shake := 0.0


func _ready() -> void:
	camera.fov = base_fov
	camera.near = 0.05
	camera.far = 1200.0
	player.landed.connect(_on_landed)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Game.is_playing():
		var s: float = InputSetup.mouse_sensitivity * sens_scale
		player.rotate_y(-event.screen_relative.x * s)
		pitch = clampf(pitch - event.screen_relative.y * s, deg_to_rad(-88), deg_to_rad(88))
		rotation.x = pitch
		var body := player.get_node_or_null("Body")
		if body:
			body.add_look_sway(event.screen_relative)


func look(yaw_delta: float, pitch_delta: float) -> void:
	## Programmatic look (used by the automated playtest).
	player.rotate_y(yaw_delta)
	pitch = clampf(pitch + pitch_delta, deg_to_rad(-88), deg_to_rad(88))
	rotation.x = pitch


func _process(delta: float) -> void:
	var movement := player.get_real_velocity()
	var speed := Vector2(movement.x, movement.z).length()
	var grounded := player.is_on_floor()
	var target_h := crouch_eye_height if player.is_crouching else eye_height
	if Game.state != Game.State.DEAD and Game.state != Game.State.RESPAWN:
		position.y = move_toward(position.y, target_h, delta * 3.5)

	var target_bob := clampf(speed / player.walk_speed, 0.0, 1.4) if grounded else 0.0
	_bob_weight = lerpf(_bob_weight, target_bob, 1.0 - exp(-delta * 9.0))
	var stride := (player.get_node("Body") as PlayerBody).animator.phase
	var amp := bob_amount * _bob_weight * (0.55 if player.is_crouching else 1.0)
	camera.position.y = sin(stride * 2.0) * amp * 0.65 - _dip
	camera.position.x = sin(stride) * amp * 0.42
	_dip *= exp(-delta * 8.0)
	# hurt shake
	_shake = move_toward(_shake, 0.0, delta * 2.5)
	camera.rotation = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.02

	var want_fov := sprint_fov if player.is_sprinting and speed > player.walk_speed + 0.5 else base_fov
	camera.fov = lerpf(camera.fov, want_fov * zoom, 1.0 - exp(-delta * 10.0))


## Camera jolt when the player is hit.
func shake(amount: float) -> void:
	_shake = clampf(_shake + amount, 0.0, 1.0)
	_dip += amount * 0.04


func _on_landed(impact: float) -> void:
	_dip = clampf(impact * 0.017, 0.0, 0.13)
