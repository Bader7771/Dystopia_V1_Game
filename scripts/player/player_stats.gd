class_name PlayerStats
extends Node
## Health / hunger / thirst / stamina. Hunger and thirst drain slowly; starving hurts.

signal changed

@export var max_health := 100.0
@export var max_food := 100.0
@export var max_water := 100.0

var health := 100.0
var food := 82.0
var water := 74.0
var stamina := 100.0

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
	if food <= 0.0 or water <= 0.0:
		health = maxf(0.0, health - 0.5 * delta)
	elif food > 60.0 and water > 60.0 and health < max_health:
		health = minf(max_health, health + 0.25 * delta)
	changed.emit()


func on_jump() -> void:
	stamina = maxf(0.0, stamina - 6.0)
