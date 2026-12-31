shader_type spatial;
// Всё непрозрачное в городке: слой атласа × оттенок вершины, швы панелей, потёки, грязь снизу, мох, свет подъездных ламп (запечён в вершинах).
// COLOR — оттенок и слой; UV — метры; CUSTOM0 — место в панели и её размер; CUSTOM1 — потёки, затенение, номер, свет ламп (build/kit.py).
global uniform float wetness;
global uniform float mood_night;

uniform sampler2DArray color_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray bump_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_map : filter_linear_mipmap_anisotropic, repeat_enable; // R — потёки, G — пятна, B — мелочь, A — крупные разводы
uniform float ground = 8.75;
uniform vec3 lamp : source_color = vec3(1.0, 0.76, 0.50);

const float SCALE[12] = {2.4, 1.2, 2.4, 2.0, 1.15, 1.25, 1.6, 1.8, 1.2, 3.0, 1.0, 1.0}; // м на плитку
const float BUMP[12] = {0.8, 1.0, 1.0, 0.7, 0.9, 1.0, 1.1, 0.7, 0.8, 0.6, 0.0, 0.8};

varying flat float slot;
varying flat float seed;
varying vec3 tint;
varying vec4 panel;
varying vec3 baked; // потёки, затенение, свет
varying vec3 at;

