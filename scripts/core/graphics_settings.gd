extends Node
## Graphics look + quality presets (autoload "Graphics").
##
## LOOK is the art direction (colour grade, sun, ambient, haze); QUALITY only sets how expensive the rendering is.
##   look:    "legacy"  - warm, dusty, faded Rust-Legacy grade (default)
##            "original" - the untouched pre-2026-12-03 look (SkyEnvironment.apply_original_look)
##   quality: "low" | "balanced" (default, MacBook Air M1) | "high"
##            "original" - exactly the old rendering settings (4-split 110 m PCF-ultra shadows, SSAO, volumetric fog,
##                         FSR2 0.8, 56 m grass). With look=original this reproduces the old game exactly.
## Nothing here edits materials or textures: switching back is just another apply().
##
## Command line:  -- --look=original|legacy  --quality=low|balanced|high|original   (not saved)
## In game:       F7 toggles the look, F8 cycles the quality (saved to user://graphics.cfg)

signal changed

const CFG := "user://graphics.cfg"
const LOOKS := ["legacy", "original"]
const QUALITIES := ["low", "balanced", "high"]

## Expensive rendering only. Grass/fern distances are the MultiMesh visibility ranges (grass shader fades out
## before them); "scale" is the 3D render scale, "scaler" the upscaler (Viewport.Scaling3DMode).
const PRESETS := {
	"low": {
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "shadow_distance": 50.0, "shadow_split": 0.25,
		"shadow_atlas": 2048, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, "shadow_blur": 1.0,
		"ssao": false, "volumetric_fog": false, "glow": false,
		"scaler": Viewport.SCALING_3D_MODE_FSR, "scale": 0.7, "fxaa": true,
		"grass": 34.0, "ferns": 38.0, "saplings": 90.0, "tree_detail": 50.0, "lod_px": 4.0,
	},
	"balanced": {
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "shadow_distance": 58.0, "shadow_split": 0.22,
		"shadow_atlas": 2048, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, "shadow_blur": 1.0,
		"ssao": false, "volumetric_fog": false, "glow": true,
		"scaler": Viewport.SCALING_3D_MODE_FSR, "scale": 0.8, "fxaa": true,
		"grass": 42.0, "ferns": 44.0, "saplings": 105.0, "tree_detail": 74.0, "lod_px": 2.5,
	},
	"high": {
		"shadow_mode": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "shadow_distance": 100.0, "shadow_split": 0.0,
		"shadow_atlas": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, "shadow_blur": 1.1,
		"ssao": true, "volumetric_fog": false, "glow": true,
		"scaler": Viewport.SCALING_3D_MODE_METALFX_TEMPORAL, "scale": 0.8, "fxaa": false,
		"grass": 56.0, "ferns": 55.0, "saplings": 140.0, "tree_detail": 86.0, "lod_px": 1.0,
	},
}

var look := "legacy"
var quality := "balanced"
var _cli_override := false
var _lut: ImageTexture3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	if cfg.load(CFG) == OK:
		look = String(cfg.get_value("graphics", "look", look))
		quality = String(cfg.get_value("graphics", "quality", quality))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look="):
			look = a.get_slice("=", 1)
			_cli_override = true
		elif a.begins_with("--quality="):
			quality = a.get_slice("=", 1)
			_cli_override = true
	if not look in LOOKS:
		look = "legacy"
	if not (quality in QUALITIES or quality == "original"):
		quality = "balanced"
	print("[Graphics] look %s, quality %s" % [look, quality])


func set_look(l: String) -> void:
	look = l
	apply()
	_save()


func set_quality(q: String) -> void:
	quality = q
	apply()
	_save()


func _save() -> void:
	if _cli_override:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "look", look)
	cfg.set_value("graphics", "quality", quality)
	cfg.save(CFG)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_F7:
		set_look("original" if look == "legacy" else "legacy")
		Game.toast("Look: " + ("Rust Legacy" if look == "legacy" else "Original"))
	elif event.physical_keycode == KEY_F8:
		var i := QUALITIES.find(quality)
		set_quality(QUALITIES[(i + 1) % QUALITIES.size()])
		Game.toast("Graphics: Legacy " + quality.capitalize())
	else:
		return
	get_viewport().set_input_as_handled()


## Apply look + quality to the running scene. Safe to call any time (missing parts are skipped).
func apply() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var sky := scene.get_node_or_null("Environment") as SkyEnvironment
	if sky and sky.world_env:
		var env := sky.world_env.environment
		sky.apply_original_look()
		sky.apply_original_quality()
		if quality != "original":
			_apply_quality_env(env, sky.sun, PRESETS[quality])
		if look == "legacy":
			_apply_legacy_look(env, sky.sun)
	_apply_viewport()
	var veg := scene.get_node_or_null("World/Vegetation")
	if veg:
		_apply_vegetation(veg)
	changed.emit()


# ---------------------------------------------------------------- quality

