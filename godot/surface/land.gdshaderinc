// Земля: одна и та же и на сетке местности, и на откосе дороги, чтобы стыка не было видно.
global uniform float wetness;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D mask_map : filter_linear, repeat_disable;
uniform vec4 map_rect;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable; // R, G, B, A — крупный … мелкий, всех значений поровну
uniform sampler2D grass_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY // OpenGL обещает материалу только 16 картинок
uniform sampler2D grass_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_n : filter_linear_mipmap_anisotropic, repeat_enable;
#endif

struct Soil {
	vec3 color;
	vec3 normal; // мировая
	float rough;
	float pool; // лужа
};

vec2 map_uv(vec2 p) {
	vec2 px = vec2(textureSize(height_map, 0));
	return ((p - map_rect.xy) / map_rect.zw * (px - 1.0) + 0.5) / px;
}

float land(vec2 p) {
	return textureLod(height_map, map_uv(p), 0.0).r;
}

vec3 land_normal(vec2 p) {
	return normalize(vec3(land(p - vec2(2, 0)) - land(p + vec2(2, 0)), 4.0, land(p - vec2(0, 2)) - land(p + vec2(0, 2))));
}

// Сколько неба видно из лужи по лучу: низко над землёй его закрывает лес. Нужно там, где зеркало (mirror.gdshaderinc) не достаёт
float open_sky(vec2 p, vec3 ray) {
	vec2 to = normalize(ray.xz + 0.0001);
	float wood = max(textureLod(mask_map, map_uv(p + to * 9.0), 0.0).r, textureLod(mask_map, map_uv(p + to * 22.0), 0.0).r);
	return 1.0 - 0.9 * smoothstep(0.08, 0.45, wood) * smoothstep(0.80, 0.40, ray.y);
}

