class_name Animal
extends CharacterBody3D
## A wild animal (wolf, bear): physics body + state machine AI + procedural animation + carcass harvesting.
##
## States
##   IDLE     stands, breathes, sniffs the ground                 WANDER  walks to random spots around its home
##   ALERT    noticed the player: faces them, growls / huffs      CHASE   runs at the player
##   ATTACK   in range: bite / swipe (damage lands mid-animation) FLEE    wolf at low health runs away
##   RETURN   lost interest: walks back to its home area          DEAD    carcass; E to harvest meat and hide
## Senses (checked a few times per second): sight within a forward cone and with a clear line of sight, hearing
## (sprinting, attacks: Animal.broadcast_noise), pack mates alerting each other, and being hurt.
## Movement is a CharacterBody3D (collides with the terrain, trees, rocks, the player and other animals) steered by
## feeler rays around obstacles, kept on land and off cliffs, with stuck detection that picks a detour.
## Far from the player the AI ticks slowly and the skeleton stops animating.

enum State { IDLE, WANDER, ALERT, CHASE, ATTACK, FLEE, RETURN, DEAD }

const LAYER := 16                     ## physics layer 5: creatures
const SHELL_DIST := 32.0              ## fur shells only up close
const ANIM_DIST := 150.0
const THINK_FAR := 120.0
const PHYS_LOD_DIST := 70.0            ## beyond this, calm animals step their physics every PHYS_LOD_STEP frames
const PHYS_LOD_STEP := 3
const MONUMENT_KEEP_OUT := 6.0         ## metres around the military yard that wandering animals avoid

static var _strand_tex: Texture2D
static var _clump_tex: Texture2D

var species: AnimalSpecies
var map: IslandMap
var home := Vector3.ZERO
var home_radius := 40.0
var pack: Array = []                  ## other members of this pack (wolves)
var state := State.IDLE
var health := 100.0
var arrows_in := 0                    ## arrows stuck in the body, recovered when harvested
var meat_left := 0
var hide_left := 0

var rig := QuadrupedRig.new()
var _visual: Node3D
var _skel: Skeleton3D
var _mesh: MeshInstance3D
var _mat_full: ShaderMaterial
var _mat_lod: ShaderMaterial
var _shells_on := true
var _state_t := 0.0
var _think_t := 0.0
var _target := Vector3.ZERO           ## where it wants to go
var _speed_want := 0.0
var _player: PlayerController
var _player_dist := 999.0
var _sees_player := false
var _known_player_pos := Vector3.ZERO
var _attack_t := -1.0
var _attack_cd := 0.0
var _hit_done := false
var _stuck_t := 0.0
var _lod_acc := 0.0
var _lod_n := 0
var _stuck_from := Vector3.ZERO
var _detour := Vector3.ZERO
var _detour_t := 0.0
var _chase_t := 0.0
var _flee_t := 0.0
var _call_t := 0.0
var _step_t := 0.0
var _snd_cd := 0.0
var _yaw_rate := 0.0
var _anim_skip := 0
var _despawn_t := 0.0
var _harvested := false
var _lean := Basis.IDENTITY
var rng := RandomNumberGenerator.new()


static func create(sp: AnimalSpecies, island: IslandMap, at: Vector3, home_pos: Vector3, seed_value: int) -> Animal:
	var a := Animal.new()
	a.species = sp
	a.map = island
	a.home = home_pos
	a.rng.seed = seed_value
	a.position = at
	return a


