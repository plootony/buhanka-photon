shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
// Слой грязи поверх готовых материалов модели. dirt: 0 чисто, 1 по самые окна.
#include "res://vehicle/tire.gdshaderinc"
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
uniform bool by_height = false;
uniform float cab_half = 0.8; // полуширина салона, куда грязь не попадает
uniform mat4 to_car = mat4(1.0); // из координат детали в оси машины
varying vec3 local;
varying vec3 facing;
varying float radius;

float hash(vec3 p) {
	uvec3 q = uvec3(ivec3(p) + 4096) * uvec3(1597334677u, 3812015801u, 2798796415u);
	uint n = (q.x ^ q.y ^ q.z) * 1597334677u;
	return float(n >> 8u) / 16777215.0;
}
float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void vertex() { local = (to_car * vec4(VERTEX, 1.0)).xyz; facing = mat3(to_car) * NORMAL; radius = length(VERTEX.yz); if (!by_height) VERTEX = squash(VERTEX); }

void fragment() {
	if (!by_height && radius > cut) discard;
	float amount = dirt;
	if (by_height) {
		// Снизу плотный слой, выше только брызги; возле колёс грязи больше
		float arch = exp(-pow((abs(local.z) - 1.24) / 0.65, 2.0));
		amount = dirt * (1.05 + 0.55 * arch) - (local.y - 0.6) * 0.85;
		amount *= smoothstep(0.0, 0.08, dirt);
		// В салон грязь не попадает: там детали внутри кузова и стенки, повёрнутые внутрь
		bool room = local.y > 0.84 && abs(local.x) < 1.03 && local.z > -2.1 && local.z < 2.2;
		// к углам кузова уже
		bool deep = abs(local.x) < cab_half - max(0.0, abs(local.z) - 1.78) * 0.42 && local.z > -1.95 && local.z < 2.0 && local.y < 2.1;
		bool inward = local.y > 0.74 && abs(local.x) < 1.03 && abs(local.z) < 2.3 && dot(facing.xz, local.xz) < 0.0;
		// Ниша горловины бака (FUEL в tools/uaz452.py) глубже стенки, но снаружи: её свод и полка повёрнуты к точке перед проёмом, а кожух в салоне — от неё
		vec3 mouth = vec3(sign(local.x) * 1.02, 0.86, local.x < 0.0 ? -0.025 : -0.508) - local;
		bool neck = abs(mouth.z) < 0.072 && abs(mouth.x) < 0.16 && mouth.y > -0.085 && mouth.y < 0.102 && (abs(local.x) > 0.895 || dot(facing, mouth) > 0.0);
		bool floor_top = abs(local.x) < 0.95 && local.z > -2.02 && local.z < 2.03 && local.y > 0.6 && facing.y > 0.3;
		bool firewall = abs(local.x) < 0.9 && local.z < -1.7 && local.y > 0.6 && facing.z > 0.3;
		if (!neck && ((room && deep) || inward || floor_top || firewall)) amount = -1.0;
	}
	// Дальше шум не нужен там, где грязи не выйдет и при самом большом его значении, 1: салон, верх, края пятен
	if (amount <= -0.12) discard;
	float big = noise(local * 4.0) * 0.6 + noise(local * 11.0) * 0.4;
	if (big * 0.55 + 0.45 + 0.12 <= 1.0 - amount) discard;
	float fine = noise(local * 45.0) * 0.6 + noise(local * 110.0) * 0.4;
	float n = big * 0.55 + fine * 0.45;
	float a = smoothstep(1.0 - amount, 1.0 - amount + 0.28, n + 0.12) * step(0.001, dirt);
	ALBEDO = mix(vec3(0.085, 0.058, 0.036), vec3(0.17, 0.12, 0.078), fine);
	ROUGHNESS = 0.75;
	SPECULAR = 0.3;
	ALPHA = a * 0.96;
}
