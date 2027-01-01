#[compute]
#version 450
// Отбор деревьев и кустов одной породы: что в кадре, кладёт в пачки своих подробностей. Числа ставит picker.gd.
// Закрытое соседями не ищем: сквозь кроны видно почти всё, убрать удавалось одно дерево из ста.
layout(local_size_x = 64) in;

layout(set = 0, binding = 0, std430) readonly buffer Rows { vec4 rows[]; }; // по четыре на предмет: матрица по строкам, свои данные
layout(set = 0, binding = 1, std430) readonly buffer Params {
	vec4 eye;
	vec4 planes[5]; // кадр: наружу, w — сдвиг
};
// Пачка: команда рисования (второе число — сколько предметов, у второго материала сетки — седьмое) и сами предметы
#define PACK(n) \
	layout(set = 1, binding = n, std430) buffer Command##n { uint command##n[]; }; \
	layout(set = 1, binding = n + 4, std430) writeonly buffer Out##n { vec4 out##n[]; };
PACK(0) PACK(1) PACK(2) PACK(3)
layout(push_constant, std430) uniform Push {
	vec4 from; // с какого расстояния подробность, м
	vec4 to;
	uint first;
	uint count; // ноль — только обнулить пачки
	uint parts; // материалов у сетки
	float level; // 1 — расстояние без высоты
	vec2 size; // вылет и высота, м
	float share; // больше нуля — у предмета своя дальность, в d.w; видно его до этой доли от неё
} p;

#define CLEAR(n) command##n[1] = 0u; if (p.parts > 1u) command##n[6] = 0u;
#define PUT(n) { \
	uint i = atomicAdd(command##n[1], 1u) * 4u; \
	if (p.parts > 1u) atomicAdd(command##n[6], 1u); \
	out##n[i] = a; out##n[i + 1u] = b; out##n[i + 2u] = c; out##n[i + 3u] = d; }

void main() {
	uint n = gl_GlobalInvocationID.x;
	if (p.count == 0u) {
		if (n == 0u) { CLEAR(0) CLEAR(1) CLEAR(2) CLEAR(3) }
		return;
	}
	if (n >= p.count) {
		return;
	}
	n = (n + p.first) * 4u;
	vec4 a = rows[n], b = rows[n + 1u], c = rows[n + 2u], d = rows[n + 3u];
	vec3 root = vec3(a.w, b.w, c.w);
	vec3 way = eye.xyz - root;
	way.y *= 1.0 - p.level;
	float far = length(way);
	bvec4 on = bvec4(uvec4(greaterThanEqual(vec4(far), p.from)) & uvec4(lessThan(vec4(far), p.to)));
	if (!any(on) || (p.share > 0.0 && far > d.w * p.share)) {
		return;
	}
	vec3 up = vec3(a.y, b.y, c.y);
	vec3 half_ = vec3(p.size.x, p.size.y * 0.5, p.size.x) * length(up) + 0.4; // запас на ветер и наклон
	vec3 mid = root + up * p.size.y * 0.5;
	for (int i = 0; i < 5; i++) {
		if (dot(planes[i].xyz, mid) - planes[i].w > dot(abs(planes[i].xyz), half_)) {
			return;
		}
	}
	if (on.x) PUT(0)
	if (on.y) PUT(1)
	if (on.z) PUT(2)
	if (on.w) PUT(3)
}
