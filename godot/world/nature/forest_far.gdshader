shader_type spatial;
render_mode world_vertex_coords, cull_disabled, shadows_disabled;
#include "res://world/nature/forest_cover.gdshaderinc"
// Дальние деревья: плоская картинка, повёрнутая к камере. Столбец картинки — дерево, ряд — с какой стороны смотрим.
// Пачка: INSTANCE_CUSTOM.r — оттенок, g — столбец / 8, b — сторона картинки в метрах / 64.
uniform sampler2D far_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 cells = vec2(8.0, 4.0);
uniform float sink = 0.35;
uniform float gain = 1.6;
uniform float leaf_gain = 1.0; // хвоя на картинке темнее, чем у модели: подгоняем, чтобы смена не бросалась в глаза
uniform float top_gain = 1.55; // сверху видны освещённые макушки, а картинка снята сбоку
uniform vec3 eye;
uniform vec4 show = vec4(34.0, 40.0, 145.0, 160.0);
uniform vec2 stand; // где стоял игрок, когда набирали пачки моделей
uniform vec3 back = vec3(0.0, 0.0, -2.0); // куда смотрел (x, z) и косинус угла, за которым моделей нет: там картинка сразу
uniform float crown = 2.5;
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;

varying flat float shown;
varying flat float side; // сторона дерева, дробная: между двумя картинками переход точками
varying flat float column;
varying flat vec3 tint;
varying flat vec3 across;
varying flat vec3 toward;
varying flat float steep; // насколько смотрим сверху

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 to = eye - root;
	float far = length(to.xz);
	toward = vec3(to.x, 0.0, to.z) / max(far, 0.01);
	across = vec3(toward.z, 0.0, -toward.x);
	float come = clamp((far - show.x) / (show.y - show.x), 0.0, 1.0);
	vec2 off = root.xz - stand;
	float reach = length(off);
	if (reach > 9.0 && dot(off, back.xy) < reach * back.z - crown) come = 1.0;
	float gone = clamp((far - show.z) / (show.w - show.z), 0.0, 1.0);
	shown = gone > 0.0 ? 1.0 + gone : come;
	column = floor(INSTANCE_CUSTOM.g * cells.x + 0.5);
	tint = mix(vec3(0.80, 0.82, 0.84), vec3(1.16, 1.12, 1.02), INSTANCE_CUSTOM.r);
	vec2 local = vec2(dot(toward, MODEL_MATRIX[0].xyz), dot(toward, MODEL_MATRIX[2].xyz));
	side = (atan(local.x, local.y) / TAU + 1.0) * cells.y;
	float size = INSTANCE_CUSTOM.b * 64.0;
	float grow = length(MODEL_MATRIX[1].xyz);
	steep = clamp((eye.y - root.y - size * grow * 0.6) / max(far, 1.0) * 1.6, 0.0, 1.0);
	VERTEX = come <= 0.0 || gone >= 1.0 ? root
			: root + (across * (UV.x - 0.5) * size * 0.5 + vec3(0.0, (1.0 - UV.y) * size - sink, 0.0)) * grow;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	float d = dots(FRAGCOORD.xy);
	// Середина промежутка между сторонами — узкий переход
	float row = mod(floor(side) + step(d, smoothstep(0.4, 0.6, fract(side))), cells.y);
	vec2 uv = (vec2(column, row) + clamp(UV, 0.004, 0.996)) / cells;
	vec4 c = textureGrad(far_map, uv, dFdx(UV) / cells, dFdy(UV) / cells);
	float cover = clamp((c.a - 0.3) / max(fwidth(c.a), 0.02) + 0.5, 0.0, 1.0);
	COVER(cover, shown > 1.0 ? clamp(4.0 - 2.0 * shown, 0.0, 1.0) : clamp(shown * 2.0, 0.0, 1.0))
	// Картинка снята вполсилы: у рыжей коры цвет ярче единицы
	// Хвоя зелёная или желтоватая; кора рыжая (красного больше) или белёсая (синего столько же)
	float needles = smoothstep(-0.2, 0.0, (c.g - c.r) / (c.g + 0.001)) * smoothstep(0.02, 0.2, (c.g - c.b) / (c.g + 0.001));
	c.rgb *= mix(1.0, leaf_gain * mix(1.0, top_gain, steep), needles);
	c.rgb *= 1.75 * tint * gain * (1.0 - 0.35 * wet);
	// Освещаем как округлую крону
	vec3 n = normalize(across * (UV.x - 0.5) * 2.2 + toward * 0.5 + vec3(0.0, 0.75, 0.0));
	float white = snow * smoothstep(0.35, 0.75, c.g / (c.r + c.b + 0.02) + 0.25);
	ALBEDO = mix(c.rgb, vec3(0.62, 0.65, 0.70), white * 0.7);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
