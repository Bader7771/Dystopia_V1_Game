extends Node
## Registry of every item type in the game (autoload "Items").

const C := ItemData.Category
const S := ItemData.Slot

var _items: Dictionary = {}


func _enter_tree() -> void:
	_add(&"wood", "Wood", "Chopped timber. Used for building, fuel and crafting.", 1000, C.RESOURCE)
	_add(&"stone", "Stone", "Raw stone, broken from rock deposits with a pickaxe.", 1000, C.RESOURCE)
	_add(&"metal", "Metal Fragments", "Smelted metal pieces. Used for better tools and building parts.", 1000, C.RESOURCE)
	_add(&"cloth", "Cloth", "Woven fibre. Used for clothing, bandages and torches.", 250, C.RESOURCE)
	_add(&"stone_hatchet", "Stone Hatchet", "A sharpened stone lashed to a wooden handle. Chops trees for wood.", 1, C.TOOL)
	_add(&"stone_pickaxe", "Stone Pickaxe", "A crude pick for breaking stone deposits into usable stone.", 1, C.TOOL)
	_add(&"torch", "Torch", "A cloth-wrapped stick. Lights the way at night.", 1, C.LIGHT)

	_clothing(&"shirt", "Worn T-Shirt", "A faded cotton T-shirt. Better than nothing against the wind.", S.SHIRT, "Outfit_shirt", 3)
	_clothing(&"jacket", "Field Jacket", "A heavy canvas jacket with deep pockets and a flannel lining.", S.JACKET, "Outfit_jacket", 8)
	_clothing(&"pants", "Denim Jeans", "Tough denim trousers. Protects your legs from thorns and cold.", S.LEGS, "Outfit_pants", 5)
	_clothing(&"boots", "Leather Boots", "Sturdy leather boots. The island floor is rough on bare feet.", S.FEET, "Outfit_boots", 3)

	var beans := _add(&"canned_beans", "Canned Beans", "A dented tin of beans. Restores 30 food.\nDouble-click or select and left-click to eat.", 10, C.CONSUMABLE)
	beans.restore = {"food": 30.0}
	var bandage := _add(&"bandage", "Bandage", "A roll of coarse cloth. Restores 20 health.\nDouble-click or select and left-click to use.", 10, C.CONSUMABLE)
	bandage.restore = {"health": 20.0}

	_items[&"wood"].pickup_model = load("res://assets/models/survival/wood_pickup.glb")
	_items[&"stone"].pickup_model = load("res://assets/models/survival/stone_pickup.glb")


func _add(id: StringName, nm: String, desc: String, stack: int, cat: int) -> ItemData:
	var d := ItemData.new()
	d.id = id
	d.display_name = nm
	d.description = desc
	d.max_stack = stack
	d.category = cat
	var icon_path := "res://assets/icons/%s.png" % id
	if ResourceLoader.exists(icon_path):
		d.icon = load(icon_path)
	var model_path := "res://assets/models/items/%s.glb" % id
	if ResourceLoader.exists(model_path):
		d.held_model = load(model_path)
	_items[id] = d
	return d


func _clothing(id: StringName, nm: String, desc: String, slot: int, mesh: String, warmth: int) -> void:
	var d := _add(id, nm, desc, 1, C.CLOTHING)
	d.equip_slot = slot
	d.outfit_mesh = mesh
	d.warmth = warmth


func get_item(id: StringName) -> ItemData:
	return _items.get(id)


func all_ids() -> Array:
	return _items.keys()
