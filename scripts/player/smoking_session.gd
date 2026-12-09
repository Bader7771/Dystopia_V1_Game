class_name SmokingSession
extends Node

const PACK := &"cigarette_pack"
const CIGARETTE := &"cigarette"
const CAPACITY := 20
const EXTRACT_TIME := 1.34
const LIGHT_TIME := 1.72
const FINISH_TIME := 0.56
const FLAME_TIME := 0.89

enum Stage { IDLE, EXTRACT, HOLD, LIGHT, SMOKE, FINISH }

@export_range(2.0, 75.0, 0.5) var duration := 16.0
@export_range(0.0, 20.0, 0.5) var health_per_cigarette := 4.0

var stage := Stage.IDLE
var elapsed := 0.0

@onready var who: PlayerInteraction = get_parent()
@onready var stats: PlayerStats = get_parent().get_parent().get_node("Stats")


func _ready() -> void:
	set_process(false)


static func remaining(slot: Dictionary) -> int:
	return clampi(int(slot.get("cigarettes", CAPACITY)), 0, CAPACITY)


func use() -> void:
	if not Game.is_playing() or stats.dead:
		return
	var world := who.construction()
	if not world or not world.supported():
		Game.toast("Smoking is available in local worlds", null, Game.Note.INFO)
		return
	match stage:
		Stage.IDLE:
			_extract(world)
		Stage.HOLD:
			if who.body.viewmodel.is_ready():
				_enter(Stage.LIGHT)


func _extract(world: BuildingWorld) -> void:
	var index := who.active_slot
	var slot = who.inventory.get_slot(index)
	if slot == null or slot.id != PACK or who.body.held_item() != PACK or not who.body.viewmodel.is_ready():
		return
	var count := remaining(slot)
	if count == 0:
		Game.toast("The cigarette packet is empty", Items.get_item(PACK).icon, Game.Note.INFO)
		return
	var inventory := who.inventory
	var previous := inventory.slots.duplicate(true)
	inventory.set_block_signals(true)
	if int(slot.qty) == 1:
		slot.cigarettes = count - 1
	else:
		inventory.take_from(index, 1)
		if inventory.add_item(PACK, 1, {"cigarettes": count - 1}) != 0:
			inventory.slots = previous
			inventory.set_block_signals(false)
			Game.toast("Make room for the opened packet", null, Game.Note.WARN)
			return
	inventory.set_block_signals(false)
	if not world._save_state():
		inventory.slots = previous
		Game.toast("Couldn't save the packet", null, Game.Note.WARN)
		return
	_enter(Stage.EXTRACT)
	inventory.changed.emit()


func _process(delta: float) -> void:
	if stage == Stage.IDLE:
		return
	if stats.dead:
		cancel()
		who._refresh_held()
		return
	if not Game.is_playing():
		return
	var last := elapsed
	elapsed += delta
	match stage:
		Stage.EXTRACT:
			if last < 0.58 and elapsed >= 0.58:
				Sfx.play("cloth", -15.0)
			if elapsed >= EXTRACT_TIME:
				_enter(Stage.HOLD)
				who.body.viewmodel.handoff(CIGARETTE)
				Game.toast("Left-click to light the cigarette", Items.get_item(CIGARETTE).icon, Game.Note.INFO)
		Stage.LIGHT:
			if last < FLAME_TIME and elapsed >= FLAME_TIME:
				Sfx.play("cloth", -17.0)
			if elapsed >= LIGHT_TIME:
				_enter(Stage.SMOKE)
		Stage.SMOKE:
			var active := maxf(0.0, minf(elapsed, duration) - last)
			if stats.health < stats.max_health:
				stats.health = minf(stats.max_health, stats.health + active * health_per_cigarette / duration)
				stats.changed.emit()
			if elapsed >= duration:
				_enter(Stage.FINISH)
		Stage.FINISH:
			if elapsed >= FINISH_TIME:
				cancel()
				who._refresh_held()


func burn_fraction() -> float:
	if stage == Stage.FINISH:
		return 1.0
	return clampf(elapsed / duration, 0.0, 1.0) if stage == Stage.SMOKE else 0.0


func lit() -> bool:
	return stage == Stage.SMOKE or (stage == Stage.LIGHT and elapsed >= FLAME_TIME)


func cancel() -> void:
	_enter(Stage.IDLE)


func _enter(next: Stage) -> void:
	stage = next
	elapsed = 0.0
	set_process(next != Stage.IDLE)
