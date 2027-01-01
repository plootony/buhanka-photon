#[compute]
#version 450
// Отбор травы: из узора плиток берёт пучки, которые растут на этом месте и попадают в кадр, и кладёт в пачку своей
// подробности. Высота, густота и пятна считаются здесь один раз на пучок, а не в каждой вершине (grass.gdshader).
layout(local_size_x = 64) in;

const int LODS = 6;

layout(set = 0, binding = 0, std430) readonly buffer Pattern { vec4 pattern[]; }; // xy — место в плитке, z — поворот, w — номер 0..1
layout(set = 0, binding = 1, std430) readonly buffer Jobs { vec4 jobs[]; }; // xy — угол плитки, z — первый пучок, w — сколько
layout(set = 0, binding = 2, std430) readonly buffer Params {
	vec4 eye; // w — дальность травы
	vec4 map_rect;
	vec4 town_rect;
	vec4 sight; // отрезок, вдоль которого трава низкая, чтобы не закрывать указатель
	vec4 lot; // стоянка: угол и размер
	vec4 dense; // x — докуда густота полная, y — какая она
	vec4 planes[5]; // кадр: наружу, w — сдвиг
	vec4 from[LODS]; // x — с какого расстояния подробность, y — сколько мест в пачке
};
layout(set = 0, binding = 3) uniform sampler2D height_map;
layout(set = 0, binding = 4) uniform sampler2D mask_map;
layout(set = 0, binding = 5) uniform sampler2D noise;
layout(set = 0, binding = 6) uniform sampler2D town_mask;
// Пачка подробности: команда рисования (второе число — сколько пучков) и сами пучки. Массив буферов Godot не связывает.
#define PACK(n) \
	layout(set = 1, binding = n, std430) buffer Command##n { uint command##n[]; }; \
	layout(set = 2, binding = n, std430) writeonly buffer Tufts##n { vec4 tufts##n[]; };
PACK(0) PACK(1) PACK(2) PACK(3) PACK(4) PACK(5)

