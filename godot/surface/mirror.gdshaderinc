// Отражение: картинки зеркальной камеры (surface/mirror.gd), чёткая и две размытые. Ищем по направлению луча, поэтому годятся и рябь,
// и неровная дорога: место на картинке берём для точки луча в far метрах.
global uniform float mood_day; // от 1 до 2 — ясный день

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec4 mirror(vec3 p, vec3 ray, float far, float blur) { // зеркал нет, отражается одно небо
	return vec4(0.0);
}
#else
uniform sampler2D mirror_0 : filter_linear, repeat_disable, hint_default_black;
uniform sampler2D mirror_1 : filter_linear, repeat_disable, hint_default_black;
uniform sampler2D mirror_2 : filter_linear, repeat_disable, hint_default_black;
uniform mat4 mirror_clip;
uniform float mirror_on = 0.0;

// Чёткая картинка — вдвое мельче экрана и без сглаживания: белый столбик или знак в свете фар шириной в её точку то есть, то нет.
// Среднее по соседям, яркое сжато до усреднения — отражение в луже не мигает
vec3 near_mirror(vec2 uv) {
	vec2 px = 1.0 / vec2(textureSize(mirror_0, 0));
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 9; i++) {
		vec3 c = min(textureLod(mirror_0, uv + (vec2(float(i % 3), float(i / 3)) - 1.0) * 1.5 * px, 0.0).rgb, vec3(60.0));
		c = any(isnan(c)) ? vec3(0.0) : c;
		sum += c / (1.0 + max(c.r, max(c.g, c.b)));
	}
	sum /= 9.0;
	return sum / max(1.0 - max(sum.r, max(sum.g, sum.b)), 0.02);
}

// blur: 0 — чётко, 1 — слегка, 2 — сильно (вытянуто по вертикали). A — насколько картинке можно верить.
vec4 mirror(vec3 p, vec3 ray, float far, float blur) {
	vec4 c = mirror_clip * vec4(p + ray * far, 1.0);
	vec2 uv = vec2(c.x, -c.y) / max(c.w, 0.001) * 0.5 + 0.5;
	vec2 e = min(uv, 1.0 - uv);
	float ok = mirror_on * step(0.001, c.w) * smoothstep(0.0, 0.04, min(e.x, e.y));
	uv = clamp(uv, 0.002, 0.998);
	vec3 r = blur < 1.0 ? mix(near_mirror(uv), textureLod(mirror_1, uv, 0.0).rgb, max(blur, 0.0))
			: mix(textureLod(mirror_1, uv, 0.0).rgb, textureLod(mirror_2, uv, 0.0).rgb, min(blur - 1.0, 1.0));
	r = any(isnan(r)) ? vec3(0.0) : clamp(r, 0.0, 60.0);
	r = mix(r, vec3(dot(r, vec3(0.3, 0.6, 0.1))), 0.4 * max(mood_day - 1.0, 0.0)); // синее небо поверх рыжих листьев давало сиреневые лужи
	return vec4(r / (1.0 + 0.6 * max(r.r, max(r.g, r.b))), ok); // яркое небо у солнца не выжигает воду
}
#endif

// Доля отражённого водой, F0 = 0,02; степень чуть мягче честной пятой: камера высоко, а лужи под ней не должны быть дырами
float water_fresnel(float facing) {
	return 0.02 + 0.98 * pow(1.0 - clamp(facing, 0.0, 1.0), 4.3);
}
