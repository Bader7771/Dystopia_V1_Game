class_name Recipe
extends RefCounted
## One crafting blueprint: what it makes, what it costs, how long one batch takes.

var output: StringName
var amount := 1                 ## items produced per craft
var cost := {}                  ## item id -> quantity per craft
var time := 3.0                 ## seconds per craft
var group := ""                 ## list section: Tools, Weapons, Clothing, Medical


func _init(p_output: StringName = &"", p_cost := {}, p_time := 3.0, p_amount := 1, p_group := "") -> void:
	output = p_output
	cost = p_cost
	time = p_time
	amount = p_amount
	group = p_group


## How many times this can be crafted from what `inv` holds.
func max_crafts(inv: Inventory) -> int:
	var n := 999
	for id in cost:
		n = mini(n, inv.count(id) / int(cost[id]))
	return n


## Every recipe in the game, in display order.
static func all() -> Array[Recipe]:
	return [
		Recipe.new(&"stone_hatchet", {&"wood": 50, &"stone": 25}, 6.0, 1, "Tools"),
		Recipe.new(&"stone_pickaxe", {&"wood": 50, &"stone": 40}, 6.0, 1, "Tools"),
		Recipe.new(&"torch", {&"wood": 10, &"cloth": 5}, 3.0, 1, "Tools"),
		Recipe.new(&"spear", {&"wood": 60, &"stone": 10}, 6.0, 1, "Weapons"),
		Recipe.new(&"bow", {&"wood": 80, &"cloth": 15}, 10.0, 1, "Weapons"),
		Recipe.new(&"arrow", {&"wood": 12, &"stone": 5}, 4.0, 4, "Weapons"),
		# low-tier firearms from exclusion-zone salvage (gunpowder, pipes, springs): the M4 / AK stay military loot only
		Recipe.new(&"pistol_ammo", {&"gunpowder": 10, &"metal": 5}, 5.0, 6, "Weapons"),
		Recipe.new(&"shotgun_shells", {&"gunpowder": 10, &"metal": 5, &"cloth": 2}, 5.0, 4, "Weapons"),
		Recipe.new(&"revolver", {&"metal": 60, &"metal_pipe": 1, &"gun_spring": 2}, 20.0, 1, "Weapons"),
		Recipe.new(&"shotgun", {&"metal": 80, &"wood": 60, &"metal_pipe": 2, &"gun_spring": 2}, 25.0, 1, "Weapons"),
		Recipe.new(&"cloth_facewrap", {&"cloth": 4}, 4.0, 1, "Clothing"),
		Recipe.new(&"balaclava", {&"cloth": 3}, 3.0, 1, "Clothing"),
		Recipe.new(&"canvas_shirt", {&"cloth": 8}, 5.0, 1, "Clothing"),
		Recipe.new(&"canvas_pants", {&"cloth": 10}, 6.0, 1, "Clothing"),
		Recipe.new(&"canvas_boots", {&"cloth": 6}, 5.0, 1, "Clothing"),
		Recipe.new(&"leather_helmet", {&"animal_hide": 4, &"cloth": 4}, 8.0, 1, "Clothing"),
		Recipe.new(&"hide_vest", {&"animal_hide": 10, &"cloth": 6}, 12.0, 1, "Clothing"),
		Recipe.new(&"leather_gloves", {&"animal_hide": 3, &"cloth": 2}, 6.0, 1, "Clothing"),
		Recipe.new(&"shirt", {&"cloth": 15}, 6.0, 1, "Clothing"),
		Recipe.new(&"pants", {&"cloth": 25}, 8.0, 1, "Clothing"),
		Recipe.new(&"bandage", {&"cloth": 6}, 3.0, 1, "Medical"),
		Recipe.new(BuildingData.SATCHEL, {&"gunpowder": 45, &"metal": 20, &"cloth": 8}, 16.0, 1, "Deployables"),
		Recipe.new(BuildingData.LOCK, {&"metal": 30, &"wood": 10}, 7.0, 1, "Deployables"),
		Recipe.new(&"sleeping_bag", {&"cloth": 12}, 8.0, 1, "Deployables"),
	]
