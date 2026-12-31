shader_type spatial;
render_mode specular_disabled; // без зайчиков от солнца и ламп: от них окна белели целиком; небо отражается
// Окна: комната за стеклом считается лучом в коробке (без сетки и ламп), занавески, рама, отражение неба.
// UV — метры от угла стекла; CUSTOM0 — размер стекла, отступ от левой стены комнаты, ширина комнаты; COLOR — случайные числа окна и вид;
// CUSTOM1 — рама (0 белая старая, 0,5 коричневая, 1 пластик), затенение, —, доля ширины до стойки.
global uniform float mood_night;
global uniform float mood_day;

uniform sampler2DArray color_map : source_color, filter_linear_mipmap, repeat_enable;

varying flat vec3 seed;
varying flat int kind; // 0 комната, 1 лестница, 2 киоск, 3 балкон, 4 лампа у подъезда, 5 фонарь
varying flat vec4 box;
varying flat vec4 frame;

void vertex() {
	seed = COLOR.rgb;
	kind = int(COLOR.a * 255.0 / 16.0 + 0.5);
	box = CUSTOM0;
	frame = CUSTOM1;
}

float hash(float n) { return fract(sin(n * 91.345 + 3.1) * 47453.55); }

void fragment() {
	vec2 size = box.xy;
	vec2 uv = UV;
	float px = max(fwidth(uv.x), fwidth(uv.y));
	float lit_part = mood_night < 0.26 ? mix(0.035, 0.25, mood_night / 0.26) : mix(0.25, 0.35, (mood_night - 0.26) / 0.74);
	lit_part *= 1.0 - 0.7 * mood_day; // днём свет почти никому не нужен
	float dusk = smoothstep(0.08, 0.3, mood_night);
	if (kind >= 4) {
		float on = kind == 4 ? dusk * step(0.01, seed.r) : dusk;
		ALBEDO = vec3(0.1);
		EMISSION = (kind == 4 ? vec3(1.0, 0.70, 0.40) : vec3(1.0, 0.80, 0.56)) * 7.0 * on;
		ROUGHNESS = 0.6;
	} else {
		float a = hash(seed.r * 7.0 + seed.g), b = hash(seed.g * 5.0 + seed.b), c = hash(seed.b * 3.0 + seed.r);
		bool lit = kind == 0 ? seed.r < lit_part : kind == 1 ? seed.r > 0.5 && mood_night > 0.12 : kind == 2 ? true : seed.r < lit_part * 0.55;
		bool telly = kind == 0 && lit && seed.b > 0.84;
		vec3 v = normalize(-VIEW);
		vec3 ray = vec3(dot(v, TANGENT), dot(v, BINORMAL), max(-dot(v, NORMAL), 0.04));
		float sill = size.y > 1.8 ? 0.1 : 0.9;
		vec3 room = kind == 2 ? vec3(box.w, 1.25, 1.3) : kind == 3 ? vec3(box.w, 1.55, 1.0) : kind == 1 ? vec3(box.w, 2.7, 2.2) : vec3(box.w, 2.6, 4.2 + a);
		vec3 o = vec3(box.z + uv.x, uv.y + (kind == 2 ? 0.02 : kind == 3 ? 0.2 : sill), 0.0);
		vec3 far = mix(vec3(0.0), room, step(0.0, ray));
		vec3 t3 = (far - o) / (abs(ray) + 1e-4) * sign(ray + 1e-6) ;
		t3 = max(t3, 0.0);
		float t = min(t3.x, min(t3.y, t3.z));
		vec3 hit = o + ray * t;

		// Обстановка
		vec3 paper = mix(vec3(0.34, 0.27, 0.17), mix(vec3(0.20, 0.27, 0.20), vec3(0.36, 0.20, 0.15), b), step(0.45, a));
		vec3 col;
		float shade = 1.0;
		vec3 bulb = vec3(room.x * 0.5, room.y - 0.35, room.z * 0.45);
		if (t == t3.y) {
			col = ray.y > 0.0 ? vec3(0.42, 0.41, 0.38) : vec3(0.13, 0.085, 0.05);
		} else if (t == t3.z) {
			col = paper * (0.88 + 0.12 * step(0.5, fract(hit.x * 5.0 + a)));
			vec2 q = hit.xy;
			if (kind == 0) { // ковёр на стене, шкаф, картина
				vec2 r = abs(q - vec2(room.x * mix(0.3, 0.7, b), 1.55)) - vec2(0.85, 0.55);
				if (b > 0.55 && max(r.x, r.y) < 0.0) {
					col = mix(vec3(0.24, 0.045, 0.035), vec3(0.30, 0.20, 0.10), step(0.5, fract(max(r.x, r.y) * 5.0)));
				} else if (b < 0.4 && q.x < room.x * 0.42 && q.y < 2.1) {
					col = vec3(0.11, 0.06, 0.03) * (0.8 + 0.4 * step(0.03, abs(fract(q.x * 1.6) - 0.5)));
				}
			} else if (kind == 1) {
				col = q.y < 1.4 ? vec3(0.09, 0.16, 0.15) : vec3(0.34, 0.33, 0.29);
			} else if (kind == 2) {
				col = textureLod(color_map, vec3(q.x / room.x * 0.98, 1.0 - q.y / room.y * 0.31, 10.0), max(log2(px * 330.0), 0.0)).rgb;
				col = mix(vec3(dot(col, vec3(0.3, 0.55, 0.15))), col, 0.45) * vec3(0.95, 0.88, 0.76);
			} else {
				col = vec3(0.16, 0.15, 0.135) * (0.7 + 0.5 * step(0.5, fract(hit.x * 1.3 + b)));
			}
		} else {
			col = kind == 1 ? vec3(0.24, 0.27, 0.24) : paper;
		}
		vec3 l = bulb - hit;
		shade = 1.3 / (0.55 + dot(l, l));
		// Штора у стекла: тюль и плотные полотна по бокам
		float hang = 0.0;
		vec3 cloth = vec3(0.0);
		float drape = 0.0;
		if (kind == 0) {
			vec2 w = uv + ray.xy / ray.z * 0.12;
			float fold = 0.72 + 0.28 * sin(w.x * 46.0 + sin(w.x * 9.0 + a * 20.0) * 3.0 + b * 30.0);
			hang = step(0.30, c) * (c < 0.62 ? smoothstep(-0.02, 0.05, w.y) : 1.0) * mix(0.45, 0.75, a) * mix(0.8, 1.1, fold);
			cloth = vec3(0.55, 0.53, 0.48) * fold;
			float open = c > 0.86 ? 0.52 : mix(0.02, 0.36, b * b) * step(0.42, a); // какая доля окна закрыта с каждой стороны
			float edge = min(w.x, size.x - w.x) / size.x + 0.012 * sin(w.y * 7.0 + a * 9.0);
			drape = 1.0 - smoothstep(open - 0.01, open + 0.01, edge);
			vec3 dye = mix(mix(vec3(0.36, 0.17, 0.07), vec3(0.30, 0.09, 0.05), b), mix(vec3(0.20, 0.23, 0.14), vec3(0.34, 0.28, 0.17), a), step(0.5, seed.b));
			cloth = mix(cloth, dye * fold, drape);
			hang = clamp(mix(hang, 0.97, drape), 0.0, 1.0);
		} else if (kind == 3) {
			hang = step(0.75, a) * 0.8;
			cloth = vec3(0.32, 0.30, 0.26);
		}
		// Цвет лампы
		vec3 light = mix(vec3(1.0, 0.50, 0.20), vec3(1.0, 0.68, 0.40), a);
		light = mix(light, vec3(0.86, 0.95, 1.0), step(0.82, b) * 0.85);
		float power = mix(0.65, 1.45, hash(seed.r * 50.0));
		if (kind == 1) {
			light = mix(vec3(1.0, 0.72, 0.40), vec3(0.80, 0.95, 0.85), step(0.6, seed.g));
			power = 0.38;
		} else if (kind == 2) {
			light = vec3(1.0, 0.80, 0.55);
			power = 0.62;
		} else if (kind == 3) {
			power = 0.6;
		} else if (telly) {
			float f = floor(TIME * 2.3 + seed.r * 90.0);
			light = mix(vec3(0.25, 0.42, 1.0), vec3(0.55, 0.65, 0.95), hash(f)) * mix(0.35, 1.0, hash(f + 0.5));
			power = 0.7;
			shade = 0.5 + 0.5 * exp(-length(hit - vec3(room.x * 0.5, 0.8, room.z * 0.8)));
		}
		vec3 inside = col * shade;
		vec3 glow = mix(inside, cloth * mix(0.55, 0.85, shade) * mix(1.0, 0.8, drape), hang) * light * power * (lit ? 1.0 : 0.0);
		// Днём внутри видно только то, что у стекла
		vec3 dim = mix(col * 0.05 * exp(-hit.z * 0.8), cloth * 0.34, hang);

		// Рама
		float e = min(min(uv.x, size.x - uv.x), min(uv.y, size.y - uv.y));
		float bar = 1.0 - smoothstep(0.055 - px, 0.055 + px, e);
		float m = frame.a * size.x;
		if (kind == 3) {
			float u = abs(fract(uv.x / size.x * 4.0 + 0.5) - 0.5) / 4.0 * size.x;
			bar = max(bar, (1.0 - smoothstep(0.028 - px, 0.028 + px, u)) * step(1.5, size.x));
		} else if (frame.a > 0.01) {
			bar = max(bar, 1.0 - smoothstep(0.044 - px, 0.044 + px, abs(uv.x - m)));
			if (frame.r < 0.9 && size.y > 1.1) {
				bar = max(bar, (1.0 - smoothstep(0.028 - px, 0.028 + px, abs(uv.y - size.y * 0.72))) * step(m, uv.x));
			}
		}
		bar *= clamp(0.11 / px, 0.35, 1.0);
		vec3 paint = frame.r < 0.25 ? vec3(0.33, 0.32, 0.28) : frame.r < 0.75 ? vec3(0.12, 0.07, 0.04) : vec3(0.55, 0.55, 0.54);
		ALBEDO = mix(dim, paint * mix(0.75, 1.0, c), bar);
		// Старое стекло чуть ведёт: у каждой створки свой наклон
		vec2 pane = vec2(hash(seed.g * 9.0 + step(m, uv.x)), hash(seed.b * 9.0 + step(m, uv.x) * 2.0)) - 0.5;
		NORMAL = normalize(NORMAL + (TANGENT * pane.x + BINORMAL * pane.y) * 0.05 * (1.0 - bar) + (TANGENT * sin(uv.y * 5.0 + a * 9.0) + BINORMAL * sin(uv.x * 4.0 + b * 9.0)) * 0.008);
		ROUGHNESS = mix(kind == 3 ? 0.30 : 0.22, 0.85, bar);
		SPECULAR = mix(0.36, 0.25, bar); // стёкла пыльные
		EMISSION = glow * (1.0 - bar) * mix(0.42, 1.0, smoothstep(0.0, 0.4, mood_night)) * (kind == 2 ? mix(0.45, 1.0, dusk) : 1.0);
		AO = frame.g;
		AO_LIGHT_AFFECT = 0.3;
	}
}
