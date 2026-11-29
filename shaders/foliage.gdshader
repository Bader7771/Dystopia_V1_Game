shader_type spatial;
// Conifer branch cards: alpha-cut, wind driven by vertex colour (R = flex weight, G = phase),
// darker toward the trunk for fake self-shadowing, backlight translucency.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform float alpha_cut = 0.42;
uniform vec3 tint : source_color = vec3(1.0);
uniform float wind_strength = 0.18;
uniform float inner_dark = 0.5;
uniform vec3 backlight_color : source_color = vec3(0.32, 0.4, 0.14);

varying float v_flex;
varying float v_var;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float ph = COLOR.g * 6.2831 + origin.x * 0.11 + origin.z * 0.07;
	float flex = COLOR.r;
	float t = TIME;
	float gust = 0.6 + 0.4 * sin(t * 0.35 + origin.x * 0.01);
	vec3 sway = vec3(sin(t * 1.4 + ph), sin(t * 2.3 + ph * 1.3) * 0.5, sin(t * 1.1 + ph * 0.7) * 0.6);
	VERTEX += sway * flex * flex * wind_strength * gust;
	// whole-tree sway grows with height
	float hs = VERTEX.y * VERTEX.y * 0.00045 * gust;
	VERTEX.x += sin(t * 0.8 + origin.z * 0.05) * hs;
	VERTEX.z += sin(t * 0.63 + origin.x * 0.05) * hs * 0.6;
	v_flex = flex;
	v_var = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	float inner = mix(inner_dark, 1.0, smoothstep(0.1, 0.9, v_flex));
	vec3 var_tint = mix(vec3(0.92, 1.0, 0.9), vec3(1.06, 1.02, 0.86), v_var);
	ALBEDO = a.rgb * tint * var_tint * inner * 1.15;
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = 0.7;
	ROUGHNESS = 0.82;
	SPECULAR = 0.25;
	BACKLIGHT = backlight_color * inner;
	AO = inner;
	AO_LIGHT_AFFECT = 0.25;
}
