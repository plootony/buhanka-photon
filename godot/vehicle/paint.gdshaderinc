// Эмаль кузова: старая, полуматовая, без лака. Редкие капли и подтёки, пыль, понизу дорожная грязь; листы чуть неровные.
// Общее для целой краски (paint.gdshader) и изношенной (wear.gdshaderinc): та меняет цвет и говорит, где эмали уже нет.
#include "res://vehicle/window_light.gdshaderinc"
#include "res://vehicle/reflect.gdshaderinc"
#include "res://vehicle/noise.gdshaderinc"

global uniform float wetness;
global uniform float mood_night;
global uniform float mood_day;

struct Enamel {
	vec3 albedo;
	vec3 glow;
	float spec;
	float rough;
	vec3 bump;  // добавка к нормали в осях детали
	float coat; // сила отражения мира
	float mist; // насколько оно размыто
};

// 0 — изнанка панелей: сухая и без лака. p, n — в осях машины
float is_outer(vec3 p, vec3 normal) {
	float o = step(0.0, dot(normal, p - vec3(0.0, 1.15, clamp(p.z, -1.8, 1.3))));
	// Проёмы дверей и подоконники тоже внутри
	vec3 n = abs(normal);
	o *= 1.0 - step(0.6, n.y) * step(0.7, p.y) * step(p.y, 1.7);
	return o * (1.0 - step(0.7, n.z) * step(abs(p.z), 1.55));
}

// Капли в клетках: xy — наклон стенки капли, z — есть ли она
vec3 drops(vec2 p, float share) {
	vec2 i = floor(p);
	vec2 c = 0.3 + 0.4 * vec2(hash(i), hash(i + 17.0));
	vec2 d = fract(p) - c;
	float r = 0.1 + 0.2 * hash(i + 5.0);
	float in_drop = step(hash(i + 41.0), share) * smoothstep(r, r * 0.75, length(d));
	return vec3(d / r, 1.0) * in_drop;
}

// Главная сторона: крыша, борт или торец
vec2 side_uv(vec3 pos, vec3 a) {
	return a.y > 0.6 ? pos.xz : a.x > a.z ? pos.zy : pos.xy;
}

