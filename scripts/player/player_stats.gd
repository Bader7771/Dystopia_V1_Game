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
## What killed the player: {"kind": "player"/"soldier"/"wolf"/"bear"/"animal"/"fall"/"starvation"/"thirst"/"radiation", "name"}.
## Set by the hit that brought health to 0; empty = unknown (see RespawnSystem.describe_cause).
var death_cause := {}
## Radiation exposure 0..100 (Radiation). Written by the server; the owning peer gets it through _sync_radiation.
var radiation := 0.0
var rad_rate := 0.0              ## rad/s taken right now (after the suit)
var rad_protection := 0.0        ## share kept out by the worn clothing
var in_rad_zone := false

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
			_die({"kind": "starvation" if food <= 0.0 else "thirst"})
	elif food > 60.0 and water > 60.0 and health < max_health and radiation <= Radiation.THRESHOLD:
		health = minf(max_health, health + 0.25 * delta)
	changed.emit()


## Damage from an attack or a fall. Ignored outside normal play or inventory (intro, pause, death).
## `cause` names the source (see death_cause); armour does not soften falls.
func damage(amount: float, from: Vector3, cause := {}) -> void:
	if dead or not (Game.state == Game.State.PLAYING or Game.state == Game.State.INVENTORY or Game.state == Game.State.MAP):
		return
	if cause.get("kind", "") != "fall":
		amount *= 1.0 - armor_fraction()
	health = maxf(0.0, health + minf(0.0, -amount))
	hurt.emit(amount, from)
	changed.emit()
	if health <= 0.0:
		_die(cause)


## Damage absorbed by worn clothing and armour (0..0.6).
func armor_fraction() -> float:
	var inter := get_parent().get_node_or_null("Interaction") as PlayerInteraction
	if inter == null:
		return 0.0
	var a := 0.0
	for id in inter.inventory.equipped():
		a += Items.get_item(id).armor
	return minf(a, 0.6)


func _die(cause := {}) -> void:
	if dead:
		return
	dead = true
	death_cause = cause.duplicate()
	died.emit()


func revive(hp: float) -> void:
	dead = false
	health = hp
	set_radiation(0.0, 0.0, rad_protection, false)
	changed.emit()


## Server: new radiation state for this player (Radiation.step); sent on to the player's own peer.
func set_radiation(dose: float, rate: float, prot: float, in_zone: bool) -> void:
	radiation = dose
	rad_rate = rate
	rad_protection = prot
	in_rad_zone = in_zone
	var peer := player.get_multiplayer_authority()
	if multiplayer.is_server() and peer > 1 and multiplayer.get_peers().has(peer):
		_sync_radiation.rpc_id(peer, dose, rate, prot, in_zone)


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_radiation(dose: float, rate: float, prot: float, in_zone: bool) -> void:
	radiation = dose
	rad_rate = rate
	rad_protection = prot
	in_rad_zone = in_zone


## Server: radiation sickness. Gradual, bypasses armour (a vest does not stop gamma rays), no hit flinch.
func radiation_damage(amount: float) -> void:
	if dead or not (Game.state == Game.State.PLAYING or Game.state == Game.State.INVENTORY or Game.state == Game.State.MAP):
		return
	health = maxf(0.0, health - amount)
	changed.emit()
	if health <= 0.0:
		_die({"kind": "radiation"})


func on_jump() -> void:
	stamina = maxf(0.0, stamina - 6.0)
