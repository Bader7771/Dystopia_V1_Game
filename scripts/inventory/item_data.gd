class_name ItemData
extends Resource
## Static definition of an item type.

enum Category { RESOURCE, TOOL, LIGHT, CLOTHING, CONSUMABLE, WEAPON, AMMO }
## Equipment slots. Shirts and jackets share the TORSO slot (one top at a time); CHEST is worn armour.
enum Slot { NONE = -1, HEAD = 0, CHEST = 1, TORSO = 2, HANDS = 3, LEGS = 4, FEET = 5, FACE = 6 }

const SLOT_NAMES := ["HEAD", "CHEST", "TORSO", "HANDS", "LEGS", "FEET", "FACE"]
const SLOT_LABELS := ["Head", "Chest armour", "Jacket / shirt", "Gloves", "Legs", "Boots", "Face protection"]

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
@export var armor := 0.0  ## Clothing: fraction of incoming damage it absorbs (summed over worn pieces, capped).
@export var outfit_tint := Color(1, 1, 1)  ## Clothing: colour multiplied over the outfit mesh (military recolours).
@export var rad_protection := 0.0
@export var full_body := false   ## Clothing: one-piece outfit covering every clothing slot (nothing else is worn with it).  ## Clothing: share of radiation it keeps out (summed over worn pieces, see Radiation).
@export var restore := {}  ## Consumable: {"health": 15, "food": 30, "water": 0}
@export var weapon: WeaponData  ## Tools and weapons: how it fights (see WeaponController).
@export var placeable := false  ## Deployables (sleeping bag): selected in the hotbar it shows a placement preview.


func category_name() -> String:
	if placeable:
		return "Deployable"
	match category:
		Category.TOOL: return "Tool"
		Category.LIGHT: return "Light Source"
		Category.CLOTHING: return "Clothing · " + SLOT_LABELS[equip_slot] if equip_slot >= 0 else "Clothing"
		Category.CONSUMABLE: return "Consumable"
		Category.WEAPON: return "Weapon"
		Category.AMMO: return "Ammunition"
	return "Resource"


func is_holdable() -> bool:
	return category == Category.TOOL or category == Category.LIGHT or category == Category.WEAPON
