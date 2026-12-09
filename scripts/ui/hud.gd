class_name HUD
extends Control
## In-game HUD: crosshair, health / hunger / thirst, hotbar, selected-item toast, pause overlay,
## aimed-at resource info, interaction prompt, notification feed, and the wake-up intro prompt.

var stats: PlayerStats
var interaction: PlayerInteraction
var _bars: Array[StatBar] = []
var _hotbar: Array[SlotUI] = []
var _toast: Label
var _toast_t := 0.0
var _hint: Label
var _hint_t := 9.0
var _pause: Control
var _gameplay: Control          # everything hidden during the intro
var _crosshair: Crosshair
var _target: TargetInfo
var _prompt: InteractPrompt
var _feed: VBoxContainer
var _intro: IntroOverlay
var _weapon_hud: WeaponHUD
var _rad: RadIndicator


func setup(p_stats: PlayerStats, p_interaction: PlayerInteraction) -> void:
	stats = p_stats
	interaction = p_interaction
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_gameplay = Control.new()
	_gameplay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_gameplay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_gameplay)
	_crosshair = Crosshair.new()
	_gameplay.add_child(_crosshair)
	_target = TargetInfo.new()
	_gameplay.add_child(_target)
	_prompt = InteractPrompt.new()
	_gameplay.add_child(_prompt)

	# vitals, bottom-right
	var vit := VBoxContainer.new()
	vit.add_theme_constant_override("separation", 5)
	vit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	vit.offset_left = -250; vit.offset_top = -118; vit.offset_right = -24; vit.offset_bottom = -24
	vit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_gameplay.add_child(vit)
	for spec in [["health", UIStyle.HEALTH], ["food", UIStyle.FOOD], ["water", UIStyle.WATER]]:
		var b := StatBar.new(spec[0], spec[1])
		vit.add_child(b)
		_bars.append(b)

	# radiation, just above the vitals; only shown while exposed (Radiation)
	_rad = RadIndicator.new()
	_rad.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_rad.offset_left = -250; _rad.offset_right = -24; _rad.offset_top = -168; _rad.offset_bottom = -124
	_rad.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_gameplay.add_child(_rad)

	# hotbar, bottom-centre
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 5)
	hb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	var w := 6 * 70 + 5 * 5
	hb.offset_left = -w / 2.0; hb.offset_right = w / 2.0; hb.offset_top = -94; hb.offset_bottom = -24
	_gameplay.add_child(hb)
	for i in Inventory.HOTBAR_SIZE:
		var s := SlotUI.new(interaction.inventory, i, 70)
		s.hotkey = str(i + 1)
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(s)
		_hotbar.append(s)
	interaction.hotbar_changed.connect(_on_hotbar)

	_toast = UIStyle.label("", 20, UIStyle.TEXT, true)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.offset_left = -200; _toast.offset_right = 200; _toast.offset_top = -130; _toast.offset_bottom = -100
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gameplay.add_child(_toast)

	_hint = UIStyle.label("WASD move  ·  SHIFT sprint  ·  SPACE jump  ·  CTRL crouch  ·  E interact  ·  TAB inventory  ·  H building plan  ·  1-6 / wheel hotbar\nLMB attack / shoot / draw  ·  RMB aim / spear throw stance  ·  R reload  ·  F inspect  ·  ESC pause", 15, UIStyle.TEXT_DIM)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_hint.position = Vector2(24, 20)
	_gameplay.add_child(_hint)

	# notification feed, bottom-right above the vitals
	_feed = VBoxContainer.new()
	_feed.alignment = BoxContainer.ALIGNMENT_END
	_feed.add_theme_constant_override("separation", 4)
	_feed.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_feed.offset_left = -300; _feed.offset_right = -24; _feed.offset_top = -372; _feed.offset_bottom = -172
	_feed.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_feed)
	Game.notify.connect(_on_notify)

	var wc := interaction.get_parent().get_node_or_null("Weapons") as WeaponController
	if wc:
		_weapon_hud = WeaponHUD.new()
		_gameplay.add_child(_weapon_hud)
		_weapon_hud.setup(wc, stats)

	_intro = IntroOverlay.new()
	add_child(_intro)

	_pause = _make_pause()
	add_child(_pause)
	Game.state_changed.connect(_on_state)
	interaction.target_changed.connect(_on_target)
	_on_hotbar(interaction.active_slot)
	_on_state(Game.state)


