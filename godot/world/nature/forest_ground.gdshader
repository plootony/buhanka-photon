shader_type spatial;
#include "res://world/nature/forest_noise.gdshaderinc"
// Земля леса и поляны полигона. UV.x — расстояние вбок от оси дороги, UV.y — путь вдоль неё; UV2 — то же для просеки.
// COLOR: r — площадка, g — низина или котлован с грязью, b — есть ли здесь просека, a — разъезженная полоса полигона.
// floor_map: R хвоя под елями и соснами, G листва под берёзами, B густота травы, A тень под деревом.
uniform sampler2D floor_map : filter_linear, repeat_disable;
uniform sampler2D land_map : filter_linear, repeat_disable; // та же, что у травы: G — её густота
uniform sampler2D slope_map : filter_linear_mipmap_anisotropic, repeat_disable; // наклон земли: свет не зависит от того, грубый это кусок или подробный
uniform vec2 land_from = vec2(-100.25); // что накрывают обе карты: угол и размер, м
uniform vec2 land_size = vec2(360.5, 200.5);
uniform float yard_at = 154.0; // x середины бетонки полигона
uniform float lanes[6]; // полосы: x от неё
uniform vec3 eye;
uniform float reach = 25.0; // докуда растёт трава
uniform vec3 mean = vec3(0.2, 0.16, 0.08); // её средний цвет
uniform vec2 map_from = vec2(-160.0); // что накрывает floor_map
uniform vec2 map_size = vec2(480.0, 320.0);
uniform float gain = 1.6; // без теней и SSAO земля иначе темнее нужного; в ultra меньше
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
varying vec3 world;

// Палый лист: в клетке одно повёрнутое пятно своего цвета. a — есть ли лист в точке.
vec4 leaf(vec2 p, float share, float soft) {
	vec2 i = floor(p);
	float r = hash(i), a = hash(i + 71.0) * 6.283;
	vec2 d = fract(p) - 0.3 - 0.4 * vec2(hash(i + 13.0), hash(i + 37.0));
	d = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d;
	float inside = (1.0 - smoothstep(0.34 - soft, 0.34 + soft, length(d * vec2(1.0, 1.7)))) * step(r, share);
	vec3 c = mix(vec3(0.150, 0.088, 0.036), vec3(0.235, 0.165, 0.062), hash(i + 5.0));
	return vec4(c * (0.75 + 0.5 * hash(i + 91.0)), inside);
}

