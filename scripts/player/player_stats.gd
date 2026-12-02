class_name PlayerStats
extends Node
## Health / hunger / thirst / stamina. Hunger and thirst drain slowly; starving hurts.

signal changed
signal hurt(amount: float, from: Vector3)
signal died

@export var max_health := 100.0
@export var max_food := 100.0
@export var max_water := 100.0

var health := 100.0
var food := 82.0
var water := 74.0
var stamina := 100.0
var dead := false

@onready var player: PlayerController = get_parent()


func _process(delta: float) -> void:
	var exertion := 1.0
	if player.is_sprinting and player.horizontal_speed() > 1.0:
		exertion = 2.2
		stamina = maxf(0.0, stamina - 12.0 * delta)
	else:
		stamina = minf(100.0, stamina + 18.0 * delta)
	food = maxf(0.0, food - 0.035 * exertion * delta)
	water = maxf(0.0, water - 0.055 * exertion * delta)
	if dead:
		return
	if food <= 0.0 or water <= 0.0:
		health = maxf(0.0, health - 0.5 * delta)
		if health <= 0.0:
			_die()
	elif food > 60.0 and water > 60.0 and health < max_health:
		health = minf(max_health, health + 0.25 * delta)
	changed.emit()


## Damage from an attack (animals). Ignored outside normal play or inventory (intro, pause, death).
func damage(amount: float, from: Vector3) -> void:
	if dead or not (Game.state == Game.State.PLAYING or Game.state == Game.State.INVENTORY or Game.state == Game.State.MAP):
		return
	amount *= 1.0 - armor_fraction()
	health = maxf(0.0, health + minf(0.0, -amount))
	hurt.emit(amount, from)
	changed.emit()
	if health <= 0.0:
		_die()


## Damage absorbed by worn clothing and armour (0..0.6).
func armor_fraction() -> float:
	var inter := get_parent().get_node_or_null("Interaction") as PlayerInteraction
	if inter == null:
		return 0.0
	var a := 0.0
	for id in inter.inventory.equipped():
		a += Items.get_item(id).armor
	return minf(a, 0.6)


func _die() -> void:
	if dead:
		return
	dead = true
	died.emit()


func revive(hp: float) -> void:
	dead = false
	health = hp
	changed.emit()


func on_jump() -> void:
	stamina = maxf(0.0, stamina - 6.0)
