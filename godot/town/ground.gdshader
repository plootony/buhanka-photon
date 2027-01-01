shader_type spatial;
// Дворы: битый асфальт, утоптанная земля, тротуар. Что где — маска городка (R асфальт, G земля, A свет ламп); края рваные, мимо — точки пропускаются, видна земля под ним.
global uniform float wetness;
global uniform float mood_night;

uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec4 rect;
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sod_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 lamp : source_color = vec3(1.0, 0.76, 0.50);

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float dots(vec2 p, float t) { return fract(52.9829189 * fract(dot(floor(p) + 5.588238 * floor(mod(t * 60.0, 64.0)), vec2(0.06711056, 0.00583715)))); }

void fragment() {
	vec2 p = at.xz;
	vec4 m = texture(mask, (p - rect.xy) / rect.zw);
	vec4 big = texture(noise, p / 61.0);
	vec4 mid = texture(noise, p.yx / 13.0);
	vec4 small = texture(noise, p / 2.7);
	float ragged = mid.b * 0.45 + small.g * 0.35 + big.b * 0.2 - 0.5;
	float hard = smoothstep(0.42, 0.56, m.r + ragged * 0.75); // асфальт
	float soft = smoothstep(0.25, 0.75, m.g + ragged * 0.9);
	if (max(hard, soft) < 0.04 + 0.92 * dots(FRAGCOORD.xy, TIME)) {
		discard;
	}
	vec4 a = texture(asphalt_c, p / 2.3);
	vec3 an = texture(asphalt_n, p / 2.3).rgb;
	vec4 d = texture(dirt_c, p.yx / 2.1);
	vec3 dn = texture(dirt_n, p.yx / 2.1).rgb;
	vec4 s = texture(sod_c, p / 2.6);

	vec3 tar = vec3(dot(a.rgb, vec3(0.33))) * vec3(1.0, 0.985, 0.96) * 0.95 * mix(0.66, 1.28, big.g * 0.5 + mid.r * 0.5);
	// Трещины и ямы: в них земля
	float vein = abs(texture(noise, p / 7.0).b - 0.5);
	float crack = (1.0 - smoothstep(0.004, 0.022, vein)) * smoothstep(0.35, 0.65, mid.g);
	float web = abs(texture(noise, p / 2.1 + 0.37).g - 0.5); // сетка мелких трещин островами
	crack = max(crack, (1.0 - smoothstep(0.006, 0.035, web)) * smoothstep(0.52, 0.66, mid.b * 0.6 + big.a * 0.4) * 0.8);
	// Заплатки: в клетке 9 × 7 м одна, под своим углом, шов залит битумом
	vec2 cell = floor(p / vec2(9.0, 7.0));
	vec4 r4 = fract(sin(vec4(dot(cell, vec2(12.99, 78.23)), dot(cell, vec2(39.35, 11.14)), dot(cell, vec2(73.16, 52.24)), dot(cell, vec2(27.61, 93.9)))) * 43758.55);
	vec2 pq = p - (cell + 0.32 + 0.36 * r4.xy) * vec2(9.0, 7.0);
	float turn = (r4.z - 0.5) * 0.7;
	pq = vec2(pq.x * cos(turn) - pq.y * sin(turn), pq.x * sin(turn) + pq.y * cos(turn));
	vec2 pe = abs(pq) - mix(vec2(0.45, 0.4), vec2(1.9, 1.2), r4.wz) + (small.b - 0.5) * 0.10;
	float edge_d = max(pe.x, pe.y);
	float patch_on = step(0.45, r4.w) * (1.0 - smoothstep(-0.02, 0.02, edge_d));
	float seal = step(0.45, r4.w) * (1.0 - smoothstep(0.02, 0.05, abs(edge_d)));
	tar = mix(tar, tar * mix(0.55, 1.45, r4.x), patch_on * 0.85) * (1.0 - 0.6 * seal);
	crack *= 1.0 - patch_on;
	float hole = smoothstep(0.70, 0.80, mid.a * 0.55 + big.r * 0.45 + 0.08 * small.b);
	hard *= 1.0 - max(hole, 0.75 * crack);
	vec3 mud = d.rgb * vec3(0.62, 0.52, 0.43) * mix(0.55, 1.15, mid.b);
	mud = mix(mud, s.rgb * vec3(0.23, 0.20, 0.13), smoothstep(0.45, 0.7, mid.r * 0.5 + small.r * 0.3 + big.a * 0.2) * (1.0 - 0.6 * m.r));
	// К краям асфальт занесён грязью
	float rim = 1.0 - smoothstep(0.62, 1.0, m.r + (mid.g - 0.5) * 0.5 + (small.r - 0.5) * 0.35);
	tar = mix(tar, d.rgb * vec3(0.55, 0.47, 0.39), clamp(rim * 0.8 + 0.35 * smoothstep(0.5, 0.75, big.b * 0.5 + mid.a * 0.5), 0.0, 0.85));
	vec3 color = mix(mud, tar, hard);
	// Прелый лист: пятна по 6 см, гуще у кромок и под деревьями
	vec2 lp = p / 0.075 + (small.rg - 0.5) * 6.0;
	vec2 li = floor(lp);
	vec4 lr = fract(sin(vec4(dot(li, vec2(127.1, 311.7)), dot(li, vec2(269.5, 183.3)), dot(li, vec2(113.5, 271.9)), dot(li, vec2(246.1, 124.6)))) * 43758.55);
	vec2 lo = fract(lp) - 0.3 - 0.4 * lr.xy;
	float la = lr.z * 6.28;
	lo = vec2(lo.x * cos(la) - lo.y * sin(la), lo.x * sin(la) + lo.y * cos(la)) * vec2(1.0, 1.9);
	float many = clamp(rim * hard * 0.25 + 0.2 * smoothstep(0.55, 0.8, big.r * 0.5 + mid.b * 0.5) + 0.02, 0.0, 0.8);
	float leaf_far = smoothstep(0.35, 1.0, max(fwidth(p.x), fwidth(p.y)) / 0.075);
	float litter = mix(step(lr.w, many) * (1.0 - smoothstep(0.30, 0.38, length(lo))), many * 0.32, leaf_far);
	vec3 leaf = mix(mix(vec3(0.115, 0.058, 0.026), vec3(0.17, 0.105, 0.045), lr.x), vec3(0.062, 0.040, 0.026), step(0.5, lr.y));
	vec2 bump = mix((dn.rg * 2.0 - 1.0) * 0.8, (an.rg * 2.0 - 1.0) * 0.7, hard);
	float rough = mix(dn.b, mix(0.75, 0.95, an.b), hard);
	// Листья и сор пятнами, лужи в низинах
	float dist = length(VERTEX);
	float flat_up = smoothstep(0.996, 0.9995, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz).y);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float lod = log2(max(fwidth(p.x), fwidth(p.y)) / 8.5 * 1024.0); // textureQueryLod в OpenGL нет
