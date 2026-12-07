class_name IndustrialLoot
extends RefCounted
## Loot of the Exclusion Zone (the abandoned radioactive industrial site): low-tier crafting materials for simple
## firearms, never guns. It complements the military station instead of replacing it: no M4 / AK, no armour, no
## rifle ammunition. Rows are [item id, weight, min qty, max qty]; a crate draws `rolls` distinct rows.
##   SUPPLY  industrial crates: gunpowder, metal fragments, springs, pipes. ELITE = the crates inside the hot
##           zones (reactor hall, waste pit): about twice the gunpowder and the only real chance of weapon parts.
##   LOCKER  decontamination lockers: a little first aid, and the complete one-piece hazmat suit: always in the
##           elite locker (inside the hot reactor hall, reached unprotected), SUIT_CHANCE in the two others.

enum Kind { SUPPLY, LOCKER }

const SUIT := &"hazmat_suit"
const SUIT_CHANCE := 0.3

const TABLES := {
	Kind.SUPPLY: {
		"rolls": [[2, 3], [3, 4]],
		"standard": [[&"gunpowder", 34, 15, 40], [&"metal", 30, 20, 60], [&"gun_spring", 14, 1, 2],
			[&"metal_pipe", 12, 1, 1], [&"cloth", 12, 5, 15], [&"weapon_parts", 3, 1, 1]],
		"elite": [[&"gunpowder", 30, 30, 70], [&"gun_spring", 20, 1, 3], [&"metal_pipe", 18, 1, 2],
			[&"metal", 18, 40, 90], [&"weapon_parts", 10, 1, 2], [&"pistol_ammo", 8, 6, 14]],
	},
	Kind.LOCKER: {
		"rolls": [[1, 1], [1, 2]],
		"standard": [[&"bandage", 30, 1, 3], [&"cloth", 24, 4, 10], [&"painkillers", 14, 1, 1], [&"gunpowder", 16, 10, 20]],
		"elite": [[&"bandage", 30, 1, 3], [&"small_medkit", 20, 1, 1], [&"painkillers", 20, 1, 2], [&"gunpowder", 16, 10, 25]],
	},
}


## Returns an Array of [id, qty, extra] to put into a crate.
static func roll(kind: int, elite: bool, rng: RandomNumberGenerator) -> Array:
	var tier := 1 if elite else 0
	var out: Array = []
	var have := {}
	if kind == Kind.LOCKER and (elite or rng.randf() < SUIT_CHANCE):
		out.append([SUIT, 1, {}])
		have[SUIT] = true
	var t: Dictionary = TABLES[kind]
	var table: Array = t["elite" if elite else "standard"]
	var r: Array = t["rolls"][tier]
	var n := rng.randi_range(r[0], r[1])
	var guard := 0
	while n > 0 and guard < 40:
		guard += 1
		var e: Array = MilitaryLoot._pick(table, 1, rng)
		if have.has(e[0]):
			continue
		have[e[0]] = true
		out.append([e[0], rng.randi_range(e[2], e[3]), {}])
		n -= 1
	return out
