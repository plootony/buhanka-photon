// Общее у деревьев: смена подробности точками, ветер, свет сквозь листву.
// Пачка: INSTANCE_CUSTOM.r — тон листвы (рыжий..тёмно-зелёный), g — фаза, b — яркость, a — порода / 32 (у дальних картинок).
global uniform vec3 wind; // xz — куда, y — сила
global uniform float wetness;

uniform vec4 show = vec4(-2.0, -1.0, 1e6, 1e7); // появиться между x и y, исчезнуть между z и w, м от камеры

varying flat float shown; // 0..1 — появляется, 1..2 — исчезает
varying vec3 tone;

// Узор каждый кадр новый, TAA складывает его в ровную полупрозрачность.
// У зеркал TAA нет (камеры без слоя Mirror.HIDDEN: лужи, озеро, стёкла машины): там узор стоит, иначе отражённые кроны кипят
#define GRAIN ((CAMERA_VISIBLE_LAYERS & 2u) != 0u ? TIME : 0.0)
float dots(vec2 p, float t) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	t = 0.0; // TAA нет, узор стоит
#endif
	return fract(52.9829189 * fract(dot(floor(p) + 5.588238 * floor(mod(t * 60.0, 64.0)), vec2(0.06711056, 0.00583715))));
}

float stage(float far) {
	float come = clamp((far - show.x) / (show.y - show.x), 0.0, 1.0);
	float gone = clamp((far - show.z) / (show.w - show.z), 0.0, 1.0);
	return gone > 0.0 ? 1.0 + gone : come;
}

// Старая и новая модель делят точки между собой: без просветов и без щелчка
bool hidden(float d) { return shown < 1.0 ? d >= shown : d < shown - 1.0; }

// Цвет листвы, картинка листа серая. kind — порода, r — тон дерева, branch — тон ветки 0..1.
// Доли в лесу (по forest.bin): r < 0,28 — рыжие и золотые, 15 %; до 0,42 — желтеющие, 20 %; дальше зелёные
vec3 hue(float kind, float r, float branch) {
	if (kind > 9.5) return mix(vec3(0.76, 0.98, 0.78), vec3(0.96, 1.05, 0.72), r); // хвоя
	if (kind > 6.5) r = mix(r, 1.0, 0.35); // молодняк зелёный
	float x = r + (branch - 0.5) * 0.12;
	float strand = mix(0.13, 0.03, smoothstep(0.42, 0.70, r)); // в зелёной кроне отдельные жёлтые пряди
	x = mix(x, min(x, 0.30), smoothstep(strand, strand * 0.4, branch));
	vec3 c = mix(vec3(0.30, 0.135, 0.050), vec3(0.36, 0.215, 0.065), smoothstep(0.02, 0.18, x)); // рыжий, оранжевый
	c = mix(c, vec3(0.335, 0.255, 0.075), smoothstep(0.14, 0.25, x)); // золотой
	c = mix(c, vec3(0.200, 0.230, 0.072), smoothstep(0.25, 0.32, x)); // желтеющий
	c = mix(c, vec3(0.125, 0.180, 0.060), smoothstep(0.32, 0.41, x)); // оливковый
	c = mix(c, vec3(0.070, 0.130, 0.050), smoothstep(0.41, 0.72, x)); // тёмно-зелёный
	return c * (kind < 3.5 ? vec3(1.15, 1.12, 1.05) : vec3(1.0)) * mix(0.84, 1.16, branch); // берёза светлее
}

// Без кислоты на прямом солнце
vec3 calm(bool broad, vec3 c) { return mix(vec3(dot(c, vec3(0.3, 0.6, 0.1))), c, broad ? 0.80 : 0.68); }

// Нормаль с рельефом из карты rg; касательные — из производных, в сетках их нет
vec3 bumped(vec3 n, vec2 rg, float strength, vec3 at, vec2 uv) {
	vec2 slope = rg * 2.0 - 1.0;
	vec3 px = dFdx(at), py = dFdy(at);
	vec2 ux = dFdx(uv), uy = dFdy(uv);
	vec3 t = cross(py, n) * ux.x + cross(n, px) * uy.x;
	vec3 s = cross(py, n) * ux.y + cross(n, px) * uy.y;
	float k = inversesqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
	return normalize(n + (t * k * slope.x - s * k * slope.y) * strength);
}

// Куда ветер сдвигает точку: v — в мире, root — корень, flex — гибкость ветки
vec3 blow(vec3 v, vec3 root, float flex, float phase, float seed, float t) {
	vec2 dir = normalize(wind.xz + vec2(0.0001));
	float high = max(v.y - root.y, 0.0);
	float gust = 0.55 + 0.45 * sin(dot(root.xz, dir) * 0.045 - t * 0.9) + 0.25 * sin(dot(root.xz, dir) * 0.13 - t * 1.7 + seed * 6.0);
	float bend = high * high * 0.0009 * (gust + 0.35 * sin(t * (1.1 + seed * 0.4) + seed * 40.0));
	float p = t * (1.7 + phase * 0.9) + phase * 37.0 + seed * 20.0;
	vec3 s = vec3(sin(p), 0.6 * sin(p * 1.31 + 1.0), cos(p * 0.83)) * flex * 0.13 * (0.4 + gust);
	return (vec3(dir.x, 0.0, dir.y) * (bend + flex * 0.10 * gust) + s) * wind.y;
}
