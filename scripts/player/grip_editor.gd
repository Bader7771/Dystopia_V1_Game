extends CanvasLayer
## Opt-in overlay. The world is paused while a preview item uses the actual first-person rig.

var vm: Viewmodel
var _panel: PanelContainer
var _form: VBoxContainer
var _item_list: OptionButton
var _target: OptionButton
var _status: Label
var _clip: OptionButton
var _camera: Camera3D
var _ids: Array[StringName] = []
var _values := {}
var _before: StringName
var _previous_process: Node.ProcessMode
var _angle := 0


func _ready() -> void:
	name = "GripEditor"
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 30
	_panel = PanelContainer.new()
	_panel.position = Vector2(16, 24)
	add_child(_panel)
	var layout := VBoxContainer.new()
	_panel.add_child(layout)
	var title := Label.new()
	title.text = "Grip editor · F7 to close"
	layout.add_child(title)
	_item_list = OptionButton.new()
	_ids.append(BuildingData.PLAN)
	_item_list.add_item("Building Plan")
	for id in Items.all_ids():
		if HoldProfiles.has_profile(id) and Items.get_item(id).held_model:
			_ids.append(id)
			_item_list.add_item(Items.get_item(id).display_name)
	layout.add_child(_item_list)
	_item_list.item_selected.connect(_select)
	_target = OptionButton.new()
	layout.add_child(_target)
	_target.item_selected.connect(func(_index: int): _rebuild())
	var views := HBoxContainer.new()
	layout.add_child(views)
	for label in ["First person", "Front", "Left", "Right"]:
		var button := Button.new()
		button.text = label
		views.add_child(button)
		button.pressed.connect(_view.bind(views.get_child_count() - 1))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(470, 350)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)
	_clip = OptionButton.new()
	layout.add_child(_clip)
	_clip.item_selected.connect(func(index: int):
		if index > 0:
			vm.play(_clip.get_item_text(index))
			_clip.select(0))
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	var save := Button.new()
	save.text = "Save profile"
	actions.add_child(save)
	save.pressed.connect(_save)
	var reset := Button.new()
	reset.text = "Reset preview"
	actions.add_child(reset)
	reset.pressed.connect(func():
		_values.clear()
		_apply()
		_rebuild())
	var reload := Button.new()
	reload.text = "Reload saved"
	actions.add_child(reload)
	reload.pressed.connect(func():
		var error := HoldProfiles.reload_calibration()
		if error != OK:
			_status.text = error_string(error)
			return
		_values = HoldProfiles.calibration(vm.item_id)
		_apply()
		_rebuild()
		_status.text = "Showing saved grip")
	_status = Label.new()
	layout.add_child(_status)
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.fov = 57.0
	_camera.near = 0.02
	_panel.hide()
	set_process(false)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_F7 and event.pressed and not event.echo and Game.is_playing():
		get_viewport().set_input_as_handled()
		if _panel.visible:
			_close()
		elif not get_tree().paused:
			_open()


func _open() -> void:
	_before = vm.wanted_id
	_previous_process = vm.process_mode
	vm.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_panel.show()
	set_process(true)
	var index := maxi(0, _ids.find(_before))
	_item_list.select(index)
	_select(index)


func _close() -> void:
	_view(0)
	vm.handoff(_before)
	vm.process_mode = _previous_process
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_panel.hide()
	set_process(false)


func _select(index: int) -> void:
	var id := _ids[index]
	_values = HoldProfiles.calibration(id)
	vm.handoff(id)
	_target.clear()
	_target.add_item("Viewmodel position")
	for side in ["r", "l"]:
		if vm.profile.grips.has(side):
			_target.add_item("Right hand" if side == "r" else "Left hand")
			_target.set_item_metadata(_target.item_count - 1, side)
	_target.select(0)
	_clip.clear()
	_clip.add_item("Preview action")
	for clip in vm.profile.clips:
		_clip.add_item(clip)
	_status.text = ""
	_rebuild()


