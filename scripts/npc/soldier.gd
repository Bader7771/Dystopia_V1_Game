class_name Soldier
extends CharacterBody3D
## Hostile military soldier guarding the Abandoned Military Supply Station.
##
## Built from the shared pieces: the hazmat-suit model (gas mask, air tank), Universal Animation Library locomotion
## and death (UalLocomotion / UalLibrary), the player's ArmRig + AK / shotgun HoldProfiles grips for a two-handed,
## shouldered rifle hold (fingers wrapped on the grip and handguard), the weapon models / sounds, ImpactFX, and the existing
## loot window for the body (the dead soldier exposes `inventory` / `display_name` like a LootContainer).
##
## Behaviour (server only):
##   PATROL / GUARD  walk a waypoint loop, or hold a post and scan the area
##   ALERT           heard a shot / was hit / a squad mate called it in: turn toward it, radio squelch
##   COMBAT          sees a player: short reaction delay, then aimed bursts; keeps a leash on the monument
##   SEARCH          lost sight: go to the last known position, look around, then RETURN to the route / post
##   DEAD            falls, the body stays CORPSE_TIME seconds (lootable), then disappears
## Accuracy is deliberately human: reaction delay on first sight, spread that grows with range and with a moving
## target, bursts with pauses, damage 8-11 per rifle round (before the player's armour). Tuned so one rifleman
## needs roughly 25-30 s of exposure to kill an unarmoured, standing player (a squad of three: ~10 s).
##
## Multiplayer: AI, perception, shooting, damage and loot run on the server only. Clients receive transform /
## state / aim through a MultiplayerSynchronizer and play effects from _fx_* RPCs; damage dealt by a client's
## weapon is forwarded to the server (take_damage -> _server_damage). One peer at a time may search a body.

enum State { PATROL, GUARD, ALERT, COMBAT, SEARCH, RETURN, DEAD }

const LAYER := 16                         ## creatures layer: hit by weapons and the interaction ray
## Hazmat suit + gas mask + air tank on a UE-mannequin skeleton renamed to the survivor's bone names, so
## CharacterAnimator drives it the same way (built by tools/blender/make_hazmat_soldier.py).
const MODEL := "res://assets/models/character/hazmat_soldier.glb"
const MAX_HEALTH := 110.0
const WALK := 1.7
const RUN := 3.8
const SIGHT := 58.0
const FOV_DOT := 0.2                      ## ~78 degrees either side of where he looks
const LEASH := 58.0                       ## never strays further than this from the monument centre
const THINK_NEAR := 0.2
const THINK_FAR := 1.0
const SLEEP_DIST := 170.0                 ## nobody within this: no physics, no animation
const CORPSE_TIME := 300.0
const EYE := 1.62

const GUNS := {
	"rifle": {"model": "res://assets/models/items/ak47.glb", "sound": "ak_fire", "damage": Vector2(8, 11), "pellets": 1,
		"burst": Vector2i(2, 4), "interval": 0.14, "pause": Vector2(1.3, 2.2), "range": 70.0, "spread": 0.028, "hand": 0.30},
	"shotgun": {"model": "res://assets/models/items/shotgun.glb", "sound": "shotgun_fire", "damage": Vector2(5, 7), "pellets": 6,
		"burst": Vector2i(1, 1), "interval": 1.0, "pause": Vector2(1.3, 1.8), "range": 20.0, "spread": 0.065, "hand": 0.385},
}

var gun := "rifle"
var route: Array[Vector3] = []            ## world positions; empty = guard
var post := Vector3.ZERO
var post_yaw := 0.0
var monument_center := Vector3.ZERO
var map: IslandMap

var state := State.PATROL
var health := MAX_HEALTH
var aim_pitch := 0.0                      ## replicated: where the gun points (radians)
var net_state := 0                        ## replicated copy of `state`
var inventory := Inventory.new(8, false)  ## the body's loot (rolled by the server on death)
var display_name := "Soldier's Body"
var looter := 0

