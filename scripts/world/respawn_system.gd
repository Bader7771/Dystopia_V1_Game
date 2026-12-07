class_name RespawnSystem
extends Node
## Death, the dropped backpack, beach respawns and sleeping bags (node "Respawn" under World: the same path on
## every peer, so its RPCs line up).
##
## Server-authoritative (the host, or the single-player game through Godot's offline peer):
##   * a death becomes a numbered death event: the dead player's items go into ONE DeathBackpack at the spot,
##     spawned on every peer. A peer with an unresolved death cannot die again (no second drop) and each event
##     allows exactly one respawn;
##   * the respawn choice ("beach" or one of the player's own sleeping bags) is validated here: the event must
##     belong to the asking peer and be unused, a bag must exist, belong to that player and still be safe;
##   * sleeping bags are placed / picked up only here, kept in `bags`, sent to peers that join later and saved to
##     SAVE_PATH so they survive reconnections and restarts. Owner = the player's name (peer ids change between
##     sessions).
## A client only learns about its own death and its own bags: other players' bags and positions are never sent.

signal respawn_options(info: Dictionary)   ## local player: death event ready -> open the respawn map
signal respawned(xf: Transform3D)          ## local player: the server granted a respawn here
signal place_result(ok: bool, reason: String)
signal bags_changed

const SAVE_PATH := "user://saves/island_1337.json"   ## the island is always generated from seed 1337
const SAVE_VERSION := 1
const MAX_BAGS_PER_PLAYER := 6
const BAG_SCENE_NAME := "SleepingBag_%d"

var world: World
var beach := BeachSpawns.new()
var bags := {}                    ## bag id -> SleepingBag (on every peer that knows it)
var save_path := SAVE_PATH
var _rng := RandomNumberGenerator.new()
var _deaths := {}                 ## server: death id -> {peer, owner, pos, cause, used}
var _open_death := {}             ## server: peer -> unresolved death id
var _next_death := 1
var _next_bag := 1
var _names := {}                  ## server: peer -> player name


## The RespawnSystem of the running world (null before the world is built).
static func find(from: Node) -> RespawnSystem:
	var scene := from.get_tree().current_scene if from.is_inside_tree() else null
	return scene.get_node_or_null("World/Respawn") as RespawnSystem if scene else null


func setup(p_world: World, grid: SpatialGrid, tree_grid: SpatialGrid) -> void:
	world = p_world
	name = "Respawn"
	_rng.seed = hash(Game.session_seed + 7177)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save="):
			save_path = a.get_slice("=", 1)
	var t := Time.get_ticks_msec()
	beach.build(world.map, grid, tree_grid)
	print("[Respawn] %d beach spawn points in %d ms" % [beach.points.size(), Time.get_ticks_msec() - t])


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.connected_to_server.connect(func(): register_player.rpc_id(1, Game.player_name))
	if multiplayer.is_server():
		load_bags()


# ================================================================ identity

func owner_key(peer: int) -> String:
	if peer == multiplayer.get_unique_id() and multiplayer.is_server():
		return Game.player_name
	return _names.get(peer, "peer_%d" % peer)


@rpc("any_peer", "call_remote", "reliable")
func register_player(player_name: String) -> void:
	if multiplayer.is_server():
		_names[multiplayer.get_remote_sender_id()] = player_name.strip_edges().left(24)


func _on_peer_connected(peer: int) -> void:
	if multiplayer.is_server():
		# a joining (or reconnecting) peer learns where its own bags are once it has told us its name
		get_tree().create_timer(1.0).timeout.connect(func(): _send_bags(peer))


# ================================================================ death

## Local player died. `slots` is every inventory slot (hotbar, backpack and worn equipment).
func report_death(pos: Vector3, yaw: float, slots: Array, cause: Dictionary) -> void:
	if multiplayer.is_server():
		server_player_died(multiplayer.get_unique_id(), pos, yaw, slots, cause)
	else:
		_request_death.rpc_id(1, pos, yaw, slots, cause)