func _rebuild() -> void:
	for node in _form.get_children():
		_form.remove_child(node)
		node.queue_free()
	var id := "item" if _target.selected == 0 else String(_target.get_item_metadata(_target.selected))
	var data: Dictionary = _values.get_or_add(id, {})
	for property in ["position", "angles"]:
		var row := HBoxContainer.new()
		_form.add_child(row)
		var label := Label.new()
		label.text = "XYZ metres" if property == "position" else "XYZ degrees"
		label.custom_minimum_size.x = 92
		row.add_child(label)
		var current: Vector3 = data.get(property, Vector3.ZERO)
		for axis in 3:
			var limit := 0.45 if property == "position" else 180.0
			_slider(row, current[axis], limit, 0.001 if property == "position" else 1.0,
				func(value: float):
					var vector: Vector3 = data.get(property, Vector3.ZERO)
					vector[axis] = value
					data[property] = vector
					_apply())
	if id == "item":
		var scale_row := HBoxContainer.new()
		_form.add_child(scale_row)
		var scale_label := Label.new()
		scale_label.text = "Item scale"
		scale_row.add_child(scale_label)
		_slider(scale_row, data.get("scale", 1.0), 1.25, 0.01, func(value: float):
			data.scale = value
			_apply(), 0.75)
		return
	var headings := Label.new()
	headings.text = "Finger · Base · Middle · Tip · Spread (degrees)"
	_form.add_child(headings)
	var joints: Array = data.get_or_add("joints", [[0., 0., 0.], [0., 0., 0.], [0., 0., 0.], [0., 0., 0.], [0., 0., 0.]])
	var spread: Array = data.get_or_add("spread", [0., 0., 0., 0., 0.])
	for digit in ArmRig.FINGERS.size():
		var row := HBoxContainer.new()
		_form.add_child(row)
		var label := Label.new()
		label.text = ArmRig.FINGERS[digit].capitalize()
		label.custom_minimum_size.x = 92
		row.add_child(label)
		for joint in 3:
			_slider(row, joints[digit][joint], 65.0, 1.0, func(value: float):
				joints[digit][joint] = value
				_apply())
		_slider(row, spread[digit], 25.0, 1.0, func(value: float):
			spread[digit] = value
			_apply())
	for adjustment in ["thumb_roll", "thumb_spread"]:
		var row := HBoxContainer.new()
		_form.add_child(row)
		var label := Label.new()
		label.text = adjustment.capitalize()
		row.add_child(label)
		_slider(row, data.get(adjustment, 0.0), 90.0, 1.0, func(value: float):
			data[adjustment] = value
			_apply())


func _slider(parent: Control, value: float, limit: float, step: float, on_change: Callable, low := -INF) -> void:
	var slider := SpinBox.new()
	slider.min_value = -limit if low == -INF else low
	slider.max_value = limit
	slider.step = step
	slider.value = value
	slider.custom_minimum_size.x = 76
	parent.add_child(slider)
	slider.value_changed.connect(on_change)


func _apply() -> void:
	vm.profile = HoldProfiles.calibrated(vm.item_id, _values)
	_status.text = "Unsaved changes"


func _save() -> void:
	var error := HoldProfiles.save_calibration(vm.item_id, _values)
	_status.text = "Saved " + HoldProfiles.calibration_path().get_file() if error == OK else error_string(error)


func _view(index: int) -> void:
	_angle = index
	if index == 0:
		(vm.get_parent() as Camera3D).make_current()
	else:
		_process(0.0)
		_camera.make_current()


func _process(_delta: float) -> void:
	if _angle == 0 or not vm.item:
		return
	var offsets := [Vector3.ZERO, Vector3(0.03, 0.11, -0.78), Vector3(-0.63, 0.13, -0.10), Vector3(0.63, 0.13, -0.10)]
	var center := vm.item_root.global_position
	_camera.global_position = center + vm.global_basis * offsets[_angle]
	_camera.look_at(center, Vector3.UP)
