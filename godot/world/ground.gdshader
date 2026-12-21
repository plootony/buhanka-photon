shader_type spatial;
// Цвет земли по каналам вершин: R дорога, G грунт, B грязь. Шум считается от мировых координат.
uniform float gain = 1.6; // без теней и SSAO земля иначе темнее нужного; в ultra меньше
varying vec3 world;

float hash(vec2 p) {
	// Целочисленный хеш: вариант с sin() даёт швы между клетками из-за округления
	uvec2 q = uvec2(ivec2(p) + 32768) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	return float(n >> 8u) / 16777215.0;
}
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	float fade = clamp(1.0 - length(VERTEX) / 60.0, 0.0, 1.0);
	float big = noise(world.xz * 0.25);
	float fine = mix(0.5, noise(world.xz * 9.0) * 0.6 + noise(world.xz * 23.0) * 0.4, fade);
	vec3 grass = mix(vec3(0.060, 0.085, 0.026), vec3(0.125, 0.135, 0.048), big);
	vec3 dirt = mix(vec3(0.135, 0.092, 0.055), vec3(0.205, 0.148, 0.092), big);
	vec3 road = mix(vec3(0.17, 0.165, 0.15), vec3(0.22, 0.213, 0.195), big);
	vec3 mud = mix(vec3(0.045, 0.028, 0.017), vec3(0.075, 0.048, 0.029), big);
	vec3 c = grass * clamp(1.0 - COLOR.r - COLOR.g - COLOR.b, 0.0, 1.0) + road * COLOR.r + dirt * COLOR.g + mud * COLOR.b;
	// Метки через 10 м на дороге помогают чувствовать скорость
	float mark = step(0.97, fract(world.z / 10.0)) * step(abs(world.x), 3.6) * COLOR.r;
	c = mix(c * (0.72 + 0.56 * fine), vec3(0.7), mark * 0.6);
	ALBEDO = c * gain;
	ROUGHNESS = mix(0.95, 0.35, COLOR.b);
	SPECULAR = 0.1;
}
