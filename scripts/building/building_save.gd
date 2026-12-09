class_name BuildingSave
extends RefCounted

const DEFAULT_PATH := "user://saves/building_1337.json"
const VERSION := 1

static func path() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--building-save="):
			return arg.trim_prefix("--building-save=")
	return DEFAULT_PATH


static func read() -> Dictionary:
	var file := path()
	if not FileAccess.file_exists(file):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(file))
	if data is Dictionary and int(data.get("version", 0)) == VERSION:
		return data
	push_error("Unreadable building save: %s" % file)
	return {"unreadable": true}


static func write(data: Dictionary) -> Error:
	var file := ProjectSettings.globalize_path(path())
	var error := DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	if error != OK:
		return error
	var stream := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	if stream == null:
		return FileAccess.get_open_error()
	stream.store_string(JSON.stringify(data))
	stream.flush()
	error = stream.get_error()
	stream.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(file + ".tmp", file)


static func pack_position(p: Vector3) -> Array:
	return [p.x, p.y, p.z]


static func unpack_position(p: Array) -> Vector3:
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


static func restore_slots(inv: Inventory, slots: Array) -> void:
	inv.slots.fill(null)
	var legacy_face: Dictionary = {}
	for i in mini(inv.size(), slots.size()):
		var slot = slots[i]
		if not slot is Dictionary:
			continue
		var id := StringName(slot.get("id", ""))
		var item := Items.get_item(id)
		if item == null or int(slot.get("qty", 0)) < 1:
			continue
		var restored: Dictionary = slot.duplicate(true)
		restored.id = id
		restored.qty = mini(int(slot.qty), item.max_stack)
		if id == SmokingSession.PACK:
			restored.cigarettes = SmokingSession.remaining(slot)
		if inv.player_layout and i == inv.equip_index(ItemData.Slot.HEAD) and item.equip_slot == ItemData.Slot.FACE:
			legacy_face = restored
		elif inv.accepts(i, id):
			inv.slots[i] = restored
	if not legacy_face.is_empty():
		var face := inv.equip_index(ItemData.Slot.FACE)
		if inv.slots[face] == null and inv.accepts(face, legacy_face.id):
			inv.slots[face] = legacy_face
		elif inv.add_item(legacy_face.id, legacy_face.qty, Inventory.extra_of(legacy_face)) > 0:
			inv.slots[inv.equip_index(ItemData.Slot.HEAD)] = legacy_face
