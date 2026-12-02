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
		_grant_open.rpc_id(peer)


@rpc("authority", "call_remote", "reliable")
func _grant_open() -> void:
	_open_locally()


@rpc("any_peer", "call_remote", "reliable")
func request_release() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == looter:
		looter = 0


## Server: claim the crate for `peer` (a lock held by a peer that has left is ignored).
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
		var on := not is_empty() and fmod(_beacon_t, 1.6) < 0.12
		_beacon.light_energy = 2.2 if on else 0.0
		(_beacon.get_meta("bulb") as StandardMaterial3D).emission_energy_multiplier = 4.0 if on else 0.15
	if not opened or not multiplayer.is_server():
		return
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
	var strap_mat := StandardMaterial3D.new()
	strap_mat.albedo_color = Color(0.85, 0.66, 0.12)
	strap_mat.roughness = 0.7
	# a hazard-yellow band painted round the body, just under the lid line
	var band := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(bb.size.x + 0.008, 0.07, bb.size.z + 0.008)
	band.mesh = bm
	band.material_override = strap_mat
	band.position = Vector3(bb.get_center().x, bb.position.y + bb.size.y * 0.55, bb.get_center().z)
	m.add_child(band)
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
	bulb.position = Vector3(bb.end.x - 0.08, bb.end.y + 0.02, bb.position.z + 0.08)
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
