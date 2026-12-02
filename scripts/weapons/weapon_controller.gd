class_name WeaponController
extends Node
## Turns input into actions for the item in the hands, using its WeaponData:
##   MELEE    hatchet / pickaxe / torch: swing; the "hit" moment of the swing chops, mines or hurts an animal
##   SPEAR    thrust like a melee weapon; hold RMB for the throwing stance, click to throw (the spear lands as a pickup)
##   FIREARM  AK-47: hitscan with spread and recoil, magazine stored on the inventory slot ("ammo"), R reloads
##            from Rifle Ammo in the inventory, RMB aims down the sights
##   BOW      hold LMB to draw, release to shoot an arrow projectile (power grows with the draw)
## The viewmodel plays the animation and reports its key moments through clip_event; this node does the gameplay.
## Nothing happens unless the game is in normal play (inventory, pause, intro and death all block weapons).

signal ammo_changed
signal hit_confirmed(killed: bool)
signal fired

const SHOT_MASK := 1 | 16          ## world + creatures (pickups are ignored by attacks)

var last_arrow_origin := Vector3.ZERO   ## debug / tests: where and which way the last arrow left
var last_arrow_dir := Vector3.ZERO
var vm: Viewmodel
var reloading := false
var _cooldown := 0.0
var _heat := 0.0                   ## rifle: extra spread from sustained fire
var _recoil_debt := 0.0            ## camera climb to recover when the trigger is released
var _since_shot := 9.0
var _dry_clicked := false
var _trigger_reset := true     ## semi-automatic weapons fire once per trigger pull
var _draw_sound := false
var _remote_shotgun_reload := false
var _thrown := false
var drive_viewmodel := true        ## autotest turns this off to pose the viewmodel directly

@onready var player: PlayerController = get_parent()
@onready var interaction: PlayerInteraction = get_parent().get_node("Interaction")
@onready var body: PlayerBody = get_parent().get_node("Body")


func _ready() -> void:
	vm = body.viewmodel
	vm.clip_event.connect(_on_clip_event)
	vm.switched.connect(func(_id): reloading = false; ammo_changed.emit())
	interaction.inventory.changed.connect(func(): ammo_changed.emit())
	interaction.hotbar_changed.connect(func(_i): ammo_changed.emit())


# ================================================================ queries (HUD, tests)

func held_id() -> StringName:
	return body.held_item()


func weapon() -> WeaponData:
	var id := held_id()
	if id == &"":
		return null
	var d: ItemData = Items.get_item(id)
	return d.weapon if d else null


func slot() -> Variant:
	return interaction.inventory.get_slot(interaction.active_slot)


## Rounds in the rifle's magazine (stored on the inventory slot, so it survives switching and moving the rifle).
func loaded() -> int:
	var s = slot()
	if s == null:
		return 0
	if s.id == &"shotgun":
		return clampi(int(s.get("ammo", 2)), 0, Items.get_item(&"shotgun").weapon.mag_size)
	return int(s.get("ammo", 0))


func reserve() -> int:
	var w := weapon()
	return interaction.inventory.count(w.ammo_item) if w and w.ammo_item != &"" else 0


# ================================================================ input

func _unhandled_input(event: InputEvent) -> void:
	if not Game.is_playing() or not player.is_multiplayer_authority():
		return
	if event.is_action_pressed("reload"):
		reload()
	elif event.is_action_pressed("inspect"):
		inspect()


