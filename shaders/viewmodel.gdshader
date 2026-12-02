shader_type spatial;
// First-person item material (converted from the imported glTF materials by Viewmodel).
// Drawn with its own field of view (global "viewmodel_fov") and with depth squeezed into the nearest few percent of
// the depth range, so tools and weapons never sink into trees, rocks or walls the player stands against.
// Lighting, shadows and fog still use the real view-space position, so the item is lit like the world around it.
render_mode cull_back, depth_draw_opaque, diffuse_burley;

global uniform float viewmodel_fov;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform bool has_albedo = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform float normal_strength = 1.0;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap;
uniform bool has_orm = false;
uniform float roughness = 0.8;
uniform float metallic = 0.0;
uniform vec4 uv_xform = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 emission = vec3(0.0);
uniform bool use_vertex_color = false;

#include "res://shaders/viewmodel_inc.gdshaderinc"

void vertex() {
	VIEWMODEL_PROJECT
}

void fragment() {
	vec2 uv = UV * uv_xform.xy + uv_xform.zw;
	vec4 a = albedo_color;
	if (has_albedo) a *= texture(albedo_tex, uv);
	if (use_vertex_color) a *= COLOR;
	float luminance = dot(a.rgb, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = mix(a.rgb, vec3(luminance), 0.09);
	float r = roughness;
	float m = metallic;
	if (has_orm) {
		vec4 o = texture(orm_tex, uv);
		r *= o.g;
		m *= o.b;
	}
	ROUGHNESS = max(r, 0.38);
	METALLIC = m;
	SPECULAR = 0.38;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, uv).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	EMISSION = emission;
}
