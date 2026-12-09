class_name WorldStreamer
extends Node
## Streams the island around the players, the way GTA III streamed Liberty City, adapted to Godot and this game.
##
## The island is cut into 8 x 8 chunks of 64 m (the terrain chunk grid). Every chunk knows its terrain LOD meshes, its
## vegetation / stone MultiMeshes and its colliders (scanned props, tree trunks, medium rocks, stone deposits).
## What streams and how:
##   rendering  - terrain chunks have three LOD meshes (1, 2, 4 m grid); vegetation, stones and props already fade
##                by distance. Godot evaluates those visibility ranges on the render thread, so nothing is toggled
##                from script.
##   collision  - a chunk's static bodies are in the physics space only while somebody is within ACTIVE_IN m of
##                it (removed beyond ACTIVE_OUT: hysteresis). The terrain heightmap collider is never removed.
##   wildlife   - animals further than ANIMAL_OUT m from every player are suspended (no processing), resumed
##                within ANIMAL_IN m. Their state stays on the node, so nothing is reset.
##   monument   - its detail layer is loaded on a worker thread on approach and freed far away (MilitaryMonument).
## Gameplay state is never streamed out: crates, soldiers, trees, deposits and pickups keep their nodes and
## objects for the whole session, so unloading can never respawn loot, revive NPCs or regrow resources.
##
## Focus points are every node in the "players" group (on a server: everybody, so one player's movement never
## unloads what another needs), each player's position 1.5 s ahead (prefetch in the direction of travel), and this
## peer's own camera. Collider switches go through a queue with a per-frame time budget, nearest first; a chunk
## somebody is standing in (or about to) is switched on at once.

const CHUNK := 64.0
const GRID := 8                             ## IslandMap.SIZE / CHUNK
const NEAR_IN := 64.0                       ## tiers by distance from the nearest focus point to the chunk's square
const NEAR_OUT := 88.0
const ACTIVE_IN := 160.0
const ACTIVE_OUT := 200.0
const URGENT := 24.0                        ## a chunk this close with its colliders off: switch it on immediately
const ANIMAL_IN := 128.0
const ANIMAL_OUT := 150.0
const PREDICT_SEC := 1.5
const PREDICT_MAX := 60.0
const TICK := 0.2
const BUDGET_USEC := 1200

enum Tier { FAR, MEDIUM, NEAR }


class Chunk:
	var coord: Vector2i
	var rect: Rect2
	var tier := Tier.NEAR
	var colliders_on := true
	var queued := false
	var terrain: Array = []                 ## MeshInstance3D per LOD
	var multimeshes: Array = []             ## vegetation and stone MultiMeshInstance3D whose instances sit here
	var meshes := 0                         ## scanned props / deposits drawn here
	var bodies: Array = []                  ## CollisionObject3D switched with the chunk
	var shapes := 0


var enabled := true
var world: World
var chunks := {}                            ## Vector2i -> Chunk
var switches := 0                           ## stats: collider switches done (on + off)
var last_switch_usec := 0
var max_switch_usec := 0
var _queue: Array = []
var _tick_t := 0.0
var _suspended := {}                        ## Animal -> health when suspended
var frame_log: Array[String] = []           ## what streaming did this frame (hitch diagnostics in tests)


static func disabled_by_args() -> bool:
	return "--no-streaming" in OS.get_cmdline_user_args()