func _process(delta: float) -> void:
	_cooldown -= delta
	_since_shot += delta
	if not player.is_multiplayer_authority():
		return
	_heat = move_toward(_heat, 0.0, delta * 0.08)
	var playing := Game.is_playing()
	var w := weapon()
	var kind := w.kind if w else -1
	var lmb := playing and Input.is_action_pressed("use")
	var rmb := playing and Input.is_action_pressed("aim")
	if drive_viewmodel:
		vm.aim_want = rmb and kind == WeaponData.Kind.FIREARM and not reloading
		vm.throw_want = rmb and kind == WeaponData.Kind.SPEAR and not _thrown
	player.head.zoom = 0.72 if vm.aim > 0.5 else 1.0
	player.head.sens_scale = 0.6 if vm.aim > 0.5 else 1.0
	if not drive_viewmodel:
		pass
	elif kind == WeaponData.Kind.BOW:
		_bow(w, lmb)
	else:
		vm.draw_want = false
	if not lmb:
		_dry_clicked = false
		_trigger_reset = true
	# camera recoil recovery once the trigger is released
	if _since_shot > 0.12 and _recoil_debt > 0.0:
		var r := minf(_recoil_debt, delta * 0.18)
		_recoil_debt -= r
		player.head.look(0.0, -r)
	if vm.clip_name == "inspect" and (lmb or rmb):
		vm.cancel_clip()          # shooting / aiming interrupts the inspection
	if not playing or w == null or not vm.is_ready():
		return
	match kind:
		WeaponData.Kind.MELEE:
			if lmb and vm.clip_name == "":
				vm.play("attack")
		WeaponData.Kind.SPEAR:
			if lmb and vm.clip_name == "":
				if vm.throw_ready > 0.9:
					vm.play("throw")
				elif vm.throw_ready < 0.05:
					vm.play("attack")
		WeaponData.Kind.FIREARM:
			if lmb and not reloading and vm.clip_name != "reload" and _cooldown <= 0.0 and (w.automatic or _trigger_reset):
				_trigger_reset = false
				_fire_rifle(w)


## Look the held weapon over (F). Only items whose hold profile has an "inspect" clip (the rifle).
func inspect() -> bool:
	if reloading or vm.aim > 0.1 or not vm.has_clip("inspect"):
		return false
	return vm.play("inspect")


func reload() -> bool:
	var w := weapon()
	if w == null or w.kind != WeaponData.Kind.FIREARM or reloading:
		return false
	if loaded() >= w.mag_size:
		return false
	if reserve() <= 0:
		Game.toast("No %s" % Items.get_item(w.ammo_item).display_name, Items.get_item(w.ammo_item).icon, Game.Note.WARN)
		return false
	if vm.clip_name == "inspect":
		vm.cancel_clip()
	if not vm.play("reload"):
		return false
	reloading = true
	if held_id() == &"shotgun":
		vm.shotgun_spent = int(slot().get("spent_chambers", 0))
		vm.shotgun_reload_count = mini(w.mag_size - loaded(), reserve())
		vm.shotgun_reload_first = 1 if loaded() == 0 and vm.shotgun_reload_count == 1 else 0
		if not multiplayer.is_server():
			if rpc_id(1, "_request_shotgun_reload", interaction.active_slot) != OK:
				vm.cancel_clip()
				reloading = false
				return false
	return true


func _on_clip_event(nm: String) -> void:
	var w := weapon()
	match nm:
		"swing":
			Sfx.play("thrust" if held_id() == &"spear" else "swing", -9.0, 0.12)
		"hit":
			_melee_hit(w)
		"release":
			_throw_spear(w)
		"mag_out":
			Sfx.play("ak_mag_out", -4.0)
		"mag_in":
			Sfx.play("ak_mag_in", -3.0)
		"bolt":
			Sfx.play("ak_bolt", -3.0)
		"cylinder_open", "cylinder_close":
			Sfx.play("revolver_cylinder", -3.0)
		"shell":
			Sfx.play("ak_mag_in", -10.0, 0.11)
		"break_open", "break_close":
			Sfx.play("ak_bolt", -9.0, 0.08)
		"extract":
			if vm.shotgun_spent != 0:
				Sfx.play("shell_casing", -8.0, 0.08)
		"reloaded":
			_finish_reload(w)
		"handle":   # inspection: hands shifting on the rifle
			Sfx.play("cloth", -14.0, 0.15)


# ================================================================ melee

func _ray(reach: float, dir := Vector3.ZERO) -> Dictionary:
	var cam := player.head.camera
	var from := cam.global_position
	if dir == Vector3.ZERO:
		dir = -cam.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, SHOT_MASK, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(q)


func _melee_hit(w: WeaponData) -> void:
	if w == null or not Game.is_playing():
		return
	var hit := _ray(w.reach)
	_alert(w.noise_radius)
	if hit.is_empty():
		return
	var col: Object = hit.collider
	if col.has_method("take_damage"):
		var killed: bool = col.take_damage(w.damage * randf_range(0.9, 1.1), player.global_position, hit.position)
		ImpactFX.blood(get_tree().current_scene, hit.position, hit.normal)
		Sfx.play_at("hit_flesh", hit.position, -2.0)
		hit_confirmed.emit(killed)
		return
	var d: ItemData = Items.get_item(held_id())
	if w.gathers or d.category == ItemData.Category.TOOL or d.category == ItemData.Category.LIGHT:
		if interaction.gather_hit(held_id(), hit, w.gather_damage):
			return
	if not (hit.collider is ResourcePickup):
		Sfx.play_at("arrow_hit" if held_id() == &"spear" else "wrong_tool", hit.position, -9.0)


