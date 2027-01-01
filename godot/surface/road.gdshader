shader_type spatial;
// Дорога. UV — метры: поперёк от оси (плюс — вправо) и вдоль. Асфальт, заплатки, колеи, разметка, грязь, лужи, листья; к краю — обочина.
#include "land.gdshaderinc"
#include "mirror.gdshaderinc"

uniform sampler2D asphalt_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patch_c : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patch_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 pools; // порог лужи: вдали от озера, у озера
uniform mat4 to_car; // мир → оси машины
uniform float tail = 0.0; // горят задние фонари

varying vec3 at;
varying vec3 right;
varying vec3 up;
varying vec2 wet; // для light(): сырость с лужей, доля блеска

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	right = TANGENT;
	up = NORMAL;
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Полоса шириной 2w вокруг нуля, сглаженная по размеру пикселя
float band(float x, float w, float px) {
	return (1.0 - smoothstep(w - px, w + px, abs(x))) * min(1.0, w / px * 3.0);
}

// Опавшие листья: не больше одного на клетку. A — есть ли лист
vec4 leaves(vec2 uv, float amount, float px) {
	vec2 cell = floor(uv / 0.17);
	float r = hash(cell);
	if (r > amount) {
		return vec4(0.0);
	}
	float turn = 6.283 * hash(cell + 7.1);
	float size = mix(0.020, 0.042, hash(cell + 3.3));
	vec2 q = uv - (cell + 0.5 + (vec2(hash(cell + 1.7), hash(cell + 2.9)) - 0.5) * 0.5) * 0.17;
	q = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * q / size;
	float half_width = 0.58 * (1.0 - q.x * q.x) * (1.0 - 0.35 * q.x);
	float d = max(abs(q.y) - half_width, abs(q.x) - 1.0);
	float a = 1.0 - smoothstep(-px / size, px / size, d);
	vec3 c = mix(vec3(0.20, 0.085, 0.022), vec3(0.34, 0.20, 0.035), hash(cell + 5.5));
	c = mix(c, vec3(0.09, 0.045, 0.022), step(0.55, hash(cell + 9.2)));
	c *= 0.75 + 0.5 * smoothstep(0.0, 0.5, abs(q.y)); // прожилка
	return vec4(c, a);
}

// Камешки: наклон XY, яркость, есть ли камень
vec4 stones(vec2 uv, float amount) {
	vec2 cell = floor(uv / 0.13);
	float r = hash(cell + 21.0);
	if (r > amount) {
		return vec4(0.0);
	}
	vec2 q = (fract(uv / 0.13) - 0.5 - (vec2(hash(cell + 31.0), hash(cell + 41.0)) - 0.5) * 0.4) / mix(0.12, 0.30, hash(cell + 51.0));
	q.x *= mix(0.7, 1.4, hash(cell + 61.0));
	float d = dot(q, q);
	return vec4(q * 0.9, mix(0.4, 1.3, hash(cell + 71.0)), 1.0 - smoothstep(0.75, 1.0, d));
}

