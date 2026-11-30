class_name ItemData
extends Resource
## Static definition of an item type.

enum Category { RESOURCE, TOOL, LIGHT, CLOTHING, CONSUMABLE }
enum Slot { NONE = -1, SHIRT = 0, JACKET = 1, LEGS = 2, FEET = 3 }

const SLOT_NAMES := ["SHIRT", "JACKET", "LEGS", "FEET"]

@export var id: StringName
@export var display_name: String
@export_multiline var description: String
@export var icon: Texture2D
@export var max_stack: int = 1
@export var category: Category = Category.RESOURCE
@export var held_model: PackedScene  ## Optional model shown in the player's hand.
@export var pickup_model: PackedScene  ## Optional model for the item lying in the world.
@export var equip_slot: int = Slot.NONE  ## Clothing: which equipment slot it goes in.
@export var outfit_mesh: String = ""  ## Clothing: name of the survivor mesh it shows (e.g. "Outfit_jacket").
@export var warmth := 0  ## Clothing: shown on the item card.
@export var restore := {}  ## Consumable: {"health": 15, "food": 30, "water": 0}


func category_name() -> String:
	match category:
		Category.TOOL: return "Tool"
		Category.LIGHT: return "Light Source"
		Category.CLOTHING: return "Clothing · " + SLOT_NAMES[equip_slot].capitalize() if equip_slot >= 0 else "Clothing"
		Category.CONSUMABLE: return "Consumable"
	return "Resource"


func is_holdable() -> bool:
	return category == Category.TOOL or category == Category.LIGHT
