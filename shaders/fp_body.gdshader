shader_type spatial;
// Character material with model-space clipping and a clothing mask.
// clip_mode 0 = full body, 1 = full body minus everything within 0.38 m of the camera (camera at the eyes
//           during the wake-up; works in any pose, back faces hidden so no cut surfaces show),
//           2 = arms only (first-person viewmodel, own FOV, drawn in front of the world).
// The body mesh carries a vertex colour mask (R shirt, G jacket, B pants, A boots): skin under worn clothes
// is discarded so it cannot poke through. Head and hands have no mask channel: hide_regions (bit 1 head + neck,
// bit 2 hands) discards skin by bone weight baked into UV2 (Outfit._add_region_uv2).
render_mode cull_disabled, depth_draw_opaque, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 recolor : source_color = vec4(1.0);   // military clothing: desaturate, then tint (white = off)
uniform float roughness = 0.85;
uniform float metallic = 0.0;
uniform sampler2D roughness_tex : hint_roughness_g, filter_linear_mipmap;
uniform bool skin_finish = false;
uniform bool has_rough = false;      // skin: per-pixel roughness (oily forehead / scalp, matte palms)
uniform float specular = 0.35;
uniform int clip_mode = 0;
uniform bool alpha_cut = false;
uniform bool use_mask = false;
uniform vec4 hide_mask = vec4(0.0);
uniform float uv_scale = 1.0;
uniform bool body_arm_weights = false;
uniform bool sleeve_weights = false;
uniform int hide_regions = 0;   // bit 1: head + neck, bit 2: hands, bit 4: neck base + collarbones, bit 8: arms (UV2, see Outfit)
global uniform float viewmodel_fov;

#include "res://shaders/viewmodel_inc.gdshaderinc"

varying vec4 vmask;
varying float vregion;
varying float varm;

void vertex() {
	vmask = use_mask ? COLOR : vec4(0.0);
	vregion = 0.0;
	varm = sleeve_weights ? UV2.x : 0.0;
	if (body_arm_weights && (clip_mode == 2 || hide_regions != 0)) {
		float head_w = mod(UV2.x, 2.0);
		float upper_w = floor(UV2.x * 0.5 + 0.01) / 8.0;
		float hand_w = mod(UV2.y, 2.0);
		float arm_w = floor(UV2.y * 0.5 + 0.01) / 8.0;
		varm = hand_w + arm_w;
		vregion = ((hide_regions & 1) != 0 ? head_w : 0.0) + ((hide_regions & 2) != 0 ? hand_w : 0.0)
			+ ((hide_regions & 4) != 0 ? upper_w : 0.0) + ((hide_regions & 8) != 0 ? arm_w : 0.0);
	}
	if (clip_mode == 2) {
		VIEWMODEL_PROJECT   // first-person arms share the item projection (see viewmodel.gdshader)
	} else {
		// writing POSITION in one branch turns off Godot's own projection for every branch
		POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	}
}

void fragment() {
	if (clip_mode == 2) {
		// Bone weights isolate the arms before posing. A spatial cutoff opens holes as joints move.
		if (varm < 0.54) discard;
	} else if (clip_mode == 1) {
		if (length(VERTEX) < 0.38 || !FRONT_FACING) discard;
	}
	if (use_mask && (dot(vmask, hide_mask) > 0.5 || vregion > 0.3)) discard;
	vec4 a = texture(albedo_tex, UV * uv_scale) * albedo_color;
	if (recolor.r < 0.999 || recolor.g < 0.999 || recolor.b < 0.999) {
		float l = dot(a.rgb, vec3(0.3, 0.55, 0.15));
		a.rgb = clamp(vec3(l) * recolor.rgb * 2.2, 0.0, 1.0);
	}
	if (alpha_cut && a.a < 0.5) discard;
	float surface_roughness = has_rough ? texture(roughness_tex, UV * uv_scale).g : roughness;
	if (skin_finish) {
		float l = dot(a.rgb, vec3(0.3, 0.55, 0.15));
		a.rgb = mix(a.rgb, vec3(l), 0.08);
		surface_roughness = max(0.70, surface_roughness);
	}
	ALBEDO = FRONT_FACING ? a.rgb : a.rgb * 0.6;
	ROUGHNESS = surface_roughness;
	SPECULAR = skin_finish ? 0.22 : specular;
	METALLIC = metallic;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV * uv_scale).rgb;
		NORMAL_MAP_DEPTH = skin_finish ? 0.72 : 1.0;
	}
}
