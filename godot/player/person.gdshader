shader_type spatial;
// Человек: кожа и простая одежда. Что где — в цвете вершины (player/build/dress.gd).
render_mode cull_disabled;

uniform bool headless = false; // смотрим его глазами: корпус не нужен, иначе ворот лезет в кадр
varying float kind;
varying float torso;
varying float sleeve;
varying float fold; // 0 — дно складки
varying vec3 rest; // место на теле в Т-позе, м: по нему рисуются ногти и складки

void vertex() {
	kind = COLOR.r;
	torso = COLOR.g;
	sleeve = COLOR.b;
	fold = COLOR.a;
	rest = vec3(abs(CUSTOM0.x), CUSTOM0.yz);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// Суставы пальцев в Т-позе (из скелета): второй, третий, кончик; большой — последний
const vec3 KNUCKLE[15] = {
	vec3(0.8207, 1.4052, 0.0155), vec3(0.8501, 1.3978, 0.0211), vec3(0.8756, 1.3900, 0.0259),
	vec3(0.8308, 1.4101, -0.0117), vec3(0.8612, 1.4018, -0.0097), vec3(0.8893, 1.3958, -0.0079),
	vec3(0.8266, 1.4092, -0.0364), vec3(0.8521, 1.4032, -0.0359), vec3(0.8738, 1.3981, -0.0355),
	vec3(0.8149, 1.4123, -0.0589), vec3(0.8357, 1.4053, -0.0599), vec3(0.8542, 1.3985, -0.0609),
	vec3(0.7394, 1.3904, 0.0196), vec3(0.7651, 1.3724, 0.0371), vec3(0.7892, 1.3578, 0.0477)
};

// x — рельеф, м; y — ноготь; z — краснота костяшек; w — тень складок
vec4 hand(vec3 p, out float dirt) {
	dirt = 0.0;
	vec4 r = vec4(0.0);
	for (int f = 0; f < 5; f++) {
		vec3 j2 = KNUCKLE[f * 3], j3 = KNUCKLE[f * 3 + 1], tip = KNUCKLE[f * 3 + 2];
		vec3 dir = normalize(tip - j3);
		vec3 up = f == 4 ? vec3(0.25, 0.72, 0.65) : vec3(0.0, 1.0, 0.0);
		up = normalize(up - dir * dot(up, dir));
		vec3 across = cross(dir, up);
		vec3 q = p - tip;
		float back = smoothstep(0.0, 0.003, dot(q, up));
		vec2 n = vec2(dot(q, dir) + 0.004, dot(q, across)) / (f == 4 ? vec2(0.0085, 0.0070) : vec2(0.0070, 0.0054));
		float e = length(n * n); // скруглённый прямоугольник
		r.y = max(r.y, back * (1.0 - smoothstep(0.8, 1.05, e)));
		// Грязь под ногтем: тёмная дужка у кончика
		dirt = max(dirt, back * smoothstep(0.62, 0.95, e) * (1.0 - smoothstep(1.05, 1.5, e)) * smoothstep(0.2, 0.75, n.x) * 0.85);
		r.w = max(r.w, back * smoothstep(0.75, 1.0, e) * (1.0 - smoothstep(1.0, 1.7, e)) * 0.7);
		for (int k = 0; k < 2; k++) {
			vec3 c = p - (k == 0 ? j2 : j3);
			float along = dot(c, dir), off = length(c - dir * along);
			float here = (1.0 - smoothstep(0.011, 0.015, off)) * smoothstep(-0.002, 0.004, dot(c, up));
			along += 0.0012 * sin(dot(c, across) * 420.0 + float(f));
			float lines = exp(-pow(along / 0.0007, 2.0)) + 0.7 * exp(-pow((along - 0.0026) / 0.0006, 2.0)) + 0.6 * exp(-pow((along + 0.0029) / 0.0006, 2.0));
			r.w = max(r.w, lines * here * 0.8);
			r.z = max(r.z, here * exp(-pow(along / 0.007, 2.0)));
		}
	}
	// Сухожилия на тыльной стороне ладони
	float palm = smoothstep(0.70, 0.73, p.x) * (1.0 - smoothstep(0.78, 0.80, p.x)) * smoothstep(1.405, 1.415, p.y);
	r.x = palm * 0.0007 * cos(p.z * 6.2832 / 0.0225 + 0.6) - r.w * 0.0005 + r.y * 0.0002;
	return r;
}

void fragment() {
	if (headless && (torso > 0.5 || sleeve < 0.5 && rest.x < 0.3 && rest.y > 1.1)) {
		discard;
	}
	float part = rest.x > 0.5 && sleeve < 0.5 ? 0.0 : kind;
	float skin = step(part, 0.17), jacket = step(abs(part - 0.33), 0.165), boots = step(0.83, part);
	float weave = hash(floor(UV * 2400.0));
	vec3 cloth = mix(vec3(0.035, 0.040, 0.050), vec3(0.050, 0.047, 0.043), jacket) * (0.85 + 0.3 * weave);
	if (sleeve > 0.5) {
		// Вязка: столбики по 4 мм, на манжете — резинка; вдали гаснет
		float cuff = step(0.602, UV.y);
		float near = 1.0 - smoothstep(0.25, 0.9, fwidth(UV.y) * 500.0);
		vec2 k = vec2(UV.x * mix(64.0, 40.0, cuff), UV.y * 330.0);
		float rib = abs(fract(k.x) - 0.5) * 2.0;
		float knit = mix(0.5 + 0.5 * sin((k.y + rib * 0.9) * 6.2832), 0.6, cuff);
		float relief = mix(0.55, (1.0 - rib * rib) * (0.5 + 0.5 * knit), near);
		float worn = noise(vec2(UV.x * 9.0, UV.y * 40.0));
		cloth = vec3(0.056, 0.054, 0.050) * (0.45 + 0.9 * relief) * mix(0.80, 1.12, worn) * mix(0.45, 1.10, fold) * mix(1.0, 0.82, cuff);
	}
	cloth = mix(cloth, vec3(0.012), boots);
	vec4 h = vec4(0.0);
	vec3 flesh = vec3(0.0);
	float grain = 0.0;
	if (skin > 0.5) {
		float dirt;
		h = hand(rest, dirt);
		float cells = noise(rest.xz * 900.0 + rest.y * 500.0), fine = noise(rest.zx * 2300.0 - rest.y * 900.0);
		grain = cells * 0.6 + fine * 0.4;
		float blotch = noise(rest.xz * 70.0 + rest.y * 40.0);
		flesh = mix(vec3(0.225, 0.190, 0.165), vec3(0.240, 0.178, 0.150), blotch) * (0.80 + 0.32 * grain);
		flesh = mix(flesh, vec3(0.250, 0.145, 0.122), 0.55 * h.z);
		flesh = mix(flesh, vec3(0.275, 0.235, 0.205), h.y * 0.7) * (1.0 - 0.60 * h.w);
		flesh = mix(flesh, vec3(0.030, 0.024, 0.020), dirt);
		// Рельеф — по производным высоты: развёртка тут ни при чём
		float relief = h.x + grain * 0.00022;
		vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
		vec3 rx = cross(dy, NORMAL), ry = cross(NORMAL, dx);
		float det = dot(dx, rx);
		vec3 slope = sign(det) * (dFdx(relief) * rx + dFdy(relief) * ry);
		NORMAL = normalize(max(abs(det), 1e-12) * NORMAL - slope * step(1e-12, abs(det)));
	}
	ALBEDO = mix(cloth, flesh, skin) * (headless && !FRONT_FACING ? 0.0 : 1.0); // срез рукава у плеча — темнота, а не изнанка
	ROUGHNESS = mix(0.92, mix(0.74 + 0.12 * grain, 0.5, h.y), skin);
	SPECULAR = headless && !FRONT_FACING ? 0.0 : mix(0.12, 0.28, skin);
}
