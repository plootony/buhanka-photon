#[versions]
view = "";
picture = "#define PICTURE"; // зеркала и отражения машины: сразу в кадр, смаза и углов у них нет

#[compute]
#version 450
#VERSION_DEFINES
// Туман: дальняя дымка и низовые слои над полем и водой. Идёт по лучу до глубины, высоту земли берёт со сглаженной карты.
layout(local_size_x = 8, local_size_y = 8) in;

#ifndef PICTURE
layout(set = 0, binding = 0) uniform sampler2D color_tex;
#endif
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2) uniform sampler2D land_tex; // R — сглаженная высота, G — густота леса
layout(set = 0, binding = 3) uniform sampler2D noise_tex;
#ifdef PICTURE
layout(rgba16f, set = 0, binding = 4) uniform restrict image2D result;
#else
layout(rgba16f, set = 0, binding = 4) uniform restrict writeonly image2D result;
#endif
layout(set = 0, binding = 5, std140) uniform Params {
	mat4 cam; // камера -> мир
	vec4 proj; // 1/P00, 1/P11, Z.z, W.z
	vec4 land_rect;
	vec4 sun; // xyz — к солнцу, w — номер кадра
	vec4 cool; // rgb — дымка в стороне, a — плотность дальней дымки, 1/м
	vec4 warm; // rgb — дымка к солнцу, a — плотность низового тумана, 1/м
	vec4 low; // rgb — цвет низового тумана в стороне, a — его толщина, м
	vec4 low_warm; // rgb — к солнцу, a — рваность 0..1
	vec4 wind; // xy — сдвиг рисунка, м; z — сила затенения в углах, w — ночь
} p;

const int STEPS = 14;
const float REACH = 3600.0;
const float NEAR = 20.0; // ближе тумана нет, м: у самой камеры кадр остаётся чистым

vec3 place(ivec2 at, vec2 size) {
	float d = texelFetch(depth_tex, at, 0).r;
	float z = p.proj.w / max(d + p.proj.z, 1e-7);
	vec2 ndc = (vec2(at) + 0.5) / size * 2.0 - 1.0;
	return vec3(ndc * p.proj.xy, -1.0) * z;
}

#ifndef PICTURE
// Затенение в углах, под машиной и в траве — прямо по глубине. Встроенное SSAO ради нормалей рисует весь лес вторым выходом
// и стоит втрое дороже. Дрожание по кадрам сглаживает TAA.
float corners(ivec2 px, ivec2 size, vec3 at, float jitter) {
	float z = -at.z;
	float reach = min(1.3, z * 0.3);
	float span = min(reach / (z * p.proj.x) * float(size.x) * 0.5, float(size.x) * 0.04);
	if (span < 3.0) return 1.0;
	vec2 s = vec2(size);
	ivec2 last = size - 1;
	vec3 r = place(min(px + ivec2(1, 0), last), s) - at, l = at - place(max(px - ivec2(1, 0), ivec2(0)), s);
	vec3 b = place(min(px + ivec2(0, 1), last), s) - at, t = at - place(max(px - ivec2(0, 1), ivec2(0)), s);
	vec3 n = normalize(cross(abs(r.z) < abs(l.z) ? r : l, abs(b.z) < abs(t.z) ? b : t));
	n *= -sign(dot(n, at));
	float sum = 0.0;
	const int TAPS = 7;
	for (int i = 0; i < TAPS; i++) {
		float k = (float(i) + jitter) / float(TAPS);
		float a = (float(i) + jitter) * 2.39996 + jitter * 6.2832;
		ivec2 q = clamp(px + ivec2(vec2(cos(a), sin(a)) * span * mix(0.06, 1.0, k)), ivec2(0), last);
		vec3 v = place(q, s) - at;
		float vv = dot(v, v);
		sum += max(dot(v, n) - 0.012 * z * 0.3 - 0.01, 0.0) / sqrt(vv + 1e-4) * smoothstep(reach * reach * 1.6, 0.0, vv);
	}
	float ao = clamp(1.0 - sum / float(TAPS) * p.wind.z, 0.0, 1.0);
	return mix(ao, 1.0, smoothstep(45.0, 80.0, z));
}
#endif

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(result);
	if (any(greaterThanEqual(px, size))) return;
#ifdef PICTURE
	vec4 src = imageLoad(result, px);
