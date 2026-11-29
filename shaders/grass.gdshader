shader_type spatial;
// Grass card clumps (MultiMesh). INSTANCE_CUSTOM: x = atlas offset, y = tint variation, z = height scale.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform float alpha_cut = 0.4;
uniform float fade_start = 36.0;
uniform float fade_end = 50.0;
uniform vec3 base_tint : source_color = vec3(0.72, 0.9, 0.48);
uniform vec3 dry_tint : source_color = vec3(0.98, 0.94, 0.58);
uniform float wind_strength = 0.12;

varying float v_tint;
varying float v_h;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = distance(wp, CAMERA_POSITION_WORLD);
	float shrink = 1.0 - smoothstep(fade_start, fade_end, d);
	v_h = UV.y;
	float top = 1.0 - UV.y;
	VERTEX.y *= shrink * INSTANCE_CUSTOM.z;
	float ph = wp.x * 0.35 + wp.z * 0.27;
	float gust = 0.6 + 0.4 * sin(TIME * 0.5 + wp.x * 0.03);
	VERTEX.x += sin(TIME * 1.9 + ph) * top * top * wind_strength * gust;
	VERTEX.z += sin(TIME * 1.5 + ph * 1.3) * top * top * wind_strength * 0.6 * gust;
	UV.x = UV.x * 0.5 + INSTANCE_CUSTOM.x;
	v_tint = INSTANCE_CUSTOM.y;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec4 a = texture(albedo_tex, UV);
	vec3 tint = mix(base_tint, dry_tint, v_tint);
	float ao = mix(0.55, 1.0, 1.0 - v_h);
	ALBEDO = a.rgb * tint * ao * 1.35;
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	BACKLIGHT = vec3(0.25, 0.3, 0.12) * (1.0 - v_h);
}
