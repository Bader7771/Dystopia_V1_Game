extends Node
## Registry of every item type in the game (autoload "Items").

var _items: Dictionary = {}


func _enter_tree() -> void:
	_add(&"wood", "Wood", "Chopped timber. Used for building, fuel and crafting.", 1000, ItemData.Category.RESOURCE)
	_add(&"stone", "Stone", "Raw stone. Gathered from rocks with a hatchet or pickaxe.", 1000, ItemData.Category.RESOURCE)
	_add(&"metal", "Metal Fragments", "Smelted metal pieces. Used for better tools and building parts.", 1000, ItemData.Category.RESOURCE)
	_add(&"cloth", "Cloth", "Woven fibre. Used for clothing, bandages and torches.", 250, ItemData.Category.RESOURCE)
	_add(&"stone_hatchet", "Stone Hatchet", "A sharpened stone lashed to a wooden handle. Good for chopping trees.", 1, ItemData.Category.TOOL)
	_add(&"stone_pickaxe", "Stone Pickaxe", "A crude pick for breaking rocks and gathering stone and ore.", 1, ItemData.Category.TOOL)
	_add(&"torch", "Torch", "A cloth-wrapped stick. Lights the way at night.", 1, ItemData.Category.LIGHT)


func _add(id: StringName, nm: String, desc: String, stack: int, cat: int) -> void:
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


func get_item(id: StringName) -> ItemData:
	return _items.get(id)


func all_ids() -> Array:
	return _items.keys()