var rng := RandomNumberGenerator.new()
var _visual: Node3D
var _model: Node3D
var _skel: Skeleton3D
var _anim := CharacterAnimator.new()        ## limp fallback pose only
var _retarget := UalLibrary.Retarget.new()
var _loco: UalLocomotion
var _rig := ArmRig.new()
var _hold := {}                             ## HoldProfiles entry of the carried gun
var _raise := 0.0                           ## 0 low ready .. 1 shouldered
var _death_t := -1.0                        ## time into the death clip (-1: alive)
var _gun_node: Node3D
var _muzzle: Node3D
var _flash: OmniLight3D
var _flash_t := 0.0
var _route_i := 0
var _target := Vector3.ZERO
var _speed_want := 0.0
var _look_yaw := 0.0                      ## wanted body yaw
var _state_t := 0.0
var _think_t := 0.0
var _wait_t := 0.0
var _player: PlayerController
var _player_dist := 999.0
var _sees := false
var _seen_t := 0.0                        ## how long the current sighting has lasted
var _lost_t := 0.0
var _known := Vector3.ZERO
var _burst_left := 0
var _shot_cd := 0.0
var _scan_base := 0.0
var _corpse_t := 0.0
var _stuck_t := 0.0
var _stuck_from := Vector3.ZERO
var _detour := Vector3.ZERO
var _detour_t := 0.0
var _pose_elapsed := 0.0
var _player_scan_left := 0.0
var _steer_left := 0.0
var _steer_input := Vector3.ZERO
var _steer_output := Vector3.ZERO
static var benchmark_enabled := false
static var benchmark_usec := 0
var _sleeping := false
var debug_freeze := false                 ## tests: no AI (pose inspection)
var shots_fired := 0                      ## stats (tests / tuning)
var shots_hit := 0


func setup(p_gun: String, p_route: Array[Vector3], p_post: Vector3, p_post_yaw: float, center: Vector3, island: IslandMap, seed_value: int) -> void:
	gun = p_gun
	route = p_route
	post = p_post
	post_yaw = p_post_yaw
	monument_center = center
	map = island
	rng.seed = seed_value


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 1 | LAYER
	floor_max_angle = deg_to_rad(48.0)
	floor_snap_length = 0.5
	var cs := CollisionShape3D.new()
	cs.name = "Body"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.78
	cs.shape = cap
	cs.position.y = 0.89
	add_child(cs)
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_model = (load(MODEL) as PackedScene).instantiate() as Node3D
	_model.rotation.y = PI          # model faces +Z, Godot forward is -Z
	_visual.add_child(_model)
	_skel = PlayerBody.find_skeleton(_model)
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 180.0
	_anim.setup(_skel)
	_retarget.setup(_skel)
	_loco = UalLocomotion.new(_retarget.scale)
	_rig.setup(_skel)
	_hold = HoldProfiles.get_profile(&"shotgun" if gun == "shotgun" else &"ak47")
	var g: Dictionary = GUNS[gun]
	_gun_node = (load(g.model) as PackedScene).instantiate() as Node3D
	(_skel.get_parent() as Node3D).add_child(_gun_node)
	_muzzle = _gun_node.find_child("MuzzleL" if gun == "shotgun" else "Muzzle", true, false) as Node3D
	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.75, 0.4)
	_flash.omni_range = 6.0
	_flash.light_energy = 0.0
	_gun_node.add_child(_flash)
	if _muzzle:
		_flash.position = _gun_node.to_local(_muzzle.global_position)
	health = MAX_HEALTH
	if route.is_empty():
		global_position = post
		rotation.y = post_yaw
		_scan_base = post_yaw
		_enter(State.GUARD)
	else:
		global_position = route[0]
		_enter(State.PATROL)
	_look_yaw = rotation.y
	_think_t = rng.randf() * 0.3
	_setup_sync()
	add_to_group("soldiers")


