shader_type sky;
// Небо как в кадрах: тяжёлые облака, светлая щель у солнца, хребты в дымке. Рисунок облаков и хребтов запечён (build/sky.py),
// цвета приходят из таблицы atmosphere.gd. Цвет дымки у горизонта тот же, что у дальнего тумана (fog.glsl).

uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform sampler2D cumulus : filter_linear_mipmap, repeat_enable; // облака ясного дня (build/cumulus.gd): плотность, свет слева, свет справа, свет неба
uniform sampler2D ridges : filter_linear, repeat_enable;
uniform vec3 sun_dir = vec3(0.42, 0.15, -0.9);
uniform float drift = 0.0; // поворот облаков, доли круга

uniform vec3 cloud_dark;
uniform vec3 cloud_light;
uniform vec3 cloud_warm; // подсветка снизу у солнца
uniform vec3 gap_near; // щель у солнца
uniform vec3 gap_far; // щель в стороне
uniform vec3 gap_rim; // во что красится щель у края облаков, множитель
uniform float gap_height; // градусы у солнца
uniform float gap_width; // градусы по азимуту
uniform vec3 sun_color;
uniform vec3 sun_edge; // во что красится край облака у солнца, множитель
uniform float murk; // 0..1, сколько дымки поверх облаков у горизонта
uniform vec3 haze_cool;
uniform vec3 haze_warm;
uniform vec3 veil; // солнце сквозь облака: светлое пятно без диска
uniform vec3 rift; // просветы между облаками высоко в небе
uniform float clear = 0.0; // 1 — ясный день: rift — синева над головой, gap_far — небо у горизонта, gap_near — ореол солнца
uniform vec3 ridge_dark;
uniform vec3 ridge_warm;
uniform vec3 ground;

float tone(float az, float el) {
	// Картинка доходит до зенита вместе с небом: оборвись она раньше, последняя строка сошлась бы над головой конусом
	vec2 uv = vec2(az / TAU + drift, 1.0 - (5.5 + el * (1.45 - 0.00568 * el)) / 90.0);
	return textureLod(clouds, uv, 0.0).r;
}

// Второй слой, выше и мельче. По кругу он уложен дважды и в зените сошёлся бы в точку, поэтому над головой лежит плоско
float tone_high(float az, float el) {
	float top = smoothstep(42.0, 58.0, el);
	float t = 0.0;
	if (top < 1.0) {
		t = textureLod(clouds, vec2(1.31 - az / TAU * 2.0 - drift * 1.7, 1.0 - (6.0 + el * (2.1 - 0.01296 * el)) / 90.0), 0.0).r;
	}
	if (top > 0.0) {
		float a = az + drift * 0.85 * TAU;
		vec2 q = (90.0 - el) * 0.75 * vec2(sin(a), cos(a));
		t = mix(t, textureLod(clouds, vec2(0.31 + q.x * 1.3 / 360.0, 1.0 - (40.0 + q.y) / 90.0), 0.0).r, top);
	}
	return t;
}

// Ясное небо: синева, белеющая книзу, ореол и диск солнца, редкие белые облака
vec3 clear_sky(vec3 d, float az, float up, float sun_az, bool ambient) {
	vec3 col = mix(rift, gap_far, exp(-up / 17.0));
	float to_sun = degrees(acos(clamp(dot(d, sun_dir), -1.0, 1.0)));
	col += gap_near * (0.30 * exp(-to_sun / 16.0) + 0.75 * exp(-to_sun / 3.6) + 3.0 * exp(-to_sun / 0.9));
	vec4 c = textureLod(cumulus, vec2(az / TAU + drift + 0.83, 1.0 - pow(up / 90.0, 0.6)), ambient ? 3.0 : 0.0);
	float lit = mix(c.g, c.b, 0.5 + 0.5 * sin(sun_az - az)); // солнце слева или справа от облака
	float against = exp(-to_sun / 22.0); // облако перед солнцем: середина темнее, края горят
	lit = mix(lit, 0.35 * lit + 1.1 * (1.0 - c.r), against);
	float cover = smoothstep(0.02, 0.95, c.r) * smoothstep(4.0, 13.0, to_sun) * smoothstep(3.0, 8.0, up); // тают у самого солнца (свет на земле ровный) и за хребтами
	col = mix(col, cloud_dark * c.a + cloud_light * lit, cover * 0.96);
	if (ambient) { // рассеянный свет: диска нет, солнце — отдельная лампа; и он серее неба, иначе асфальт в тени синий, а листья сиреневые
		return mix(vec3(dot(col, vec3(0.3, 0.6, 0.1))), col, 0.40);
	}
	return col + sun_color * 20.0 * clear * clear * smoothstep(0.34, 0.26, to_sun) * (1.0 - cover);
}

