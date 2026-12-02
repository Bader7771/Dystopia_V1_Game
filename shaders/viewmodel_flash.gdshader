shader_type spatial;
// Additive, unshaded first-person effect (muzzle flash), drawn like the viewmodel.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float viewmodel_fov;
uniform sampler2D tex : source_color, filter_linear;
uniform vec4 tint : source_color = vec4(1.0, 0.75, 0.4, 1.0);
uniform float intensity = 1.0;

#include "res://shaders/viewmodel_inc.gdshaderinc"

void vertex() {
	VIEWMODEL_PROJECT
}

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb * intensity * 3.0;
	ALPHA = t.a * intensity;
}