@rpc("any_peer", "call_remote", "reliable")
func _request_death(pos: Vector3, yaw: float, slots: Array, cause: Dictionary) -> void:
	if multiplayer.is_server():
		server_player_died(multiplayer.get_remote_sender_id(), pos, yaw, slots, cause)


## Server: one death event per death. Returns its id (0 if refused: the peer is already dead).
func server_player_died(peer: int, pos: Vector3, yaw: float, slots: Array, cause: Dictionary) -> int:
	if not multiplayer.is_server():
		return 0
	if _open_death.has(peer):
		return 0
	var id := _next_death
	_next_death += 1
	var who := owner_key(peer)
	var clean := _clean_slots(slots)
	_deaths[id] = {"peer": peer, "owner": who, "pos": pos, "cause": cause, "used": false}
	_open_death[peer] = id
	if not clean.is_empty():
		var ground := pos
		if world and world.map:
			ground.y = maxf(world.map.height_at(pos.x, pos.z), pos.y - 1.5)
		_spawn_backpack.rpc(id, ground, yaw, clean, who)
	var info := {"death_id": id, "pos": pos, "cause": cause, "bags": _bag_list(who)}
	if peer == multiplayer.get_unique_id():
		_death_info(info)
	else:
		_death_info.rpc_id(peer, info)
	return id


## Only real items go into the backpack (ids the game knows, positive quantities).
func _clean_slots(slots: Array) -> Array:
	var out: Array = []
	for s in slots:
		if s is Dictionary and s.has("id") and s.has("qty") and Items.get_item(StringName(s.id)) != null and int(s.qty) > 0:
			var d: Dictionary = s.duplicate(true)
			d.id = StringName(s.id)
			d.qty = int(s.qty)
			out.append(d)
	return out


@rpc("authority", "call_local", "reliable")
func _spawn_backpack(death_id: int, pos: Vector3, yaw: float, contents: Array, owner_name: String) -> void:
	var pack := DeathBackpack.new()
	pack.name = "DeathPack_%d" % death_id        # stable name: the RPC path is the same on every peer
	pack.setup_pack(death_id, owner_name, contents)
	add_child(pack)
	pack.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)


@rpc("authority", "call_remote", "reliable")
func _death_info(info: Dictionary) -> void:
	respawn_options.emit(info)


## Human readable cause for the respawn map. Unknown or missing causes stay neutral.
static func describe_cause(cause: Dictionary) -> String:
	var kind := str(cause.get("kind", ""))
	var nm := str(cause.get("name", "")).strip_edges()
	match kind:
		"player":
			return "Killed by %s" % nm if nm != "" else "Killed by another player"
		"soldier":
			return "Killed by a military soldier"
		"wolf", "bear":
			return "Killed by a %s" % kind
		"animal":
			return "Killed by a %s" % nm.to_lower() if nm != "" else "Killed by an animal"
		"fall":
			return "Died from a fall"
		"starvation":
			return "Starved to death"
		"thirst":
			return "Died of thirst"
		"radiation":
			return "Died of radiation poisoning"
	return "Cause of death unknown"


# ================================================================ respawn

