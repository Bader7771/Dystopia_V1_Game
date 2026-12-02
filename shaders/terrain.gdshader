shader_type spatial;
// Island terrain splat shader: sand / grass / grass2 / forest floor / dirt / rock (triplanar on slopes).
// World-space UVs, dual-scale sampling + macro noise to break tiling.

render_mode depth_draw_opaque, cull_back;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass2_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass2_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D control_map : filter_linear;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float map_size = 513.0;

uniform float grass_scale = 0.22;
uniform float forest_scale = 0.25;
uniform float rock_scale = 0.12;
uniform float sand_scale = 0.2;
uniform vec3 grass_tint = vec3(0.74, 0.92, 0.5);
uniform vec3 dry_tint = vec3(0.95, 0.93, 0.62);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 t = normalize(vec3(1.0, 0.0, 0.0) - NORMAL * NORMAL.x);
	TANGENT = t;
	BINORMAL = normalize(cross(NORMAL, t));
}

vec4 tex2(sampler2D s, vec2 uv) {
	// two scales, rotated, blended to hide repetition
	vec4 a = texture(s, uv);
	vec2 r = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * uv * 0.37;
	vec4 b = texture(s, r);
	return mix(a, b, 0.35);
}

float hmax(float a, float b) { return max(a, b); }

void fragment() {
	vec2 xz = wpos.xz;
	vec2 cuv = (xz + vec2(map_size * 0.5 - 0.5)) / map_size;
	vec4 ctrl = texture(control_map, cuv);
	float macro = texture(macro_noise, xz * 0.004).r;
	float macro2 = texture(macro_noise, xz * 0.031 + vec2(0.3, 0.7)).r;

	float slope = 1.0 - wnrm.y;
	float h = wpos.y;

	// --- weights
	float w_sand = 1.0 - smoothstep(1.6, 3.0 + macro2 * 1.2, h);
	float w_rock = smoothstep(0.26, 0.42, slope + (macro2 - 0.5) * 0.12) + smoothstep(36.0, 46.0, h + macro * 6.0) * 0.6;
	w_rock = clamp(w_rock, 0.0, 1.0);
	float w_forest = smoothstep(0.15, 0.6, ctrl.r + (macro2 - 0.5) * 0.25);
	float w_dirt = ctrl.b * (1.0 - w_forest) * 0.35;
	float w_grass2 = smoothstep(0.35, 0.75, ctrl.g + (macro - 0.5) * 0.4);

	// --- samples
	vec2 guv = xz * grass_scale;
	vec4 g1 = tex2(grass_albedo, guv);
	vec4 g2 = tex2(grass2_albedo, guv * 0.8);
	vec3 gn1 = texture(grass_normal, guv).rgb;
	vec3 gn2 = texture(grass2_normal, guv * 0.8).rgb;
	vec3 grass = mix(g1.rgb, g2.rgb, w_grass2);
	vec3 grass_n = mix(gn1, gn2, w_grass2);
	grass *= mix(grass_tint, dry_tint, smoothstep(0.45, 0.85, macro));

	vec2 fuv = xz * forest_scale;
	vec3 forest = tex2(forest_albedo, fuv).rgb * vec3(0.92, 0.95, 0.85);
	vec3 forest_n = texture(forest_normal, fuv).rgb;
	vec3 dirt = tex2(dirt_albedo, fuv * 0.9).rgb;
	vec3 dirt_n = texture(dirt_normal, fuv * 0.9).rgb;
	vec2 suv = xz * sand_scale;
	vec3 sand = tex2(sand_albedo, suv).rgb * vec3(1.06, 1.03, 0.97);
	vec3 sand_n = texture(sand_normal, suv).rgb;

	// rock: triplanar
	vec3 bw = pow(abs(wnrm), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 rx = texture(rock_albedo, wpos.zy * rock_scale).rgb;
	vec3 ry = texture(rock_albedo, wpos.xz * rock_scale).rgb;
	vec3 rz = texture(rock_albedo, wpos.xy * rock_scale).rgb;
	vec3 rock = rx * bw.x + ry * bw.y + rz * bw.z;
	rock = mix(rock, rock * vec3(0.9, 0.95, 0.85), macro);
	vec3 rock_n = texture(rock_normal, wpos.xz * rock_scale).rgb * bw.y
		+ texture(rock_normal, wpos.zy * rock_scale).rgb * bw.x
		+ texture(rock_normal, wpos.xy * rock_scale).rgb * bw.z;

	// --- blend (height-ish blending using albedo luminance for crisper transitions)
	vec3 col = grass;
	vec3 nrm = grass_n;
	col = mix(col, dirt, w_dirt);
	nrm = mix(nrm, dirt_n, w_dirt);
	col = mix(col, forest, w_forest);
	nrm = mix(nrm, forest_n, w_forest);
	// roads and the gravel yard of the military monument (control alpha)
	float w_road = smoothstep(0.15, 0.75, ctrl.a + (macro2 - 0.5) * 0.2);
	col = mix(col, dirt * vec3(0.9, 0.88, 0.84), w_road);
	nrm = mix(nrm, dirt_n, w_road);
	float sand_edge = clamp(w_sand * 1.6 - (1.0 - dot(sand, vec3(0.33))) * 0.6, 0.0, 1.0);
	col = mix(col, sand, sand_edge);
	nrm = mix(nrm, sand_n, sand_edge);
	float rock_edge = clamp(w_rock * 1.5 - 0.25 + (dot(rock, vec3(0.33)) - 0.4), 0.0, 1.0);
	col = mix(col, rock, rock_edge);
	nrm = mix(nrm, rock_n, rock_edge);

	// wet sand darkening near the waterline
	col *= mix(1.0, 0.62, 1.0 - smoothstep(-0.2, 0.7, h));

	// distant grass gets the colour the (culled) grass cards would give it
	float far_t = smoothstep(30.0, 140.0, length(wpos - CAMERA_POSITION_WORLD));
	float grassy = (1.0 - w_forest) * (1.0 - rock_edge) * (1.0 - sand_edge);
	col = mix(col, col * vec3(0.62, 0.86, 0.42) * 1.05, far_t * grassy * 0.8);
	// subtle large-scale brightness variation
	col *= 0.86 + macro * 0.28;

	ALBEDO = col;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.2;
	ROUGHNESS = mix(0.92, 0.75, 1.0 - smoothstep(-0.2, 0.7, h));
	SPECULAR = 0.35;
}
