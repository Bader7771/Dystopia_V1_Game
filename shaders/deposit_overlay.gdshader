shader_type spatial;
// Overlay pass for mineable stone deposits: lightens the scanned boulder towards pale granite and adds
// feldspar / quartz flecks, so deposits read differently from the dark, mossy decorative rocks.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley;

uniform vec3 granite = vec3(0.6, 0.58, 0.54);
uniform float lighten = 0.36;

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float big = vnoise(wpos * 1.3);
	float fleck = vnoise(wpos * 38.0);
	float fleck2 = vnoise(wpos * 61.0 + 7.0);
	vec3 col = granite * (0.85 + 0.3 * big);
	float a = lighten * (0.7 + 0.5 * big);
	if (fleck > 0.78) { col = vec3(0.86, 0.82, 0.78); a = 0.75; }          // quartz / feldspar
	else if (fleck2 > 0.82) { col = vec3(0.16, 0.15, 0.15); a = 0.6; }     // dark mica
	// leave crevices (facing down) darker
	a *= smoothstep(-0.6, 0.2, wnrm.y);
	ALBEDO = col;
	ALPHA = a;
	ROUGHNESS = 0.8;
}
