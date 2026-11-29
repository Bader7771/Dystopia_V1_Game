shader_type spatial;
// Ocean: gentle vertex swell, scrolling noise normals, depth-based colour + shoreline foam, soft refraction.
render_mode blend_mix, depth_draw_always, cull_disabled, specular_schlick_ggx;

uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_color : source_color = vec3(0.16, 0.42, 0.42);
uniform vec3 deep_color : source_color = vec3(0.03, 0.12, 0.17);
uniform vec3 foam_color : source_color = vec3(0.9, 0.93, 0.92);
uniform float clarity = 3.5;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME;
	float w = sin(wpos.x * 0.07 + t * 0.8) * 0.12 + sin(wpos.z * 0.05 - t * 0.6) * 0.1
		+ sin((wpos.x + wpos.z) * 0.13 + t * 1.3) * 0.04;
	VERTEX.y += w;
}

void fragment() {
	vec2 uv1 = wpos.xz * 0.035 + vec2(TIME * 0.012, TIME * 0.008);
	vec2 uv2 = wpos.xz * 0.06 + vec2(-TIME * 0.01, TIME * 0.015);
	vec3 n = normalize(mix(texture(normal_a, uv1).rgb, texture(normal_b, uv2).rgb, 0.5));
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = 0.6;

	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec4 view = INV_PROJECTION_MATRIX * ndc;
	view.xyz /= view.w;
	float water_depth = max(0.0, -view.z - (-VERTEX.z));

	float fade = 1.0 - exp(-water_depth / clarity);
	vec2 refr_uv = SCREEN_UV + (n.xy - 0.5) * 0.02 * clamp(water_depth, 0.0, 1.0);
	vec3 refr = textureLod(screen_tex, refr_uv, 1.0).rgb;
	vec3 water = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, fade));
	vec3 col = mix(refr * shallow_color * 2.2, water, clamp(fade * 1.15, 0.0, 1.0));

	float foam_n = texture(normal_a, wpos.xz * 0.25 + TIME * 0.03).r;
	float foam = (1.0 - smoothstep(0.0, 0.45, water_depth)) * smoothstep(0.45, 0.75, foam_n + 0.1);
	col = mix(col, foam_color, foam * 0.55);

	ALBEDO = col;
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.6;
	ALPHA = clamp(0.55 + fade * 0.5 + foam, 0.0, 1.0) * smoothstep(0.0, 0.08, water_depth + 0.02);
}
