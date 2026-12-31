// Общее у деревьев: смена подробности точками, ветер, свет сквозь листву.
// Пачка: INSTANCE_CUSTOM.r — тон листвы (рыжий..золотой), g — фаза, b — яркость, a — порода / 32 (у дальних картинок).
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

// Тон кроны: broad — листва, иначе хвоя; r — от рыжего к золотому
vec3 hue(bool broad, float r) {
	return broad ? mix(vec3(0.98, 0.83, 0.74), vec3(0.93, 1.06, 0.80), r) : mix(vec3(0.86, 0.95, 1.0), vec3(1.1, 1.04, 0.86), r);
}

// Без кислоты на прямом солнце
vec3 calm(bool broad, vec3 c) { return mix(vec3(dot(c, vec3(0.3, 0.6, 0.1))), c, broad ? 0.86 : 0.68); }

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
