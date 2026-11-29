class_name ItemData
extends Resource
## Static definition of an item type.

enum Category { RESOURCE, TOOL, LIGHT }

@export var id: StringName
@export var display_name: String
@export_multiline var description: String
@export var icon: Texture2D
@export var max_stack: int = 1
@export var category: Category = Category.RESOURCE
@export var held_model: PackedScene  ## Optional model shown in the player's hand.


func category_name() -> String:
	match category:
		Category.TOOL: return "Tool"
		Category.LIGHT: return "Light Source"
	return "Resource"