func _ready() -> void:
	name = "%s_%d" % [species.display_name, get_instance_id() % 100000]
	collision_layer = LAYER
	collision_mask = 1 | LAYER
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.6
	safe_margin = 0.02
	health = species.max_health
	meat_left = rng.randi_range(species.meat.x, species.meat.y)
	hide_left = rng.randi_range(species.hide.x, species.hide.y)
	rotation.y = rng.randf() * TAU
	# collision: a capsule along the body
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = species.body_radius
	cap.height = species.body_length
	cs.shape = cap
	cs.rotation.x = PI / 2
	cs.position = Vector3(0, species.body_height, 0)
	cs.name = "Body"
	add_child(cs)
	# model + skeleton + fur
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	var scene: PackedScene = load(species.model_path)
	var m := scene.instantiate() as Node3D
	_visual.add_child(m)
	_skel = PlayerBody.find_skeleton(m)
	for c in m.find_children("*", "MeshInstance3D", true, false):
		_mesh = c as MeshInstance3D
	if _mesh:
		_build_fur()
		_mesh.visibility_range_end = 220.0
	rig.setup(_skel, species.id == &"bear")
	rig.stride = species.strides
	_call_t = rng.randf_range(20.0, 90.0)
	_think_t = rng.randf() * 0.3
	_enter(State.IDLE if rng.randf() < 0.5 else State.WANDER)
	add_to_group("animals")


# ================================================================ fur material

func _build_fur() -> void:
	if _strand_tex == null:
		var img := Image.create(256, 256, false, Image.FORMAT_L8)
		var r := RandomNumberGenerator.new()
		r.seed = 77
		for y in 256:
			for x in 256:
				img.set_pixel(x, y, Color.from_hsv(0, 0, pow(r.randf(), 0.7)))
		_strand_tex = ImageTexture.create_from_image(img)
		var n := FastNoiseLite.new()
		n.frequency = 0.05
		var ci := n.get_image(128, 128, false, false, true)
		_clump_tex = ImageTexture.create_from_image(ci)
	_mat_full = _fur_pass(0.0)
	_mat_lod = _fur_pass(0.0)
	var prev := _mat_full
	for k in species.fur_shells:
		var sh := _fur_pass(float(k + 1) / species.fur_shells)
		prev.next_pass = sh
		prev = sh
	_mesh.material_override = _mat_full