func _on_hotbar(i: int) -> void:
	for k in _hotbar.size():
		_hotbar[k].selected = k == i
		_hotbar[k].queue_redraw()
	var s = interaction.inventory.get_slot(i)
	_toast.text = Items.get_item(s.id).display_name.to_upper() if s != null else ""
	_toast_t = 2.0


func _on_state(s: int) -> void:
	_pause.visible = s == Game.State.PAUSED
	_crosshair.visible = s == Game.State.PLAYING
	if _weapon_hud:
		_weapon_hud.visible = s != Game.State.PAUSED
	var intro := s == Game.State.INTRO or s == Game.State.LOADING
	if intro:
		_gameplay.visible = false
		_gameplay.modulate.a = 0.0
	elif not _gameplay.visible:
		_gameplay.visible = true
		_hint_t = 12.0
		create_tween().tween_property(_gameplay, "modulate:a", 1.0, 1.2)
	_on_target()


func _on_target() -> void:
	var playing := Game.state == Game.State.PLAYING
	var res := interaction.target_resource if playing else null
	var inter := interaction.target_interactable if playing and is_instance_valid(interaction.target_interactable) else null
	_target.set_target(res, interaction)
	_prompt.set_text(inter.interact_prompt() if inter else "")
	_crosshair.active = res != null or inter != null
	_crosshair.queue_redraw()


func _on_notify(text: String, icon: Texture2D, kind: int) -> void:
	# merge repeated gains of the same item ("+20 Wood" twice -> "+40 Wood")
	if kind == Game.Note.GAIN and text.begins_with("+") and text.contains(" "):
		var nm := text.substr(text.find(" ") + 1)
		var amt := text.substr(1, text.find(" ") - 1)
		for c in _feed.get_children():
			if c is Notice and c.item_name == nm and c.age < 2.5 and amt.is_valid_int() and c.amount > 0:
				c.add_amount(int(amt))
				return
	var n := Notice.new(text, icon, kind)
	_feed.add_child(n)
	while _feed.get_child_count() > 5:
		_feed.get_child(0).free()


func _process(delta: float) -> void:
	if stats:
		_bars[0].set_value(stats.health, stats.max_health)
		_bars[1].set_value(stats.food, stats.max_food)
		_bars[2].set_value(stats.water, stats.max_water)
		_rad.update_from(stats, delta)
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_hint_t -= delta
	_hint.modulate.a = clampf(_hint_t / 2.0, 0.0, 1.0)
	# no dot crosshair while aiming down the rifle sights
	if _weapon_hud and Game.state == Game.State.PLAYING:
		_crosshair.visible = _weapon_hud.weapons.vm.aim < 0.5
	if Game.state == Game.State.PLAYING:
		if interaction.target_resource:
			_target.refresh(interaction)
		var piece := interaction.target_interactable
		if is_instance_valid(piece) and piece is BuildingPiece:
			var planting := interaction.body.held_item() == BuildingData.SATCHEL
			_prompt.set_text("" if planting else piece.interact_prompt())
	# the rifle's magazine count is drawn on its slot and changes without an inventory signal
	var ai := interaction.active_slot
	if ai >= 0 and ai < _hotbar.size():
		_hotbar[ai].queue_redraw()
	var wake := get_tree().current_scene.get_node_or_null("WakeUp") as WakeUpSequence
	_intro.update_from(wake, delta)


func _make_pause() -> Control:
	var c := ColorRect.new()
	c.color = Color(0, 0, 0, 0.55)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.visible = false
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.offset_left = -220; v.offset_right = 220; v.offset_top = -80; v.offset_bottom = 80
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	c.add_child(v)
	var t := UIStyle.label("PAUSED", 44, UIStyle.TEXT, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UIStyle.label("Click or press ESC to resume", 17, UIStyle.TEXT_DIM)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	return c


# ---------------------------------------------------------------- widgets

class Crosshair extends Control:
	var active := false

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 3.2, Color(0, 0, 0, 0.35))
		draw_circle(Vector2.ZERO, 2.0, Color(1, 1, 1, 0.9))
		if active:  # subtle ring when aiming at something usable
			draw_arc(Vector2.ZERO, 9.0, 0, TAU, 32, Color(0, 0, 0, 0.3), 3.0, true)
			draw_arc(Vector2.ZERO, 9.0, 0, TAU, 32, Color(1, 1, 1, 0.75), 1.4, true)