void vertex() {
	slot = floor(COLOR.a * 255.0 + 0.5);
	tint = COLOR.rgb;
	panel = CUSTOM0;
	baked = CUSTOM1.rga;
	seed = CUSTOM1.b;
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	int k = int(slot + 0.5);
	bool sheet = k >= 10; // вывески и мозаика: готовая картинка
	vec2 uv = vec2(UV.x, -UV.y) / SCALE[k];
	if (!sheet) {
		uv += vec2(seed * 7.3, seed * 3.7);
	}
	vec4 c = texture(color_map, vec3(uv, slot));
	vec4 b = texture(bump_map, vec3(uv, slot));
	vec3 color = c.rgb * tint * (sheet ? 0.8 : 4.0);
	if (k == 5) { // кирпич выгорел и закоптился
		color = mix(vec3(dot(color, vec3(0.3, 0.55, 0.15))), color, 0.5) * 0.9;
	}
	vec3 n = normalize(INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float up = n.y;
	float h = at.y - ground;
	float side = 1.0 - smoothstep(0.3, 0.7, abs(up));

	// Грязь: координаты вдоль стены в мире, чтобы не повторялась
	vec2 wall = vec2(dot(at.xz, vec2(n.z, -n.x)), at.y);
	vec2 p = mix(at.xz, wall, side);
	float streak = texture(dirt_map, vec2(p.x * 0.23, -p.y * 0.031 + seed * 0.3)).r;
	vec4 blot = texture(dirt_map, p * 0.085 + 0.3);
	float fine = texture(dirt_map, p * 0.6).b;
	color *= mix(0.80, 1.16, blot.g) * mix(0.92, 1.06, seed);
	float run = smoothstep(0.42, 0.86, baked.r * 0.62 + streak * 0.55 - 0.10 + (fine - 0.5) * 0.16);
	color = mix(color, color * vec3(0.40, 0.385, 0.35), run * mix(0.55, 0.9, side));
	// Брызги с земли, мох внизу и на всём плоском
	float splash = (1.0 - smoothstep(0.05, 1.25, h + (blot.g - 0.5) * 1.1 + (fine - 0.5) * 0.3)) * side;
	color = mix(color, vec3(0.060, 0.050, 0.040) * mix(0.7, 1.3, fine), splash * (sheet ? 0.3 : 0.62));
	float moss = smoothstep(0.50, 0.74, blot.a * 0.55 + fine * 0.45 + 0.20 * (1.0 - smoothstep(0.0, 0.8, h)) + 0.10 * smoothstep(0.5, 0.9, up) - 0.13 * side);
	color = mix(color, vec3(0.040, 0.047, 0.022) * mix(0.6, 1.4, c.a), moss * (sheet ? 0.2 : 0.7));

	// Швы: тёмная мастика неровной полосой, кромки панелей скошены
	vec2 tilt = (b.rg * 2.0 - 1.0) * BUMP[k];
	if (panel.z > 0.0) {
		vec2 q = min(panel.xy, panel.zw - panel.xy);
		vec2 px = fwidth(panel.xy);
		float w = 0.016 + 0.030 * smoothstep(0.45, 0.8, blot.b * 0.5 + streak * 0.5) + (fine - 0.5) * 0.012;
		vec2 line = (1.0 - smoothstep(vec2(w) - px, vec2(w) + px, q)) * min(vec2(1.0), w / px * 1.5);
		float seam = max(line.x, line.y);
		color = mix(color, vec3(0.052, 0.050, 0.047), seam * mix(0.55, 0.9, streak));
		// Битум поверх шва: чёрная полоса кистью, местами
		float brush = smoothstep(0.38, 0.55, fract(seed * 7.77 + floor(at.y / 2.8) * 0.37) * 0.6 + blot.b * 0.4);
		vec2 smear = 1.0 - smoothstep(vec2(0.045), vec2(0.085) + (fine - 0.3) * 0.05, q + (streak - 0.5) * 0.03);
		color = mix(color, vec3(0.030, 0.029, 0.028) * mix(0.8, 1.5, fine), max(smear.x, smear.y) * brush * 0.85 * step(2.0, panel.z));
		vec2 near = (1.0 - smoothstep(0.0, 0.07, q)) * (1.0 - smoothstep(0.01, 0.04, px));
		tilt += sign(panel.xy - panel.zw * 0.5) * near * 0.35;
		// У самого шва панель грязнее
		color *= 1.0 - 0.22 * max(1.0 - smoothstep(0.0, 0.30, q.x), 1.0 - smoothstep(0.0, 0.35, panel.w - panel.y)) * streak;
	}
	if (panel.z > 2.0 && !sheet) { // ржавые потёки от закладных: у краёв панели, сверху вниз
		float fall = panel.w - panel.y;
		float side_x = min(abs(panel.x - 0.16), abs(panel.z - 0.16 - panel.x));
		float pick = panel.x < panel.z * 0.5 ? fract(seed * 17.31) : fract(seed * 41.77);
		float width = 0.045 + 0.05 * smoothstep(0.0, 0.5, fall) + (streak - 0.5) * 0.10;
		float rusty = step(0.52, pick) * (1.0 - smoothstep(width * 0.3, width, side_x)) * exp(-fall / mix(0.35, 1.3, pick)) * smoothstep(0.25, 0.6, streak + 0.25 * fine);
		color = mix(color, vec3(0.105, 0.052, 0.026) * mix(0.7, 1.3, fine), clamp(rusty * 1.1, 0.0, 0.8));
	}
	float wet = wetness * mix(0.35, 1.0, smoothstep(0.35, 0.75, blot.a + 0.35 * up * step(0.5, up)));
	color *= 1.0 - 0.24 * wet;

	ALBEDO = color * mix(0.72, 1.0, baked.g);
	ROUGHNESS = clamp(b.b * mix(1.0, 0.86, wet), 0.62, 1.0);
	SPECULAR = 0.22;
	AO = baked.g * mix(0.6, 1.0, b.a);
	AO_LIGHT_AFFECT = 0.35;
	NORMAL = normalize(NORMAL + TANGENT * tilt.x * 0.8 + BINORMAL * tilt.y * 0.8);
	EMISSION = color * lamp * (baked.b * baked.b * 4.0) * smoothstep(0.10, 0.35, mood_night) * mix(1.35, 0.75, mood_night) * max(0.35 + 0.65 * b.a, 0.0);
}
