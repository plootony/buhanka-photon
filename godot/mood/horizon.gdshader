shader_type spatial;
render_mode cull_disabled;
// Дальние холмы: пятна тёмного леса и сухой травы, вблизи их не увидеть.

varying vec3 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float blot(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = blot(at.xz / 170.0) * 0.6 + blot(at.xz / 47.0) * 0.3 + blot(at.xz / 11.0) * 0.1;
	ALBEDO = mix(vec3(0.10, 0.075, 0.035), vec3(0.022, 0.024, 0.014), smoothstep(0.38, 0.55, n));
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