#else
	float lod = textureQueryLod(noise, p.yx / 8.5).x;
#endif
	float level = textureLod(noise, p.yx / 8.5, max(lod, 2.5)).r * 0.55 + big.b * 0.45;
	float deep = level + 0.05 * (small.r - 0.5) + 0.035 * (0.5 - mix(d.g, a.g, hard)) - 0.728; // край рвётся по зерну
	float pool = wetness * smoothstep(0.0, 0.03, deep) * flat_up * (1.0 - smoothstep(25.0, 70.0, dist));
	float brim = smoothstep(-0.09, 0.0, deep) * flat_up; // сырая кайма
	float damp = wetness * max(mix(0.45, 0.8, smoothstep(0.3, 0.75, level)), brim);
	litter *= 1.0 - 0.75 * pool;
	color = mix(color, mix(leaf, vec3(0.10, 0.062, 0.032), leaf_far), litter);
	color *= mix(1.0, 0.68, damp) * mix(1.0, 0.68, pool);
	rough = mix(mix(rough, rough * 0.90, damp), 0.10, pool);
	bump *= 1.0 - pool;

	ALBEDO = color;
	ROUGHNESS = rough;
	// Вода: F0 = 0,02; издали вскользь небо не слепит
	SPECULAR = 0.2 * (1.0 - smoothstep(0.0, 0.3, pool)) + mix(0.35, 0.16, smoothstep(8.0, 45.0, dist)) * smoothstep(0.6, 1.0, pool);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(bump.x, 0.0, -bump.y, 0.0)).xyz * 0.7);
	// Лужа чуть обращена к зрителю: отражает тёмные тучи повыше, а не светлую полосу у горизонта
	vec3 high = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(NORMAL + (VIEW - high * dot(VIEW, high)) * 0.30 * pool);
	EMISSION = color * lamp * (m.a * m.a * 4.0) * smoothstep(0.10, 0.35, mood_night) * mix(1.35, 0.75, mood_night);
}
