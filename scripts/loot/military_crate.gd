class_name MilitaryCrate
extends LootContainer
## A rusty military crate at the Abandoned Military Supply Station: weapon, armour or medical supplies.
## Uses the normal LootContainer flow (E to open, contents next to the player's inventory) and the shared Inventory.
##
## Server-authoritative: only the server (the host, or the single-player game through Godot's offline peer) rolls
## the loot and runs the respawn timer. State reaches other peers through _sync_state (lid + contents snapshot);
## clients ask the server to open a crate with request_open.
## Respawn: once looted empty the crate refills after RESPAWN seconds; one left half-looted is cleared and
## refilled after twice that. A crate is never refilled while somebody has it open.
## Anti-duplication: the server lets ONE peer search a crate at a time (looter); every take is a move out of the
## single server-side Inventory, so two players can never receive the same stack.
## Kind.SPECIAL is the one-of-a-kind M4 cache: black paint, a hazard-yellow band and a blinking red locator beacon.

const MODELS := {
	MilitaryLoot.Kind.WEAPON: preload("res://assets/models/monument/mil_crate_weapon.glb"),
	MilitaryLoot.Kind.ARMOR: preload("res://assets/models/monument/mil_crate_armor.glb"),
	MilitaryLoot.Kind.MEDICAL: preload("res://assets/models/monument/mil_crate_medical.glb"),
	MilitaryLoot.Kind.SPECIAL: preload("res://assets/models/monument/mil_crate_weapon.glb"),
}
const NAMES := {
	MilitaryLoot.Kind.WEAPON: "Military Weapon Crate",
	MilitaryLoot.Kind.ARMOR: "Military Armour Crate",
	MilitaryLoot.Kind.MEDICAL: "Medical Supply Crate",
	MilitaryLoot.Kind.SPECIAL: "Special Forces Weapon Cache",
}
const RESPAWN := {   # seconds after being looted empty
	MilitaryLoot.Kind.WEAPON: 900.0,
	MilitaryLoot.Kind.ARMOR: 600.0,
	MilitaryLoot.Kind.MEDICAL: 420.0,
	MilitaryLoot.Kind.SPECIAL: 1800.0,
}
const SLOTS := 12

var kind: int = MilitaryLoot.Kind.WEAPON
var elite := false
var respawn_left := -1.0          ## server: seconds until refill (-1 = not counting)
var _rng := RandomNumberGenerator.new()
var _applying_sync := false
var looter := 0                   ## server: peer id currently searching this crate (0 = nobody)
var _beacon: OmniLight3D
var _beacon_t := 0.0
var _take_pending := false


func setup(p_kind: int, p_elite: bool, seed_value: int) -> void:
	kind = p_kind
	elite = p_elite
	_rng.seed = seed_value
	display_name = NAMES[kind]
	location_kind = "military"


func _ready() -> void:
	inventory = Inventory.new(SLOTS, false)
	inventory.changed.connect(_on_inventory_changed)
	var m := (MODELS[kind] as PackedScene).instantiate() as Node3D
	add_child(m)
	_lid = m.find_child("Lid", true, false) as Node3D
	var bb := AABB()
	var first := true
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visibility_range_end = 160.0
		var a: AABB = (mi as MeshInstance3D).transform * (mi as MeshInstance3D).mesh.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bb.size
	cs.shape = box
	cs.position = bb.get_center()
	add_child(cs)
	if kind == MilitaryLoot.Kind.SPECIAL:
		_dress_special(m, bb)
	add_to_group("loot")
	add_to_group("military_crate")
	if multiplayer.is_server():
		refill()


func interact_prompt() -> String:
	var tag := "  [ELITE]" if elite else ""
	if opened and is_empty():
		return "Search %s  (empty)" % display_name
	return ("Search %s%s" if opened else "Open %s%s") % [display_name, tag]


func interact(_who: PlayerInteraction) -> void:
	if multiplayer.is_server():
		if _server_try_open(multiplayer.get_unique_id()):
			_open_locally()
		else:
			Game.toast("Someone is already searching this crate", null, Game.Note.WARN)
	else:
		request_open.rpc_id(1)


