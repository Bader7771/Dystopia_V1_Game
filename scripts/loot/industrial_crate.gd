class_name IndustrialCrate
extends MilitaryCrate
## A loot container of the Exclusion Zone: a rusted industrial supply crate or a decontamination locker
## (IndustrialLoot). Same server-authoritative flow as MilitaryCrate (rolled by the server, one looter at a time,
## RPC state sync, hidden once emptied until it refills); only the table, the model and the timers differ.

const CRATE_MODEL := preload("res://assets/models/exclusion/ez_crate.glb")
const LOCKER_MODEL := preload("res://assets/models/exclusion/ez_locker.glb")
const ZONE_RESPAWN := {IndustrialLoot.Kind.SUPPLY: 600.0, IndustrialLoot.Kind.LOCKER: 900.0}

var zone_kind: int = IndustrialLoot.Kind.SUPPLY


func setup_zone(p_kind: int, p_elite: bool, seed_value: int) -> void:
	zone_kind = p_kind
	elite = p_elite
	_rng.seed = seed_value
	display_name = "Decontamination Locker" if zone_kind == IndustrialLoot.Kind.LOCKER else "Industrial Crate"
	location_kind = "exclusion"
	open_sound = "military_box_open"


func _roll() -> Array:
	return IndustrialLoot.roll(zone_kind, elite, _rng)


func _respawn_time() -> float:
	return ZONE_RESPAWN[zone_kind] * (1.5 if elite else 1.0)


func _box_model() -> PackedScene:
	return LOCKER_MODEL if zone_kind == IndustrialLoot.Kind.LOCKER else CRATE_MODEL


func _crate_group() -> String:
	return "industrial_crate"


func interact_prompt() -> String:
	if opened and is_empty():
		return "Search %s  (empty)" % display_name
	return ("Search %s" if opened else "Open %s") % display_name