void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = world.xz;
	vec4 lay = texture(floor_map, (p - map_from) / map_size);
	// Сколько метров земли в точке экрана. Мелочь, которая мельче точки, уходит в свой средний цвет: не рябит и не «прогружается»
	float foot = sqrt(length(dFdx(p)) * length(dFdy(p)));
	float near = 1.0 - smoothstep(0.012, 0.075, foot);
	float big = noise(p * 0.23);
	float mid = noise(p * 1.3);
	float fine = near > 0.0 ? mix(0.5, noise(p * 11.0) * 0.6 + mix(0.5, noise(p * 31.0), 1.0 - smoothstep(0.006, 0.025, foot)) * 0.4, near) : 0.5;

	vec3 soil = mix(vec3(0.075, 0.058, 0.041), vec3(0.112, 0.086, 0.058), mid);
	vec3 litter = mix(vec3(0.120, 0.082, 0.045), vec3(0.178, 0.126, 0.066), big);
	vec3 needles = mix(vec3(0.095, 0.063, 0.039), vec3(0.135, 0.088, 0.051), mid);
	vec3 straw = mix(vec3(0.150, 0.125, 0.064), vec3(0.205, 0.172, 0.092), big);
	vec3 c = mix(soil, litter, smoothstep(0.15, 0.6, lay.g + 0.5 * mid - 0.1));
	c = mix(c, needles, smoothstep(0.2, 0.7, lay.r + 0.4 * (mid - 0.5)));
	c = mix(c, straw, smoothstep(0.35, 0.75, lay.b + 0.6 * (mid - 0.5)));
	float rough = 0.95;

	// Наклон земли из карты. За стенами её нет, там нормаль меша
	vec2 q = (p - land_from) / land_size;
	bool on_map = q.x > 0.0 && q.y > 0.0 && q.x < 1.0 && q.y < 1.0;
	vec2 lean = on_map ? texture(slope_map, q).rg : vec2(0.0);

	// Дорога: колеи — голая глина, между ними и по краям трава
	bool spur = abs(UV2.x) < abs(UV.x);
	vec2 way = spur ? UV2 : UV;
	float d = abs(way.x) + (noise(p * 0.9) - 0.5) * 0.5;
	float road = (1.0 - smoothstep(1.7, 2.35, d)) * (spur ? COLOR.b : 1.0);
	float rut = 1.0 - smoothstep(0.24, 0.5, abs(abs(way.x) + (mid - 0.5) * 0.12 - 0.72));
	float bare = max(max(rut, smoothstep(0.42, 0.62, noise(p * 0.5 + 9.0)) * 0.8) * road, COLOR.r * smoothstep(0.25, 0.6, big + 0.3 * mid));
	vec3 clay = mix(vec3(0.125, 0.090, 0.060), vec3(0.190, 0.142, 0.096), 0.5 * big + 0.5 * mid);
	c = mix(c, mix(straw, clay, 0.45), road * 0.7);
	c = mix(c, clay, bare);
	if (COLOR.a > 0.0) { // полосы полигона: разъезженный грунт, колеи темнее
		float lane = smoothstep(0.3, 0.6, COLOR.a + 0.6 * (mid - 0.5) * (1.0 - COLOR.a) + 0.3 * (big - 0.5));
		float side = 100.0;
		for (int i = 0; i < 6; i++) side = min(side, abs(p.x - yard_at - lanes[i]));
		float track = 1.0 - smoothstep(0.2, 0.55, abs(side + (mid - 0.5) * 0.3 - 0.75));
		c = mix(c, mix(clay, straw, 0.35 * smoothstep(0.5, 0.75, noise(p * 0.6 + 3.0))) * (1.0 - 0.28 * track), lane * 0.92);
		bare = max(bare, lane);
	}
	c = mix(c, vec3(0.060, 0.040, 0.025), COLOR.g);
	// Обрывы — срез земли: сверху вниз картинка на них растянулась бы
	float cut = smoothstep(0.75, 1.1, length(lean));
	c = mix(c, mix(soil, clay, noise(vec2(p.x + p.y, world.y * 4.0) * 1.7)) * (0.7 + 0.6 * noise(vec2((p.x - p.y) * 5.0, world.y * 14.0))), cut * 0.85);
	bare = max(bare, cut);

	// Бетонка полигона: плиты по 6 м, край обкрошен. Стёртые метки через 10 м помогают чувствовать скорость
	float out_x = abs(p.x - yard_at);
	if (out_x < 5.0 && abs(p.y) < 93.0) {
		float crumb = (noise(p * 1.9) - 0.5) * 0.45 + (noise(p * 7.0) - 0.5) * 0.12;
		float slab = (1.0 - smoothstep(3.92, 4.0 + foot, out_x + crumb)) * (1.0 - smoothstep(91.9, 92.0 + foot, abs(p.y) + crumb));
		vec3 stone = old_concrete(p, near);
		float gap = min(out_x, abs(fract(p.y / 6.0 + 0.5) - 0.5) * 6.0);
		stone *= 1.0 - 0.6 * (1.0 - smoothstep(0.02, 0.05, gap)) * near;
		float mark = smoothstep(0.0, foot + 0.01, 0.15 - abs(fract(p.y / 10.0) * 10.0 - 9.85)) * step(out_x, 3.6);
		stone = mix(stone, vec3(0.52, 0.51, 0.48), mark * (0.15 + 0.5 * smoothstep(0.35, 0.6, noise(p * 3.7))));
		c = mix(c, stone, slab);
		bare = max(bare, slab);
	}

	float fallen = clamp(lay.g * 0.9 + 0.12, 0.0, 1.0) * (1.0 - 0.75 * bare) * (1.0 - COLOR.g);
	vec3 strewn = mix(c, vec3(0.193, 0.127, 0.049), 0.27 * fallen); // те же листья издалека: их доля и средний цвет
	if (near > 0.0) {
		float soft = clamp(foot * 13.0, 0.02, 0.3);
		vec4 one = leaf(p * 13.0, 0.75, soft);
		vec4 two = leaf(p * 13.0 + vec2(0.47, 31.6), 0.6, soft);
		c = mix(c, one.rgb, one.a * step(hash(floor(p * 13.0) + 3.0), fallen));
		c = mix(c, two.rgb, two.a * step(hash(floor(p * 13.0 + vec2(0.47, 31.6)) + 3.0), fallen));
	}
	c = mix(strewn, c, near);
	c *= 0.72 + 0.56 * fine;
	// Где трава редеет и кончается, землю красим под неё: край травы не виден
	c = mix(c, mean * (0.85 + 0.3 * mid), 0.75 * texture(land_map, q).g * smoothstep(0.2, 0.95, distance(p, eye.xz) / reach));

	// Лужи: в колеях местами стоит вода. Чем мокрее, тем их больше
	float low = noise(vec2(way.y * 0.33, sign(way.x) * 7.0 + 20.0)) - 0.35 * noise(vec2(way.y * 1.7, 3.0)) - 0.10 * (mid - 0.5);
	// Насколько глубока колея в этой точке: вода заполняет сначала её дно, поэтому берег неровный
	float deep = low - 0.9 * abs(abs(way.x) - 0.72) + 0.42 * wet;
	float open = (1.0 - COLOR.r) * (1.0 - COLOR.g) * road;
	float pool = smoothstep(0.50, 0.53, deep) * open;
	float damp = max(wet * 0.7, smoothstep(0.30, 0.50, deep) * open * 0.8);
	c *= 1.0 - 0.45 * damp;
	rough = mix(rough, 0.55, damp);
	c = mix(c, vec3(0.034, 0.028, 0.021), pool);
	rough = mix(rough, 0.05, pool);

	c *= 1.0 - 0.42 * lay.a;
	float white = snow * smoothstep(0.0, 0.35, snow * 1.3 - 0.45 * mid - 0.4 * bare) * (1.0 - pool);
	c = mix(c, vec3(0.62, 0.65, 0.70), white);
	ALBEDO = c * gain;
	if (on_map) NORMAL = normalize((VIEW_MATRIX * vec4(lean.x, 1.0, lean.y, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, pool));
	ROUGHNESS = mix(rough, 0.8, white);
	SPECULAR = mix(0.1, 0.5, pool);
}