func _open_locally() -> void:
	if opened:
		Sfx.play("cloth", -6.0)
	Game.open_container(self)


@rpc("any_peer", "call_remote", "reliable")
func request_open() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if _server_try_open(peer):
		_sync_state.rpc_id(peer, true, _snapshot())
		_grant_open.rpc_id(peer)


@rpc("authority", "call_remote", "reliable")
func _grant_open() -> void:
	_take_pending = false
	if Game.is_playing():
		_open_locally()
	else:
		request_release.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func request_release() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == looter:
		looter = 0


## Remote inventory UI: reserve only the space the player currently has, then ask the host to remove those stacks.
func take_remote(indices: Array[int]) -> bool:
	if multiplayer.is_server() or _take_pending or not opened or Game.container != self:
		return false
	var interaction := Game.player.get_node("Interaction") as PlayerInteraction
	var projected := Inventory.new()
	projected.slots = interaction.inventory.slots.duplicate(true)
	var requests: Array = []
	for i in indices:
		var slot = inventory.get_slot(i)
		if slot == null:
			continue
		var qty: int = slot.qty - projected.add_item(slot.id, slot.qty, Inventory.extra_of(slot))
		if qty > 0:
			requests.append([i, slot.id, qty])
	if requests.is_empty():
		return false
	_take_pending = true
	if rpc_id(1, "_request_take", requests) != OK:
		_take_pending = false
		return false
	return true


@rpc("any_peer", "call_remote", "reliable")
func _request_take(requests: Array) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	_grant_take.rpc_id(peer, _server_take(peer, requests))


func _server_take(peer: int, requests: Array) -> Array:
	var taken: Array = []
	if not multiplayer.is_server() or not opened or peer != looter or requests.size() > SLOTS:
		return taken
	for request in requests:
		if not (request is Array) or request.size() != 3:
			continue
		if not (request[0] is int and request[1] is StringName and request[2] is int):
			continue
		var i: int = request[0]
		var qty: int = request[2]
		if i < 0 or i >= inventory.size() or qty <= 0:
			continue
		var slot = inventory.get_slot(i)
		if slot == null or slot.id != request[1]:
			continue
		var id: StringName = slot.id
		var extra := Inventory.extra_of(slot)
		taken.append([id, inventory.take_from(i, qty), extra])
	return taken


@rpc("authority", "call_remote", "reliable")
func _grant_take(stacks: Array) -> void:
	_take_pending = false
	if not is_instance_valid(Game.player):
		return
	var interaction := Game.player.get_node("Interaction") as PlayerInteraction
	for stack in stacks:
		var got := interaction.give(stack[0], stack[1], stack[2])
		if got < stack[1]:
			interaction.spawn_dropped_item(stack[0], stack[1] - got, stack[2])


## Server: claim the crate for the requesting peer. Disconnected peers no longer hold a lock.
func _server_try_open(peer: int) -> bool:
	if looter != 0 and looter != peer and (looter == 1 or looter in multiplayer.get_peers()):
		return false
	looter = peer
	_server_open()
	return true


func _server_open() -> void:
	if opened:
		return
	opened = true
	_sync_state.rpc(true, _snapshot())


## Server: roll fresh loot and close the lid.
func refill() -> void:
	if not multiplayer.is_server():
		return
	_applying_sync = true
	inventory.slots.fill(null)
	for e in MilitaryLoot.roll(kind, elite, _rng):
		inventory.add_item(e[0], e[1], e[2])
	_applying_sync = false
	inventory.changed.emit()
	opened = false
	respawn_left = -1.0
	_sync_state.rpc(false, _snapshot())


func _process(delta: float) -> void:
	if _beacon:
		_beacon_t += delta
		var on := not opened and fmod(_beacon_t, 2.3) < 0.14
		_beacon.light_energy = 0.7 if on else 0.0
		(_beacon.get_meta("bulb") as StandardMaterial3D).emission_energy_multiplier = 1.7 if on else 0.12
	if not opened or not multiplayer.is_server():
		return
	if looter > 1 and not looter in multiplayer.get_peers():
		looter = 0
	if Game.container == self or looter != 0:      # someone is looking inside: hold the timer
		return
	if respawn_left < 0.0:
		respawn_left = RESPAWN[kind] * (1.0 if is_empty() else 2.0)
	respawn_left -= delta
	if respawn_left <= 0.0:
		refill()


