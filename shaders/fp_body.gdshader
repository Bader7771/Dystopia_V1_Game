shader_type spatial;
// Character material with model-space clipping for first-person rendering.
// clip_mode 0 = full body, 2 = arms only (first-person viewmodel).
render_mode cull_disabled, depth_draw_opaque, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness = 0.85;
uniform int clip_mode = 0;
uniform bool alpha_cut = false;

varying vec3 mpos;

void vertex() {
	mpos = VERTEX;
}

void fragment() {
	if (clip_mode == 2) {
		bool keep = mpos.y > 0.85 && (abs(mpos.x) > 0.2 || mpos.z > 0.2);
		if (!keep) discard;
	}
	vec4 a = texture(albedo_tex, UV) * albedo_color;
	if (alpha_cut && a.a < 0.5) discard;
	ALBEDO = FRONT_FACING ? a.rgb : a.rgb * 0.6;
	ROUGHNESS = roughness;
	SPECULAR = 0.35;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