## Name and remaining health of the aimed-at tree / deposit, under the crosshair.
class TargetInfo extends Control:
	var _name := ""
	var _frac := 1.0
	var _shown := 1.0
	var _hp := ""
	var _note := ""
	var _note_col := UIStyle.TEXT_DIM
	var _flash := 0.0
	var _alpha := 0.0
	var _want := false

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		offset_left = -120; offset_right = 120; offset_top = 26; offset_bottom = 84
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_target(res: ResourceNode, inter: PlayerInteraction) -> void:
		_want = res != null
		if res:
			if res.display_name != _name:
				_shown = res.health_frac()
			_name = res.display_name.to_upper()
			refresh(inter)

	func refresh(inter: PlayerInteraction) -> void:
		var res := inter.target_resource
		if res == null:
			return
		var f := res.health_frac()
		if f < _frac - 0.001:
			_flash = 1.0
		_frac = f
		_hp = "%d / %d" % [ceili(res.health), int(res.max_health)]
		var held := inter.body.held_item()
		if not res.accepts(held):
			_note = "Needs a %s" % res.tools_text()
			_note_col = Color(0.9, 0.55, 0.4)
		elif inter.target_distance > PlayerInteraction.HIT_REACH:
			_note = "Move closer"
			_note_col = UIStyle.TEXT_DIM
		else:
			_note = ""

	func _process(delta: float) -> void:
		_alpha = move_toward(_alpha, 1.0 if _want else 0.0, delta * 6.0)
		_shown = lerpf(_shown, _frac, minf(1.0, delta * 10.0))
		_flash = maxf(0.0, _flash - delta * 3.0)
		modulate.a = _alpha
		if _alpha > 0.0:
			queue_redraw()

	func _draw() -> void:
		var f := UIStyle.title_font()
		var w := size.x
		var tw := f.get_string_size(_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string_outline(f, Vector2((w - tw) * 0.5, 14), _name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 3, Color(0, 0, 0, 0.55))
		draw_string(f, Vector2((w - tw) * 0.5, 14), _name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UIStyle.TEXT)
		var bw := 150.0
		var bx := (w - bw) * 0.5
		draw_rect(Rect2(bx - 1, 21, bw + 2, 7), Color(0, 0, 0, 0.55))
		draw_rect(Rect2(bx, 22, bw * _shown, 5), Color(1, 0.95, 0.85, 0.35 + 0.5 * _flash))
		draw_rect(Rect2(bx, 22, bw * _frac, 5), UIStyle.ACCENT.lerp(Color(1, 0.9, 0.7), _flash * 0.6))
		var b := UIStyle.body_font()
		var hw := b.get_string_size(_hp, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string_outline(b, Vector2((w - hw) * 0.5, 42), _hp, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.5))
		draw_string(b, Vector2((w - hw) * 0.5, 42), _hp, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UIStyle.TEXT_DIM)
		if _note != "":
			var nw := b.get_string_size(_note, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			draw_string_outline(b, Vector2((w - nw) * 0.5, 58), _note, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(0, 0, 0, 0.55))
			draw_string(b, Vector2((w - nw) * 0.5, 58), _note, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, _note_col)


## "[E] Collect Wood ×20" under the crosshair.
class InteractPrompt extends Control:
	var _text := ""
	var _alpha := 0.0

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		offset_left = -200; offset_right = 200; offset_top = 30; offset_bottom = 62
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_text(t: String) -> void:
		var show_text := t != ""
		if show_text == get_meta("want", false) and (not show_text or t == _text):
			return
		if show_text:
			_text = t
		set_meta("want", show_text)
		queue_redraw()

	func _process(delta: float) -> void:
		_alpha = move_toward(_alpha, 1.0 if get_meta("want", false) else 0.0, delta * 8.0)
		modulate.a = _alpha

	func _draw() -> void:
		if _text == "":
			return
		var f := UIStyle.body_font()
		var tf := UIStyle.title_font()
		var tw := f.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var key := 24.0
		var total := key + 9 + tw
		var x0 := (size.x - total) * 0.5
		draw_style_box(UIStyle.box(Color(0.06, 0.06, 0.055, 0.6), 4, Color(1, 1, 1, 0.06)), Rect2(x0 - 8, 2, total + 16, 30))
		draw_style_box(UIStyle.box(Color(0.92, 0.88, 0.8, 0.95), 3, Color(0, 0, 0, 0)), Rect2(x0, 6, key, 22))
		var kw := tf.get_string_size("E", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(tf, Vector2(x0 + (key - kw) * 0.5, 23), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.1, 0.1, 0.09))
		draw_string_outline(f, Vector2(x0 + key + 9, 23), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 3, Color(0, 0, 0, 0.5))
		draw_string(f, Vector2(x0 + key + 9, 23), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UIStyle.TEXT)


## One line of the notification feed: icon + "+20 Wood", slides in, fades out.
class Notice extends Control:
	var text := ""
	var icon: Texture2D
	var kind := 0
	var age := 0.0
	var item_name := ""
	var amount := 0
	var life := 3.6
	var _h := 34.0
	var _fs := 16

	func _init(t: String, ic: Texture2D, k: int) -> void:
		text = t
		icon = ic
		kind = k
		# per-hit gathering gains: small and brief (several arrive in a row while chopping)
		if k == Game.Note.HARVEST:
			life = 1.7
			_h = 26.0
			_fs = 14
		custom_minimum_size = Vector2(276 if k != Game.Note.HARVEST else 150, _h)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if t.begins_with("+") and t.contains(" ") and t.substr(1, t.find(" ") - 1).is_valid_int():
			amount = int(t.substr(1, t.find(" ") - 1))
			item_name = t.substr(t.find(" ") + 1)

	func add_amount(n: int) -> void:
		amount += n
		text = "+%d %s" % [amount, item_name]
		age = 0.0
		queue_redraw()

	func _process(delta: float) -> void:
		age += delta
		var a_in := clampf(age / 0.18, 0.0, 1.0)
		var a_out := clampf((life - age) / 0.5, 0.0, 1.0)
		modulate.a = a_in * a_out
		position.x = (1.0 - a_in) * 40.0 if size.x > 0 else 0.0
		if age > life:
			queue_free()

	func _draw() -> void:
		var col := UIStyle.TEXT
		var accent := Color(0.55, 0.72, 0.38)
		if kind == Game.Note.WARN:
			accent = Color(0.86, 0.36, 0.26)
		elif kind == Game.Note.INFO:
			accent = UIStyle.ACCENT
		# right-aligned box (HARVEST notices are narrower than the feed)
		var w := custom_minimum_size.x
		var x0 := size.x - w
		draw_style_box(UIStyle.box(Color(0.06, 0.06, 0.055, 0.72), 3, Color(1, 1, 1, 0.05)), Rect2(x0, 0, w, size.y))
		draw_rect(Rect2(x0, 0, 3, size.y), accent)
		var ih := size.y - 4.0
		if icon:
			draw_texture_rect(icon, Rect2(x0 + 9, 2, ih, ih), false)
		var f := UIStyle.title_font()
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x
		draw_string(f, Vector2(size.x - tw - 12, size.y * 0.5 + _fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, col)


## Letterbox bars and the "PRESS SPACE TO WAKE UP" prompt of the intro.
class IntroOverlay extends Control:
	var _bars := 0.0
	var _prompt := 0.0
	var _t := 0.0

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func update_from(wake: WakeUpSequence, delta: float) -> void:
		_t += delta
		var intro := Game.state == Game.State.INTRO and wake != null
		var bars_want := 1.0 if intro and not wake.waking else 0.0
		if intro and wake.waking:
			bars_want = 1.0 - smoothstep(0.0, 0.35, wake.progress)
		_bars = move_toward(_bars, bars_want, delta * 1.5)
		var p_want := 1.0 if intro and wake.waiting else 0.0
		_prompt = move_toward(_prompt, p_want, delta * (1.2 if p_want > 0.0 else 4.0))
		visible = _bars > 0.0 or _prompt > 0.0
		if visible:
			queue_redraw()

	func _draw() -> void:
		var h := size.y * 0.085 * _bars
		draw_rect(Rect2(0, 0, size.x, h), Color(0, 0, 0, 0.92))
		draw_rect(Rect2(0, size.y - h, size.x, h), Color(0, 0, 0, 0.92))
		if _prompt <= 0.0:
			return
		var pulse := 0.72 + 0.28 * sin(_t * 2.4)
		var a := _prompt * pulse
		var f := UIStyle.title_font()
		var fs := 17
		var lead := "PRESS"
		var key := "SPACE"
		var tail := "TO WAKE UP"
		var lw := f.get_string_size(lead, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var kw := f.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2).x + 22
		var tw := f.get_string_size(tail, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var gap := 12.0
		var total := lw + gap + kw + gap + tw
		var x := (size.x - total) * 0.5
		var y := size.y - size.y * 0.085 * 0.5 - 4 if _bars > 0.5 else size.y - 60
		var white := Color(0.92, 0.89, 0.82, a)
		draw_string(f, Vector2(x, y + 6), lead, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, white)
		x += lw + gap
		draw_style_box(UIStyle.box(Color(0, 0, 0, 0), 3, Color(0.92, 0.89, 0.82, a * 0.85), 1), Rect2(x, y - 13, kw, 26))
		draw_string(f, Vector2(x + 11, y + 5), key, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2, Color(UIStyle.ACCENT, a))
		x += kw + gap
		draw_string(f, Vector2(x, y + 6), tail, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, white)


## Radiation: trefoil, exposure bar with the sickness threshold marked, and what is coming in right now.
## Fades in on exposure, out once the dose is gone; the frame pulses red while the dose is hurting.
class RadIndicator extends Control:
	var dose := 0.0
	var rate := 0.0
	var prot := 0.0
	var in_zone := false
	var _alpha := 0.0
	var _t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(226, 44)

	func update_from(st: PlayerStats, delta: float) -> void:
		dose = st.radiation
		rate = st.rad_rate
		prot = st.rad_protection
		in_zone = st.in_rad_zone
		_t += delta
		var want := 1.0 if (in_zone or dose > 0.5) else 0.0
		_alpha = move_toward(_alpha, want, delta * 3.0)
		modulate.a = _alpha
		visible = _alpha > 0.01
		if visible:
			queue_redraw()

	func _draw() -> void:
		var h := 26.0
		var sick := dose > Radiation.THRESHOLD
		var frame := Color(0, 0, 0, 0)
		if sick:
			frame = Color(0.9, 0.2, 0.12, 0.45 + 0.4 * sin(_t * 6.0))
		draw_style_box(UIStyle.box(Color(0.06, 0.06, 0.055, 0.72), 3, frame), Rect2(0, 18, size.x, h))
		var yel := Color(0.86, 0.78, 0.18)
		draw_style_box(UIStyle.box(Color(yel.r, yel.g, yel.b, 0.25), 3, Color(0, 0, 0, 0)), Rect2(0, 18, h, h))
		_trefoil(Vector2(h * 0.5, 18 + h * 0.5), h * 0.4)
		var bx := h + 6
		var bw := size.x - bx - 6
		draw_rect(Rect2(bx, 24, bw, h - 12), Color(1, 1, 1, 0.06))
		var frac := clampf(dose / Radiation.MAX_DOSE, 0.0, 1.0)
		var col := yel.lerp(Color(0.92, 0.3, 0.12), clampf((dose - Radiation.THRESHOLD) / 40.0, 0.0, 1.0))
		draw_rect(Rect2(bx, 24, bw * frac, h - 12), Color(col.r, col.g, col.b, 0.92))
		var tx := bx + bw * Radiation.THRESHOLD / Radiation.MAX_DOSE
		draw_line(Vector2(tx, 21), Vector2(tx, 18 + h - 3), Color(1, 1, 1, 0.55), 2.0)
		var f := UIStyle.title_font()
		var txt := str(int(round(dose)))
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string_outline(f, Vector2(bx + bw - tw - 6, 18 + h * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 3, Color(0, 0, 0, 0.6))
		draw_string(f, Vector2(bx + bw - tw - 6, 18 + h * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UIStyle.TEXT)
		# status line above the bar
		var line := ""
		if in_zone:
			line = "RADIATION  +%.1f/s" % rate
			if prot > 0.0:
				line += "  ·  suit %d%%" % int(round(prot * 100.0))
		elif dose > 0.5:
			line = "Radiation fading"
		if sick:
			line = "RADIATION SICKNESS" + ("  +%.1f/s" % rate if in_zone else "")
		var lc := Color(0.95, 0.4, 0.25) if sick else (yel if in_zone else UIStyle.TEXT_DIM)
		draw_string_outline(f, Vector2(2, 13), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(0, 0, 0, 0.7))
		draw_string(f, Vector2(2, 13), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, lc)

	func _trefoil(c: Vector2, r: float) -> void:
		var col := Color(1, 1, 1, 0.92)
		for k in 3:
			var a0 := -PI / 2.0 + k * TAU / 3.0 - PI / 6.0
			var pts := PackedVector2Array()
			for i in 9:
				var a := a0 + PI / 3.0 * i / 8.0
				pts.append(c + Vector2(cos(a), sin(a)) * r * 0.32)
			for i in 9:
				var a := a0 + PI / 3.0 * (8 - i) / 8.0
				pts.append(c + Vector2(cos(a), sin(a)) * r)
			draw_colored_polygon(pts, col)
		draw_circle(c, r * 0.2, col)


class StatBar extends Control:
	var kind := ""
	var color := Color.WHITE
	var value := 1.0
	var max_value := 1.0

	func _init(k: String, c: Color) -> void:
		kind = k
		color = c
		custom_minimum_size = Vector2(226, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(v: float, m: float) -> void:
		if absf(v - value) > 0.05 or m != max_value:
			value = v
			max_value = m
			queue_redraw()

	func _draw() -> void:
		var h := size.y
		draw_style_box(UIStyle.box(Color(0.06, 0.06, 0.055, 0.72), 3), Rect2(Vector2.ZERO, size))
		# icon cell
		draw_style_box(UIStyle.box(Color(color.r, color.g, color.b, 0.22), 3, Color(0, 0, 0, 0)), Rect2(0, 0, h, h))
		_icon(Vector2(h * 0.5, h * 0.5), h * 0.36)
		# bar
		var bx := h + 6
		var bw := size.x - bx - 6
		var frac := clampf(value / max_value, 0.0, 1.0)
		draw_rect(Rect2(bx, 6, bw, h - 12), Color(1, 1, 1, 0.06))
		draw_rect(Rect2(bx, 6, bw * frac, h - 12), Color(color.r, color.g, color.b, 0.92))
		draw_rect(Rect2(bx, 6, bw * frac, 2), Color(1, 1, 1, 0.18))
		var f := UIStyle.title_font()
		var txt := str(int(round(value)))
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string_outline(f, Vector2(bx + bw - tw - 6, h * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 3, Color(0, 0, 0, 0.6))
		draw_string(f, Vector2(bx + bw - tw - 6, h * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UIStyle.TEXT)

	func _icon(c: Vector2, r: float) -> void:
		var col := Color(1, 1, 1, 0.92)
		match kind:
			"health":  # cross
				draw_rect(Rect2(c.x - r * 0.28, c.y - r * 0.85, r * 0.56, r * 1.7), col)
				draw_rect(Rect2(c.x - r * 0.85, c.y - r * 0.28, r * 1.7, r * 0.56), col)
			"food":  # drumstick-ish: round meat + bone
				draw_circle(c + Vector2(-r * 0.18, -r * 0.18), r * 0.62, col)
				draw_line(c + Vector2(r * 0.1, r * 0.1), c + Vector2(r * 0.75, r * 0.75), col, r * 0.28)
				draw_circle(c + Vector2(r * 0.8, r * 0.62), r * 0.17, col)
				draw_circle(c + Vector2(r * 0.62, r * 0.8), r * 0.17, col)
			"water":  # droplet
				draw_circle(c + Vector2(0, r * 0.28), r * 0.58, col)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.52, r * 0.05), c + Vector2(r * 0.52, r * 0.05), c + Vector2(0, -r * 0.95)]), col)