// Имена здесь не должны совпадать с uniform из wear.gdshaderinc: Godot 4.8 их путает.
// paint — цвет поверхности; bare — где эмали нет (ржавчина, грунт, налёт): там ни капель, ни отблеска; pos, face — в осях машины;
// facing — нормаль к глазу; street 0 — внутренние панели без капель и грязи; dist — до глаза, м; fine — сколько метров в точке экрана
Enamel enamel(vec3 paint, float bare, vec3 pos, vec3 face, vec3 facing, float outer, float street, float dist, float fine) {
	Enamel e;
	e.bump = vec3(0.0);
	e.coat = 0.0;
	e.mist = 0.0;
	float gloss = street * outer;
	float fill = mix(0.040, 0.020, smoothstep(0.0, 0.9, mood_night)) * (1.0 + 1.6 * mood_day) * smoothstep(0.0, 2.0, pos.y);
	if (gloss < 0.01) { // изнанка и салон: просто тёмная краска, остальное там не видно, а стоит дорого
		e.albedo = outer > 0.5 ? paint * 0.95 : paint * 0.17 + 0.012;
		e.spec = 0.5;
		e.rough = 0.55;
		e.glow = (e.albedo * 0.75 + vec3(0.016, 0.017, 0.020)) * outer * fill;
		if (pos.z > 0.2) { // кабина: свет неба из окон
			e.glow += (e.albedo + 0.010) * window_light(pos, facing, mood_night, mood_day) * 1.6;
		}
		return e;
	}
	vec3 a = abs(face);
	vec2 uv = side_uv(pos, a);
	float side = 1.0 - smoothstep(0.35, 0.7, a.y);
	float whole = 1.0 - bare;
	float wet = wetness * gloss * whole * (1.0 - max(mood_day - 1.0, 0.0)); // ясным днём (mood_day больше 1) сухо

	float far_drops = 1.0 - smoothstep(0.15, 0.5, fine * 60.0);
	vec3 d = far_drops * whole > 0.0 ? (drops(uv * 60.0, 0.16) + drops(uv * 27.0 + 7.0, 0.10)) * far_drops * wet : vec3(0.0);
	// Подтёки по бортам: вода смыла пыль, под ними темнее и чуть глаже
	float run = side * smoothstep(0.66, 0.82, noise(vec2((uv.x + 0.004 * sin(uv.y * 40.0)) * 38.0, uv.y * 1.3)));
	float film = noise(uv * 5.0) * 0.6 + noise(uv * 13.0) * 0.4;

	// Пыль везде тонко, гуще на крыше и под карнизом; грязь — брызгами от колёс у порогов и на корме
	float low = 1.0 - smoothstep(0.35, 1.35 + 0.30 * step(pos.z, -2.0), pos.y);
	float dust = (0.12 + 0.24 * film + 0.12 * smoothstep(0.5, 0.9, a.y)) * (1.0 - 0.35 * run) * gloss * (1.0 - 0.8 * bare);
	float dirt = low * low * smoothstep(0.05, 0.6, noise(uv * 9.0) * 0.55 + noise(uv * 41.0) * 0.45) * gloss;
	dirt = max(dirt, low * step(0.8, noise(uv * 95.0)) * 0.7 * gloss) * (1.0 - 0.5 * run) * (1.0 - 0.92 * bare); // ржавчина и сколы видны из-под неё

	// Краска выгорела пятнами
	vec3 color = paint * mix(0.82, 1.08, noise(uv * 2.3 + 3.0));
	color = mix(color * 0.18 + 0.012, color, outer); // изнанка тёмная, почти без цвета
	color = mix(color, vec3(0.070, 0.062, 0.054), dust);
	color *= 1.0 - 0.10 * run * wet;
	float drop = min(d.z, 1.0);
	e.albedo = mix(color * (1.0 - 0.25 * drop), vec3(0.078, 0.064, 0.050), dirt * 0.85);
	e.spec = mix(0.5, 0.25, max(dirt, dust * 1.5)) + 0.16 * drop;
	e.rough = mix(mix(mix(0.50, 0.62, film), 0.47, run * wet), 0.9, dirt * 0.8) - 0.28 * drop;
	// В тени стенки добирают рассеянного неба, книзу слабее: иначе корма против солнца — чёрное пятно
	e.glow = (color * 0.75 + vec3(0.016, 0.017, 0.020)) * outer * (1.0 - dirt) * fill * mix(0.75, 1.35, smoothstep(-0.2, 0.9, face.y));
	// Листы гуляют: отблеск неба на них ломается, а не лежит полосой
	vec2 n = d.xy;
	if (dist < 25.0) {
		vec2 w = uv * vec2(2.6, 3.4);
		float h = noise(w);
		n = d.xy * 0.35 + vec2(noise(w + vec2(0.2, 0.0)) - h, noise(w + vec2(0.0, 0.2)) - h) * 0.16 * outer;
	}
	e.bump = a.y > 0.6 ? vec3(n.x, 0, n.y) : a.x > a.z ? vec3(0, n.y, n.x) : vec3(n.x, n.y, 0);
	e.coat = outer * (1.0 - dirt) * clamp(1.15 - dust * 1.6, 0.0, 1.0) * whole;
	e.mist = 0.2 + 1.5 * dust + log2(1.0 + dist * 0.04);
	return e;
}

// Старая эмаль: слабый чёткий отблеск мира, на скользящем взгляде сильнее. Пыль его мутит, грязь понизу гасит.
// at, ray — точка и отражённый луч в мире, cosine — между нормалью и взглядом
void enamel_shine(inout Enamel e, vec3 at, vec3 ray, float cosine) {
	if (car_shine.w * e.coat <= 0.0) {
		return;
	}
	float coat = mix(0.30, 0.75, pow(1.0 - clamp(cosine, 0.0, 1.0), 4.0)) * e.coat * car_shine.w;
	float through = 1.0 - min(coat * 0.6, 0.6); // что отразилось, то до краски не дошло
	e.albedo *= through;
	e.glow = e.glow * through + around_crisp(at, ray, e.mist) * coat;
}
