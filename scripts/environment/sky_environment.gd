class_name SkyEnvironment
extends Node3D
## Sky (HDRI panorama), sun light, fog, tonemapping and colour grading.
## The values below are the ORIGINAL look and rendering cost; the Graphics autoload (scripts/core/graphics_settings.gd)
## re-applies them and then layers the Rust Legacy look / quality presets on top, so the original stays reachable
## with  -- --look=original --quality=original  (or F7 in game).

const SKY_HDR := "res://assets/sky/sky_partly_cloudy.hdr"
# Sun position measured from the HDRI (u = 0.595, elevation 48 deg); tuned so shadows match the sky.
@export var sun_elevation_deg := 42.0
@export var sun_azimuth_deg := -34.0

var sun: DirectionalLight3D
var world_env: WorldEnvironment


func _ready() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_blend_splits = true
	sun.rotation_degrees = Vector3(-sun_elevation_deg, sun_azimuth_deg, 0)
	add_child(sun)

	var env := Environment.new()
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = load(SKY_HDR)
	pano.energy_multiplier = 1.0
	sky.sky_material = pano
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.sky_rotation = Vector3(0, deg_to_rad(0.0), 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 6.0
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.8
	env.ssao_power = 1.4
	env.ssao_light_affect = 0.15
	env.glow_intensity = 0.25
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 2.2
	env.set_glow_level(5, 0.0)
	env.set_glow_level(6, 0.0)
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.volumetric_fog_density = 0.0028
	env.volumetric_fog_anisotropy = 0.4
	env.volumetric_fog_length = 90.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_sky_affect = 0.0

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	apply_original_look()
	apply_original_quality()


## Every colour / mood value the Rust Legacy look changes, at its original setting.
func apply_original_look() -> void:
	var env := world_env.environment
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 1.55
	sun.light_angular_distance = 0.6
	sun.light_volumetric_fog_energy = 0.6
	env.ambient_light_color = Color(0, 0, 0)
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.85
	env.tonemap_exposure = 1.0
	env.fog_light_color = Color(0.68, 0.74, 0.8)
	env.fog_sun_scatter = 0.12
	env.fog_sky_affect = 0.15
	env.fog_depth_begin = 70.0
	env.fog_depth_end = 520.0
	env.fog_depth_curve = 1.6
	env.fog_aerial_perspective = 0.35
	env.volumetric_fog_albedo = Color(0.85, 0.88, 0.9)
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.05
	env.adjustment_color_correction = null


## Every expensive rendering setting the quality presets change, at its original setting.
func apply_original_quality() -> void:
	var env := world_env.environment
	sun.shadow_blur = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	RenderingServer.directional_shadow_atlas_set_size(
		ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"))
	env.ssao_enabled = true
	env.volumetric_fog_enabled = true
	env.glow_enabled = true
