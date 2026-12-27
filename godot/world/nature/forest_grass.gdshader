shader_type spatial;
render_mode world_vertex_coords, cull_disabled, shadows_disabled;
// Сухая трава вокруг камеры. Пачка одна и никогда не меняется: вершинный шейдер сам переставляет пучки вслед за камерой,
// так что каждый стоит на своём месте в мире. Высоту земли и густоту берёт из land_map: R — высота, G — густота.
uniform sampler2D land_map : filter_linear, repeat_disable;
uniform float land_size = 200.5; // 401 точка по 0,5 м
uniform float gain = 1.6;
uniform vec3 eye;
uniform vec2 ahead; // середина квадрата травы, сдвинута вперёд по взгляду
uniform float side = 35.0; // сторона квадрата, м
uniform float reach = 22.0; // дальше травы нет
uniform float wind = 0.35;
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
varying vec3 tint;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p) + 32768) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	return float(n >> 8u) / 16777215.0;
}

void vertex() {
	vec2 base = MODEL_MATRIX[3].xz;
	vec2 at = base + side * floor((ahead - base) / side + 0.5);
	vec4 land = textureLod(land_map, at / land_size + 0.5, 0.0);
	vec2 id = floor(at * 8.0);
	float a = hash(id) * TAU, lot = hash(id + 57.0);
	float far = distance(at, eye.xz);
	float size = (0.65 + 0.6 * hash(id + 19.0)) * (0.6 + 0.4 * land.g) * (1.0 - smoothstep(reach * 0.72, reach, far));
	if (lot > land.g || size < 0.05) {
		VERTEX = vec3(0.0, -1000.0, 0.0);
	} else {
		vec3 v = VERTEX - MODEL_MATRIX[3].xyz;
		v = vec3(v.x * cos(a) + v.z * sin(a), v.y, v.z * cos(a) - v.x * sin(a)) * size;
		float t = TIME * 1.6 + dot(at, vec2(0.35, 0.22));
		v.xz += (vec2(sin(t), cos(t * 0.8)) * 0.10 + 0.03 * sin(TIME * 5.0 + UV2.y * TAU)) * UV2.x * UV2.x * wind;
		v.y *= 1.0 - 0.25 * wet - 0.4 * snow;
		VERTEX = vec3(at.x, land.r, at.y) + v;
	}
	tint = 4.0 * COLOR.rgb * COLOR.rgb * mix(0.75, 1.2, hash(id + 5.0)) * mix(0.55, 1.0, UV2.x);
	// Травинку освещаем как землю под ней, иначе пучки рябят
	NORMAL = normalize(vec3(NORMAL.x * 0.35, 1.0, NORMAL.z * 0.35));
}

void fragment() {
	vec3 c = tint * gain * (1.0 - 0.4 * wet);
	ALBEDO = mix(c, vec3(0.62, 0.65, 0.70), snow * 0.8);
	if (!FRONT_FACING) NORMAL = -NORMAL; // изнанку Godot перевернул, а светиться она должна так же
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