func _setup_sync() -> void:
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var cfg := SceneReplicationConfig.new()
	for prop in [":position", ":rotation", ":net_state", ":aim_pitch", ":health"]:
		cfg.add_property(NodePath(prop))
		cfg.property_set_replication_mode(NodePath(prop), SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = cfg
	sync.replication_interval = 0.1
	add_child(sync)


# ================================================================ damage (any peer -> server)

func is_dead() -> bool:
	return state == State.DEAD


## Weapon hit (from the existing weapon controller). Returns true if this hit killed him.
func take_damage(amount: float, from: Vector3, at: Vector3) -> bool:
	if state == State.DEAD:
		return false
	if at.y - global_position.y > 1.5:
		amount *= 2.0                     # head shot
	if not multiplayer.is_server():
		_server_damage.rpc_id(1, amount, from)
		return health - amount <= 0.0     # predicted, for the hit marker only
	return _apply_damage(amount, from)


@rpc("any_peer", "call_remote", "reliable")
func _server_damage(amount: float, from: Vector3) -> void:
	if multiplayer.is_server() and state != State.DEAD:
		_apply_damage(clampf(amount, 0.0, 120.0), from)


func _apply_damage(amount: float, from: Vector3) -> bool:
	health -= amount
	if health <= 0.0:
		_server_die()
		return true
	_known = from
	if not _sees:
		_enter(State.ALERT)
	_call_squad(from)
	return false


## A gunshot or a squad mate's call: investigate.
func hear(pos: Vector3) -> void:
	if state == State.DEAD or state == State.COMBAT:
		return
	_known = pos
	_enter(State.ALERT)


static func broadcast_noise(tree: SceneTree, pos: Vector3, radius: float) -> void:
	for n in tree.get_nodes_in_group("soldiers"):
		var s := n as Soldier
		if s and not s.is_dead() and s.global_position.distance_to(pos) < radius:
			s.hear(pos)


func _call_squad(pos: Vector3) -> void:
	for n in get_tree().get_nodes_in_group("soldiers"):
		var s := n as Soldier
		if s and s != self and not s.is_dead() and s.global_position.distance_to(global_position) < 40.0:
			s.hear(pos)


# ================================================================ state machine

func _enter(s: State) -> void:
	if state == State.DEAD:
		return
	var prev := state
	state = s
	net_state = s
	_state_t = 0.0
	match s:
		State.PATROL:
			_target = route[_route_i]
			_speed_want = WALK
		State.GUARD:
			_speed_want = 0.0
		State.ALERT:
			_speed_want = 0.0
			if prev in [State.PATROL, State.GUARD, State.RETURN]:
				_fx_radio.rpc()
		State.COMBAT:
			_seen_t = 0.0
			_lost_t = 0.0
			if prev != State.SEARCH:
				_fx_radio.rpc()
		State.SEARCH:
			_target = _leashed(_known) if not route.is_empty() else global_position
			_speed_want = RUN * 0.75
			_wait_t = 0.0
		State.RETURN:
			if route.is_empty():
				_target = post
			else:
				_route_i = _nearest_route_point()
				_target = route[_route_i]
			_speed_want = WALK


func _physics_process(delta: float) -> void:
	if benchmark_enabled:
		var started := Time.get_ticks_usec()
		_tick_ai(delta)
		benchmark_usec += Time.get_ticks_usec() - started
	else:
		_tick_ai(delta)


func _tick_ai(delta: float) -> void:
	if Game.state == Game.State.PAUSED or Game.state == Game.State.LOADING:
		return
	_player_scan_left -= delta
	if _player_scan_left <= 0.0 or not is_instance_valid(_player):
		_player_scan_left = 0.25
		_player = _closest_player()
	_player_dist = global_position.distance_to(_player.global_position) if _player else 999.0
	_sleeping = _player_dist > SLEEP_DIST
	if _flash_t > 0.0:
		_flash_t -= delta
		_flash.light_energy = 3.0 if _flash_t > 0.0 else 0.0
	if not multiplayer.is_server():
		return                            # clients: transform / state arrive through the synchronizer
	if state == State.DEAD:
		_corpse_update(delta)
		return
	if _sleeping or debug_freeze:
		return
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = THINK_NEAR if _player_dist < 90.0 else THINK_FAR
		_think()
	_state_t += delta
	_shot_cd -= delta
	_act(delta)
	_move(delta)


func _closest_player() -> PlayerController:
	var best: PlayerController = null
	var bd := INF
	for n in get_tree().get_nodes_in_group("players"):
		var p := n as PlayerController
		if p and not p.stats.dead:
			var d := p.global_position.distance_squared_to(global_position)
			if d < bd:
				bd = d
				best = p
	if best == null and Game.player:
		best = Game.player as PlayerController
	return best


func _player_valid() -> bool:
	return _player != null and not _player.stats.dead and Game.state != Game.State.INTRO and Game.state != Game.State.DEAD


## Perception, a few times per second.
func _think() -> void:
	var was := _sees
	_sees = false
	if not _player_valid():
		if state == State.COMBAT:
			_enter(State.RETURN)
		return
	var d := _player_dist
	var sight := SIGHT * (0.55 if _player.is_crouching else 1.0)
	if d < sight:
		var to := _player.global_position - global_position
		to.y = 0.0
		var look := Vector3(-sin(rotation.y), 0, -cos(rotation.y))
		var in_cone := look.dot(to.normalized()) > FOV_DOT or d < 5.0 or state == State.COMBAT
		if in_cone and _line_of_sight():
			_sees = true
	# footsteps close by
	if not _sees and d < (14.0 if _player.is_sprinting else 5.0) and not _player.is_crouching and _player.horizontal_speed() > 1.0:
		hear(_player.global_position)
	if _sees:
		_known = _player.global_position
		if state != State.COMBAT:
			_enter(State.COMBAT)
			_call_squad(_known)
	elif was and state == State.COMBAT:
		_lost_t = 0.0


func _line_of_sight() -> bool:
	var from := global_position + Vector3.UP * EYE
	var to := _player.head.camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, _excl([get_rid(), _player.get_rid()]))
	if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return true
	# head hidden: is the chest visible?
	q.to = _player.global_position + Vector3.UP * 1.0
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _act(delta: float) -> void:
	match state:
		State.PATROL:
			if _wait_t > 0.0:
				_wait_t -= delta
				_speed_want = 0.0
				_look_yaw = _scan_base + sin(_state_t * 0.8) * 0.9
			else:
				_speed_want = WALK
				if _flat_dist(_target) < 0.8:
					_route_i = (_route_i + 1) % route.size()
					_target = route[_route_i]
					if rng.randf() < 0.45:
						_wait_t = rng.randf_range(1.5, 4.0)
						_scan_base = rotation.y
		State.GUARD:
			_speed_want = 0.0
			_look_yaw = _scan_base + sin(_state_t * 0.35) * 1.1
			if _flat_dist(post) > 1.0:
				_target = post
				_speed_want = WALK
		State.ALERT:
			_speed_want = 0.0
			_face_point(_known)
			if _state_t > 1.6:
				_enter(State.SEARCH)
		State.COMBAT:
			_combat(delta)
		State.SEARCH:
			if route.is_empty() or _flat_dist(_target) < 1.2:
				_speed_want = 0.0
				_wait_t += delta
				_look_yaw = _scan_base + sin(_wait_t * 1.1) * 1.4
				if _wait_t < 0.1:
					_scan_base = rotation.y
				if _wait_t > 7.0:
					_enter(State.RETURN)
			elif _state_t > 20.0:
				_enter(State.RETURN)
		State.RETURN:
			if _flat_dist(_target) < 1.0:
				if route.is_empty():
					_scan_base = post_yaw
					_enter(State.GUARD)
				else:
					_enter(State.PATROL)
	aim_pitch = lerpf(aim_pitch, _wanted_pitch(), delta * 6.0)


