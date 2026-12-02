shader_type spatial;
// Animal coat. One material per pass: shell 0 is the solid skin, shells > 0 are offset copies along the normal
// (chained with next_pass) where only strand texels survive, so the coat reads as real fur up close.
// Vertex colour = coat colour (linear), vertex alpha = fur length (0 on nose / eyes / pads).
render_mode cull_back, depth_draw_opaque, diffuse_burley;

uniform float shell = 0.0;            // 0 = base skin, 0..1 = height of this shell
uniform float fur_len = 0.025;        // metres at full length
uniform float density = 2.5;          // strand texture repeats over the UV island
uniform float droop = 0.35;           // gravity on long hair
uniform sampler2D strands : filter_nearest, repeat_enable;
uniform sampler2D clumps : filter_linear, repeat_enable;
uniform float tint = 1.0;

varying float fur;

void vertex() {
	fur = COLOR.a;
	float h = shell * fur_len * fur;
	VERTEX += NORMAL * h;
	VERTEX.y -= h * shell * droop;
}

void fragment() {
	vec2 uv = UV * density;
	float clump = texture(clumps, uv * 0.18).r;
	float n = texture(strands, uv).r * (0.75 + 0.5 * clump);
	if (shell > 0.0) {
		if (fur < 0.05 || n < 0.12 + shell * 0.85) discard;
	}
	// roots darker (self-shadowing in the coat), tips lighter and slightly warmer
	float ao = mix(0.42, 1.0, shell);
	vec3 col = COLOR.rgb * tint * (0.8 + 0.35 * clump) * ao;
	col *= mix(1.0, 1.12, shell * fur);
	ALBEDO = col;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.08, 0.06, 0.04) * shell;
}
