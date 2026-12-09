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
## Landing faster than this (m/s, about a 4 m drop) hurts; FALL_DAMAGE hit points per m/s above it.
const FALL_SAFE_SPEED := 11.0
const FALL_DAMAGE := 9.0
## New players and respawned survivors carry a single rock.
const RESPAWN_KIT := [[&"rock", 1]]
const DEATH_SEQUENCE := 3.6     ## seconds of the fall before the respawn map opens

@onready var head: PlayerCamera = $Head
@onready var collider: CollisionShape3D = $Collider
@onready var stats: PlayerStats = $Stats

var is_sprinting := false
var is_crouching := false
var move_input := Vector2.ZERO
var _was_on_floor := true
var _prev_vy := 0.0
var _standing_clearance := SphereShape3D.new()
var death_id := 0               ## current unresolved death event (0 = alive)
var _death_seq := 0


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
	var placement := PlacementController.new()
	add_child.call_deferred(placement)
	add_child.call_deferred(BuildingController.new())


func _on_hurt(amount: float, from: Vector3) -> void:
	head.shake(clampf(amount / 25.0, 0.2, 0.8))
	Sfx.play("player_hurt", -4.0, 0.08)
	# knock back a little, away from the attacker
	var away := global_position - from
	away.y = 0.0
	if away.length() > 0.01:
		velocity += away.normalized() * clampf(amount * 0.12, 0.5, 3.5)


## Death: the body falls (library death clip, seen from a camera pulled back beside it), everything carried and
## worn goes into a backpack at the spot (server, RespawnSystem), and once the fall has played the island map
## opens as the respawn screen (MapUI.open_respawn). No death screen or message.
func _on_died() -> void:
	Game.set_state(Game.State.DEAD)
	_death_seq += 1
	var seq := _death_seq
	velocity = Vector3(0.0, minf(velocity.y, 0.0), 0.0)
	var inter := $Interaction as PlayerInteraction
	var body := $Body as PlayerBody
	inter.put_away_plan()
	body.play_death()
	_death_camera()
	# unfinished crafts give their materials back first, so they end up in the backpack too
	var crafting := get_node_or_null("Crafting") as CraftingQueue
	while crafting and not crafting.jobs.is_empty():
		crafting.cancel(0)
	# hand everything to the server for the backpack, then empty the inventory (the body keeps its look)
	var slots: Array = inter.inventory.slots.duplicate(true)
	inter.inventory.slots.fill(null)
	inter.inventory.changed.emit()
	var rs := RespawnSystem.find(self)
	if rs:
		if not rs.respawned.is_connected(respawn_at):
			rs.respawned.connect(respawn_at)
		if not rs.respawn_options.is_connected(_on_respawn_options):
			rs.respawn_options.connect(_on_respawn_options)
		rs.report_death(global_position, rotation.y, slots, stats.death_cause)
	await get_tree().create_timer(DEATH_SEQUENCE, false).timeout
	if seq == _death_seq and stats.dead and Game.state == Game.State.DEAD:
		Game.set_state(Game.State.RESPAWN)


func _on_respawn_options(info: Dictionary) -> void:
	death_id = int(info.get("death_id", 0))


## Pull the camera back to the side of the falling body, looking down at it.
func _death_camera() -> void:
	var from := head.transform
	var eye := Vector3(1.15, 1.75, -1.9)
	var look := Vector3(0.0, 0.3, 0.9)                # the body falls backwards (+Z behind the player)
	var to := Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
	var tw := create_tween()
	tw.tween_method(func(t: float): head.transform = from.interpolate_with(to, t), 0.0, 1.0, 1.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## The server granted a respawn: wake up there with a fresh start.
func respawn_at(xf: Transform3D) -> void:
	_death_seq += 1
	death_id = 0
	global_transform = Transform3D(Basis(Vector3.UP, xf.basis.get_euler().y), xf.origin)
	velocity = Vector3.ZERO
	head.transform = Transform3D(Basis.IDENTITY, Vector3(0, head.eye_height, 0))
	head.pitch = 0.0
	($Body as PlayerBody).stop_death()
	stats.revive(60.0)
	stats.death_cause = {}
	stats.food = maxf(stats.food, 40.0)
	stats.water = maxf(stats.water, 40.0)
	var inter := $Interaction as PlayerInteraction
	for e in RESPAWN_KIT:
		inter.inventory.add_item(e[0], e[1])
	inter.select_slot(0)
	Game.set_state(Game.State.PLAYING)


func _fall_damage(impact: float) -> void:
	if impact <= FALL_SAFE_SPEED or global_position.y < IslandMap.SEA_LEVEL - 0.4:
		return
	stats.damage((impact - FALL_SAFE_SPEED) * FALL_DAMAGE, global_position + Vector3.UP, {"kind": "fall"})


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
	var may_step := playing and is_on_floor() and velocity.y <= 0.0 and not dir.is_zero_approx()
	move_and_slide()
	if may_step:
		_step_onto_foundation(dir)

	if is_on_floor() and not _was_on_floor:
		landed.emit(-_prev_vy)
		_fall_damage(-_prev_vy)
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


## The wooden deck presents a short step at its skirt. Check both motions so a
## closed door, wall, or overhead obstruction can still stop the player.
func _step_onto_foundation(direction: Vector3) -> void:
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		var piece := contact.get_collider() as BuildingPiece
		if not piece or piece.kind != BuildingData.FOUNDATION:
			continue
		var rise := piece.global_position.y - global_position.y
		var normal := contact.get_normal()
		if rise <= 0.012 or rise > BuildingData.FOOTING_DEPTH or normal.y > 0.65:
			continue
		var axis := Vector3.RIGHT if absf(normal.x) > absf(normal.z) else Vector3.BACK
		var inward := axis * -signf(normal.dot(axis))
		if inward.dot(direction) < 0.45:
			continue
		var lift := Vector3.UP * (rise + 0.025)
		var raised := global_transform.translated(lift)
		var distance := (piece.global_position - global_position).dot(inward) - BuildingData.GRID + 0.045
		var advance := inward * maxf(distance, 0.045)
		if test_move(global_transform, lift) or test_move(raised, advance):
			continue
		global_transform = raised.translated(advance)
		velocity.y = 0.0
		apply_floor_snap()
		return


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
