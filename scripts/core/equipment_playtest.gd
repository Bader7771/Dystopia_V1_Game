extends RefCounted
## Runs the live wake, equipment, locomotion and construction input against an isolated save.

const ARMOR := {&"kevlar_vest": [ItemData.Slot.CHEST, Outfit.PLATE_CARRIER],
	&"camo_pants": [ItemData.Slot.LEGS, Outfit.LEG_GUARDS],
	&"military_helmet": [ItemData.Slot.FACE, Outfit.FACE_GUARD]}

var driver: Node
var player: PlayerController
var who: PlayerInteraction
var vm: Viewmodel


func run(test: Node, local_player: PlayerController, returning: bool) -> void:
	driver = test
	player = local_player
	who = player.get_node("Interaction")
	vm = who.body.viewmodel
	if not BuildingSave.path().get_file().begins_with("husk-base-test-"):
		driver._check(false, "equipment playtest needs an isolated world profile")
		return
	if returning:
		_returning_player()
		return
	driver._check(Game.state == Game.State.INTRO, "a genuinely fresh session runs the wake sequence")
	driver._check(who.inventory.count(&"rock") == 1 and who.inventory.slots.filter(func(s): return s != null).size() == 1,
		"fresh profile carries exactly one rock")
	var base_pieces: Array[String] = []
	for mesh: MeshInstance3D in who.body.shadow_root.find_children("*", "MeshInstance3D", true, false):
		if mesh.visible and Outfit.piece_of(mesh) != "":
			base_pieces.append(Outfit.piece_of(mesh))
	driver._check(base_pieces == [Outfit.SHORTS] and who.inventory.equipped().is_empty(),
		"the live wake-up body wears only its base shorts")
	await driver._wait(2.6)
	await driver._shot("fresh-wake")
	var wake := player.get_parent().get_node_or_null("WakeUp") as WakeUpSequence
	while Game.state == Game.State.INTRO and wake and not wake.waiting and not wake.waking:
		await driver._frames(1)
	if Game.state == Game.State.INTRO and wake and wake.waiting:
		await driver._tap(KEY_SPACE)
	while Game.state == Game.State.INTRO:
		await driver._frames(1)
	driver._check(not Items.get_item(BuildingData.PLAN) and who.inventory.add_item(BuildingData.PLAN, 1) == 1,
		"the plan has a view model but no collectible item")
	await _armor_shot("starter-appearance", Vector3(1.04, 1.30, -2.60), .30)
	player.head.look(PI, 0)
	await _armor_shot("starter-reverse-light", Vector3(.73, 1.30, -2.55), .32)
	player.head.look(-PI, 0)

	var world: World = player.get_parent().get_node("World")
	player.global_transform = world.camp_transform()
	await driver._wait(0.65)
	await _building_menu()
	for id: StringName in ARMOR:
		var spec: Array = ARMOR[id]
		who.inventory.add_item(id, 1)
		for i in who.inventory.storage_size:
			var stack = who.inventory.get_slot(i)
			if stack != null and stack.id == id:
				who.inventory.toggle_equip(i)
				break
		var worn = who.inventory.get_slot(who.inventory.equip_index(spec[0]))
		var piece := who.body.shadow_skel.get_node_or_null(NodePath(spec[1])) as MeshInstance3D
		driver._check(worn != null and worn.id == id and piece != null and piece.visible and piece.skin != null,
			"%s equips to its own slot and attaches to the skinned survivor" % id)
	await driver._third_person_shot(player, "armor-standing")
	await _armor_shot("mask-front", Vector3(0,1.67,-1.07), .12, 1.69)
	await _armor_shot("mask-side", Vector3(1.04,1.65,-.18), .12, 1.69)
	await _armor_shot("mask-three-quarter", Vector3(.72,1.67,-.88), .12, 1.69)
	await _armor_shot("mask-back", Vector3(.30,1.69,1.02), .12, 1.69)
	await driver._tap(KEY_TAB)
	await driver._shot("armor-inventory")
	await driver._tap(KEY_TAB)
	player.head.look(.65, -.9)
	await driver._third_person_shot(player, "armor-looking-down", .14)
	player.head.look(-.65, .9)
	Input.action_press("move_forward")
	await _armor_shot("armor-walk", Vector3(1.8,1.27,-2.75), .32)
	Input.action_press("sprint")
	await _armor_shot("armor-run", Vector3(1.8,1.27,-2.75), .33)
	driver._check(player.is_sprinting, "the armored player sprints using normal movement input")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	Input.action_press("crouch")
	await _armor_shot("armor-crouch", Vector3(2.03,1.20,-2.45), .35)
	driver._check(player.is_crouching, "the armored player crouches")
	Input.action_release("crouch")
	await driver._wait(.22)
	var airborne := [false]
	var sample := func(): airborne[0] = airborne[0] or not player.is_on_floor()
	player.get_tree().physics_frame.connect(sample)
	await driver._tap(KEY_SPACE)
	await _armor_shot("armor-jump", Vector3(2.12,1.22,-2.50), .11)
	player.get_tree().physics_frame.disconnect(sample)
	driver._check(airborne[0], "the armored player leaves the ground on jump")
	await driver._wait(.56)
	who.inventory.add_item(&"stone_hatchet", 1)
	who.inventory.add_item(&"revolver", 1, {"ammo": 2})
	await _held(&"stone_hatchet")
	await driver._third_person_shot(player, "armor-tool", .14)
	await _held(&"revolver")
	Input.action_press("aim")
	await driver._third_person_shot(player, "armor-aim", .25)
	Input.action_release("aim")