func _combat(delta: float) -> void:
	if _sees:
		_seen_t += delta
		_lost_t = 0.0
		_known = _player.global_position
	else:
		_lost_t += delta
		if _lost_t > 1.5:
			_enter(State.SEARCH)
			return
	_face_point(_known)
	var g: Dictionary = GUNS[gun]
	var d := _player_dist
	# close in when out of range (within the leash), back off a little when crowded, otherwise hold and shoot
	var to_center := Vector2(global_position.x - monument_center.x, global_position.z - monument_center.z).length()
	if (d > g.range * 0.8 or not _sees) and to_center < LEASH and not route.is_empty():
		_target = _leashed(_known)
		_speed_want = RUN if d > g.range else WALK
	elif d < 3.0 and not route.is_empty():
		_target = global_position + (global_position - _player.global_position).normalized() * 3.0
		_speed_want = WALK
	else:
		_speed_want = 0.0
	# reaction time before the first shot, then bursts
	if _sees and _seen_t > 0.75 and d < g.range and _shot_cd <= 0.0 and _facing_error() < 0.35 and _player_valid():
		if _burst_left <= 0:
			_burst_left = rng.randi_range(g.burst.x, g.burst.y)
		_fire()
		_burst_left -= 1
		_shot_cd = g.interval if _burst_left > 0 else rng.randf_range(g.pause.x, g.pause.y)


