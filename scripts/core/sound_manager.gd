extends Node
## Sound effects and ambience (autoload "Sfx"). All sounds are synthesised by tools/make_sounds.py.
##   Sfx.play_at("axe_hit", pos)   -> random variant axe_hit_0..2 if present, positional, slight pitch variation
##   Sfx.play("cloth")             -> 2D (UI / first-person)
## Ambience: surf gets louder near the coast, wind louder up high.

const DIR := "res://assets/audio/"
const POOL := 12

var _streams := {}          # name -> Array[AudioStream] (variants)
var _pool: Array[AudioStreamPlayer3D] = []
var _pool_i := 0
var _ui: Array[AudioStreamPlayer] = []
var _ui_i := 0
var _surf: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _amb_t := 0.0
var _surf_target := -40.0
var _wind_target := -40.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var d := DirAccess.open(DIR)
	if d:
		var seen := {}
		for f0 in d.get_files():
			# exported builds list only "x.wav.import" (the .wav itself is remapped)
			var f := f0.trim_suffix(".import")
			if not f.ends_with(".wav") or seen.has(f):
				continue
			seen[f] = true
			var nm := f.get_basename()
			var key := nm
			if nm.length() > 2 and nm[-2] == "_" and nm[-1].is_valid_int():
				key = nm.substr(0, nm.length() - 2)
			var st: AudioStream = load(DIR + f)
			if st:
				if not _streams.has(key):
					_streams[key] = []
				_streams[key].append(st)
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 6.0
		p.max_distance = 70.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.8
		add_child(p)
		_pool.append(p)
	for i in 4:
		var u := AudioStreamPlayer.new()
		add_child(u)
		_ui.append(u)
	_surf = _loop("surf_loop")
	_wind = _loop("wind_loop")


func _loop(nm: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.volume_db = -60.0
	add_child(p)
	var st := _pick(nm)
	if st is AudioStreamWAV:
		var w := (st as AudioStreamWAV).duplicate() as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
		p.stream = w
	return p


func _pick(nm: String) -> AudioStream:
	var arr: Array = _streams.get(nm, [])
	if arr.is_empty():
		return null
	return arr[randi() % arr.size()]


func has_sound(nm: String) -> bool:
	return _streams.has(nm)


func play_at(nm: String, pos: Vector3, volume_db := 0.0, pitch_var := 0.08) -> void:
	var st := _pick(nm)
	if st == null:
		return
	var p := _pool[_pool_i]
	_pool_i = (_pool_i + 1) % POOL
	p.stream = st
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.play()


func play(nm: String, volume_db := 0.0, pitch_var := 0.05) -> void:
	var st := _pick(nm)
	if st == null:
		return
	var p := _ui[_ui_i]
	_ui_i = (_ui_i + 1) % _ui.size()
	p.stream = st
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.play()


func start_ambience() -> void:
	for p in [_surf, _wind]:
		if p.stream and not p.playing:
			p.play()


func _process(delta: float) -> void:
	_amb_t -= delta
	if _amb_t <= 0.0:
		_amb_t = 0.5
		_update_targets()
	_surf.volume_db = move_toward(_surf.volume_db, _surf_target, delta * 12.0)
	_wind.volume_db = move_toward(_wind.volume_db, _wind_target, delta * 12.0)


func _update_targets() -> void:
	var pl := Game.player as Node3D
	var world := get_tree().current_scene.get_node_or_null("World") if get_tree().current_scene else null
	if pl == null or world == null or world.get("map") == null:
		return
	var cam := get_viewport().get_camera_3d()
	var pos: Vector3 = cam.global_position if cam else pl.global_position
	var map: IslandMap = world.map
	# distance to open water: probe outward in 12 directions
	var best := 200.0
	for k in 12:
		var a := k * TAU / 12.0
		for r in [6.0, 12.0, 24.0, 40.0, 70.0, 110.0]:
			if map.height_at(pos.x + cos(a) * r, pos.z + sin(a) * r) < -0.2:
				best = minf(best, r)
				break
	_surf_target = lerpf(-6.0, -34.0, clampf((best - 6.0) / 90.0, 0.0, 1.0))
	_wind_target = lerpf(-22.0, -9.0, clampf((pos.y - 4.0) / 50.0, 0.0, 1.0))
