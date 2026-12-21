shader_type spatial;
// Поверхность грязи. field: R высота, G размешанность.
uniform sampler2D field : filter_linear, repeat_disable;
uniform sampler2D floor_map : filter_linear, repeat_disable;
uniform float cell = 0.1;
uniform float water_level = -0.25;
uniform float gain = 2.2; // без теней и SSAO исходный цвет почти чёрный; в ultra меньше
varying vec3 world;
varying vec2 tex;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p) + 32768) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	return float(n >> 8u) / 16777215.0;
}
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float lumps(vec2 p) { return noise(p * 7.0) * 0.6 + noise(p * 17.0) * 0.3 + noise(p * 41.0) * 0.15; }

void vertex() {
	vec2 n = vec2(textureSize(field, 0));
	tex = UV * (n - 1.0) / n + 0.5 / n;
	float h = textureLod(field, tex, 0.0).r;
	float thick = h - textureLod(floor_map, tex, 0.0).r;
	VERTEX.y = h - 0.06 * (1.0 - smoothstep(0.0, 0.05, thick));  // где грязи нет, прячем меш под землю
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 px = 1.0 / vec2(textureSize(field, 0));
	vec2 f = texture(field, tex).rg;
	float hx = texture(field, tex + vec2(px.x, 0)).r - texture(field, tex - vec2(px.x, 0)).r;
	float hz = texture(field, tex + vec2(0, px.y)).r - texture(field, tex - vec2(0, px.y)).r;
	float near = clamp(1.0 - length(VERTEX) / 35.0, 0.0, 1.0);
	// Мелкие комья: сильнее там, где грязь размешана
	float amp = (0.010 + 0.022 * f.g) * near;
	float e = 0.02;
	float c0 = lumps(world.xz);
	vec2 bump = vec2(lumps(world.xz + vec2(e, 0)) - c0, lumps(world.xz + vec2(0, e)) - c0) / e * amp;
	float wet = smoothstep(water_level + 0.12, water_level + 0.01, f.r);
	bump *= 1.0 - 0.7 * wet;
	vec3 n = normalize(vec3(-hx / (2.0 * cell) - bump.x, 1.0, -hz / (2.0 * cell) - bump.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	vec3 crust = mix(vec3(0.060, 0.040, 0.025), vec3(0.098, 0.068, 0.043), noise(world.xz * 0.6));
	vec3 slop = vec3(0.036, 0.023, 0.014);
	vec3 c = mix(crust, slop, clamp(f.g * 1.2 + wet * 0.5, 0.0, 1.0));
	ALBEDO = c * gain * (0.75 + 0.5 * mix(0.5, c0, near));
	ROUGHNESS = mix(mix(0.58, 0.34, f.g), 0.16, wet);
	SPECULAR = 0.12 + 0.25 * wet;  // больше — и небо в отражении красит грязь в синий
}