func _fire() -> void:
	var g: Dictionary = GUNS[gun]
	var from := _muzzle.global_position if _muzzle else global_position + Vector3.UP * 1.4
	var aim := _player.global_position + Vector3.UP * rng.randf_range(0.9, 1.5)
	var dir := (aim - from).normalized()
	var d := _player_dist
	var moving := clampf(_player.horizontal_speed() / 5.0, 0.0, 1.0)
	var cone: float = g.spread + 0.022 * moving + clampf(d / 400.0, 0.0, 0.05) + (0.045 if _seen_t < 2.2 else 0.0)
	if _player.is_crouching:
		cone *= 1.15
	var space := get_world_3d().direct_space_state
	var dmg := 0.0
	var rng_m: float = g.range
	var end := from + dir * rng_m
	var near_miss := false
	for k in int(g.pellets):
		var pd := _spread(dir, cone)
		var q := PhysicsRayQueryParameters3D.create(from, from + pd * rng_m, 1, _excl([get_rid()]))
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			near_miss = near_miss or _passes_near(from, pd, _player.head.camera.global_position, 1.6)
			continue
		if k == 0:
			end = hit.position
		if hit.collider == _player:
			dmg += rng.randf_range(g.damage.x, g.damage.y) * (1.0 if d < g.range * 0.5 else 0.75)
		else:
			near_miss = near_miss or _passes_near(from, pd, _player.head.camera.global_position, 1.6)
			if k < 2:
				_fx_impact.rpc(hit.position, hit.normal)
	shots_fired += 1
	if dmg > 0.0:
		shots_hit += 1
		_player.stats.damage(dmg, global_position, {"kind": "soldier", "name": "Military soldier"})
	_fx_fire.rpc(end, near_miss and dmg <= 0.0)


static func _excl(base: Array) -> Array[RID]:
	var out: Array[RID] = []
	out.assign(base)
	out.append_array(MilitaryMonument.see_through)
	return out


static func _passes_near(from: Vector3, dir: Vector3, p: Vector3, r: float) -> bool:
	var t := (p - from).dot(dir)
	return t > 0.0 and (from + dir * t).distance_to(p) < r


func _spread(fwd: Vector3, cone: float) -> Vector3:
	var side := fwd.cross(Vector3.UP).normalized()
	var up := side.cross(fwd).normalized()
	var r := sqrt(rng.randf()) * cone
	var a := rng.randf() * TAU
	return (fwd + side * cos(a) * r + up * sin(a) * r).normalized()


func _wanted_pitch() -> float:
	if state == State.COMBAT and _player:
		var from := global_position + Vector3.UP * 1.4
		var to := _player.global_position + Vector3.UP * 1.1
		return atan2(to.y - from.y, Vector2(to.x - from.x, to.z - from.z).length())
	return -0.25 if state in [State.PATROL, State.GUARD, State.RETURN] else 0.0


func _facing_error() -> float:
	var to := _known - global_position
	return absf(wrapf(atan2(-to.x, -to.z) - rotation.y, -PI, PI))


func _face_point(p: Vector3) -> void:
	var to := p - global_position
	if Vector2(to.x, to.z).length() > 0.2:
		_look_yaw = atan2(-to.x, -to.z)


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func _leashed(p: Vector3) -> Vector3:
	var off := Vector2(p.x - monument_center.x, p.z - monument_center.z)
	if off.length() > LEASH - 4.0:
		off = off.normalized() * (LEASH - 4.0)
	return Vector3(monument_center.x + off.x, p.y, monument_center.z + off.y)


