// Отражения машины: круговая картинка мира из shine.gd. car_shine: xyz — откуда снята, w — сила (0 — выключено).
global uniform vec4 car_shine;
uniform sampler2D shine_map : filter_linear_mipmap, repeat_enable, hint_default_black;

vec2 shine_uv(vec3 r) {
	return vec2(atan(r.x, -r.z) / TAU + 0.5, clamp(acos(clamp(r.y, -1.0, 1.0)) / PI, 0.004, 0.996));
}

// at — точка на кузове, r — отражённый луч, оба в мире; blur — уровень размытия 0..6
vec3 around(vec3 at, vec3 r, float blur) {
	vec2 uv = shine_uv(r);
	float far = max(textureLod(shine_map, uv, 1.0).a, 3.0);
	vec3 off = at - car_shine.xyz;
	off *= min(1.0, 3.0 / max(length(off), 0.01)); // деталь, снятая и унесённая от машины, отражает то же, что машина
	vec3 to = normalize(r + off / far); // борт длинный: близкое видно с разных его концов по-разному
	return textureLod(shine_map, shine_uv(to), blur).rgb;
}

// То же для краски и стекла: светлое ярче, тёмное темнее среднего. Иначе ровное небо ложится серым налётом, а ночью и вовсе одно оно
vec3 around_crisp(vec3 at, vec3 r, float blur) {
	const vec3 GRAY = vec3(0.3, 0.6, 0.1);
	float mean = dot(textureLod(shine_map, vec2(0.25, 0.35), 6.0).rgb + textureLod(shine_map, vec2(0.75, 0.35), 6.0).rgb, GRAY) * 0.5;
	vec3 c = around(at, r, blur);
	return c * clamp(dot(c, GRAY) / max(mean, 1e-4), 0.1, 2.2);
}

// Для RADIANCE хрома и чёрного глянца: r — луч в мире, on — 0…1, сколько поверхности ещё блестит
vec4 shiny_radiance(vec3 at, vec3 r, float rough, float on) {
	return vec4(around(at, r, rough * 8.0) * (0.5 + car_shine.w), min(car_shine.w * 2.0, 1.0) * on);
}