void sky() {
	vec3 d = EYEDIR;
	float el = degrees(asin(clamp(d.y, -1.0, 1.0)));
	float az = atan(d.x, -d.z);
	float sun_az = atan(sun_dir.x, -sun_dir.z);
	float sun_el = degrees(asin(sun_dir.y));
	float off = degrees(abs(mod(az - sun_az + PI, TAU) - PI));
	float up = max(el, 0.0);

	float t = tone(az, up);
	// Чуть сдвинутая вторая выборка даёт толщину: светлее там, где к солнцу тоньше
	float t2 = tone(az + (sun_az > az ? 0.02 : -0.02), max(up - 1.2, 0.0));
	// Просветы не остаются гладкими
	t -= (1.0 - clamp(tone_high(az, up), 0.0, 1.0)) * 0.55 * smoothstep(0.25, 0.8, t);
	float body = clamp(t, 0.0, 1.1);
	vec3 col = mix(cloud_dark, cloud_light, body * body * (3.0 - 2.0 * min(body, 1.0)));
	col += rift * smoothstep(0.55, 0.95, body) * smoothstep(8.0, 30.0, up);
	// Тёплая подсветка краёв и низа облаков у солнца
	float near = exp(-off * off / (gap_width * gap_width * 1.2)) * exp(-max(up - gap_height * 0.8, 0.0) / 6.5);
	col += cloud_warm * near * (0.35 + 0.65 * smoothstep(-0.25, 0.35, t - t2 + (t - 0.5) * 0.6));

	// Щель под облаками: рваный край по рисунку облаков
	float side = exp(-off * off / (gap_width * gap_width));
	float edge = gap_height * mix(0.42, 1.0, side) + (t - 0.45) * 7.0;
	float gap = smoothstep(edge + 1.6, edge - 2.2, up);
	float d_sun = length(vec2(off * 0.55, up - sun_el));
	float rim = smoothstep(edge - 7.0, edge + 1.0, up); // у края облаков щель рыжеет и розовеет
	vec3 open = mix(gap_far, gap_near, exp(-off / (gap_width * 0.75)));
	open += sun_color * (0.10 * exp(-d_sun / 5.0) + 0.5 * exp(-d_sun * d_sun / 5.0));
	open *= mix(vec3(1.0), gap_rim, rim);
	open = mix(open, cloud_light * 1.25, smoothstep(45.0, 110.0, off)); // вдали от солнца просветы серые
	col = mix(col, open, gap);
	// Свет солнца пробивает и край облаков
	col += sun_color * sun_edge * 0.016 * exp(-d_sun / 6.0);

	col += veil * (0.35 + 0.65 * body) * exp(-d_sun / 11.0);

	if (clear > 0.0) {
		col = mix(col, clear_sky(d, az, up, sun_az, AT_CUBEMAP_PASS), clear);
	}

	// Хребты от дальнего к ближнему, подножия тонут в дымке
	float warm = exp(-off / 22.0);
	vec3 haze = mix(haze_cool, haze_warm, warm);
	vec3 rock = mix(ridge_dark, ridge_warm, warm);
	vec4 h = textureLod(ridges, vec2(az / TAU, 0.5), 0.0);
	// В стороне от солнца облака у горизонта тонут в дымке: дальний хребет не вырезан из бумаги
	col = mix(col, haze, mix(0.55 * exp(-up / 3.5), mix(0.92, 0.55, exp(-off / 30.0)) * exp(-max(up - 4.0 * (1.0 - warm), 0.0) / 4.0), murk));
	// Дымка не обрывается по гребню, а поднимается в тёмные облака и тает; светлые просветы она не гасит
	col = mix(col, max(col, haze), 0.9 * exp(-pow(up / 13.0, 2.0)));
	vec3 air = min(haze * 1.12, col); // хребет не светлее неба за ним
	float px = 0.04;
	for (int i = 0; i < 4; i++) {
		float k = float(i) / 3.0;
		vec3 c = mix(air, rock, mix(0.34, 0.92, k));
		// подножие светлее гребня: в долинах лежит туман
		c = mix(mix(c, air, 0.92), c, smoothstep(h[i] * 0.25, h[i], up));
		c = mix(air, c, smoothstep(0.5, 1.9, h[i])); // низкие гряды почти тонут
		col = mix(col, c, smoothstep(h[i] + px, h[i] - px, el));
	}
	if (el < 0.0) {
		col = mix(haze, ground, smoothstep(0.0, -14.0, el));
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	col = pow(col, vec3(1.0 / 2.2)); // OpenGL ждёт цвет неба в sRGB
#endif
	COLOR = col;
}