func _nearest_route_point() -> int:
	var best := 0
	var bd := INF
	for i in route.size():
		var d := route[i].distance_squared_to(global_position)
		if d < bd:
			bd = d
			best = i
	return best


func _move(delta: float) -> void:
	var desired := Vector3.ZERO
	_steer_left -= delta
	if _speed_want > 0.05:
		var to := _target - global_position
		to.y = 0.0
		if to.length() > 0.3:
			desired = to.normalized()
	# stuck: barely moved while trying to walk -> short detour
	_stuck_t += delta
	if _stuck_t > 1.0:
		if _speed_want > 1.0 and _flat_dist(_stuck_from) < 0.3:
			_detour = Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
			_detour_t = 0.8
			if state == State.SEARCH:
				_target = global_position      # give up on reaching that exact spot, look around here
		_stuck_t = 0.0
		_stuck_from = global_position
	if _detour_t > 0.0:
		_detour_t -= delta
		desired = _detour
	if desired != Vector3.ZERO:
		if _steer_left <= 0.0 or _steer_input.dot(desired) < 0.86:
			_steer_input = desired
			_steer_output = _steer(desired)
			_steer_left = 0.085 if _player_dist < 55.0 else 0.15
		desired = _steer_output
	else:
		_steer_left = 0.0
	var hv := Vector3(velocity.x, 0, velocity.z).move_toward(desired * _speed_want, 10.0 * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
	# body yaw: toward the movement unless fighting / scanning
	if hv.length() > 0.4 and state != State.COMBAT and state != State.ALERT:
		_look_yaw = atan2(-hv.x, -hv.z)
	rotation.y = lerp_angle(rotation.y, _look_yaw, clampf(delta * 6.0, 0.0, 1.0))
	if not is_on_floor() or hv.length_squared() > 0.0001 or desired != Vector3.ZERO:
		move_and_slide()


## Feeler rays at waist height bend the wanted direction around walls, crates and barrels.
func _steer(dir: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3.UP * 0.8
	var best := dir
	var best_score := -INF
	for a in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:
		var d := dir.rotated(Vector3.UP, a)
		var q := PhysicsRayQueryParameters3D.create(from, from + d * 1.6, 1, [get_rid()])
		var hit := space.intersect_ray(q)
		if hit.is_empty() and a == 0.0:
			return dir
		var clear := 1.6 if hit.is_empty() else from.distance_to(hit.position)
		var score := clear / 1.6 - absf(a) * 0.3
		if score > best_score:
			best_score = score
			best = d
	return best


# ================================================================ animation (every peer)

func _process(delta: float) -> void:
	if benchmark_enabled:
		var started := Time.get_ticks_usec()
		_tick_pose(delta)
		benchmark_usec += Time.get_ticks_usec() - started
	else:
		_tick_pose(delta)


func _tick_pose(delta: float) -> void:
	if _skel == null or Game.state == Game.State.PAUSED or _sleeping:
		return
	if not multiplayer.is_server():
		state = net_state as State
	if state == State.DEAD:
		if _death_t >= 0.0:
			_death_t += delta
			_play_death(_death_t)
		return
	# Cap pose solves independently of the display refresh rate. The host's movement and shot timers stay at physics rate.
	_pose_elapsed += delta
	var pose_interval := 1.0 / 15.0 if _player_dist > 65.0 else (1.0 / 42.0 if state == State.COMBAT else 1.0 / 30.0)
	if _pose_elapsed < pose_interval:
		return
	var elapsed := _pose_elapsed
	_pose_elapsed = 0.0
	# model space: the model faces +Z (turned PI under the body), +X is his left
	var local_v := global_transform.basis.inverse() * velocity
	var model_v := Vector3(-local_v.x, 0.0, -local_v.z)
	var raised := state in [State.COMBAT, State.ALERT, State.SEARCH]
	_raise = move_toward(_raise, 1.0 if raised else 0.0, elapsed * 3.0)
	var pose := _loco.update(elapsed, model_v, is_on_floor(), 0.0)
	UalLocomotion.look_pitch(pose, clampf(aim_pitch, -0.7, 0.7) * lerpf(0.2, 0.75, _raise), 0.6)
	_retarget.apply(pose)
	_pose_rifle()


## Long gun held in both hands, placed from the posed body (skeleton space: +Z forward, +X his left):
##   shouldered (combat): sights level with the right eye, cheek on the stock, butt in the shoulder pocket
##   low ready (patrol):  butt against the right chest, muzzle down and a little across the body
## The right hand takes the pistol grip, the left the handguard (HoldProfiles grips), fingers curled around them.
func _pose_rifle() -> void:
	var p := clampf(aim_pitch, -0.7, 0.7)
	var head := _skel.get_bone_global_pose(_skel.find_bone("head"))
	var shoulder := _skel.get_bone_global_pose(_skel.find_bone("upperarm_r")).origin
	var eye := head.origin + head.basis * Vector3(-0.034, 0.075, 0.095)
	# shouldered
	var f_aim := Vector3(0.0, sin(p), cos(p))
	var b_aim := HoldProfiles.gun_pose(Vector3.ZERO, f_aim, Vector3.UP).basis
	var rear: Vector3 = Vector3(0, 0.0875, -0.215) if gun != "shotgun" else Vector3(0, 0.06, -0.10)
	var aim_xf := Transform3D(b_aim, eye + f_aim * 0.27 - b_aim * rear)
	# low ready
	var f_low := Vector3(0.28, -0.62, 0.75).normalized()
	var b_low := HoldProfiles.gun_pose(Vector3.ZERO, f_low, Vector3(-0.35, 1, 0.3)).basis
	var butt := shoulder + Vector3(0.07, -0.13, 0.13)
	var low_xf := Transform3D(b_low, butt - b_low * Vector3(0, -0.02, 0.33))
	var item := low_xf.interpolate_with(aim_xf, smoothstep(0.0, 1.0, _raise))
	var grips: Dictionary = _hold.grips
	var poles: Dictionary = _hold.poles
	_rig.solve_arm("r", item * (grips.r as Transform3D), poles.r, 0.55, true)
	_rig.solve_arm("l", item * (grips.l as Transform3D), poles.l, 0.55, true)
	_rig.curl("r", _hold.curls.r, _hold.styles.r)
	_rig.curl("l", _hold.curls.l, _hold.styles.l)
	# the gun follows the right palm exactly (no gap between hand and grip)
	_gun_node.transform = _skel.transform * (_rig.palm_xf("r") * (grips.r as Transform3D).affine_inverse())
	_retarget.sync_followers()
	_visual.rotation.y = 0.0


func _play_death(t: float) -> void:
	var length := UalLibrary.clip_length(&"Death01")
	_retarget.apply(UalLibrary.sample(&"Death01", minf(t, length)))
	if t >= length:
		_death_t = -1.0   # final pose stays on the skeleton


# ================================================================ effects (RPC to every peer)

@rpc("authority", "call_local", "unreliable")
func _fx_fire(end: Vector3, whiz: bool) -> void:
	var g: Dictionary = GUNS[gun]
	var from := _muzzle.global_position if _muzzle else global_position + Vector3.UP * 1.4
	Sfx.play_at(g.sound, from, 2.0, 0.06)
	_flash_t = 0.05
	ImpactFX.dust(get_tree().current_scene, from, (end - from).normalized())
	if whiz and Game.player and (Game.player as Node3D).global_position.distance_to(from) > 4.0:
		Sfx.play_at("bullet_whiz", (Game.player as PlayerController).head.camera.global_position + (from - end).normalized() * 0.5, -2.0, 0.1)


@rpc("authority", "call_local", "unreliable")
func _fx_impact(at: Vector3, normal: Vector3) -> void:
	ImpactFX.dust(get_tree().current_scene, at, normal)
	Sfx.play_at("bullet_hit", at, -6.0, 0.1)


@rpc("authority", "call_local", "reliable")
func _fx_radio() -> void:
	Sfx.play_at("radio_squelch", global_position + Vector3.UP * 1.5, 0.0, 0.05)


# ================================================================ death and the body

func _server_die() -> void:
	health = 0.0
	inventory.slots.fill(null)
	for e in MilitaryLoot.roll(MilitaryLoot.Kind.SOLDIER, false, rng):
		inventory.add_item(e[0], e[1], e[2])
	_corpse_t = CORPSE_TIME
	_fx_die.rpc(inventory.slots.duplicate(true))


@rpc("authority", "call_local", "reliable")
func _fx_die(contents: Array) -> void:
	state = State.DEAD
	net_state = State.DEAD
	velocity = Vector3.ZERO
	if not multiplayer.is_server():
		for i in mini(contents.size(), inventory.slots.size()):
			inventory.slots[i] = contents[i]
	# low lying collision: still hit by the interaction ray (creatures layer), the player walks over it
	var cs := get_node("Body") as CollisionShape3D
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 0.35, 1.8)
	cs.shape = box
	cs.position = Vector3(0, 0.18, 0.75)
	collision_mask = 1
	ImpactFX.blood(get_tree().current_scene, global_position + Vector3.UP * 1.1, Vector3.UP)
	# drop the rifle beside him, relax the arms, fall backwards
	var at := _gun_node.global_transform
	_gun_node.get_parent().remove_child(_gun_node)
	get_parent().add_child(_gun_node)
	_gun_node.global_transform = at
	var rest := global_position + global_basis.x * 0.8 + Vector3.UP * 0.05
	var tg := create_tween()
	tg.tween_property(_gun_node, "global_position", rest, 0.5).set_ease(Tween.EASE_IN)
	tg.parallel().tween_property(_gun_node, "rotation", Vector3(0, rotation.y + 1.3, PI / 2), 0.5)
	# fall with the library's death animation (played in _process), the thud when he hits the ground
	for side in ["l", "r"]:
		_rig.curl(side, [], &"relaxed")
	_visual.rotation.y = 0.0
	_death_t = 0.0
	_play_death(0.0)
	get_tree().create_timer(UalLibrary.clip_length(&"Death01") * 0.6).timeout.connect(
		func(): Sfx.play_at("body_fall", global_position, 0.0, 0.05))
	_flash.light_energy = 0.0


func _corpse_update(delta: float) -> void:
	if looter != 0 or Game.container == self:
		return
	_corpse_t -= delta
	if _corpse_t <= 0.0 or (_is_empty() and _corpse_t < CORPSE_TIME - 45.0):
		_fx_despawn.rpc()


@rpc("authority", "call_local", "reliable")
func _fx_despawn() -> void:
	collision_layer = 0
	var tw := create_tween()
	tw.tween_property(_visual, "position:y", -0.6, 2.0).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_gun_node, "position:y", _gun_node.position.y - 0.4, 2.0)
	tw.tween_callback(_gun_node.queue_free)
	tw.tween_callback(queue_free)


