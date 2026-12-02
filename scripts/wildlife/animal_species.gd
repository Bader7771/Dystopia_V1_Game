class_name AnimalSpecies
extends Resource
## Definition of an animal kind: model, body size, senses, speeds, combat and loot. All AI behaviour lives in
## Animal; species only change numbers and a few personality switches.

@export var id: StringName
@export var display_name := ""
@export var model_path := ""
@export var max_health := 100.0
# body (collision capsule lying along the body)
@export var body_radius := 0.3
@export var body_length := 1.2
@export var body_height := 0.55          ## capsule centre above the ground
@export var eye_height := 0.8
# movement (m/s)
@export var walk_speed := 1.5
@export var trot_speed := 3.8
@export var run_speed := 7.6
@export var turn_rate := 5.0             ## rad/s
@export var strides := Vector3(1.1, 1.7, 2.7)   ## metres per gait cycle: walk, trot, gallop
# senses
@export var sight := 28.0
@export var hearing := 14.0
@export var aggro_range := 24.0          ## starts the chase from the alert state
@export var give_up := 45.0              ## stops chasing past this distance
@export var alert_time := Vector2(1.2, 2.2)
@export var always_aggressive := true    ## false: only attacks when approached closely or hurt (bear)
@export var provoke_range := 10.0        ## non-aggressive species: closer than this triggers an attack
@export var flee_health := 0.0           ## fraction of health under which it runs away (0 = never)
# combat
@export var attack_range := 1.7
@export var attack_damage := Vector2(9.0, 13.0)
@export var attack_interval := 1.15
@export var attack_hit_at := 0.32        ## seconds into the attack animation when the damage lands
# loot
@export var meat := Vector2i(3, 5)
@export var hide := Vector2i(2, 3)
# fur
@export var fur_len := 0.025
@export var fur_shells := 8
@export var fur_density := 2.5
# sounds (Sfx names)
@export var snd_alert := ""
@export var snd_attack := ""
@export var snd_hurt := ""
@export var snd_death := ""
@export var snd_call := ""
@export var snd_step := "paw_step"


static func wolf() -> AnimalSpecies:
	var s := AnimalSpecies.new()
	s.id = &"wolf"
	s.display_name = "Wolf"
	s.model_path = "res://assets/models/animals/wolf.glb"
	s.max_health = 90.0
	s.body_radius = 0.26; s.body_length = 1.25; s.body_height = 0.62; s.eye_height = 0.88
	s.walk_speed = 1.5; s.trot_speed = 3.8; s.run_speed = 7.6
	s.strides = Vector3(1.15, 1.8, 2.8)
	s.sight = 30.0; s.hearing = 15.0; s.aggro_range = 24.0; s.give_up = 45.0
	s.flee_health = 0.22
	s.attack_range = 1.75; s.attack_damage = Vector2(9, 13); s.attack_interval = 1.15; s.attack_hit_at = 0.3
	s.meat = Vector2i(3, 5); s.hide = Vector2i(2, 3)
	s.fur_len = 0.028; s.fur_shells = 8; s.fur_density = 2.6
	s.snd_alert = "wolf_growl"; s.snd_attack = "wolf_snarl"; s.snd_hurt = "wolf_yelp"; s.snd_death = "wolf_death"
	s.snd_call = "wolf_howl"; s.snd_step = "paw_step"
	return s


static func bear() -> AnimalSpecies:
	var s := AnimalSpecies.new()
	s.id = &"bear"
	s.display_name = "Bear"
	s.model_path = "res://assets/models/animals/bear.glb"
	s.max_health = 260.0
	s.body_radius = 0.44; s.body_length = 1.85; s.body_height = 0.78; s.eye_height = 0.95
	s.walk_speed = 1.25; s.trot_speed = 3.0; s.run_speed = 6.6; s.turn_rate = 3.2
	s.strides = Vector3(1.3, 2.0, 2.9)
	s.sight = 20.0; s.hearing = 12.0; s.aggro_range = 10.0; s.give_up = 35.0
	s.always_aggressive = false; s.provoke_range = 9.0
	s.alert_time = Vector2(2.5, 3.5)
	s.attack_range = 2.35; s.attack_damage = Vector2(20, 28); s.attack_interval = 1.8; s.attack_hit_at = 0.5
	s.meat = Vector2i(8, 12); s.hide = Vector2i(5, 7)
	s.fur_len = 0.045; s.fur_shells = 10; s.fur_density = 2.0
	s.snd_alert = "bear_huff"; s.snd_attack = "bear_roar"; s.snd_hurt = "bear_hurt"; s.snd_death = "bear_death"
	s.snd_call = "bear_huff"; s.snd_step = "bear_step"
	return s
