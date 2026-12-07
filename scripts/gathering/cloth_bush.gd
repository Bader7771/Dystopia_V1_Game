class_name ClothBush
extends StaticBody3D
## A wild cotton shrub (assets/models/survival/cloth_bush.glb, built by tools/blender/make_cloth_bush.py): E picks
## its white bolls for CLOTH (10) cloth straight into the inventory ("+10 Cloth"). Picked, only the dry shrub and empty
## husks are left until it regrows REGROW_TIME seconds later.
## Server-authoritative like the loot crates: clients ask the server, which checks the bush is ready and the picker is
## close, marks it picked for everyone and hands out the cloth. Players walk through it (pickup layer: only the
## interaction ray hits it).

const MODEL := preload("res://assets/models/survival/cloth_bush.glb")
const ITEM := &"cloth"
const CLOTH := 10
const REGROW_TIME := 480.0
const VIEW_DIST := 95.0
const REACH := 3.6                  ## server-side distance check from the picker

var ready_to_pick := true
var regrow_left := 0.0
var _cotton: Array[MeshInstance3D] = []


func _ready() -> void:
	collision_layer = ResourcePickup.LAYER
	collision_mask = 0
	add_to_group("cloth_bushes")
	var m := MODEL.instantiate() as Node3D
	m.name = "Model"
	add_child(m)
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = VIEW_DIST
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fix_materials(mi)
		if String(mi.name).begins_with("Cotton"):
			_cotton.append(mi)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.36
	cyl.height = 0.72
	cs.shape = cyl
	cs.position.y = 0.36
	add_child(cs)
	_apply_state()


## Leaf cards: alpha scissor, both sides; leaves / husks / cotton take their tone from the vertex colours.
static var _mat_cache := {}
static func _fix_materials(mi: MeshInstance3D) -> void:
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if src == null:
			continue
		if not _mat_cache.has(src):
			var m := src.duplicate() as BaseMaterial3D
			if m.albedo_texture and String(m.resource_name).begins_with("LeafCard"):
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = 0.3
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			elif m.albedo_texture == null:
				m.vertex_color_use_as_albedo = true
			m.metallic = 0.0
			_mat_cache[src] = m
		mi.set_surface_override_material(i, _mat_cache[src])


## Server only, while picked: count down to regrowth.
func _process(delta: float) -> void:
	if ready_to_pick or not multiplayer.is_server():
		set_process(false)
		return
	regrow_left -= delta
	if regrow_left <= 0.0:
		_set_ready.rpc(true)


func can_interact() -> bool:
	return ready_to_pick


func interact_prompt() -> String:
	return "Gather Cloth"


func interact(who: PlayerInteraction) -> void:
	if not ready_to_pick:
		return
	if multiplayer.is_server():
		_server_pick(who, multiplayer.get_unique_id())
	else:
		_request_pick.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_pick() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	for n in get_tree().get_nodes_in_group("players"):
		var p := n as PlayerController
		if p and p.get_multiplayer_authority() == peer:
			_server_pick(p.get_node("Interaction") as PlayerInteraction, peer)
			return


## Server: one pick per regrowth, only from close by. Returns the cloth handed out.
func _server_pick(who: PlayerInteraction, peer: int) -> int:
	if not ready_to_pick or who == null or who.player.stats.dead:
		return 0
	if who.player.global_position.distance_to(global_position) > REACH:
		return 0
	regrow_left = REGROW_TIME
	_set_ready.rpc(false)
	if peer == multiplayer.get_unique_id():
		_grant(who, CLOTH)
	else:
		_grant_remote.rpc_id(peer, CLOTH)
	return CLOTH


@rpc("authority", "call_remote", "reliable")
func _grant_remote(n: int) -> void:
	var p := Game.player as PlayerController
	if p:
		_grant(p.get_node("Interaction") as PlayerInteraction, n)


func _grant(who: PlayerInteraction, n: int) -> void:
	Sfx.play("cloth", -3.0, 0.05)
	var got := who.give(ITEM, n, {}, Game.Note.HARVEST)
	if got < n:
		who.spawn_dropped_item(ITEM, n - got, {})   # full inventory: the rest lands at the player's feet


@rpc("authority", "call_local", "reliable")
func _set_ready(v: bool) -> void:
	ready_to_pick = v
	if not v:
		regrow_left = REGROW_TIME
	_apply_state()
	set_process(not v and multiplayer.is_server())


func _apply_state() -> void:
	for mi in _cotton:
		mi.visible = ready_to_pick