func _is_empty() -> bool:
	for s in inventory.slots:
		if s != null:
			return false
	return true


func can_interact() -> bool:
	return state == State.DEAD and collision_layer != 0


func interact_prompt() -> String:
	return "Search %s%s" % [display_name, "  (empty)" if _is_empty() else ""]


func interact(_who: PlayerInteraction) -> void:
	if multiplayer.is_server():
		if _try_lock(multiplayer.get_unique_id()):
			_open_locally()
		else:
			Game.toast("Someone is already searching this body", null, Game.Note.WARN)
	else:
		_request_open.rpc_id(1)


func _open_locally() -> void:
	Sfx.play("cloth", -4.0)
	Game.open_container(self)


func _try_lock(peer: int) -> bool:
	if looter != 0 and looter != peer and (looter == 1 or looter in multiplayer.get_peers()):
		return false
	looter = peer
	return true


@rpc("any_peer", "call_remote", "reliable")
func _request_open() -> void:
	if multiplayer.is_server() and state == State.DEAD and _try_lock(multiplayer.get_remote_sender_id()):
		_grant_open.rpc_id(multiplayer.get_remote_sender_id())


@rpc("authority", "call_remote", "reliable")
func _grant_open() -> void:
	_open_locally()


@rpc("any_peer", "call_remote", "reliable")
func _request_release() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == looter:
		looter = 0


func on_closed() -> void:
	if multiplayer.is_server():
		looter = 0
	else:
		_request_release.rpc_id(1)
