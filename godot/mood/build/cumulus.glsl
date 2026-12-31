#version 450
// Редкие кучевые облака ясного дня панорамой: лучи из точки на земле сквозь слой облаков. Запускает cumulus.gd
layout(local_size_x = 8, local_size_y = 8) in;
layout(rgba8, set = 0, binding = 0) uniform restrict writeonly image2D result; // R — плотность, G и B — свет солнца слева и справа, A — свет неба
layout(push_constant, std430) uniform Params { ivec2 size; int from; float cover; } p;

const float PI = 3.14159265;
const float BASE = 1300.0, TALL = 1000.0; // низ слоя и его толщина, м
const float REACH = 26000.0;

float hash(vec3 q) {
	uvec3 u = uvec3(ivec3(q) + 32768) * uvec3(1597334677u, 3812015801u, 2798796415u);
	uint n = (u.x ^ u.y ^ u.z) * 1597334677u;
	n ^= n >> 15;
	n *= 2246822519u;
	return float(n ^ (n >> 13)) / 4294967295.0;
}

float noise(vec3 q) {
	vec3 i = floor(q), f = fract(q);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 q, int n) {
	float s = 0.0, a = 0.5, w = 0.0;
	for (int i = 0; i < n; i++) {
		s += a * noise(q);
		w += a;
		a *= 0.5;
		q = q.yzx * 2.03 + 17.3;
	}
	return s / w;
}

float cells(vec3 q) { // округлые клубы: близость к ближайшей точке
	vec3 i = floor(q), f = fract(q);
	float d = 9.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 o = vec3(x, y, z);
		vec3 c = o + vec3(hash(i + o), hash(i + o + 41.0), hash(i + o + 83.0)) - f;
		d = min(d, dot(c, c));
	}
	return 1.0 - min(sqrt(d), 1.0);
}

float dens(vec3 q, int fine) {
	float h = (q.y - BASE) / TALL;
	if (h < 0.0 || h > 1.0) return 0.0;
	float big = fbm(vec3(q.x, 0.0, q.z) / 2300.0 + vec3(3.4, 5.0, 11.7), 3);
	float body = (big - p.cover) * 6.0; // насколько мы внутри облака; от этого и высота
	if (body < -0.3) return 0.0;
	float shape = body - h * 1.25 - 0.1;
	shape += (cells(q / 420.0) - 0.45) * 0.9 + (cells(q / 170.0 + 9.0) - 0.45) * 0.40;
	if (fine > 0) shape += (fbm(q / 95.0, fine) - 0.5) * 0.65;
	return clamp(shape * 2.2, 0.0, 1.0) * smoothstep(0.0, 0.09, h);
}

float light(vec3 q, vec3 to) {
	float sum = 0.0, step_ = 45.0;
	for (int i = 0; i < 6; i++) {
		q += to * step_;
		sum += dens(q, 0) * step_;
		step_ *= 1.5;
	}
	return exp(-sum * 0.0055) * 0.75 + 0.25 * exp(-sum * 0.0012);
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy) + ivec2(0, p.from);
	if (any(greaterThanEqual(px, p.size))) return;
	float az = (float(px.x) + 0.5) / float(p.size.x) * 2.0 * PI;
	float el = radians(90.0 * pow(1.0 - (float(px.y) + 0.5) / float(p.size.y), 1.0 / 0.6)); // к горизонту строки гуще
	vec3 dir = vec3(sin(az) * cos(el), sin(el), -cos(az) * cos(el));
	vec4 sum = vec4(vec3(0.9), 0.0); // свет слева, справа, неба; w — сколько закрыто
	float a = BASE / dir.y, b = min((BASE + TALL) / dir.y, REACH);
	if (a < REACH) {
		vec3 left = vec3(sin(az - 1.2) * 0.906, 0.423, -cos(az - 1.2) * 0.906), right = vec3(sin(az + 1.2) * 0.906, 0.423, -cos(az + 1.2) * 0.906);
		const int STEPS = 220;
		float len = (b - a) / float(STEPS), through = 1.0;
		sum = vec4(0.0);
		for (int i = 0; i < STEPS && through > 0.01; i++) {
			vec3 q = dir * (a + (float(i) + 0.5) * len);
			float d = dens(q, 4);
			if (d < 0.005) continue;
			float k = 1.0 - exp(-d * len * 0.018);
			float h = (q.y - BASE) / TALL;
			sum += vec4(light(q, left), light(q, right), 0.35 + 0.65 * smoothstep(0.0, 0.7, h), 1.0) * k * through;
			through *= 1.0 - k;
		}
		sum.rgb = sum.w > 0.004 ? sum.rgb / sum.w : vec3(0.9); // пустое — светлым: иначе по краям облаков тёмная кайма
		sum.w *= smoothstep(REACH, REACH * 0.55, a);
	}
	imageStore(result, px, vec4(sum.w, sum.rgb));
}