## Local player: respawn for `death_id` at the beach (bag_id 0) or at one of his sleeping bags.
func request_respawn(death_id: int, bag_id: int) -> void:
	if multiplayer.is_server():
		_server_respawn(multiplayer.get_unique_id(), death_id, bag_id)
	else:
		_request_respawn.rpc_id(1, death_id, bag_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_respawn(death_id: int, bag_id: int) -> void:
	if multiplayer.is_server():
		_server_respawn(multiplayer.get_remote_sender_id(), death_id, bag_id)


func _server_respawn(peer: int, death_id: int, bag_id: int) -> void:
	var d = _deaths.get(death_id)
	var deny := ""
	if d == null or d.peer != peer:
		deny = "Invalid death"
	elif d.used:
		deny = "Already respawned"
	var xf := Transform3D.IDENTITY
	if deny == "":
		if bag_id != 0:
			var bag: SleepingBag = bags.get(bag_id)
			if bag == null or not is_instance_valid(bag) or bag.owner_key != d.owner:
				deny = "That sleeping bag is gone"
			else:
				var r := bag_respawn_transform(bag)
				if r.is_empty():
					deny = "That sleeping bag is blocked or unsafe"
				else:
					xf = r.xf
		else:
			xf = beach.pick(_rng, get_tree(), world.get_world_3d().direct_space_state if world else null)
	if deny != "":
		# refresh the client's choices (a bag may have been destroyed meanwhile)
		var info := {"death_id": death_id, "pos": d.pos if d else Vector3.ZERO, "cause": d.cause if d else {},
			"bags": _bag_list(d.owner) if d else [], "error": deny}
		if peer == multiplayer.get_unique_id():
			_death_info(info)
		else:
			_death_info.rpc_id(peer, info)
		return
	d.used = true
	_open_death.erase(peer)
	if peer == multiplayer.get_unique_id():
		_grant_respawn(xf)
	else:
		_grant_respawn.rpc_id(peer, xf)


@rpc("authority", "call_remote", "reliable")
func _grant_respawn(xf: Transform3D) -> void:
	respawned.emit(xf)


## Standing spot next to a bag: beside it (either side), then at its head / foot end. {} if none is free and safe.
func bag_respawn_transform(bag: SleepingBag) -> Dictionary:
	var space := bag.get_world_3d().direct_space_state
	var b := bag.global_basis
	var o := bag.global_position
	for off in [b.x * 1.15, -b.x * 1.15, b.z * 1.6, -b.z * 1.6, b.x * 1.6 + b.z * 0.6, -b.x * 1.6 - b.z * 0.6]:
		var p: Vector3 = o + off
		if world and world.map:
			p.y = world.map.height_at(p.x, p.z)
			if p.y < IslandMap.SEA_LEVEL + 0.2:
				continue
		p.y += 0.05
		var xf := Transform3D(b, p)
		if BeachSpawns.is_safe_now(xf, get_tree(), space):
			return {"xf": xf}
	return {}


# ================================================================ sleeping bags

func _bag_list(owner: String) -> Array:
	var out: Array = []
	for id in bags:
		var b: SleepingBag = bags[id]
		if is_instance_valid(b) and b.owner_key == owner:
			out.append({"id": id, "pos": b.global_position, "yaw": b.global_rotation.y})
	return out


func my_bags() -> Array:
	return _bag_list(Game.player_name)


## Local player: place a sleeping bag (the item is already taken from his inventory; given back if refused).
func request_place(xf: Transform3D) -> void:
	if multiplayer.is_server():
		var reason := _server_place(multiplayer.get_unique_id(), xf)
		place_result.emit(reason == "", reason)
	else:
		_request_place.rpc_id(1, xf)


@rpc("any_peer", "call_remote", "reliable")
func _request_place(xf: Transform3D) -> void:
	if multiplayer.is_server():
		var peer := multiplayer.get_remote_sender_id()
		var reason := _server_place(peer, xf)
		_place_reply.rpc_id(peer, reason == "", reason)


@rpc("authority", "call_remote", "reliable")
func _place_reply(ok: bool, reason: String) -> void:
	place_result.emit(ok, reason)


func _server_place(peer: int, xf: Transform3D) -> String:
	var who := owner_key(peer)
	if _open_death.has(peer):
		return "You are dead"
	if _bag_list(who).size() >= MAX_BAGS_PER_PLAYER:
		return "You already have %d sleeping bags" % MAX_BAGS_PER_PLAYER
	var reason := SleepingBag.check_spot(world, xf, world.get_world_3d().direct_space_state)
	if reason != "":
		return reason
	var id := _next_bag
	_next_bag += 1
	_spawn_bag.rpc(id, xf.origin, xf.basis.get_euler().y, who, int(Time.get_unix_time_from_system()))
	save_bags()
	return ""


@rpc("authority", "call_local", "reliable")
func _spawn_bag(id: int, pos: Vector3, yaw: float, owner: String, placed_at: int) -> void:
	if bags.has(id) and is_instance_valid(bags[id]):
		return
	var b := SleepingBag.new()
	b.name = BAG_SCENE_NAME % id
	b.bag_id = id
	b.owner_key = owner
	b.placed_at = placed_at
	add_child(b)
	b.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	bags[id] = b
	_next_bag = maxi(_next_bag, id + 1)
	bags_changed.emit()


## Owner picks his bag up again (or the server removes a destroyed one): it stops being a respawn point.
func request_pickup(bag_id: int) -> void:
	if multiplayer.is_server():
		var ok := server_remove_bag(bag_id, owner_key(multiplayer.get_unique_id()))
		if ok:
			_return_bag_item()
	else:
		_request_pickup.rpc_id(1, bag_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_pickup(bag_id: int) -> void:
	if multiplayer.is_server():
		var peer := multiplayer.get_remote_sender_id()
		if server_remove_bag(bag_id, owner_key(peer)):
			_pickup_granted.rpc_id(peer)


@rpc("authority", "call_remote", "reliable")
func _pickup_granted() -> void:
	_return_bag_item()


func _return_bag_item() -> void:
	if Game.player:
		var inter := Game.player.get_node("Interaction") as PlayerInteraction
		var got := inter.give(&"sleeping_bag", 1)
		if got < 1:
			inter.spawn_dropped_item(&"sleeping_bag", 1, {})


## Server: remove a bag. `by_owner` = "" removes it regardless of owner (destroyed).
func server_remove_bag(bag_id: int, by_owner := "") -> bool:
	if not multiplayer.is_server():
		return false
	var b: SleepingBag = bags.get(bag_id)
	if b == null or not is_instance_valid(b):
		bags.erase(bag_id)
		return false
	if by_owner != "" and b.owner_key != by_owner:
		return false
	_remove_bag.rpc(bag_id)
	save_bags()
	return true


@rpc("authority", "call_local", "reliable")
func _remove_bag(bag_id: int) -> void:
	var b: SleepingBag = bags.get(bag_id)
	bags.erase(bag_id)
	if b and is_instance_valid(b):
		b.queue_free()
	bags_changed.emit()


## A joining peer gets the bags it owns (nobody else's: their spots stay secret).
func _send_bags(peer: int) -> void:
	if not peer in multiplayer.get_peers():
		return
	for e in _bag_list(owner_key(peer)):
		var b: SleepingBag = bags[e.id]
		_spawn_bag.rpc_id(peer, e.id, b.global_position, b.global_rotation.y, b.owner_key, b.placed_at)


# ================================================================ persistence

func save_bags() -> void:
	if not multiplayer.is_server():
		return
	var list: Array = []
	for id in bags:
		var b: SleepingBag = bags[id]
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			var p := b.global_position
			list.append({"id": id, "owner": b.owner_key, "pos": [p.x, p.y, p.z], "yaw": b.global_rotation.y,
				"placed": b.placed_at})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_path.get_base_dir()))
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("[Respawn] cannot write %s" % save_path)
		return
	f.store_string(JSON.stringify({"version": SAVE_VERSION, "next_bag": _next_bag, "bags": list}, "\t"))


func load_bags() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not (data is Dictionary) or not (data.get("bags") is Array):
		push_warning("[Respawn] ignoring unreadable save %s" % save_path)
		return
	_next_bag = maxi(_next_bag, int(data.get("next_bag", 1)))
	var n := 0
	for e in data.bags:
		if not (e is Dictionary and e.get("pos") is Array and (e.pos as Array).size() == 3):
			continue
		var pos := Vector3(float(e.pos[0]), float(e.pos[1]), float(e.pos[2]))
		_spawn_bag(int(e.id), pos, float(e.get("yaw", 0.0)), str(e.get("owner", "")), int(e.get("placed", 0)))
		n += 1
	print("[Respawn] loaded %d sleeping bags from %s" % [n, save_path])
