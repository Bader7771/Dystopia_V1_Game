extends Node
## Registry of every item type in the game (autoload "Items").

const C := ItemData.Category
const S := ItemData.Slot
## Military clothing reuses the survivor's outfit meshes, recoloured (olive, black...).
const OUTFIT_TINTS := {
	&"military_jacket": Color(1, 1, 1),
	&"combat_gloves": Color(0.2, 0.2, 0.2), &"combat_boots": Color(0.22, 0.2, 0.18),
}

var _items: Dictionary = {}


func _enter_tree() -> void:
	var lock := _add(BuildingData.LOCK, "Door Lock", "A handmade iron lock. Select it in the hotbar and press E on your closed wooden door to install it. Aim at the lock and press E to lock or unlock the door.", 5, C.TOOL)
	lock.held_model = BuildingData.model(BuildingData.LOCK)
	var satchel := _add(BuildingData.SATCHEL, "Satchel Charge", "A salvaged demolition charge for breaching timber bases. Select it in the hotbar, aim at a structure, and left-click to attach it and light the fuse.", 5, C.TOOL)
	satchel.pickup_model = satchel.held_model
	satchel.placeable = true
	var pack := _add(SmokingSession.PACK, "Cigarette Packet",
		"Select in the hotbar and left-click to take one cigarette. Left-click again to light it.", 5, C.TOOL)
	pack.pickup_model = pack.held_model
	_add(SmokingSession.CIGARETTE, "Cigarette", "Taken from a cigarette packet.", 1, C.TOOL)
	_add(&"wood", "Wood", "Chopped timber. Used for building, fuel and crafting.", 1000, C.RESOURCE)
	_add(&"stone", "Stone", "Raw stone, broken from rock deposits with a pickaxe.", 1000, C.RESOURCE)
	_add(&"metal", "Metal Fragments", "Smelted metal pieces. Used for better tools and building parts.", 1000, C.RESOURCE)
	_add(&"cloth", "Cloth", "Woven fibre. Used for clothing, bandages and torches.", 250, C.RESOURCE)
	_add(&"stone_hatchet", "Stone Hatchet", "A sharpened stone lashed to a wooden handle. Chops trees for wood.", 1, C.TOOL)
	_add(&"stone_pickaxe", "Stone Pickaxe", "A crude pick for breaking stone deposits into usable stone.", 1, C.TOOL)
	_add(&"torch", "Torch", "A cloth-wrapped stick. Lights the way at night.", 1, C.LIGHT)
	_add(&"rock", "Rock", "A fist-sized rock. Bash trees for wood and stone deposits for stone - slower than a real hatchet or pickaxe.", 1, C.TOOL)

	_clothing(&"cloth_facewrap", "Cloth Hood", "A cloth hood with an eye slit and a striped bandana over the nose and mouth.", S.HEAD, "Outfit_facewrap", 2, 0.02)
	_clothing(&"balaclava", "Knitted Balaclava", "A knitted olive face mask with eye and mouth holes. Cheap to make from a little cloth.", S.HEAD, "Outfit_balaclava", 2, 0.01)
	_clothing(&"canvas_shirt", "Cloth Shirt", "A faded khaki short-sleeved shirt, belted at the waist.", S.TORSO, "Outfit_canvas_shirt", 3, 0.01)
	_clothing(&"canvas_pants", "Cloth Pants", "Baggy khaki trousers rolled up to the calf.", S.LEGS, "Outfit_canvas_pants", 4, 0.02)
	_clothing(&"canvas_boots", "Cloth Boots", "Sacking wrapped around the feet and tied at the ankle.", S.FEET, "Outfit_canvas_boots", 3, 0.02)
	_clothing(&"shirt", "Worn T-Shirt", "A faded cotton T-shirt. Better than nothing against the wind.", S.TORSO, "Outfit_shirt", 3)
	_clothing(&"jacket", "Black Jacket", "A heavy black padded jacket, worn open, with a hood folded into the collar.", S.TORSO, "Outfit_heavy_jacket", 8, 0.04)
	_clothing(&"pants", "Denim Jeans", "Tough denim trousers. Protects your legs from thorns and cold.", S.LEGS, "Outfit_pants", 5, 0.03)
	_clothing(&"boots", "Leather Boots", "Sturdy leather boots. The island floor is rough on bare feet.", S.FEET, "Outfit_boots", 3, 0.02)
	_clothing(&"leather_helmet", "Reinforced Face Guard", "A scuffed ivory hockey-style shell on an elastic harness: angled eye ports, drilled breathing vents.", S.FACE, Outfit.FACE_GUARD, 2, 0.1)
	_clothing(&"hide_vest", "Reinforced Chest Armour", "A canvas carrier with reinforced front and back plates and a flexible lower panel.", S.CHEST, Outfit.PLATE_CARRIER, 4, 0.18)
	_clothing(&"leather_gloves", "Leather Gloves", "Rough leather gloves. Warm hands and a better grip on tools.", S.HANDS, "Outfit_gloves", 2, 0.03)

	var bag := _add(&"sleeping_bag", "Sleeping Bag", "A padded cloth bedroll. Place it on flat ground: when you die you can wake up here instead of on a random beach.\nSelect it in the hotbar · LMB place · R rotate · E on it to pick it up again", 1, C.RESOURCE)
	bag.placeable = true

	var beans := _add(&"canned_beans", "Canned Beans", "A dented tin of beans. Restores 30 food.\nDouble-click or select and left-click to eat.", 10, C.CONSUMABLE)
	beans.restore = {"food": 30.0}
	var bandage := _add(&"bandage", "Bandage", "A roll of coarse cloth. Restores 20 health.\nDouble-click or select and left-click to use.", 10, C.CONSUMABLE)
	bandage.restore = {"health": 20.0}

	# ---- weapons, ammunition and animal products (models: tools/blender/make_weapons.py)
	var ak := _add(&"ak47", "AK-47", "A battered assault rifle. 30-round magazine, fires Rifle Ammo.\nDeadly, but every animal on the island hears it.\nLMB fire · RMB aim · R reload", 1, C.WEAPON)
	var w := WeaponData.new()
	w.kind = WeaponData.Kind.FIREARM
	w.damage = 34.0; w.fire_interval = 0.105; w.automatic = true
	w.ammo_item = &"rifle_ammo"; w.mag_size = 30
	w.spread = 0.035; w.ads_spread = 0.004; w.move_spread = 0.05
	w.recoil_climb = 0.016; w.recoil_yaw = 0.006; w.max_range = 280.0
	w.noise_radius = 110.0; w.fire_sound = "ak_fire"
	ak.weapon = w
	_add(&"rifle_ammo", "Rifle Ammo", "Rifle cartridges for the AK-47. Rare and valuable.", 120, C.AMMO)
	var bow := _add(&"bow", "Bow", "A hand-made ash bow with a sinew string. Quiet and reliable.\nHold LMB to draw, release to shoot. Arrows can be collected again.", 1, C.WEAPON)
	w = WeaponData.new()
	w.kind = WeaponData.Kind.BOW
	w.damage = 48.0; w.ammo_item = &"arrow"; w.projectile_speed = 52.0
	w.noise_radius = 9.0; w.fire_sound = "bow_release"
	bow.weapon = w
	_add(&"arrow", "Arrow", "A straight shaft with a knapped stone head and feather fletching.", 64, C.AMMO)
	var spear := _add(&"spear", "Spear", "A long wooden shaft tipped with sharpened stone.\nLMB thrust · hold RMB and click to throw", 1, C.WEAPON)
	w = WeaponData.melee(32.0, 3.1)
	w.kind = WeaponData.Kind.SPEAR
	w.throw_damage = 70.0; w.projectile_speed = 26.0; w.noise_radius = 7.0
	spear.weapon = w
	var meat := _add(&"raw_meat", "Raw Meat", "Fresh meat from a hunted animal. Best cooked; eaten raw it fills you but makes you a little sick.\nDouble-click or select and left-click to eat.", 20, C.CONSUMABLE)
	meat.restore = {"food": 14.0, "health": -3.0}
	_add(&"animal_hide", "Animal Hide", "A raw pelt. Used for crafting clothing and armour.", 100, C.RESOURCE)

	# ---- military supply station loot (models: tools/blender/make_military_items.py)
	var m4 := _add(&"m4", "M4 Carbine", "A scuffed military carbine with a quad-rail handguard. 30-round magazine, fires Rifle Ammo.\nAccurate and controllable, but loud.\nLMB fire · RMB aim · R reload", 1, C.WEAPON)
	w = WeaponData.new()
	w.kind = WeaponData.Kind.FIREARM
	w.damage = 30.0; w.fire_interval = 0.092; w.automatic = true
	w.ammo_item = &"rifle_ammo"; w.mag_size = 30
	w.spread = 0.028; w.ads_spread = 0.003; w.move_spread = 0.045
	w.recoil_climb = 0.012; w.recoil_yaw = 0.005; w.max_range = 280.0
	w.noise_radius = 105.0; w.fire_sound = "m4_fire"
	m4.weapon = w
	var shotgun := _add(&"shotgun", "Double-Barrel Shotgun", "A worn break-action shotgun with side-by-side barrels and a walnut stock. Two shells, nine pellets per shot.\nDevastating up close, useless at range.\nLMB fire · RMB aim · R reload", 1, C.WEAPON)
	w = WeaponData.new()
	w.kind = WeaponData.Kind.FIREARM
	w.damage = 13.0; w.pellets = 9; w.fire_interval = 0.34; w.automatic = false
	w.ammo_item = &"shotgun_shells"; w.mag_size = 2
	w.spread = 0.07; w.ads_spread = 0.055; w.move_spread = 0.03
	w.recoil_climb = 0.045; w.recoil_yaw = 0.01; w.max_range = 45.0
	w.noise_radius = 95.0; w.fire_sound = "shotgun_fire"
	shotgun.weapon = w
	var revolver := _add(&"revolver", "Revolver", "A six-shot service revolver, blued steel gone grey with age. Fires 9mm Ammo.\nLMB fire · RMB aim · R reload", 1, C.WEAPON)
	w = WeaponData.new()
	w.kind = WeaponData.Kind.FIREARM
	w.damage = 28.0; w.fire_interval = 0.32; w.automatic = false
	w.ammo_item = &"pistol_ammo"; w.mag_size = 6
	w.spread = 0.03; w.ads_spread = 0.008; w.move_spread = 0.04
	w.recoil_climb = 0.03; w.recoil_yaw = 0.008; w.max_range = 120.0
	w.noise_radius = 80.0; w.fire_sound = "revolver_fire"
	revolver.weapon = w
	_add(&"pistol_ammo", "9mm Ammo", "Pistol cartridges. Used by the Revolver.", 100, C.AMMO)
	_add(&"shotgun_shells", "Shotgun Shells", "12 gauge buckshot shells. Used by the Double-Barrel Shotgun.", 64, C.AMMO)
	_add(&"weapon_parts", "Weapon Parts", "Springs, pins and a bolt carrier salvaged from a military armoury.\nValuable for repairing and building firearms.", 20, C.RESOURCE)

	_clothing(&"military_helmet", "Ivory Face Mask", "A weathered ivory hockey-style mask with a riveted steel brow bar, angled eye ports and drilled breathing vents.", S.FACE, Outfit.FACE_GUARD, 2, 0.16)
	_clothing(&"kevlar_vest", "Plate Carrier", "A fitted carrier with front and rear protective plates, shoulder buckles and a padded waist strap.", S.CHEST, Outfit.PLATE_CARRIER, 4, 0.28)
	_clothing(&"military_jacket", "Military Jacket", "A heavy black padded jacket, army issue, with reinforced shoulders and elbows.", S.TORSO, "Outfit_heavy_jacket", 9, 0.07)
	_clothing(&"camo_pants", "Segmented Leg Guards", "Strapped thigh plates with independent padded knee and shin guards.", S.LEGS, Outfit.LEG_GUARDS, 6, 0.06)
	_clothing(&"combat_gloves", "Combat Gloves", "Black tactical gloves with hard knuckles.", S.HANDS, "Outfit_gloves", 2, 0.05)
	_clothing(&"combat_boots", "Combat Boots", "Heavy black military boots with steel toes.", S.FEET, "Outfit_boots", 4, 0.05)
	for id in [&"military_jacket", &"combat_gloves", &"combat_boots"]:
		_items[id].outfit_tint = OUTFIT_TINTS[id]

	# exclusion zone (the radioactive industrial site, ExclusionZone): blue hazmat suit and low-tier gun materials.
	for id in [&"military_helmet", &"leather_helmet"]:
		_items[id].icon = load("res://assets/icons/face_armor.png")
	for id in [&"kevlar_vest", &"hide_vest"]:
		_items[id].icon = load("res://assets/icons/chest_armor.png")
	_items[&"camo_pants"].icon = load("res://assets/icons/leg_armor.png")

	# rad_protection sums to 0.95 for the full suit (Radiation.protection); armour stays low: it is not combat gear.
	# ONE complete suit: hood with visor and gas mask, body, gloves and boots; worn and taken off as one item and
	# covers every clothing slot (Inventory refuses other clothing while it is worn).
	_clothing(&"hazmat_suit", "Hazmat Suit", "A complete blue chemical protection suit: hood with a smoked visor and a gas mask, air hoses, rubber gloves and boots, all in one piece.\nCovers the whole body. Radiation protection 95%.", S.TORSO, "Outfit_hazmat_suit", 16, 0.12)
	_items[&"hazmat_suit"].rad_protection = 0.95
	_items[&"hazmat_suit"].full_body = true
	_add(&"gunpowder", "Gunpowder", "Coarse black powder scraped out of old industrial charges. Used for ammunition.", 250, C.RESOURCE)
	_add(&"metal_pipe", "Metal Pipe", "A short length of thick-walled steel pipe. Makes a good gun barrel.", 10, C.RESOURCE)
	_add(&"gun_spring", "Gun Spring", "A tempered steel spring. Needed to build simple firearms.", 20, C.RESOURCE)

	var small_kit := _add(&"small_medkit", "Small Medkit", "A compact first-aid kit: dressings, antiseptic, tape. Restores 40 health.\nDouble-click or select and left-click to use.", 5, C.CONSUMABLE)
	small_kit.restore = {"health": 40.0}
	var large_kit := _add(&"large_medkit", "Large Medkit", "A full military trauma kit. Restores 75 health.\nDouble-click or select and left-click to use.", 3, C.CONSUMABLE)
	large_kit.restore = {"health": 75.0}
	var pills := _add(&"painkillers", "Painkillers", "A bottle of military-issue painkillers. Restores 15 health.\nDouble-click or select and left-click to use.", 10, C.CONSUMABLE)
	pills.restore = {"health": 15.0}

	# melee values of the starting tools (they also hurt animals)
	_items[&"stone_hatchet"].weapon = WeaponData.melee(22.0, 2.7, true)
	_items[&"stone_pickaxe"].weapon = WeaponData.melee(20.0, 2.7, true)
	_items[&"torch"].weapon = WeaponData.melee(9.0, 2.5)
	# the starter rock: short reach, weaker blows (more hits per tree / deposit) and a smaller yield (ResourceNode.yields)
	_items[&"rock"].weapon = WeaponData.melee(12.0, 2.4, true)
	_items[&"rock"].weapon.gather_damage = Vector2(12.0, 16.0)

	for id in [&"ak47", &"bow", &"arrow", &"spear", &"rifle_ammo", &"raw_meat", &"animal_hide", &"m4", &"shotgun", &"revolver",
			&"pistol_ammo", &"shotgun_shells", &"weapon_parts", &"small_medkit", &"large_medkit", &"painkillers"]:
		_items[id].pickup_model = _items[id].held_model
	_items[&"wood"].pickup_model = load("res://assets/models/survival/wood_pickup.glb")
	_items[&"stone"].pickup_model = load("res://assets/models/survival/stone_pickup.glb")


func _add(id: StringName, nm: String, desc: String, stack: int, cat: int) -> ItemData:
	var d := ItemData.new()
	d.id = id
	d.display_name = nm
	d.description = desc
	d.max_stack = stack
	d.category = cat
	var icon_path := "res://assets/icons/%s.png" % id
	if ResourceLoader.exists(icon_path):
		d.icon = load(icon_path)
	var model_path := "res://assets/models/items/%s.glb" % id
	if ResourceLoader.exists(model_path):
		d.held_model = load(model_path)
	_items[id] = d
	return d


func _clothing(id: StringName, nm: String, desc: String, slot: int, mesh: String, warmth: int, armor := 0.0) -> void:
	var d := _add(id, nm, desc, 1, C.CLOTHING)
	d.equip_slot = slot
	d.outfit_mesh = mesh
	d.warmth = warmth
	d.armor = armor


func get_item(id: StringName) -> ItemData:
	return _items.get(id)


func all_ids() -> Array:
	return _items.keys()