# ================================================================ rifle

func _fire_rifle(w: WeaponData, remote_owner := 0) -> void:
	var double_barrel := held_id() == &"shotgun"
	if double_barrel and not multiplayer.is_server():
		rpc_id(1, "_request_shotgun_fire", interaction.active_slot)
		return
	var s = slot()
	if s == null:
		return
	if loaded() <= 0:
		if remote_owner != 0:
			_send_shotgun_state(remote_owner, interaction.active_slot)
			return
		if not _dry_clicked:
			_dry_clicked = true
			Sfx.play("ak_dry", -2.0)
			if reserve() > 0:
				Game.toast("Press R to reload", null, Game.Note.INFO)
		return
	var barrel := (0 if loaded() == w.mag_size else 1) if double_barrel else -1
	if double_barrel:
		s["spent_chambers"] = int(s.get("spent_chambers", 0)) | (1 << barrel)
	s["ammo"] = loaded() - 1
	_cooldown = w.fire_interval
	_since_shot = 0.0
	var cam := player.head.camera
	var moving := clampf(player.horizontal_speed() / player.sprint_speed, 0.0, 1.0)
	var cone := lerpf(w.spread, w.ads_spread, vm.aim) + w.move_spread * moving * (1.0 - vm.aim * 0.6) + _heat
	_heat = minf(_heat + 0.004, 0.03)
	# one ray per projectile (buckshot: several pellets, damage summed per target so a kill registers once)
	var dmg_by := {}
	var killed_any := false
	var falloff_start := 60.0 if w.pellets <= 1 else 8.0
	for k in w.pellets:
		var dir := _spread_dir(-cam.global_basis.z, cone)
		var hit := _ray(w.max_range, dir)
		if hit.is_empty():
			continue
		var col: Object = hit.collider
		if col.has_method("take_damage"):
			var d: float = (hit.position as Vector3).distance_to(cam.global_position)
			var falloff := clampf(1.0 - (d - falloff_start) / (300.0 if w.pellets <= 1 else 40.0), 0.25 if w.pellets > 1 else 0.6, 1.0)
			if not dmg_by.has(col):
				dmg_by[col] = [0.0, hit]
			dmg_by[col][0] += w.damage * falloff * randf_range(0.92, 1.08)
		elif k < 3:   # a few impact puffs are enough for a shotgun blast
			_surface_impact(hit, dir)
	for col in dmg_by:
		var hit: Dictionary = dmg_by[col][1]
		if not is_instance_valid(col):
			continue
		var killed: bool = col.take_damage(dmg_by[col][0], player.global_position, hit.position)
		killed_any = killed_any or killed
		ImpactFX.blood(get_tree().current_scene, hit.position, hit.normal)
		Sfx.play_at("hit_flesh", hit.position, 0.0)
	if not dmg_by.is_empty():
		hit_confirmed.emit(killed_any)
	_alert(w.noise_radius)
	if remote_owner != 0:
		Sfx.play_at(w.fire_sound, player.head.global_position, -1.0, 0.04)
		_send_shotgun_state(remote_owner, interaction.active_slot, barrel)
		return
	_present_shot(w, barrel)


func _present_shot(w: WeaponData, barrel: int) -> void:
	vm.muzzle_flash(barrel)
	var yaw := randf_range(-0.9, 0.9)
	if barrel >= 0:
		yaw += -0.45 if barrel == 0 else 0.45
	vm.kick(0.03 * (1.0 - vm.aim * 0.5), 2.6 * (1.0 - vm.aim * 0.4), yaw)
	var climb := w.recoil_climb * (0.7 if vm.aim > 0.5 else 1.0)
	player.head.look(randf_range(-w.recoil_yaw, w.recoil_yaw), climb)
	_recoil_debt += climb * 0.75
	Sfx.play(w.fire_sound if w.fire_sound != "" and Sfx.has_sound(w.fire_sound) else "ak_fire", -1.0, 0.04)
	var drop := player.global_position + player.global_basis.x * 0.5
	if w.cycle_sound != "":
		var cyc := w.cycle_sound
		get_tree().create_timer(0.32, false).timeout.connect(func(): Sfx.play(cyc, -3.0))
	if barrel < 0 and held_id() != &"revolver":
		get_tree().create_timer(0.45 if w.cycle_sound == "" else 0.5, false).timeout.connect(func(): Sfx.play_at("shell_casing", drop, -10.0, 0.1))
	ammo_changed.emit()
	fired.emit()


