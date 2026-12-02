class_name WeaponData
extends Resource
## Reusable definition of how an item fights (attached to ItemData.weapon). WeaponController reads these values;
## the viewmodel animation comes from HoldProfiles. Values are fictional and tuned for game balance.

enum Kind { MELEE, FIREARM, BOW, SPEAR }

@export var kind := Kind.MELEE
@export var damage := 20.0            ## per hit / bullet / arrow at full draw
@export var reach := 2.7              ## melee reach from the eyes (m)
@export var fire_interval := 0.1      ## firearm: seconds between shots
@export var automatic := false
@export var ammo_item: StringName = &""
@export var mag_size := 0
@export var spread := 0.0             ## hip-fire cone half-angle (rad)
@export var ads_spread := 0.0
@export var move_spread := 0.0        ## extra spread at full running speed
@export var recoil_climb := 0.0       ## camera pitch kick per shot (rad)
@export var recoil_yaw := 0.0
@export var max_range := 300.0
@export var projectile_speed := 0.0   ## bow / thrown spear (m/s)
@export var throw_damage := 0.0
@export var gathers := false          ## chops / mines resource nodes (needs a matching ResourceNode.tool)
@export var gather_damage := Vector2(19.0, 26.0)
@export var noise_radius := 12.0      ## animals within this distance hear the attack
@export var pellets := 1             ## firearm: projectiles per shot (shotgun buckshot), each doing `damage`
@export var cycle_sound := ""        ## firearm: action sound after each shot (shotgun pump)
@export var fire_sound := ""
@export var hit_sound := ""


static func melee(dmg: float, reach_m := 2.7, gathers_res := false) -> WeaponData:
	var w := WeaponData.new()
	w.kind = Kind.MELEE
	w.damage = dmg
	w.reach = reach_m
	w.gathers = gathers_res
	w.noise_radius = 8.0
	return w