func setup(w: World) -> void:
	world = w
	name = "Streamer"
	enabled = not disabled_by_args()
	for cz in GRID:
		for cx in GRID:
			var c := Chunk.new()
			c.coord = Vector2i(cx, cz)
			c.rect = Rect2(cx * CHUNK - IslandMap.HALF, cz * CHUNK - IslandMap.HALF, CHUNK, CHUNK)
			chunks[c.coord] = c
	for key in world.terrain.chunk_nodes:
		chunk_at_coord(key).terrain = world.terrain.chunk_nodes[key]
	for root in [world.vegetation, world.stones]:
		for n in root.get_children():
			if n is MultiMeshInstance3D:
				var mm := (n as MultiMeshInstance3D).multimesh
				if mm.instance_count > 0:
					chunk_at(mm.get_instance_transform(0).origin).multimeshes.append(n)
			elif n is StaticBody3D:
				_register_body(n)                 # TreeColliders_x_z / RockColliders_x_z
	for body in world.props.find_children("*", "StaticBody3D", true, false):
		_register_body(body)
		chunk_at((body as Node3D).global_position).meshes += 1
	for d in world.resources.deposits:
		_register_body(d.body)
		chunk_at(d.body.global_position).meshes += 1
	var camp := world.loot.get_node_or_null("AbandonedCamp")
	if camp:
		for body in camp.find_children("*", "StaticBody3D", true, false):
			_register_body(body)
	var shapes := 0
	var bodies := 0
	for c: Chunk in chunks.values():
		shapes += c.shapes
		bodies += c.bodies.size()
	print("[Streamer] %s: %d chunks of %d m, %d streamed bodies (%d shapes)" % ["on" if enabled else "OFF (--no-streaming)",
		chunks.size(), int(CHUNK), bodies, shapes])


func chunk_at(p: Vector3) -> Chunk:
	return chunks[Vector2i(clampi(int(floor((p.x + IslandMap.HALF) / CHUNK)), 0, GRID - 1),
		clampi(int(floor((p.z + IslandMap.HALF) / CHUNK)), 0, GRID - 1))]


func chunk_at_coord(c: Vector2i) -> Chunk:
	return chunks[c]


## A body that holds many shapes (one chunk's tree trunks) sits at the origin: use the shapes' centre.
func _register_body(body: CollisionObject3D) -> void:
	var p := body.global_position
	var shapes := body.find_children("*", "CollisionShape3D", false, false)
	if body.position == Vector3.ZERO and shapes.size() > 0:
		p = Vector3.ZERO
		for cs: CollisionShape3D in shapes:
			p += cs.position
		p /= shapes.size()
	var c := chunk_at(p)
	c.bodies.append(body)
	c.shapes += shapes.size()


func register_construction(body: BuildingPiece) -> void:
	var chunk := chunk_at(body.global_position)
	chunk.bodies.append(body)
	chunk.shapes += body.get_child_count() - 1
	if not chunk.colliders_on:
		body.process_mode = Node.PROCESS_MODE_DISABLED


func unregister_construction(body: BuildingPiece) -> void:
	var chunk := chunk_at(body.global_position)
	chunk.bodies.erase(body)
	chunk.shapes -= body.get_child_count() - 1


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	frame_log.clear()
	if not enabled or world == null or Game.state == Game.State.LOADING:
		return
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = TICK
		_tick(TICK)
	_drain_queue()


func focus_points() -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for n in get_tree().get_nodes_in_group("players"):
		var p := n as Node3D
		if p == null:
			continue
		pts.append(p.global_position)
		if p is CharacterBody3D:
			var v := (p as CharacterBody3D).velocity * PREDICT_SEC
			v.y = 0.0
			if v.length() > 2.0:
				pts.append(p.global_position + v.limit_length(PREDICT_MAX))
	var cam := get_viewport().get_camera_3d()
	if cam:
		pts.append(cam.global_position)
	return pts


static func _rect_dist(r: Rect2, p: Vector3) -> float:
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dz := maxf(maxf(r.position.y - p.z, 0.0), p.z - r.end.y)
	return sqrt(dx * dx + dz * dz)


func _tick(dt: float) -> void:
	var pts := focus_points()
	if pts.is_empty():
		return
	for c: Chunk in chunks.values():
		var d := INF
		for p in pts:
			d = minf(d, _rect_dist(c.rect, p))
		var t := Tier.FAR
		if d < NEAR_IN or (c.tier == Tier.NEAR and d < NEAR_OUT):
			t = Tier.NEAR
		elif d < ACTIVE_IN or (c.tier != Tier.FAR and d < ACTIVE_OUT):
			t = Tier.MEDIUM
		c.tier = t
		var want := t != Tier.FAR
		if want != c.colliders_on:
			if want and d < URGENT:
				_switch(c, true)                  # somebody is (nearly) standing in it: no waiting in the queue
			elif not c.queued:
				c.queued = true
				_queue.append(c)
	if not _queue.is_empty():
		# switch-ons first, nearest to anybody's predicted position first; switch-offs after
		_queue.sort_custom(func(a: Chunk, b: Chunk) -> bool:
			var wa := a.tier != Tier.FAR
			var wb := b.tier != Tier.FAR
			if wa != wb:
				return wa
			return _min_dist(a, pts) < _min_dist(b, pts))
	_tick_animals(pts)
	for site: MonumentSite in [world.monument, world.exclusion]:
		if site == null:
			continue
		var centre := site.global_position
		var nearest := INF
		for n in get_tree().get_nodes_in_group("players"):
			nearest = minf(nearest, _flat((n as Node3D).global_position, centre))
		var cam := get_viewport().get_camera_3d()
		var cam_d := _flat(cam.global_position, centre) if cam else nearest
		site.update_streaming(nearest, cam_d, dt)