func _armor_shot(name: String, offset: Vector3, settle: float, focus_height := -1.0) -> void:
	var camera := Camera3D.new()
	player.add_child(camera)
	camera.position = offset
	var focus := focus_height if focus_height >= 0 else (0.75 if name == "armor-crouch" else 0.94)
	camera.look_at(player.global_position + Vector3.UP * focus)
	camera.fov = 49
	camera.current = true
	Outfit.set_shadow(who.body.shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	vm.hide()
	await driver._wait(settle)
	await driver._shot(name)
	Outfit.set_shadow(who.body.shadow_root, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	vm.show()
	player.head.camera.make_current()
	camera.queue_free()
	await driver._wait(.15)


func _held(id: StringName) -> void:
	for i in Inventory.HOTBAR_SIZE:
		var stack = who.inventory.get_slot(i)
		if stack != null and stack.id == id:
			who.select_slot(i)
			break
	await driver._wait(.56)
	driver._check(vm.item_id == id and not vm.active_sockets.is_empty(), "%s retains its live hand grip with the armor equipped" % id)


func _building_menu() -> void:
	var plan: BuildingController = player.get_node("Building")
	var slot := who.active_slot
	await driver._tap(KEY_H)
	driver._check(plan.active() and vm.item_id == BuildingData.PLAN and vm.item != null and plan._hud.visible,
		"H immediately shows the permanent plan and its selector")
	await driver._shot("build-foundations")
	await driver._tap(KEY_BRACKETRIGHT)
	driver._check(BuildingData.ORDER[plan.selected] == BuildingData.WALL, "category navigation moves from foundations to walls")
	for expected in [BuildingData.FRAME, BuildingData.DOOR]:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		wheel.pressed = true
		Input.parse_input_event(wheel)
		await driver._frames(2)
		driver._check(BuildingData.ORDER[plan.selected] == expected, "wheel selects %s" % expected)
	await driver._shot("build-walls")
	await driver._tap(KEY_BRACKETRIGHT)
	driver._check(BuildingData.ORDER[plan.selected] == BuildingData.ROOF, "roof is directly selectable")
	await driver._shot("build-roof")
	await driver._tap(KEY_BRACKETRIGHT)
	driver._check(BuildingData.ORDER[plan.selected] == BuildingData.STORAGE, "large storage box is directly selectable")
	await driver._shot("build-storage")
	await driver._tap(KEY_ESCAPE)
	driver._check(Game.is_playing() and not plan.active() and vm.item_id == &"rock" and who.active_slot == slot,
		"Escape closes construction and restores the selected hotbar item")
	await driver._tap(KEY_H)
	await driver._tap(KEY_H)
	driver._check(not plan.active() and not plan._hud.visible and vm.item_id == &"rock", "H toggles construction off immediately")


func _returning_player() -> void:
	var revolver = who.inventory.get_slot(3)
	var face = who.inventory.get_slot(who.inventory.equip_index(ItemData.Slot.FACE))
	driver._check(revolver != null and revolver.id == &"revolver" and revolver.ammo == 4 and who.inventory.count(&"wood") == 73,
		"reopening a real save preserves positions, quantities and loaded ammunition")
	driver._check(face != null and face.id == &"military_helmet", "legacy head armor migrates to face protection")
	driver._check(who.inventory.count(BuildingData.PLAN) == 0 and who.inventory.count(&"rock") == 0,
		"old plan is removed and an absent rock stays absent in the returning profile")