#else
	vec4 src = texelFetch(color_tex, px, 0);
#endif
	float d = texelFetch(depth_tex, px, 0).r;
	vec2 ndc = (vec2(px) + 0.5) / vec2(size) * 2.0 - 1.0;
	vec3 view = vec3(ndc * p.proj.xy, -1.0);
	float z = p.proj.w / max(d + p.proj.z, 1e-7);
	float len = length(view);
	bool sky = d <= 0.0;
	float dist = sky ? REACH : min(z * len, REACH);
	vec3 dir = mat3(p.cam) * (view / len);
	vec3 eye = p.cam[3].xyz;

	float jitter = fract(52.9829189 * fract(dot(vec2(px) + 5.588238 * mod(p.sun.w, 64.0), vec2(0.06711056, 0.00583715))));
#ifndef PICTURE
	if (!sky && z < 80.0) {
		float glare = smoothstep(0.25, 1.0, max(src.r, max(src.g, src.b))); // огни и освещённое фарами не темним
		src.rgb *= mix(corners(px, size, view * z, jitter), 1.0, glare);
	}
#endif

	// Цвет дымки по направлению — как в sky.gdshader
	float off = degrees(acos(clamp(dot(normalize(dir.xz + 1e-5), normalize(p.sun.xz)), -1.0, 1.0)));
	float w = exp(-off / 22.0);
	vec3 haze = mix(p.cool.rgb, p.warm.rgb, w);
	vec3 low = mix(p.low.rgb, p.low_warm.rgb, w);

	float far_a = sky ? 0.0 : 1.0 - exp(-dist * p.cool.a);

	// Низовые слои
	float through = 1.0;
	if (dist > NEAR && !(sky && dir.y > 0.2)) {
		int from = int(max(sqrt(NEAR / dist) * float(STEPS) - jitter, 0.0)); // шаги ближе NEAR ничего не дают
		float prev = dist * float(from * from) / float(STEPS * STEPS);
		for (int i = from; i < STEPS; i++) {
			// шаги растут с расстоянием
			float k = (float(i) + jitter) / float(STEPS);
			float t = dist * k * k;
			float next = (float(i) + 1.0) / float(STEPS);
			next = dist * next * next;
			vec3 at = eye + dir * t;
			vec2 uv = (at.xz - p.land_rect.xy) / p.land_rect.zw;
			vec2 land = textureLod(land_tex, clamp(uv, 0.002, 0.998), 0.0).rg;
			float base = max(land.r, 0.0);
			float n1 = textureLod(noise_tex, (at.xz + p.wind.xy) / 420.0, 0.0).r;
			float n2 = textureLod(noise_tex, (at.xz - p.wind.xy * 0.6) / 97.0, 0.0).r;
			float n = smoothstep(p.low_warm.a * 0.75, 1.0, n1 * 0.65 + n2 * 0.35 + 0.25);
			// над водой слой тонкий; густоту берём средней по отрезку, чтобы он не рябил
			float thick = p.low.a * (0.45 + 1.1 * n1) * mix(0.3, 1.0, smoothstep(-0.3, 2.5, land.r));
			float h0 = max(eye.y + dir.y * prev - base + 0.5, 0.0) / thick;
			float h1 = max(eye.y + dir.y * next - base + 0.5, 0.0) / thick;
			float dh = h1 - h0;
			float fill = abs(dh) < 0.01 ? exp(-0.5 * (h0 + h1)) : (exp(-h0) - exp(-h1)) / dh;
			float dens = p.warm.a * n * fill * (1.0 - 0.2 * land.g);
			dens *= smoothstep(NEAR, 190.0, t);
			through *= exp(-dens * (next - prev));
			prev = next;
		}
	}
	if (sky) through = mix(through, 1.0, smoothstep(0.07, 0.2, dir.y)); // выше на небе тумана нет, но без ступеньки
	vec3 c = mix(src.rgb, haze, far_a);
	c = mix(low, c, through);
	// Ночью дальние предметы черны, и всё, что в них светит, — воздух в свете фар и фонарей перед ними: дымка его не закрывает
	if (!sky) c += min(src.rgb, vec3(0.12)) * (1.0 - (1.0 - far_a) * through) * p.wind.w;
	imageStore(result, px, vec4(c, 1.0));
}