void fragment() {
	float dist = length(VERTEX);
	vec2 uv = UV;
	float u = uv.x, s = uv.y;
	vec2 fw = fwidth(uv);
	vec3 n0 = normalize(up), r0 = normalize(right);
	vec3 f0 = cross(n0, r0);
	vec4 big = texture(noise, vec2(u / 47.0 + 0.3, s / 117.0));
	vec4 mid = texture(noise, vec2(u / 12.0, s / 29.0));
	// Для воды шум без мелочи: край лужи плавный
	float smooth_lod = max(4.3, log2(max(fw.x / 12.0, fw.y / 29.0) * 1024.0) - 1.0);
	float basin = textureLod(noise, vec2(u / 12.0, s / 29.0), smooth_lod).r;
	vec4 small = texture(noise, vec2(u, s) / 3.1);
	float ragged = mid.b * 0.55 + small.g * 0.45;
	float pass = smoothstep(1925.0, 1965.0, s) * (1.0 - smoothstep(2085.0, 2130.0, s)); // перевал: асфальт под грязью

	// --- асфальт
	float away = smoothstep(14.0, 60.0, dist);
	vec4 a = texture(asphalt_c, uv / 3.0);
	vec3 an = texture(asphalt_n, uv / 3.0).rgb;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	vec2 uv2 = vec2(-u, s) / 4.3 + 0.37;
	float other = smoothstep(0.35, 0.65, mid.g);
	a = mix(a, texture(asphalt_c, uv2), other);
	vec3 an2 = texture(asphalt_n, uv2).rgb;
	an2.x = 1.0 - an2.x;
	an = mix(an, an2, other);
#endif
	float grey = dot(a.rgb, vec3(0.33));
	vec3 color = mix(vec3(grey), a.rgb, 0.5) * 0.66 * mix(0.66, 1.34, big.g * 0.4 + mid.b * 0.6);
	color *= mix(0.55, 1.45, smoothstep(0.15, 0.85, a.a)); // зерно: щебень светлее битума
	float rough = mix(0.72, 0.95, an.b);
	vec2 bump = (an.rg * 2.0 - 1.0) * 0.9;

	// Колеи: укатаны, глаже и темнее
	float lane = abs(abs(u) - 1.75);
	float rut = exp(-pow((lane - 0.78) / 0.32, 2.0));
	color *= 1.0 - 0.16 * rut;
	rough -= 0.10 * rut;

	// Заплатки: прямоугольные, со швом
	vec2 cell = vec2(u < 0.0 ? 0.0 : 1.0, floor(s / 23.0));
	if (hash(cell + 11.0) < 0.42) {
		vec2 half_size = vec2(mix(0.5, 1.5, hash(cell + 1.0)), mix(0.8, 5.0, hash(cell + 2.0)));
		vec2 mid_at = vec2((cell.x - 0.5) * 2.0 * 1.75, (cell.y + 0.5) * 23.0 + (hash(cell + 3.0) - 0.5) * 10.0);
		vec2 q = abs(uv - mid_at) - half_size + (small.b - 0.5) * 0.07;
		float d = max(q.x, q.y);
		float inside = 1.0 - smoothstep(-fw.x - 0.01, fw.x + 0.01, d);
		vec4 pc = texture(patch_c, uv / 1.9);
		vec3 pn = texture(patch_n, uv / 1.9).rgb;
		color = mix(color, vec3(dot(pc.rgb, vec3(0.33))) * mix(0.75, 1.25, hash(cell + 4.0)) * vec3(1.0, 0.98, 0.97), inside);
		bump = mix(bump, (pn.rg * 2.0 - 1.0) * 0.6, inside);
		rough = mix(rough, 0.82, inside);
		float seam = band(d, 0.022, fw.x + fw.y * 0.3);
		color *= 1.0 - 0.65 * seam;
	}

	// Длинные трещины: линии уровня шума
	float vein = abs(texture(noise, vec2(u / 9.0 + 0.11, s / 31.0)).b - 0.5);
	float crack = 1.0 - smoothstep(0.0, 0.006 + fwidth(vein) * 1.2, vein);
	crack *= smoothstep(0.45, 0.7, mid.r) * (1.0 - 0.8 * away);
	color *= 1.0 - 0.75 * crack;
	bump *= 1.0 - 0.5 * crack;

	// --- разметка: стёрта по зерну и пятнами
	float wear = smoothstep(0.30, 0.58, a.a * 0.5 + ragged * 0.5 - 0.15 * rut);
	float gone = mix(0.12, 0.85, smoothstep(0.15, 0.50, big.b * 0.5 + mid.a * 0.5));
	float axis = band(u + 0.012 * sin(s * 0.7), 0.055, fw.x) * (1.0 - smoothstep(2.95, 3.0 + fw.y, mod(s, 8.0))) * smoothstep(0.0, 0.05 + fw.y, mod(s, 8.0));
	float side = band(abs(u) - 3.0, 0.075, fw.x);
	float paint = max(axis, side) * wear * gone * (1.0 - pass);

	// --- вода: где низко, долго стоит. Уклон и гребень оси её сгоняют. Те же числа — в pools.gd
	float slope = abs(f0.y);
	float low = basin * 0.62 + big.b * 0.38 + 0.05 * rut + 0.01 * (small.b - 0.5) - 0.05 * exp(-u * u * 4.0) + 0.05 * smoothstep(2.0, 3.3, abs(u));
	float lake = smoothstep(880.0, 1000.0, s) * (1.0 - smoothstep(1520.0, 1650.0, s)); // у озера мокро, дальше от воды — сыро, лужи редкие
	float need = mix(mix(pools.x, pools.y, lake), 1.0, smoothstep(0.025, 0.08, slope)) + 0.10 * pass + (1.0 - wetness) * 0.6;
	float deep = low + 0.03 * (0.5 - a.a) - need; // край лужи рвётся по зерну: камешки торчат
	float pool = smoothstep(0.0, 0.022, deep) * (1.0 - smoothstep(60.0, 110.0, dist));
	// Сырость — только темнота: широкие пятна вдоль дороги и кайма у луж
	float sheen = textureLod(noise, vec2(u / 19.0 + 0.6, s / 83.0), 4.5).r * 0.6 + basin * 0.25 + ragged * 0.15;
	float damp = wetness * max(smoothstep(0.36, 0.62, sheen + 0.12 * lake) * (1.0 - 0.6 * pass), smoothstep(-0.10, 0.0, deep));

	// --- грязь к краю и на перевале, обочина
	float bite = texture(noise, uv / 6.0).b; // выкрошенная кромка
	float edge = abs(u) + (ragged - 0.5) * 0.5 + (bite - 0.5) * 0.5;
	float dirt = smoothstep(3.32, 3.60, edge);
	float lip = smoothstep(3.22, 3.36, edge) * (1.0 - smoothstep(3.36, 3.6, edge)) * (1.0 - pass); // тень под изломом
	dirt = max(dirt, smoothstep(0.42, 0.85, ragged) * (0.25 * smoothstep(1.0, 2.6, abs(u)) + 0.4 * smoothstep(2.6, 3.4, abs(u))));
	dirt = max(dirt, pass);
	vec3 normal = normalize(n0 + r0 * bump.x - f0 * bump.y);
	float matte = 0.0;
	if (dirt > 0.01) {
		float own = smoothstep(3.9, 5.0, abs(u) + (ragged - 0.5) * 1.8); // дальше — обычная земля
		Soil g = soil(at.xz, dist, 1.0 - own);
		dirt = clamp(dirt * 1.25 - a.a * 0.25 * (1.0 - step(0.99, dirt)), 0.0, 1.0);
		// Утоптанная земля с песком: почти ровная и матовая, пятна тона, редкие камешки. На перевале — серо-бурый накат
		float loose = (1.0 - smoothstep(4.4, 5.6, abs(u) + (ragged - 0.5) * 1.5));
		float heap = texture(noise, uv / 5.0).b;
		vec4 grit = stones(uv, 0.05 * loose * (1.0 - away));
		g.color *= mix(1.0, mix(0.74, 1.14, heap * 0.35 + small.g * 0.3 + mid.b * 0.35), loose);
		g.color *= 1.0 - 0.45 * smoothstep(4.4, 5.8, abs(u)); // откос смотрит на солнце и светился каймой
		float track = pass * (1.0 - smoothstep(2.7, 4.4, abs(u) + (ragged - 0.5)));
		g.color = mix(g.color, vec3(0.046, 0.039, 0.033) * mix(0.7, 1.25, mid.b * 0.5 + small.g * 0.5), 0.75 * track) * (1.0 - 0.22 * track * rut);
		g.color = mix(g.color, vec3(0.085, 0.075, 0.065) * grit.z, grit.w);
		vec3 level = normalize(cross(r0, f0));
		g.normal = normalize(mix(g.normal, level, 0.65 * loose) + (r0 * grit.x + f0 * grit.y) * 0.35 * grit.w);
		g.rough = mix(g.rough, 0.97, loose);
		matte = dirt;
		color = mix(color, g.color, dirt);
		rough = mix(rough, g.rough, dirt);
		normal = normalize(mix(normal, g.normal, dirt));
		damp *= 1.0 - dirt * mix(0.6, 1.0, own);
		pool *= 1.0 - smoothstep(3.6 - 0.8 * pass, 4.6 - 0.9 * pass, abs(u));
		pool = max(pool, g.pool * own);
	}

	color *= 1.0 - 0.4 * lip;
	paint *= 1.0 - 0.75 * dirt;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY // на простом свету полотно темнее, а разметка с ним сливалась
	color *= 1.0 + 0.6 * pass;
	color = mix(color, vec3(1.0, 0.98, 0.92), min(paint * 1.6, 1.0));
#else
	color = mix(color, vec3(0.46, 0.45, 0.42) * mix(0.75, 1.0, small.g), paint * 0.9);
#endif
	rough = mix(rough, 0.6, paint);

#if CURRENT_RENDERER != RENDERER_COMPATIBILITY // листья на дороге — подробность ultra
	if (dist < 45.0) {
		float heap = smoothstep(0.30, 0.85, mid.a * 0.5 + big.g * 0.5) * (0.004 + 0.10 * smoothstep(2.8, 4.0, abs(u))) * (1.0 - 0.7 * pass) * (1.0 - smoothstep(4.8, 5.8, abs(u)));
		vec4 leaf = leaves(uv, heap * (1.0 - smoothstep(25.0, 45.0, dist)), fw.x + fw.y * 0.25);
		color = mix(color, leaf.rgb, leaf.a);
		rough = mix(rough, 0.6, leaf.a);
		pool *= 1.0 - 0.8 * leaf.a;
	}
#endif

	// Сырой асфальт темнее и чуть глаже сухого, но не блестит: рассеянный слабый отсвет неба вскользь
	color *= mix(1.0, 0.58, damp);
	rough = mix(rough, mix(0.88, 0.62, damp), 1.0 - matte);
	normal = normalize(mix(normal, n0, 0.25 * damp));
	float wood = texture(mask_map, map_uv(at.xz)).r; // деревья закрывают небо
	float gloss = mix(0.13, 0.21, damp) * (1.0 - 0.6 * matte) * (1.0 - 0.45 * wood);

	vec3 eye = (INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz;
	// Под машиной и вплотную к ней света с неба нет
	vec3 c = (to_car * vec4(at, 1.0)).xyz;
	vec2 out_car = abs(c.xz) - vec2(0.80, 1.95);
	float open = smoothstep(-0.25, 0.75, length(max(out_car, 0.0)) + min(max(out_car.x, out_car.y), 0.0));
	open = max(open, smoothstep(1.0, 2.5, abs(c.y)));

	// Лужа: тёмное дно и честное зеркало по Френелю (вода, F0 = 0,02). Блики ламп и солнца уже есть в зеркале, своих не надо
	EMISSION = vec3(0.0);
	if (pool > 0.003) {
		vec3 level = normalize(mix(normal, n0, 0.985));
		float fresnel = water_fresnel(dot(-eye, level));
		vec3 ray = reflect(eye, level);
		vec4 seen = mirror(at, ray, 30.0, 0.0);
		EMISSION = seen.rgb * seen.a * fresnel * pool;
		color *= mix(1.0, 0.5 * (1.0 - fresnel), pool);
		normal = normalize(mix(normal, level, pool));
		rough = mix(rough, 0.08, pool * (1.0 - seen.a));
		gloss = mix(gloss, 0.35 * sqrt((1.0 - seen.a) * open_sky(at.xz, ray)), pool); // зеркало выключено — отражается одно небо
	}

	wet = vec2(max(damp, pool), 0.16 * gloss * gloss * (1.0 - pool));
	ALBEDO = color;
	ROUGHNESS = rough;
	SPECULAR = gloss;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	// Серый отсвет неба под красным давал розовый: в пятне фонарей его почти нет, остаётся чистый тёмно-красный
	float glow = tail * exp(-pow(c.x / 2.0, 2.0) - pow((c.z + 3.6) / 2.3, 2.0)) * (1.0 - smoothstep(1.0, 2.5, abs(c.y)));
	AO = mix(0.15, 1.0, open) * (1.0 - 0.9 * glow);
}

// Свет обычный (Ламберт и GGX), но красный от стопов сухая дорога почти глотает: отсвет виден там, где сыро
void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float red = smoothstep(0.75, 0.95, 1.0 - LIGHT_COLOR.g / max(LIGHT_COLOR.r, 0.0001));
	vec3 c = LIGHT_COLOR * ATTENUATION * nl * mix(1.0, mix(0.6, 1.5, wet.x), red);
	c.gb *= 1.0 - red;
	DIFFUSE_LIGHT += c / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float a2 = pow(ROUGHNESS, 4.0);
	float nh = clamp(dot(NORMAL, h), 0.0, 1.0), lh = clamp(dot(LIGHT, h), 0.0, 1.0);
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float f = wet.y + (min(50.0 * wet.y, 1.0) - wet.y) * pow(1.0 - lh, 5.0);
	SPECULAR_LIGHT += c * f * SPECULAR_AMOUNT * a2 / (PI * d * d) * 0.25 / max(lh * lh * (ROUGHNESS + 0.5), 0.02);
}