func _apply_quality_env(env: Environment, sun: DirectionalLight3D, q: Dictionary) -> void:
	sun.directional_shadow_mode = q.shadow_mode
	sun.directional_shadow_max_distance = q.shadow_distance
	if q.shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS:
		sun.directional_shadow_split_1 = q.shadow_split
	sun.shadow_blur = q.shadow_blur
	RenderingServer.directional_shadow_atlas_set_size(q.shadow_atlas, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(q.shadow_filter)
	env.ssao_enabled = q.ssao
	env.volumetric_fog_enabled = q.volumetric_fog
	env.glow_enabled = q.glow


func _apply_viewport() -> void:
	var vp := get_viewport()
	if quality == "original":
		vp.scaling_3d_mode = ProjectSettings.get_setting("rendering/scaling_3d/mode")
		vp.scaling_3d_scale = ProjectSettings.get_setting("rendering/scaling_3d/scale")
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		vp.mesh_lod_threshold = 1.0
		return
	var q: Dictionary = PRESETS[quality]
	var scaler: int = q.scaler
	if scaler >= Viewport.SCALING_3D_MODE_METALFX_SPATIAL and OS.get_name() != "macOS":
		scaler = Viewport.SCALING_3D_MODE_FSR2   # MetalFX only exists on Apple GPUs
	vp.scaling_3d_mode = scaler
	vp.scaling_3d_scale = q.scale
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
	# pixels of error allowed before a finer mesh LOD is used: the scanned rocks/cliffs (up to 153k triangles)
	# drop to their coarser LODs a little sooner
	vp.mesh_lod_threshold = q.get("lod_px", 1.0)


func _apply_vegetation(veg: Node) -> void:
	var orig := quality == "original"
	var q: Dictionary = {} if orig else PRESETS[quality]
	for c in veg.get_children():
		if not c is MultiMeshInstance3D:
			continue
		var mmi := c as MultiMeshInstance3D
		var n := String(mmi.name)
		if n.begins_with("Grass_"):
			mmi.visibility_range_end = 56.0 if orig else q.grass
			var mat := mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
			if mat:
				var end: float = 50.0 if orig else q.grass - 4.0
				mat.set_shader_parameter("fade_end", end)
				mat.set_shader_parameter("fade_start", end - 14.0)
		elif n.begins_with("Ferns_"):
			mmi.visibility_range_end = 55.0 if orig else q.ferns
		elif n.begins_with("Trees_"):     # full trees up to here, then the billboard cards take over
			mmi.visibility_range_end = Vegetation.TREE_CARD_DISTANCE if orig else q.tree_detail
		elif n.begins_with("TreeCards_"):
			mmi.visibility_range_begin = Vegetation.TREE_CARD_DISTANCE if orig else q.tree_detail
		elif n.begins_with("Saplings_"):
			mmi.visibility_range_end = 140.0 if orig else q.saplings


# ---------------------------------------------------------------- look

## Warm, dusty, faded grade. Colour comes from the light (warmer sun, beige ambient fill, dusty haze) and a
## small 3D LUT; the surfaces themselves are untouched.
func _apply_legacy_look(env: Environment, sun: DirectionalLight3D) -> void:
	sun.light_color = Color(1.0, 0.87, 0.68)
	sun.light_energy = 1.6
	# muted shadows: part of the sky fill is replaced by a warm beige ambient
	env.ambient_light_sky_contribution = 0.78
	env.ambient_light_color = Color(0.78, 0.71, 0.58)
	env.ambient_light_energy = 0.95
	# dusty atmospheric haze, nearer than before, warm instead of blue-grey
	env.fog_light_color = Color(0.8, 0.75, 0.63)
	env.fog_sun_scatter = 0.18
	env.fog_depth_begin = 40.0
	env.fog_depth_end = 430.0
	env.fog_depth_curve = 1.35
	env.fog_aerial_perspective = 0.25
	env.fog_sky_affect = 0.1
	env.volumetric_fog_albedo = Color(0.9, 0.85, 0.74)
	env.tonemap_exposure = 1.04
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.0
	env.adjustment_color_correction = legacy_lut()


## 32^3 LUT, applied by Godot after tonemapping (sRGB values in and out).
func legacy_lut() -> ImageTexture3D:
	if _lut:
		return _lut
	const N := 32
	var images: Array[Image] = []
	for b in N:
		var img := Image.create_empty(N, N, false, Image.FORMAT_RGB8)
		for g in N:
			for r in N:
				img.set_pixel(r, g, legacy_grade(Color(r / (N - 1.0), g / (N - 1.0), b / (N - 1.0))))
		images.append(img)
	_lut = ImageTexture3D.new()
	_lut.create(Image.FORMAT_RGB8, N, N, N, false, images)
	return _lut


static func _band(h: float, a: float, b: float, soft: float) -> float:
	return smoothstep(a - soft, a, h) * (1.0 - smoothstep(b, b + soft, h))


static func legacy_grade(c: Color) -> Color:
	var h := c.h
	var s := c.s
	var v := c.v
	# vegetation greens: less saturated and nudged toward olive (60-165 deg)
	var green := _band(h, 0.19, 0.42, 0.06) * smoothstep(0.05, 0.2, s)
	s *= 1.0 - 0.2 * green
	h -= 0.016 * green
	# sky / sea blues: keep almost all of their colour
	var blue := _band(h, 0.5, 0.68, 0.06)
	s *= 0.94 + 0.07 * blue
	var o := Color.from_hsv(wrapf(h, 0.0, 1.0), clampf(s, 0.0, 1.0), v)
	# warm split tone: brown shadows, golden highlights (half strength on blues)
	var l := o.get_luminance()
	var k := 1.0 - 0.75 * blue
	var sh := (1.0 - l) * (1.0 - l)
	var hi := l * l
	o.r += (0.022 * sh + 0.03 * hi) * k
	o.g += (0.012 * sh + 0.018 * hi) * k
	o.b += (-0.012 * sh - 0.035 * hi) * k
	# faded print: lifted warm blacks, slightly soft whites
	o.r = 0.022 + o.r * 0.965
	o.g = 0.018 + o.g * 0.965
	o.b = 0.01 + o.b * 0.965
	return Color(clampf(o.r, 0, 1), clampf(o.g, 0, 1), clampf(o.b, 0, 1))