func on_closed() -> void:
	respawn_left = -1.0              # restart the countdown from when the crate was left alone
	if multiplayer.is_server():
		looter = 0
	else:
		request_release.rpc_id(1)


## Black paint, a hazard-yellow band and a red locator beacon that blinks while the cache is full.
func _dress_special(m: Node3D, bb: AABB) -> void:
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if src:
				var dup := src.duplicate() as BaseMaterial3D
				dup.albedo_color = Color(0.3, 0.31, 0.32)
				mi.set_surface_override_material(i, dup)
	var body := m.find_child("Body", true, false) as MeshInstance3D
	var paint_bounds := body.transform * body.get_aabb() if body else bb
	var strap_mat := StandardMaterial3D.new()
	strap_mat.albedo_color = Color(0.59, 0.47, 0.17)
	strap_mat.roughness = 0.7
	# a hazard-yellow band painted round the body, just under the lid line
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(paint_bounds.size.x + 0.008, 0.07, paint_bounds.size.z + 0.008)
	band.mesh = bm
	band.material_override = strap_mat
	band.position = Vector3(paint_bounds.get_center().x, paint_bounds.position.y + paint_bounds.size.y * 0.55, paint_bounds.get_center().z)
	m.add_child(band)
	for side in [-1, 1]:
		var stencil := Label3D.new()
		stencil.text = "ARMORY 04"
		stencil.font_size = 34
		stencil.pixel_size = 0.0019
		stencil.outline_size = 0
		stencil.modulate = Color(0.77, 0.73, 0.58)
		stencil.shaded = true
		stencil.position = Vector3(paint_bounds.get_center().x, paint_bounds.position.y + paint_bounds.size.y * 0.32,
			paint_bounds.get_center().z + side * (paint_bounds.size.z * 0.5 + 0.004))
		stencil.rotation.y = PI if side < 0 else 0.0
		m.add_child(stencil)
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	bulb.mesh = sm
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(0.9, 0.08, 0.05)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.1, 0.05)
	bulb.material_override = bulb_mat
	bulb.position = Vector3(paint_bounds.end.x - 0.12, bb.end.y + 0.01, paint_bounds.end.z - 0.12)
	add_child(bulb)
	_beacon = OmniLight3D.new()
	_beacon.light_color = Color(1.0, 0.12, 0.06)
	_beacon.omni_range = 3.5
	_beacon.light_energy = 0.0
	_beacon.position = bulb.position + Vector3(0, 0.08, 0)
	add_child(_beacon)
	_beacon.set_meta("bulb", bulb_mat)


func _on_inventory_changed() -> void:
	# server: every take / put is mirrored to the other peers
	if _applying_sync or not multiplayer.is_server() or not is_inside_tree():
		return
	if multiplayer.get_peers().size() > 0:
		_sync_state.rpc(opened, _snapshot())


func _snapshot() -> Array:
	return inventory.slots.duplicate(true)


@rpc("authority", "call_local", "reliable")
func _sync_state(is_open: bool, contents: Array) -> void:
	if not multiplayer.is_server():
		_applying_sync = true
		inventory.slots.fill(null)
		for i in mini(contents.size(), inventory.slots.size()):
			inventory.slots[i] = contents[i]
		_applying_sync = false
		inventory.changed.emit()
	opened = is_open
	var lid_open := _lid != null and _lid.rotation.x < -0.1
	if is_open and not lid_open:
		Sfx.play_at("military_box_open", global_position + Vector3(0, 0.4, 0), 0.0, 0.04)
		_swing_lid(-deg_to_rad(104.0), 0.55)
	elif not is_open and lid_open:
		_swing_lid(0.0, 0.4)


func _swing_lid(angle: float, t: float) -> void:
	if _lid == null:
		return
	var tw := create_tween()
	tw.tween_property(_lid, "rotation:x", angle, t).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
