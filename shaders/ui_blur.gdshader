shader_type canvas_item;
// Darkened, blurred copy of the game view behind menus.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float blur_lod = 2.6;
uniform vec4 tint : source_color = vec4(0.04, 0.04, 0.035, 0.55);

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb;
	c += textureLod(screen_tex, SCREEN_UV + vec2(0.004, 0.0), blur_lod).rgb;
	c += textureLod(screen_tex, SCREEN_UV - vec2(0.004, 0.0), blur_lod).rgb;
	c += textureLod(screen_tex, SCREEN_UV + vec2(0.0, 0.006), blur_lod).rgb;
	c += textureLod(screen_tex, SCREEN_UV - vec2(0.0, 0.006), blur_lod).rgb;
	c /= 5.0;
	vec2 v = SCREEN_UV - 0.5;
	float vig = 1.0 - dot(v, v) * 0.9;
	COLOR = vec4(mix(c, tint.rgb, tint.a) * vig, 1.0);
}