func _spread_dir(fwd: Vector3, cone: float) -> Vector3:
	if cone <= 0.0:
		return fwd
	var side := fwd.cross(Vector3.UP).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var up := side.cross(fwd).normalized()
	var r := sqrt(randf()) * cone
	var a := randf() * TAU
	return (fwd + side * cos(a) * r + up * sin(a) * r).normalized()


func _surface_impact(hit: Dictionary, dir: Vector3) -> void:
	var scene := get_tree().current_scene
	var res := ResourceNode.from_hit(hit.collider, hit.shape)
	if res is TreeResourceNode:
		ImpactFX.wood_chips(scene, hit.position, hit.normal)
		Sfx.play_at("arrow_hit", hit.position, -6.0)
	elif res is RockResourceNode or (hit.collider is Node and String((hit.collider as Node).name).to_lower().contains("rock")):
		ImpactFX.stone_chips(scene, hit.position, hit.normal)
		Sfx.play_at("bullet_hit", hit.position, -2.0)
	else:
		ImpactFX.dust(scene, hit.position, hit.normal)
		Sfx.play_at("bullet_hit", hit.position, -2.0)


func _finish_reload(w: WeaponData) -> void:
	if held_id() == &"shotgun" and not multiplayer.is_server():
		return
	reloading = false
	_add_loaded_ammo(w)


func _add_loaded_ammo(w: WeaponData) -> int:
	var s = slot()
	if w == null or s == null or w.kind != WeaponData.Kind.FIREARM:
		return 0
	var need := w.mag_size - loaded()
	var got := interaction.inventory.remove_item(w.ammo_item, mini(need, reserve()))
	s["ammo"] = loaded() + got
	if s.id == &"shotgun":
		s.erase("spent_chambers")
	ammo_changed.emit()
	return got


# ================================================================ host-authoritative shotgun

func _shotgun_owner() -> int:
	var peer := multiplayer.get_remote_sender_id()
	return peer if multiplayer.is_server() and peer > 1 and peer == player.get_multiplayer_authority() else 0


@rpc("any_peer", "call_remote", "reliable")
func _request_shotgun_fire(index: int) -> void:
	var peer := _shotgun_owner()
	if peer == 0:
		return
	if index != interaction.active_slot or held_id() != &"shotgun" or player.stats.dead \
			or _remote_shotgun_reload or _cooldown > 0.0:
		_send_shotgun_state(peer, index)
		return
	_fire_rifle(weapon(), peer)


@rpc("any_peer", "call_remote", "reliable")
func _request_shotgun_reload(index: int) -> void:
	var peer := _shotgun_owner()
	if peer == 0:
		return
	if _remote_shotgun_reload:
		return
	var w := weapon()
	if index != interaction.active_slot or held_id() != &"shotgun" or player.stats.dead \
			or loaded() >= w.mag_size or reserve() <= 0:
		_send_shotgun_state(peer, index)
		return
	var chambered = slot()
	_remote_shotgun_reload = true
	await get_tree().create_timer(1.82, false, true).timeout
	_remote_shotgun_reload = false
	var used := 0
	if not player.stats.dead and is_same(chambered, slot()):
		used = _add_loaded_ammo(w)
	_send_shotgun_state(peer, index, -1, used)


func _send_shotgun_state(peer: int, index: int, barrel := -1, used := 0) -> void:
	var valid := interaction.active_slot == index and held_id() == &"shotgun" and slot() != null
	var spent := int(slot().get("spent_chambers", 0)) if valid else 0
	_receive_shotgun_state.rpc_id(peer, index, loaded() if valid else -1, spent, barrel, used)