#define PUT(n) case n: { \
	uint i = atomicAdd(command##n[1], 1u); \
	if (i < uint(from[n].y)) { \
		tufts##n[i * 4u] = a; tufts##n[i * 4u + 1u] = b; tufts##n[i * 4u + 2u] = c; tufts##n[i * 4u + 3u] = d; \
	} else { \
		atomicAdd(command##n[1], 0xFFFFFFFFu); \
	} \
	break; }

void put(int lod, vec4 a, vec4 b, vec4 c, vec4 d) {
	switch (lod) { PUT(0) PUT(1) PUT(2) PUT(3) PUT(4) PUT(5) }
}

vec2 map_uv(vec2 p) {
	vec2 px = vec2(textureSize(height_map, 0));
	return ((p - map_rect.xy) / map_rect.zw * (px - 1.0) + 0.5) / px;
}

float land(vec2 p) { return textureLod(height_map, map_uv(p), 0.0).r; }
float wood(vec2 p) { return textureLod(mask_map, map_uv(p), 0.0).r; }

// На сколько откос дорожной ленты выше земли (surface.gd: профиль ленты; земля под дорогой на 0,28 м ниже)
float ribbon(float road) {
	float y = road < 5.0 ? -0.07 * smoothstep(3.0, 5.0, road) : road < 5.5 ? mix(-0.07, -0.17, (road - 5.0) * 2.0) : -0.17 - (road - 5.5) * 0.33;
	return max(y + 0.28, 0.0) * (1.0 - smoothstep(5.7, 6.0, road));
}

float yard(vec2 p) {
	vec2 uv = (p - town_rect.xy) / town_rect.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 1.0;
	}
	return 1.0 - smoothstep(0.25, 0.6, textureLod(town_mask, uv, 0.0).b);
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float two(float a, float b) { // два числа 0..1 в одном
	return floor(clamp(a, 0.0, 1.0) * 1023.0) * 1024.0 + floor(clamp(b, 0.0, 1.0) * 1023.0);
}

bool outside(vec3 p, float r) {
	for (int i = 0; i < 5; i++) {
		if (dot(planes[i].xyz, p) - planes[i].w > r) {
			return true;
		}
	}
	return false;
}

void main() {
	vec4 job = jobs[gl_WorkGroupID.x];
	if (gl_LocalInvocationID.x >= uint(job.w)) {
		return;
	}
	vec4 it = pattern[uint(job.z) + gl_LocalInvocationID.x];
	vec2 at = job.xy + it.xy;
	float reach = eye.w;
	float rank = it.w;
	float flat_d = distance(eye.xz, at);
	if (flat_d > reach || rank >= dense.y * pow(dense.x / max(flat_d, dense.x), 1.05)) {
		return;
	}
	float ground = land(at);
	if (outside(vec3(at.x, ground + 0.5, at.y), 1.6)) {
		return;
	}
	float d = distance(eye.xyz, vec3(at.x, ground, at.y));
	float keep = dense.y * min(1.0, pow(dense.x / max(d, dense.x), 1.05)) * (1.0 - smoothstep(reach * 0.6, reach, d));
	if (rank >= keep) {
		return;
	}
	vec4 m = textureLod(mask_map, map_uv(at), 0.0);
	float road = m.g * 63.75;
	if (road < 3.5) {
		return;
	}
	float h1 = hash(at * 7.3), h2 = hash(at.yx * 5.1 + 3.0);
	float shore = (m.b * 255.0 - 128.0) * 0.5;
	vec4 big = textureLod(noise, at / 310.0, 0.0);
	vec4 mid = textureLod(noise, at.yx / 47.0, 0.0);
	vec4 small = textureLod(noise, at / 9.0, 0.0);
	float clump = textureLod(noise, at / 23.0 + 0.4, 0.0).b;

	// Высота, м: кромка у дороги повыше, дальше низкая и мятая, островки бурьяна вдоль кювета, в лесу по щиколотку и с проплешинами
	float edge = road + 0.45 - 1.6 * (small.r - 0.3) - 1.2 * (mid.b - 0.5); // кромка травы неровная
	float verge = smoothstep(5.6, 7.4, edge) * (1.0 - smoothstep(9.0, 18.0, road));
	float near = max(m.r, max(max(wood(at + vec2(13, 0)), wood(at - vec2(13, 0))), max(wood(at + vec2(24, 0)), wood(at - vec2(24, 0)))));
	float trees = smoothstep(0.2, 0.5, near); // лес рядом: у самой дороги его на карте нет
	float rim = smoothstep(5.2, 6.2, edge) * (1.0 - smoothstep(6.8, 8.0, edge)) * mix(1.0, smoothstep(0.3, 0.6, small.g), trees); // узкая полоса у самой обочины
	float patchy = smoothstep(0.35, 0.75, clump * 0.55 + small.g * 0.45);
	float island = smoothstep(0.52, 0.8, small.b * 0.5 + clump * 0.5);
	float high = mix(0.26, 0.50, patchy) * mix(0.7, 1.25, small.r);
	high = mix(high, mix(0.20, mix(0.48, 0.42, trees), island), verge * mix(0.9, 0.35, trees));
	high = mix(high, mix(0.29, 0.30, trees) * mix(0.55, 1.25, small.b), rim * 0.5);
	high *= mix(1.0, 0.8, trees * (1.0 - 0.3 * rim)) * mix(0.75, 1.25, smoothstep(0.3, 0.7, small.g)); // рваный верх, без ровной стены
	float bank = 1.0 - smoothstep(4.0, 9.0, shore);
	high = mix(high, mix(0.35, 0.85, small.b), bank * 0.8);
	high *= mix(0.45, 1.0, smoothstep(4.6, 6.2, edge)) * mix(0.7, 1.6, h1 * h1);

	vec2 slope = vec2(land(at - vec2(2, 0)) - land(at + vec2(2, 0)), land(at - vec2(0, 2)) - land(at + vec2(0, 2)));

	// Густота 0..1
	float grow = mix(0.85, 1.0, patchy);
	float bald = smoothstep(0.56, 0.78, textureLod(noise, at.yx / 13.0 + 0.7, 0.0).g + (small.r - 0.5) * 0.4);
	grow *= 1.0 - bald * mix(0.12, 0.7, smoothstep(0.35, 0.7, m.r));
	grow = mix(grow, 1.0, max(max(verge * 0.5, rim * 0.6), bank * 0.9));
	float level = mid.r * 0.55 + big.g * 0.45 + 0.10 * small.b; // лужа в кювете — как в land.gdshaderinc
	float ditch = road + (mid.b * 0.6 + small.g * 0.4 - 0.5) * 3.0;
	float steep = normalize(vec3(slope.x, 4.0, slope.y)).y; // на откосе вода не стоит
	float pool = smoothstep(0.66, 0.78, level) * smoothstep(6.2, 7.6, ditch) * (1.0 - smoothstep(8.5, 10.5, ditch)) * smoothstep(0.985, 0.995, steep);
	grow *= 1.0 - 0.95 * smoothstep(0.15, 0.3, pool);
	high *= mix(1.0, 0.55, smoothstep(0.02, 0.15, pool)); // у воды низкая
	grow *= smoothstep(-0.35, 0.05, ground);
	grow *= smoothstep(4.5, 5.6, edge) * step(4.8, road);
	grow *= yard(at) * smoothstep(0.0, 1.5, distance(at, clamp(at, lot.xy, lot.xy + lot.zw)));
	vec2 along = sight.zw - sight.xy;
	float open = distance(at, sight.xy + along * clamp(dot(at - sight.xy, along) / max(dot(along, along), 1.0), 0.0, 1.0));
	open = smoothstep(2.0, 5.0, open);
	high *= mix(0.4, 1.0, open);
	bool crack = road > 3.6 && road < 4.8;
	if (crack) { // кустики в трещинах у кромки
		grow = 0.035 * smoothstep(0.45, 0.7, small.g) * smoothstep(3.5, 4.6, road);
		high = mix(0.08, 0.2, h1);
	}
	float show = clamp((grow * keep - rank) / (0.12 * keep + 0.001), 0.0, 1.0);
	if (show <= 0.0) {
		return;
	}
	int lod = 0;
	while (lod + 1 < LODS && d >= from[lod + 1].x) {
		lod++;
	}
	float weeds = max(verge * mix(0.6, 0.3, trees) * smoothstep(mix(0.3, 0.6, trees), 0.8, h2 * 0.5 + small.b * 0.5), 0.45 * smoothstep(0.66, 0.88, clump) * (1.0 - m.r)) * (crack ? 0.0 : 1.0);
	// Метёлки торчат и из низкой травы
	float tall = mix(high, max(high, mix(0.25, 0.46, clump) * mix(0.6, 1.3, h2) * mix(1.0, 0.95, trees)) * 1.12, verge * open);
	// Примятые клочья: каждый в свою сторону
	float turned = (textureLod(noise, at / 17.0 + 0.2, 0.0).g + 0.35 * h2) * 12.0;
	float lodged = (smoothstep(0.42, 0.75, textureLod(noise, at / 6.0 + 0.6, 0.0).b) * 1.8 + 0.2 + 0.4 * h1) * mix(1.0, 0.6, bank);

	// Порядок — как в начале grass.gdshader
	put(lod, vec4(at, ground + ribbon(road), it.z),
			vec4(slope, high * show, tall * show),
			vec4(turned, lodged, big.r * 0.5 + mid.b * 0.5 + 0.25 * max(rim, bank), mid.g * 0.5 + small.g * 0.2),
			vec4(weeds, two(trees, rim), two(bank, h1), 0.0));
}
