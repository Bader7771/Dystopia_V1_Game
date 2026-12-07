class_name EquipmentManager
extends Node
## Keeps what the survivor visibly wears in sync with the inventory's equipment slots
## (world body + shadow, first-person arms, and anything listening to outfit_changed such as the inventory
## preview).

signal outfit_changed(worn: Array)

var worn: Array = []

@onready var interaction: PlayerInteraction = get_parent().get_node("Interaction")
@onready var body: PlayerBody = get_parent().get_node("Body")


func _ready() -> void:
	interaction.inventory.changed.connect(_sync)
	_sync.call_deferred(true)


func _sync(initial := false) -> void:
	var now: Array = interaction.inventory.equipped()
	now.sort()
	if now == worn and not initial:
		return
	var was := worn
	worn = now
	body.apply_outfit(worn)
	outfit_changed.emit(worn)
	if not initial and not body.dying:
		Sfx.play("cloth", -3.0)
		for id in worn:
			if not was.has(id):
				var d: ItemData = Items.get_item(id)
				Game.toast("Wearing %s" % d.display_name, d.icon, Game.Note.INFO)
