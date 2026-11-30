shader_type spatial;
// Character material with model-space clipping and a clothing mask.
// clip_mode 0 = full body, 1 = full body minus everything within 0.38 m of the camera (camera at the eyes
//           during the wake-up; works in any pose, back faces hidden so no cut surfaces show),
//           2 = arms only (first-person viewmodel).
// The body mesh carries a vertex colour mask (R shirt, G jacket, B pants, A boots): skin under worn clothes
// is discarded so it cannot poke through.
render_mode cull_disabled, depth_draw_opaque, diffuse_burley;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness = 0.85;
uniform int clip_mode = 0;
uniform bool alpha_cut = false;
uniform bool use_mask = false;
uniform vec4 hide_mask = vec4(0.0);
uniform float uv_scale = 1.0;

varying vec3 mpos;
varying vec4 vmask;

void vertex() {
	mpos = VERTEX;
	vmask = use_mask ? COLOR : vec4(0.0);
}

void fragment() {
	if (clip_mode == 2) {
		bool keep = mpos.y > 0.85 && (abs(mpos.x) > 0.2 || mpos.z > 0.2);
		if (!keep) discard;
	} else if (clip_mode == 1) {
		if (length(VERTEX) < 0.38 || !FRONT_FACING) discard;
	}
	if (use_mask && dot(vmask, hide_mask) > 0.5) discard;
	vec4 a = texture(albedo_tex, UV * uv_scale) * albedo_color;
	if (alpha_cut && a.a < 0.5) discard;
	ALBEDO = FRONT_FACING ? a.rgb : a.rgb * 0.6;
	ROUGHNESS = roughness;
	SPECULAR = 0.35;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV * uv_scale).rgb;
	}
}