// Слой: вблизи плитка в scale метров, вдали втрое крупнее, чтобы не рябило и не повторялось
void layer(sampler2D c, sampler2D n, vec2 p, float scale, float away, float w, inout vec4 color, inout vec4 bump) {
	if (w <= 0.05) { // слабый слой за сильным не виден, а стоит как все
		return;
	}
	vec2 uv = p / scale;
	vec2 dx = dFdx(uv), dy = dFdy(uv);
	vec4 a = vec4(0.0);
	vec3 b = vec3(0.0);
	if (away < 0.99) {
		a = textureGrad(c, uv, dx, dy);
		b = textureGrad(n, uv, dx, dy).rgb;
	}
	if (away > 0.01) {
		mat2 turn = mat2(vec2(0.25, 0.21), vec2(-0.21, 0.25));
		vec2 far = turn * uv + 0.37;
		a = mix(a, textureGrad(c, far, turn * dx, turn * dy), away);
		b = mix(b, textureGrad(n, far, turn * dx, turn * dy).rgb, away);
	}
	w *= w * (0.12 + a.a); // по высоте: камешки и листья торчат из соседнего слоя
	color += vec4(a.rgb, 1.0) * w;
	bump += vec4(b, 1.0) * w;
}

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
// Простая графика: по одной выборке на слой, без рельефа и кочек. Травы сверху нет, поэтому земля в поле светлее и в её тон
Soil soil(vec2 p, float dist, float verge) {
	vec4 m = texture(mask_map, map_uv(p));
	float road = m.g * 63.75;
	vec4 mid = texture(noise, p.yx / 47.0);
	vec4 small = texture(noise, p / 9.0);
	float ragged = mid.b * 0.6 + small.g * 0.4;
	float litter = smoothstep(0.30, 0.62, m.r + (ragged - 0.5) * 0.7);
	float shore = (m.b * 255.0 - 128.0) * 0.5;
	float mud = max(1.0 - smoothstep(6.2, 8.5, road + (ragged - 0.5) * 5.0), 1.0 - smoothstep(0.2, 1.8, shore + (ragged - 0.5) * 2.0));
	vec3 grass = texture(grass_c, p / 2.6).rgb * mix(vec3(0.62, 0.50, 0.33), vec3(0.42, 0.42, 0.26), smoothstep(0.35, 0.75, mid.g));
	vec3 c = mix(grass, texture(litter_c, p.yx / 1.5).rgb * vec3(0.55, 0.52, 0.50), litter);
	c = mix(c, texture(dirt_c, p / 2.2).rgb * mix(vec3(0.75, 0.68, 0.60), vec3(1.18, 1.0, 0.84), verge), max(mud * 0.8, verge));
	Soil s;
	s.color = c * mix(0.7, 1.25, mid.b) * (1.0 - 0.25 * wetness);
	s.normal = land_normal(p);
	s.rough = 0.95;
	float ditch = road + (ragged - 0.5) * 3.0;
	float level = mid.r * 0.55 + texture(noise, p / 310.0).g * 0.45 + 0.10 * small.b;
	s.pool = wetness * smoothstep(0.69, 0.72, level) * smoothstep(6.2, 7.6, ditch) * (1.0 - smoothstep(8.5, 10.5, ditch)) * smoothstep(0.985, 0.995, s.normal.y);
	s.color *= 1.0 - 0.75 * s.pool;
	s.rough = mix(s.rough, 0.1, s.pool);
	return s;
}
#else
// verge: 0 — своя земля, 1 — обочина у асфальта
Soil soil(vec2 p, float dist, float verge) {
	vec4 m = texture(mask_map, map_uv(p));
	float road = m.g * 63.75;
	float shore = (m.b * 255.0 - 128.0) * 0.5;
	vec4 big = texture(noise, p / 310.0);
	vec4 mid = texture(noise, p.yx / 47.0);
	vec4 small = texture(noise, p / 9.0);
	float ragged = mid.b * 0.6 + small.g * 0.4;

	float litter = smoothstep(0.30, 0.62, m.r + (ragged - 0.5) * 0.7);
	float moss = smoothstep(0.60, 0.80, mid.r * 0.7 + small.r * 0.3) * (0.25 + 0.6 * m.r);
	float mud = 1.0 - smoothstep(6.2, 8.5, road + (ragged - 0.5) * 5.0);
	float wet_shore = 1.0 - smoothstep(0.2, 1.8, shore + (ragged - 0.5) * 2.0);
	mud = max(mud * 0.8, wet_shore);
	float grass = (1.0 - litter) * (1.0 - mud);
	litter *= 1.0 - mud * 0.8;
	mud *= 1.0 - verge;

	float away = smoothstep(12.0, 55.0, dist);
	vec4 c = vec4(0.0), b = vec4(0.0);
	layer(grass_c, grass_n, p, 2.6, away, grass * (1.0 - moss * 0.8) * (1.0 - verge), c, b);
	layer(litter_c, litter_n, p.yx, 1.5, away, litter * (1.0 - verge), c, b);
	layer(moss_c, moss_n, p + 3.7, 3.3, away, moss * (1.0 - mud) * (1.0 - verge), c, b);
	layer(mud_c, mud_n, p, 2.4, away, mud, c, b);
	layer(dirt_c, dirt_n, p, 2.2, away, verge, c, b);
	c.rgb /= max(c.a, 0.0001);
	b.rgb /= max(b.a, 0.0001);

	Soil s;
	// Осень и сырость: темнее и рыжее исходников, крупные пятна тона
	// Дернина пятнами: бурая, оливковая, серая ветошь; вдали сходится с тоном травы (cover/grass.gdshader)
	vec3 tint = mix(vec3(0.17, 0.135, 0.11), vec3(0.23, 0.185, 0.14), smoothstep(0.25, 0.75, big.r * 0.5 + mid.b * 0.5));
	tint = mix(tint, vec3(0.13, 0.155, 0.10), 0.8 * smoothstep(0.35, 0.75, mid.g * 0.6 + small.g * 0.4));
	tint = mix(tint, vec3(0.17, 0.165, 0.17), 0.7 * smoothstep(0.62, 0.85, mid.a * 0.5 + small.b * 0.5));
	tint = mix(tint, mix(vec3(0.33, 0.36, 0.38), vec3(1.25, 1.2, 1.2), mud), clamp(mud + litter, 0.0, 1.0));
	tint = mix(tint, vec3(1.18, 1.0, 0.84), verge);
	s.color = c.rgb * tint * mix(0.62, 1.30, mid.b * 0.5 + big.g * 0.5) * mix(0.8, 1.15, small.g);
	s.normal = land_normal(p);
	// Кочки: бугры около метра, между ними темно
	float open = (1.0 - verge) * smoothstep(6.8, 9.5, road);
	float knoll = texture(noise, p / 38.0).g;
	vec2 rise = vec2(knoll) - vec2(texture(noise, (p + vec2(0.25, 0.0)) / 38.0).g, texture(noise, (p + vec2(0.0, 0.25)) / 38.0).g);
	s.normal = normalize(s.normal + vec3(rise.x, 0.0, rise.y) * 0.42 * open);
	s.color *= mix(1.0, mix(0.62, 1.22, knoll), open);
	// Возле леса сырее и темнее (так же темнеет трава cover)
	float near = max(m.r, max(texture(mask_map, map_uv(p + vec2(18, 0))).r, texture(mask_map, map_uv(p - vec2(18, 0))).r));
	s.color *= mix(1.0, 0.58, smoothstep(0.15, 0.5, near) * open);
	vec2 bump = (b.rg * 2.0 - 1.0) * (1.0 - 0.6 * away) * (1.0 - 0.6 * moss) * mix(1.0, 0.16, max(verge, 1.0 - smoothstep(6.8, 9.5, road))); // под низким солнцем малейший наклон накатанного виден
	s.rough = mix(0.88, 1.0, b.b); // матово везде: под низким солнцем мокрая грязь слепит
	s.color *= 1.0 - 0.35 * wetness * clamp(mud + 0.3 * verge, 0.0, 1.0);

	// Лужи: кювет и низины грязи. Те же числа — в pools.gd
	float level = mid.r * 0.55 + big.g * 0.45 + 0.10 * small.b;
	float ditch = road + (ragged - 0.5) * 3.0;
	s.pool = wetness * smoothstep(0.66, 0.78, level) * smoothstep(6.2, 7.6, ditch) * (1.0 - smoothstep(8.5, 10.5, ditch)) * smoothstep(0.985, 0.995, s.normal.y);
	s.pool = smoothstep(0.25, 0.4, s.pool);
	bump *= 1.0 - s.pool;
	s.normal = normalize(s.normal + vec3(bump.x, 0.0, -bump.y));
	s.normal = normalize(mix(s.normal, vec3(0, 1, 0), smoothstep(0.0, 0.3, s.pool)));
	s.color *= 1.0 - 0.75 * s.pool;
	s.rough = mix(s.rough, 0.04, s.pool);
	return s;
}
#endif