@rpc("any_peer", "call_remote", "reliable")
func _receive_shotgun_state(index: int, ammo: int, spent: int, barrel: int, used: int) -> void:
	if multiplayer.is_server() or multiplayer.get_remote_sender_id() != 1 or index < 0 or index >= Inventory.HOTBAR_SIZE:
		return
	var active := index == interaction.active_slot
	if active:
		reloading = false
	var s = interaction.inventory.get_slot(index)
	if s == null or s.id != &"shotgun" or ammo < 0:
		return
	var w: WeaponData = Items.get_item(&"shotgun").weapon
	if used > 0:
		interaction.inventory.remove_item(w.ammo_item, used)
	s["ammo"] = ammo
	s["spent_chambers"] = spent
	if barrel >= 0 and active and vm.item_id == &"shotgun":
		_cooldown = w.fire_interval
		_since_shot = 0.0
		_present_shot(w, barrel)
	else:
		ammo_changed.emit()


# ================================================================ bow

func _bow(w: WeaponData, lmb: bool) -> void:
	var arrows := interaction.inventory.count(w.ammo_item)
	vm.can_nock = arrows > 0
	var want := lmb and vm.is_ready() and vm.arrow_nocked
	if want and not vm.draw_want and not _draw_sound:
		Sfx.play("bow_draw", -6.0, 0.06)
		_draw_sound = true
	if not lmb:
		_draw_sound = false
		if vm.draw_want and vm.draw > 0.3 and vm.arrow_nocked and Game.is_playing():
			_shoot_arrow(w, vm.draw)
	vm.draw_want = want
	if lmb and arrows <= 0 and not _dry_clicked:
		_dry_clicked = true
		Game.toast("No Arrows", Items.get_item(&"arrow").icon, Game.Note.WARN)


func _shoot_arrow(w: WeaponData, power: float) -> void:
	if interaction.inventory.remove_item(w.ammo_item, 1) <= 0:
		return
	var cam := player.head.camera
	var p := power * power * (3.0 - 2.0 * power)
	var aim := aim_point(cam)
	# leave from the arrow the player sees on the string (its tip), flying toward the point under the crosshair,
	# so the visual arrow and the real one share one line. At point-blank range fall back to the camera axis.
	var origin := cam.global_position + cam.global_basis * Vector3(0.0, -0.03, -0.35)
	var seen := vm.nocked_arrow_world()
	if not seen.is_empty() and cam.global_position.distance_to(aim) > 2.0:
		origin = seen[1]   # projectile origin = arrow tail; the flying arrow first covers the drawn one
	last_arrow_origin = origin
	var dir := _spread_dir((aim - origin).normalized(), 0.004 + 0.012 * (1.0 - p))
	last_arrow_dir = dir
	Projectile.launch(get_tree().current_scene, &"arrow", origin, dir * w.projectile_speed * lerpf(0.45, 1.0, p),
		w.damage * lerpf(0.35, 1.0, p), player)
	vm.release_arrow()
	Sfx.play("bow_release", -3.0, 0.05)
	_alert(w.noise_radius)
	ammo_changed.emit()
	fired.emit()


## The point under the crosshair (first thing hit up to 250 m, else 250 m out along the view).
func aim_point(cam: Camera3D) -> Vector3:
	var from := cam.global_position
	var to := from - cam.global_basis.z * 250.0
	var q := PhysicsRayQueryParameters3D.create(from, to, Projectile.MASK, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else to


# ================================================================ spear throw

func _throw_spear(w: WeaponData) -> void:
	if w == null or held_id() != &"spear":
		return
	var cam := player.head.camera
	var dir := (-cam.global_basis.z + cam.global_basis.y * 0.03).normalized()
	var origin := cam.global_position + cam.global_basis * Vector3(0.12, -0.05, -0.4)
	Projectile.launch(get_tree().current_scene, &"spear", origin, dir * w.projectile_speed, w.throw_damage, player)
	Sfx.play("thrust", -4.0, 0.08)
	if vm.item:
		vm.item.visible = false
	_thrown = true
	var idx := interaction.active_slot
	get_tree().create_timer(0.3, false).timeout.connect(func():
		var s = interaction.inventory.get_slot(idx)
		if s != null and s.id == &"spear":
			interaction.inventory.take_from(idx, 1)
		_thrown = false)
	_alert(w.noise_radius)


# ================================================================ animals hear attacks

func _alert(radius: float) -> void:
	Animal.broadcast_noise(get_tree(), player.global_position, radius)
	Soldier.broadcast_noise(get_tree(), player.global_position, radius)
