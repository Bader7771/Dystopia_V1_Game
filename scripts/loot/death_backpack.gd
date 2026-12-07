class_name DeathBackpack
extends MilitaryCrate
## The small canvas backpack left where a player died, holding everything he carried and wore
## (assets/models/survival/death_backpack.glb, tools/blender/make_death_backpack.py).
##
## Spawned on every peer by RespawnSystem for one death event (name "DeathPack_<death id>"). It reuses the
## military crate's server-authoritative looting (one looter at a time, every take a move out of the single
## server-side Inventory, snapshots to the other peers), so items cannot be duplicated; it never refills.
## Anyone can loot it, the dead player included after respawning. It disappears once emptied (when nobody has it
## open) or after DESPAWN_TIME seconds.

const MODEL_PACK := preload("res://assets/models/survival/death_backpack.glb")
const PACK_SLOTS := Inventory.HOTBAR_SIZE + Inventory.MAIN_SIZE + Inventory.EQUIP_SIZE
const DESPAWN_TIME := 1200.0      ## seconds a backpack stays in the world (20 min)

var death_id := 0
var owner_name := ""
var despawn_left := DESPAWN_TIME
var _contents: Array = []
var _removing := false


func setup_pack(p_death_id: int, p_owner: String, contents: Array) -> void:
	death_id = p_death_id
	owner_name = p_owner
	_contents = contents
	display_name = ("%s's Backpack" % owner_name) if owner_name != "" else "Dropped Backpack"
	location_kind = "death"
	open_sound = "cloth"


func _ready() -> void:
	inventory = Inventory.new(PACK_SLOTS, false)
	_applying_sync = true
	for i in mini(_contents.size(), PACK_SLOTS):
		inventory.slots[i] = _contents[i]
	_applying_sync = false
	inventory.changed.connect(_on_inventory_changed)
	var m := MODEL_PACK.instantiate() as Node3D
	m.name = "Model"
	add_child(m)
	var bb := AABB()
	var first := true
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 120.0
		var a: AABB = mi.transform * mi.mesh.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bb.size
	cs.shape = box
	cs.position = bb.get_center()
	add_child(cs)
	add_to_group("loot")
	add_to_group("death_backpack")


func interact_prompt() -> String:
	if owner_name != "" and owner_name == Game.player_name:
		return "Search your Backpack"
	return "Search Backpack"


## A backpack never refills.
func refill() -> void:
	pass


func _process(delta: float) -> void:
	if not multiplayer.is_server() or _removing:
		return
	if looter > 1 and not looter in multiplayer.get_peers():
		looter = 0
	despawn_left -= delta
	var in_use := Game.container == self or looter != 0
	if (is_empty() and not in_use) or (despawn_left <= 0.0 and not in_use):
		_removing = true
		_remove.rpc()


func on_closed() -> void:
	if multiplayer.is_server():
		looter = 0
	else:
		request_release.rpc_id(1)


@rpc("authority", "call_local", "reliable")
func _remove() -> void:
	if Game.container == self:
		Game.set_state(Game.State.PLAYING)
	queue_free()
