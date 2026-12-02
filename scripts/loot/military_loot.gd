class_name MilitaryLoot
extends RefCounted
## Loot tables of the Abandoned Military Supply Station crates. Pure data + a roller; only the server calls roll().
##
## Each crate kind has a STANDARD and an ELITE tier (elite crates sit in the hard-to-reach spots: the back of the
## hangar, the open container, the hut on the chimney platform). Every table entry is
##     [item id, weight, min qty, max qty]
## and a crate draws `rolls` distinct entries. Weapons use a separate, low "weapon chance" so rifles stay rare:
##     standard weapon crate: 30 % chance of any gun -> AK-47 ~4 % per crate
##     elite weapon crate:    65 % chance of any gun -> AK-47 ~15 % per crate
## The M4 is EXCLUSIVE to the single SPECIAL crate (SPECIAL_M4_CHANCE per fill); it never comes from ordinary
## crates or soldiers. Soldiers (SOLDIER) drop modest everyday supplies only: no guns, no armour.

enum Kind { WEAPON, ARMOR, MEDICAL, SPECIAL, SOLDIER }

const SPECIAL_M4_CHANCE := 0.09
## When the special crate holds no M4 it gets one of these instead (id, weight, min, max)
const SPECIAL_ALTERNATIVES := [
	[&"kevlar_vest", 12, 1, 1], [&"military_helmet", 20, 1, 1], [&"shotgun", 12, 1, 1],
	[&"large_medkit", 24, 1, 1], [&"weapon_parts", 32, 2, 4],
]

const WEAPON_CHANCE := [0.30, 0.65]            # [standard, elite]
const GUNS := [                               # id, weight standard, weight elite  (no M4: special crate only)
	[&"revolver", 46, 30],
	[&"shotgun", 30, 34],
	[&"ak47", 12, 20],
]

const TABLES := {
	Kind.WEAPON: {
		"rolls": [[2, 3], [3, 4]],
		"standard": [[&"pistol_ammo", 30, 10, 24], [&"shotgun_shells", 24, 6, 14], [&"rifle_ammo", 14, 10, 30],
			[&"weapon_parts", 22, 1, 3], [&"metal", 18, 15, 40]],
		"elite": [[&"pistol_ammo", 20, 18, 36], [&"shotgun_shells", 20, 10, 20], [&"rifle_ammo", 30, 24, 60],
			[&"weapon_parts", 26, 2, 5], [&"metal", 8, 30, 60]],
	},
	Kind.ARMOR: {
		"rolls": [[2, 2], [2, 3]],
		"standard": [[&"military_helmet", 14, 1, 1], [&"kevlar_vest", 6, 1, 1], [&"military_jacket", 18, 1, 1],
			[&"camo_pants", 18, 1, 1], [&"combat_gloves", 20, 1, 1], [&"combat_boots", 20, 1, 1], [&"cloth", 16, 8, 24]],
		"elite": [[&"military_helmet", 20, 1, 1], [&"kevlar_vest", 18, 1, 1], [&"military_jacket", 16, 1, 1],
			[&"camo_pants", 16, 1, 1], [&"combat_gloves", 14, 1, 1], [&"combat_boots", 14, 1, 1]],
	},
	Kind.SPECIAL: {
		"rolls": [[2, 3], [2, 3]],
		"standard": [[&"rifle_ammo", 34, 18, 36], [&"weapon_parts", 26, 2, 4], [&"small_medkit", 20, 1, 2],
			[&"shotgun_shells", 12, 8, 16], [&"pistol_ammo", 8, 20, 36]],
		"elite": [],
	},
	Kind.SOLDIER: {
		"rolls": [[2, 3], [2, 3]],
		"standard": [[&"bandage", 30, 1, 2], [&"cloth", 26, 4, 12], [&"rifle_ammo", 14, 4, 12], [&"pistol_ammo", 12, 5, 14],
			[&"painkillers", 10, 1, 1], [&"small_medkit", 5, 1, 1], [&"metal", 14, 5, 15], [&"canned_beans", 10, 1, 1],
			[&"weapon_parts", 4, 1, 1]],
		"elite": [],
	},
	Kind.MEDICAL: {
		"rolls": [[2, 3], [3, 4]],
		"standard": [[&"bandage", 40, 2, 4], [&"small_medkit", 28, 1, 2], [&"painkillers", 26, 1, 3],
			[&"large_medkit", 6, 1, 1], [&"cloth", 10, 5, 12]],
		"elite": [[&"bandage", 26, 3, 6], [&"small_medkit", 30, 1, 3], [&"painkillers", 22, 2, 4],
			[&"large_medkit", 22, 1, 2]],
	},
}


## Returns an Array of [id, qty, extra] to put into a crate.
static func roll(kind: int, elite: bool, rng: RandomNumberGenerator) -> Array:
	var tier := 1 if elite else 0
	var out: Array = []
	var have := {}
	if kind == Kind.SPECIAL:
		elite = false
		if rng.randf() < SPECIAL_M4_CHANCE:
			out.append([&"m4", 1, {"ammo": rng.randi_range(6, 18)}])
			have[&"m4"] = true
		else:
			var alt: Array = _pick(SPECIAL_ALTERNATIVES, 1, rng)
			var extra := {"ammo": 2} if alt[0] == &"shotgun" else {}
			out.append([alt[0], rng.randi_range(alt[2], alt[3]), extra])
			have[alt[0]] = true
	elif kind == Kind.SOLDIER:
		elite = false
	if kind == Kind.WEAPON and rng.randf() < WEAPON_CHANCE[tier]:
		var gun: StringName = _pick(GUNS, 1 + tier, rng)[0]
		var w: WeaponData = Items.get_item(gun).weapon
		out.append([gun, 1, {"ammo": 2 if gun == &"shotgun" else rng.randi_range(0, w.mag_size / 2)}])
		have[gun] = true
		if rng.randf() < 0.75:     # usually with a handful of the right ammunition
			out.append([w.ammo_item, rng.randi_range(w.mag_size / 2, w.mag_size + 6), {}])
			have[w.ammo_item] = true
	var t: Dictionary = TABLES[kind]
	var table: Array = t["elite" if elite else "standard"]
	var r: Array = t["rolls"][tier]
	var n := rng.randi_range(r[0], r[1])
	var guard := 0
	while n > 0 and guard < 40:
		guard += 1
		var e: Array = _pick(table, 1, rng)
		if have.has(e[0]):
			continue
		have[e[0]] = true
		out.append([e[0], rng.randi_range(e[2], e[3]), {}])
		n -= 1
	return out


static func _pick(table: Array, weight_col: int, rng: RandomNumberGenerator) -> Array:
	var total := 0
	for e in table:
		total += e[weight_col]
	var x := rng.randi_range(0, total - 1)
	for e in table:
		x -= e[weight_col]
		if x < 0:
			return e
	return table[0]