func _min_dist(c: Chunk, pts: Array[Vector3]) -> float:
	var d := INF
	for p in pts:
		d = minf(d, _rect_dist(c.rect, p))
	return d


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _drain_queue() -> void:
	var t0 := Time.get_ticks_usec()
	while not _queue.is_empty() and Time.get_ticks_usec() - t0 < BUDGET_USEC:
		var c: Chunk = _queue.pop_front()
		c.queued = false
		var want := c.tier != Tier.FAR
		if want != c.colliders_on:
			_switch(c, want)


## Put a chunk's static bodies into the physics space or take them out (CollisionObject3D.DISABLE_MODE_REMOVE).
func _switch(c: Chunk, on: bool) -> void:
	var t0 := Time.get_ticks_usec()
	for b in c.bodies:
		if is_instance_valid(b):                  # mined deposits free their body
			(b as Node).process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	c.colliders_on = on
	frame_log.append("%s %s %d bodies %.2f ms" % ["on" if on else "off", str(c.coord), c.bodies.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	switches += 1
	last_switch_usec = Time.get_ticks_usec() - t0
	max_switch_usec = maxi(max_switch_usec, last_switch_usec)


## Distant animals stop thinking and moving (beyond Animal.THINK_FAR they only stand anyway). One that is hurt
## while suspended (a long shot) is woken at once so it reacts.
func _tick_animals(pts: Array[Vector3]) -> void:
	for n in get_tree().get_nodes_in_group("animals"):
		var a := n as Animal
		var d := INF
		for p in pts:
			d = minf(d, _flat(p, a.global_position))
		if _suspended.has(a):
			if d < ANIMAL_IN or a.health != _suspended[a]:
				_suspended.erase(a)
				a.process_mode = Node.PROCESS_MODE_INHERIT
				frame_log.append("resume %s" % a.name)
		elif d > ANIMAL_OUT and a.state != Animal.State.CHASE and a.state != Animal.State.ATTACK:
			_suspended[a] = a.health
			a.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE      # still hittable
			a.process_mode = Node.PROCESS_MODE_DISABLED
			frame_log.append("suspend %s" % a.name)
	for a in _suspended.keys():
		if not is_instance_valid(a):
			_suspended.erase(a)


# ---------------------------------------------------------------- stats

func counts() -> Dictionary:
	var out := {"near": 0, "medium": 0, "far": 0, "colliders_on": 0, "bodies_on": 0, "shapes_on": 0, "queue": _queue.size(),
		"animals_suspended": _suspended.size()}
	for c: Chunk in chunks.values():
		out[["far", "medium", "near"][c.tier]] += 1
		if c.colliders_on:
			out.colliders_on += 1
			out.shapes_on += c.shapes
			for b in c.bodies:
				if is_instance_valid(b):
					out.bodies_on += 1
	return out


func stats_text() -> String:
	var k := counts()
	var m := world.monument
	return "near %d / medium %d / far %d, colliders on in %d chunks (%d bodies, %d shapes), queue %d, animals suspended %d, switches %d (max %.2f ms), monument %s (loads %d, unloads %d, %s drawn)" % [
		k.near, k.medium, k.far, k.colliders_on, k.bodies_on, k.shapes_on, k.queue, k.animals_suspended, switches,
		max_switch_usec / 1000.0, MilitaryMonument.Detail.keys()[m.detail_state], m.detail_loads, m.detail_unloads,
		"proxy" if m.proxy.visible else "detail"]
