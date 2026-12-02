class_name PlayerController
extends CharacterBody3D
## First-person movement: walk / sprint / crouch / jump with ground & air acceleration.

signal landed(impact_speed: float)

@export var walk_speed := 3.55
@export var sprint_speed := 6.8
@export var crouch_speed := 1.85
@export var ground_accel := 11.0
@export var ground_decel := 13.0
@export var air_accel := 2.2
@export var jump_velocity := 5.3
@export var gravity := 15.5
@export var stand_height := 1.8
@export var crouch_height := 1.2
@export var world_radius := 232.0

@onready var head: PlayerCamera = $Head
@onready var collider: CollisionShape3D = $Collider
@onready var stats: PlayerStats = $Stats

var is_sprinting := false
var is_crouching := false
var move_input := Vector2.ZERO
var _was_on_floor := true
var _prev_vy := 0.0
var _standing_clearance := SphereShape3D.new()


func _ready() -> void:
	collider.shape = collider.shape.duplicate()
	_standing_clearance.radius = (collider.shape as CapsuleShape3D).radius
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(48.0)
	collision_mask = 1 | 16          # world + creatures
	Game.player = self
	add_to_group("players")
	stats.hurt.connect(_on_hurt)
	stats.died.connect(_on_died)


func _on_hurt(amount: float, from: Vector3) -> void:
	head.shake(clampf(amount / 25.0, 0.2, 0.8))
	Sfx.play("player_hurt", -4.0, 0.08)
	# knock back a little, away from the attacker
	var away := global_position - from
	away.y = 0.0
	if away.length() > 0.01:
		velocity += away.normalized() * clampf(amount * 0.12, 0.5, 3.5)


## Collapse, then wake up again on the beach (inventory is kept: no item loss in this prototype).
func _on_died() -> void:
	Game.set_state(Game.State.DEAD)
	var tw := create_tween()
	tw.tween_property(head, "position:y", 0.35, 0.9).set_ease(Tween.EASE_IN)
	await get_tree().create_timer(5.0, false).timeout
	var world := get_tree().current_scene.get_node_or_null("World")
	if world:
		global_transform = world.spawn_transform()
	velocity = Vector3.ZERO
	head.position.y = head.eye_height
	stats.revive(60.0)
	stats.food = maxf(stats.food, 40.0)
	stats.water = maxf(stats.water, 40.0)
	Game.set_state(Game.State.PLAYING)


func _physics_process(delta: float) -> void:
	var playing := Game.is_playing()
	move_input = Input.get_vector("move_left", "move_right", "move_forward", "move_back") if playing else Vector2.ZERO
	var cap := collider.shape as CapsuleShape3D
	var crouch_pressed := playing and Input.is_action_pressed("crouch")
	is_crouching = crouch_pressed or (cap.height < stand_height and not _can_stand(cap))
	is_sprinting = playing and Input.is_action_pressed("sprint") and move_input.y < -0.1 and not is_crouching and stats.stamina > 1.0

	var target_speed := walk_speed
	if is_sprinting:
		target_speed = sprint_speed
	elif is_crouching:
		target_speed = crouch_speed
	if global_position.y < IslandMap.SEA_LEVEL - 0.6:
		target_speed *= 0.55  # wading

	var dir := (transform.basis * Vector3(move_input.x, 0, move_input.y))
	dir.y = 0
	dir = dir.normalized() * minf(move_input.length(), 1.0)
	var target := dir * target_speed
	var hvel := Vector3(velocity.x, 0, velocity.z)
	var accel := ground_accel if is_on_floor() else air_accel
	if is_on_floor() and dir.length() < 0.01:
		accel = ground_decel
	hvel = hvel.move_toward(target, accel * target_speed * delta / 4.0 + accel * delta)

	if is_on_floor():
		if playing and Input.is_action_just_pressed("jump") and not is_crouching:
			velocity.y = jump_velocity
			stats.on_jump()
	else:
		velocity.y -= gravity * delta

	velocity.x = hvel.x
	velocity.z = hvel.z
	_prev_vy = velocity.y
	move_and_slide()

	if is_on_floor() and not _was_on_floor:
		landed.emit(-_prev_vy)
	_was_on_floor = is_on_floor()

	# soft world boundary (the sea)
	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > world_radius:
		flat = flat.normalized() * world_radius
		global_position.x = flat.x
		global_position.z = flat.y

	# crouch collider
	var want := crouch_height if is_crouching else stand_height
	cap.height = move_toward(cap.height, want, delta * 4.0)
	collider.position.y = cap.height * 0.5


## Sweep the top of the capsule through the space gained by standing.
func _can_stand(cap: CapsuleShape3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _standing_clearance
	query.transform.origin = global_position + Vector3.UP * (cap.height - cap.radius)
	query.motion = Vector3.UP * (stand_height - cap.height)
	query.exclude = [get_rid()]
	query.collision_mask = collision_mask
	return get_world_3d().direct_space_state.cast_motion(query)[0] >= 0.999


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func get_yaw() -> float:
	return rotation.y