func _fur_pass(h: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/fur.gdshader")
	m.set_shader_parameter("shell", h)
	m.set_shader_parameter("fur_len", species.fur_len)
	m.set_shader_parameter("density", species.fur_density)
	m.set_shader_parameter("strands", _strand_tex)
	m.set_shader_parameter("clumps", _clump_tex)
	return m


# ================================================================ senses / API

## Any loud action (gunshot, melee) alerts animals within `radius` of `pos`.
static func broadcast_noise(tree: SceneTree, pos: Vector3, radius: float) -> void:
	for n in tree.get_nodes_in_group("animals"):
		var a := n as Animal
		if a and a.state != State.DEAD and a.global_position.distance_to(pos) < radius:
			a.hear(pos)


func hear(pos: Vector3) -> void:
	_known_player_pos = pos
	if state in [State.IDLE, State.WANDER, State.RETURN]:
		_enter(State.ALERT)


func is_dead() -> bool:
	return state == State.DEAD


## Weapon hit. Returns true if this hit killed the animal.
func take_damage(amount: float, from: Vector3, _at: Vector3) -> bool:
	if state == State.DEAD:
		return false
	health -= amount
	_known_player_pos = from
	if health <= 0.0:
		_die()
		return true
	_play(species.snd_hurt, 0.0, 1.5)
	if species.flee_health > 0.0 and health < species.max_health * species.flee_health:
		_enter(State.FLEE)
	elif state != State.ATTACK:
		_enter(State.CHASE)
	for p in pack:
		if is_instance_valid(p) and p != self:
			(p as Animal).hear(from)
	return false


func keep_arrow() -> void:
	arrows_in += 1


func can_interact() -> bool:
	return state == State.DEAD and not _harvested


func interact_prompt() -> String:
	return "Harvest %s" % species.display_name


## E on the carcass: meat, hide and recovered arrows go to the player's inventory (remainder stays if full).
func interact(who: PlayerInteraction) -> void:
	if not can_interact():
		return
	Sfx.play("cloth", -2.0)
	Sfx.play_at("hit_flesh", global_position + Vector3.UP * 0.4, -6.0)
	ImpactFX.blood(get_tree().current_scene, global_position + Vector3.UP * 0.35, Vector3.UP)
	if meat_left > 0:
		meat_left -= who.give(&"raw_meat", meat_left)
	if hide_left > 0:
		hide_left -= who.give(&"animal_hide", hide_left)
	if arrows_in > 0:
		arrows_in -= who.give(&"arrow", arrows_in)
	if meat_left <= 0 and hide_left <= 0 and arrows_in <= 0:
		_harvested = true
		collision_layer = 0
		var tw := create_tween()
		tw.tween_interval(0.6)
		tw.tween_property(_visual, "position:y", -0.8, 2.0).set_ease(Tween.EASE_IN)
		tw.tween_callback(queue_free)


# ================================================================ state machine

func _enter(s: State) -> void:
	if state == State.DEAD:
		return
	var prev := state
	state = s
	_state_t = 0.0
	match s:
		State.IDLE:
			_speed_want = 0.0
			_state_t = -rng.randf_range(3.0, 9.0)
		State.WANDER:
			_target = _random_spot_near(home, home_radius)
			_speed_want = species.walk_speed
		State.ALERT:
			_speed_want = 0.0
			_state_t = -rng.randf_range(species.alert_time.x, species.alert_time.y)
			if prev != State.ALERT:
				_play(species.snd_alert, -2.0, 4.0)
		State.CHASE:
			_chase_t = 0.0
			_speed_want = species.run_speed
			if prev != State.CHASE and prev != State.ATTACK:
				_play(species.snd_attack if species.id == &"bear" else species.snd_alert, 0.0, 3.0)
			for p in pack:
				if is_instance_valid(p) and p != self and (p as Animal).state in [State.IDLE, State.WANDER, State.ALERT, State.RETURN]:
					(p as Animal)._known_player_pos = _known_player_pos
					(p as Animal)._enter(State.CHASE)
		State.FLEE:
			_flee_t = rng.randf_range(6.0, 9.0)
			_speed_want = species.run_speed
		State.RETURN:
			_target = _random_spot_near(home, home_radius * 0.5)
			_speed_want = species.trot_speed * 0.8


func _die() -> void:
	health = 0.0
	state = State.DEAD
	_state_t = 0.0
	_speed_want = 0.0
	velocity = Vector3.ZERO
	_play(species.snd_death, 0.0, 0.0)
	rig.attack = 0.0
	# low collision while lying on the ground (still hit by the interaction ray)
	var cs := get_node("Body") as CollisionShape3D
	cs.position.y = species.body_height * 0.4
	(cs.shape as CapsuleShape3D).radius = species.body_radius * 0.8
	collision_mask = 1
	_despawn_t = 300.0


## Debug: per-animal physics time (usec) since last read, filled only while `profile` is true (autotest).
static var profile := false
static var prof := {}


func _physics_process(delta: float) -> void:
	if profile:
		var t0 := Time.get_ticks_usec()
		_physics_step(delta)
		var key := "%s@(%d,%d,%d) st%d" % [species.id, global_position.x, global_position.y, global_position.z, state]
		prof[key] = prof.get(key, 0) + Time.get_ticks_usec() - t0
		return
	_physics_step(delta)


func _physics_step(delta: float) -> void:
	if Game.state == Game.State.PAUSED or Game.state == Game.State.LOADING:
		return
	_player = Game.player as PlayerController
	if _player == null:
		return
	_player_dist = global_position.distance_to(_player.global_position)
	if state == State.DEAD:
		_dead_update(delta)
		return
	# physics LOD: distant animals that are not hunting / fleeing / fighting move at a lower step rate
	# (they are small on screen; the island-walk profile showed ~0.3 ms per wolf per step otherwise)
	if _player_dist > PHYS_LOD_DIST and not (state in [State.CHASE, State.ATTACK, State.FLEE]):
		_lod_acc += delta
		_lod_n += 1
		if (_lod_n + get_instance_id()) % PHYS_LOD_STEP != 0:
			return
		delta = _lod_acc
	_lod_acc = 0.0
	var far := _player_dist > THINK_FAR
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = 1.0 if far else 0.22
		_think()
	if far and state != State.CHASE:
		velocity = Vector3.ZERO
		return
	_state_t += delta
	_attack_cd -= delta
	_snd_cd -= delta
	_act(delta)
	_move(delta)
	_ambient_sounds(delta)


func _process(delta: float) -> void:
	if _skel == null:
		return
	if Game.state == Game.State.PAUSED:
		return
	# animation LOD
	var d := _player_dist
	if d > ANIM_DIST and state != State.DEAD:
		return
	_anim_skip = (_anim_skip + 1) % (1 if d < 50.0 else 3)
	if _anim_skip != 0:
		return
	var step := delta * (1.0 if d < 50.0 else 3.0)
	var hv := Vector3(velocity.x, 0, velocity.z)
	var fwd := -global_basis.z
	rig.speed = maxf(0.0, hv.dot(fwd)) if state != State.DEAD else 0.0
	rig.turn = _yaw_rate
	var want_look := 0.0
	if state in [State.ALERT, State.CHASE, State.ATTACK] and _player:
		var to := global_transform.affine_inverse() * (_player.head.camera.global_position)
		rig.look_yaw = atan2(-to.x, -to.z)
		rig.look_pitch = atan2(to.y - species.eye_height, Vector2(to.x, to.z).length())
		want_look = 1.0
	rig.look_w = lerpf(rig.look_w, want_look, step * 4.0)
	rig.alert = lerpf(rig.alert, 1.0 if state in [State.ALERT, State.CHASE] else 0.0, step * 3.0)
	rig.sniff = lerpf(rig.sniff, 1.0 if state == State.IDLE and fmod(_state_t + 20.0, 7.0) < 3.0 else 0.0, step * 2.0)
	if _attack_t >= 0.0:
		rig.attack = clampf(_attack_t / species.attack_interval, 0.0, 1.0)
	else:
		rig.attack = 0.0
	rig.update(step)
	rig.set_root_offset(Vector3(0, rig.death_drop(species.body_height), 0))
	# lean the body with the terrain slope
	if map and state != State.DEAD:
		var n := map.normal_at(global_position.x, global_position.z)
		var local_n := global_basis.inverse() * n
		var want := Basis(Quaternion(Vector3.UP, local_n.normalized()).slerp(Quaternion.IDENTITY, 0.35))
		_lean = _lean.slerp(want, clampf(step * 5.0, 0.0, 1.0))
		_visual.basis = _lean
	# fur LOD
	var close := d < SHELL_DIST
	if close != _shells_on and _mesh:
		_shells_on = close
		_mesh.material_override = _mat_full if close else _mat_lod


# ================================================================ thinking (a few times per second)

func _think() -> void:
	_sees_player = false
	if _player == null or Game.state == Game.State.INTRO or Game.state == Game.State.DEAD or _player.stats.dead:
		if state in [State.CHASE, State.ATTACK, State.ALERT]:
			_enter(State.RETURN)
		return
	var d := _player_dist
	var sight := species.sight * (0.55 if _player.is_crouching else 1.0)
	if d < sight:
		var to := (_player.global_position - global_position)
		to.y = 0.0
		var facing := (-global_basis.z).dot(to.normalized())
		var in_cone := facing > -0.2 or d < 6.0
		if in_cone and _line_of_sight():
			_sees_player = true
	var heard := d < species.hearing * (1.6 if _player.is_sprinting else (0.4 if _player.is_crouching else 0.8))
	if _sees_player or heard:
		_known_player_pos = _player.global_position
	match state:
		State.IDLE, State.WANDER, State.RETURN:
			if _sees_player or heard:
				_enter(State.ALERT)
		State.ALERT:
			if _sees_player or heard:
				var aggressive := species.always_aggressive and d < species.aggro_range
				var provoked := d < species.provoke_range
				if aggressive or provoked:
					_enter(State.CHASE)
		State.CHASE:
			if d > species.give_up or (_chase_t > 25.0 and d > 18.0):
				_enter(State.RETURN)


func _line_of_sight() -> bool:
	var from := global_position + Vector3.UP * species.eye_height
	var to := _player.head.camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid(), _player.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# ================================================================ acting (every physics frame)

func _act(delta: float) -> void:
	match state:
		State.IDLE:
			_speed_want = 0.0
			if _state_t > 0.0:
				_enter(State.WANDER)
		State.WANDER, State.RETURN:
			var flat := Vector2(_target.x - global_position.x, _target.z - global_position.z)
			if flat.length() < 1.5 or _state_t > 40.0:
				_enter(State.IDLE)
		State.ALERT:
			_speed_want = 0.0
			_face(_known_player_pos, delta)
			if _state_t > 0.0:
				_enter(State.RETURN if not species.always_aggressive else State.WANDER)
		State.CHASE:
			_chase_t += delta
			if _sees_player or _player_dist < 8.0:
				_known_player_pos = _player.global_position
			_target = _known_player_pos
			var reach := species.attack_range + species.body_length * 0.45
			_speed_want = species.run_speed if _player_dist > reach + 2.0 else species.trot_speed
			if _player_dist < reach and _attack_cd <= 0.0 and _player_valid():
				_start_attack()
		State.ATTACK:
			_speed_want = 0.0
			_face(_player.global_position, delta)
			_attack_t += delta
			if not _hit_done and _attack_t >= species.attack_hit_at:
				_hit_done = true
				_resolve_attack()
			if _attack_t >= species.attack_interval:
				_attack_t = -1.0
				_enter(State.CHASE)
		State.FLEE:
			_flee_t -= delta
			var away := global_position - _player.global_position
			away.y = 0.0
			_target = global_position + away.normalized() * 12.0
			if _flee_t <= 0.0 or _player_dist > species.give_up:
				_enter(State.RETURN)


func _player_valid() -> bool:
	return _player and not _player.stats.dead and (Game.state == Game.State.PLAYING or Game.state == Game.State.INVENTORY or Game.state == Game.State.MAP)


func _start_attack() -> void:
	state = State.ATTACK
	_attack_t = 0.0
	_hit_done = false
	_attack_cd = species.attack_interval * rng.randf_range(1.0, 1.3)
	_play(species.snd_attack, 0.0, 0.6)


func _resolve_attack() -> void:
	if not _player_valid():
		return
	var to := _player.global_position - global_position
	to.y = 0.0
	var reach := species.attack_range + species.body_length * 0.45 + 0.35
	var facing := (-global_basis.z).dot(to.normalized())
	if to.length() <= reach and facing > 0.45 and absf(_player.global_position.y - global_position.y) < 1.6:
		_player.stats.damage(rng.randf_range(species.attack_damage.x, species.attack_damage.y), global_position,
			{"kind": String(species.id) if species.id in [&"wolf", &"bear"] else "animal", "name": species.display_name})


func _face(p: Vector3, delta: float) -> void:
	var to := p - global_position
	to.y = 0.0
	if to.length() < 0.05:
		return
	var want := atan2(-to.x, -to.z)
	var diff := wrapf(want - rotation.y, -PI, PI)
	var step := clampf(diff, -species.turn_rate * delta, species.turn_rate * delta)
	rotation.y += step
	_yaw_rate = step / maxf(delta, 0.001)


func _move(delta: float) -> void:
	var desired := Vector3.ZERO
	if _speed_want > 0.05:
		var to := _target - global_position
		to.y = 0.0
		if to.length() > 0.3:
			desired = _steer(to.normalized())
	# stuck: barely moved while trying to walk
	_stuck_t += delta
	if _stuck_t > 1.2:
		var moved := Vector2(global_position.x - _stuck_from.x, global_position.z - _stuck_from.z).length()
		if _speed_want > 1.0 and moved < 0.25 * _speed_want * 0.5:
			_detour = Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
			_detour_t = 1.5
			if state in [State.WANDER, State.RETURN]:
				_target = _random_spot_near(home, home_radius)
		_stuck_t = 0.0
		_stuck_from = global_position
	if _detour_t > 0.0:
		_detour_t -= delta
		desired = _steer(_detour)
	var hv := Vector3(velocity.x, 0, velocity.z)
	var want_v := desired * _speed_want
	hv = hv.move_toward(want_v, (14.0 if _speed_want > 3.0 else 6.0) * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= 18.0 * delta
	if hv.length() > 0.3 and state != State.ATTACK:
		_face(global_position + hv, delta)
	else:
		_yaw_rate = lerpf(_yaw_rate, 0.0, delta * 5.0)
	# move_and_slide integrates over one physics step: scale for the steps a LOD tick covers
	var k := delta / get_physics_process_delta_time()
	if k > 1.01:
		velocity *= k
		move_and_slide()
		velocity /= k
	else:
		move_and_slide()


## Feeler rays at chest height: bend the wanted direction around trees and rocks, keep away from water and cliffs.
func _steer(dir: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3.UP * species.body_height
	var look := 1.6 + species.body_length * 0.6
	var best := dir
	var best_score := -INF
	for a in [0.0, 0.45, -0.45, 0.9, -0.9, 1.4, -1.4]:
		var d := dir.rotated(Vector3.UP, a)
		var q := PhysicsRayQueryParameters3D.create(from, from + d * look, 1, [get_rid()])
		if _player:
			q.exclude = [get_rid(), _player.get_rid()]
		var hit := space.intersect_ray(q)
		var clear := look if hit.is_empty() else from.distance_to(hit.position)
		var ahead := global_position + d * 2.5
		var ground_ok := true
		if map:
			var h := map.height_at(ahead.x, ahead.z)
			ground_ok = h > IslandMap.SEA_LEVEL + 1.0 and map.normal_at(ahead.x, ahead.z).y > 0.72
			# wanderers keep out of the military yard (chasing still follows the player in)
			if state != State.CHASE and map.near_monument(ahead.x, ahead.z, MONUMENT_KEEP_OUT * 0.5):
				ground_ok = false
		var score := clear / look - absf(a) * 0.35 - (0.0 if ground_ok else 1.5)
		if score > best_score:
			best_score = score
			best = d
		if a == 0.0 and hit.is_empty() and ground_ok:
			return dir
	return best


func _random_spot_near(c: Vector3, r: float) -> Vector3:
	for i in 20:
		var a := rng.randf() * TAU
		var d := rng.randf_range(r * 0.2, r)
		var p := c + Vector3(cos(a) * d, 0, sin(a) * d)
		if map == null:
			return p
		var h := map.height_at(p.x, p.z)
		if h > IslandMap.SEA_LEVEL + 1.5 and map.normal_at(p.x, p.z).y > 0.8 and map.is_inside(p.x, p.z, 25.0) \
				and not map.near_monument(p.x, p.z, MONUMENT_KEEP_OUT):
			return Vector3(p.x, h, p.z)
	return c


# ================================================================ dead

func _dead_update(delta: float) -> void:
	rig.death = minf(1.0, rig.death + delta / 0.9)
	if not is_on_floor():
		velocity.y -= 18.0 * delta
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
	_despawn_t -= delta
	if _despawn_t <= 0.0 and _player_dist > 40.0:
		queue_free()


# ================================================================ sounds

func _play(nm: String, vol := 0.0, cooldown := 1.0) -> void:
	if nm == "" or (_snd_cd > 0.0 and cooldown > 0.0):
		return
	_snd_cd = cooldown
	Sfx.play_at(nm, global_position + Vector3.UP * species.eye_height, vol, 0.06)


func _ambient_sounds(delta: float) -> void:
	# occasional howl (one wolf per pack), bears huff now and then
	_call_t -= delta
	if _call_t <= 0.0:
		_call_t = rng.randf_range(60.0, 150.0)
		var leader: bool = pack.is_empty() or pack[0] == self
		if leader and state in [State.IDLE, State.WANDER] and _player_dist < 160.0:
			Sfx.play_at(species.snd_call, global_position + Vector3.UP, 4.0 if species.id == &"wolf" else -4.0, 0.05)
	# footfalls of running animals near the player
	var sp := Vector2(velocity.x, velocity.z).length()
	if sp > species.trot_speed * 0.8 and _player_dist < 28.0:
		_step_t -= delta
		if _step_t <= 0.0:
			_step_t = clampf(species.strides.z / sp / 2.0, 0.14, 0.4)
			Sfx.play_at(species.snd_step, global_position, -4.0, 0.15)
