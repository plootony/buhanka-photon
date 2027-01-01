shader_type spatial;
render_mode world_vertex_coords, cull_disabled, shadows_disabled;
#include "res://trees/tree.gdshaderinc"
// Дальние деревья: картинка, повёрнутая к камере. Лист: ряд — порода, столбец — с какой стороны смотрим.
uniform sampler2D color_map : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bump_map : filter_linear_mipmap, repeat_disable; // rg — нормаль в осях картинки, b — затенение, a — кора 0, листва 0,4..1 по тону ветки
uniform vec2 size[16]; // сторона картинки и вылет кроны, м
const vec2 CELLS = vec2(16.0, 16.0);
const float OWN = 0.75; // своей тени у картинки нет: солнцу убавлено столько, сколько у модели съедает её крона

varying flat float turn; // сторона дерева, дробная
varying flat float row;
varying flat vec3 tree; // тон, фаза, яркость
varying flat vec3 across;
varying flat vec3 toward;
varying vec3 thin; // сколько света лист пропускает, цвет как в leaf.gdshaderinc

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 to = MAIN_CAM_INV_VIEW_MATRIX[3].xyz - root;
	float far = length(to.xz);
	toward = vec3(to.x, 0.0, to.z) / max(far, 0.01);
	across = vec3(toward.z, 0.0, -toward.x);
	// Зеркало дороги моделей не рисует (Mirror.DETAIL): в нём картинки с любого расстояния
	shown = (CAMERA_VISIBLE_LAYERS & 8u) == 0u ? 1.0 : stage(far);
	row = floor(INSTANCE_CUSTOM.a * 32.0 + 0.5);
	tree = INSTANCE_CUSTOM.rgb;
	float a = atan(dot(toward, MODEL_MATRIX[0].xyz), dot(toward, MODEL_MATRIX[2].xyz));
	turn = (a / TAU + 1.0) * CELLS.x;
	float side = size[int(row)].x;
	UV.x = 0.5 + (UV.x - 0.5) * min(2.0 * size[int(row)].y / side + 0.03, 1.0); // ель узкая: пустые бока не рисуем
	vec2 at = vec2((UV.x - 0.5) * side, (1.0 - UV.y) * side - 0.4);
	VERTEX = shown <= 0.0 ? root : root + across * at.x * length(MODEL_MATRIX[0].xyz) + MODEL_MATRIX[1].xyz * at.y;
	NORMAL = toward;
}

void fragment() {
	float d = dots(FRAGCOORD.xy, GRAIN);
	if (hidden(d)) discard;
	float col = mod(floor(turn) + step(fract(d + 0.61), smoothstep(0.35, 0.65, fract(turn))), CELLS.x);
	vec2 uv = (vec2(col, row) + clamp(UV, 0.006, 0.994)) / CELLS;
	vec2 gx = dFdx(UV) / CELLS, gy = dFdy(UV) / CELLS;
	vec4 c = textureGrad(color_map, uv, gx * 0.8, gy * 0.8);
	// Просвечивающая крона: доля закрытого набирается точками
	if (clamp((c.a - 0.08) / 0.72, 0.0, 1.0) <= fract(d + 0.29)) discard;
	vec4 b = textureGrad(bump_map, uv, gx, gy);
	vec2 s = b.rg * 2.0 - 1.0;
	vec3 n = across * s.x + vec3(0.0, s.y, 0.0) + toward * sqrt(max(1.0 - dot(s, s), 0.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	bool broad = row < 9.5;
	vec3 leaf = calm(broad, c.rgb * hue(row, tree.r, clamp((b.a - 0.4) / 0.6, 0.0, 1.0)) * tree.b * (broad ? 1.75 : 1.5)) * mix(1.0, 0.82, wetness);
	// Ствол темнее, чем у модели: там он в тени своей кроны
	vec3 bark = c.rgb * 0.9 * mix(0.85, 1.12, fract(tree.g * 7.3)) * mix(1.0, 0.72, wetness);
	ALBEDO = mix(bark, leaf, smoothstep(0.08, 0.40, b.a));
	float grey = pow(dot(c.rgb, vec3(0.3333)), 0.45);
	thin = (broad ? min(grey * 1.25, 1.0) * vec3(1.9, 1.75, 0.9) : min(grey * 1.2, 0.35) * vec3(0.8, 0.76, 0.66)) * smoothstep(0.08, 0.40, b.a);
	ROUGHNESS = 0.92;
	SPECULAR = 0.06;
	AO = b.b;
	AO_LIGHT_AFFECT = 0.45;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp((ndl + 0.3) / 1.3, 0.0, 1.0);
	float through = clamp(0.45 - 0.55 * ndl, 0.0, 1.0) * (0.55 + 3.4 * pow(max(dot(-LIGHT, VIEW), 0.0), 5.0));
	vec3 lamp = LIGHT_IS_DIRECTIONAL ? vec3(OWN) : row < 9.5 ? vec3(0.72, 0.60, 0.66) : vec3(0.62, 0.48, 0.56);
	DIFFUSE_LIGHT += lamp * ATTENUATION * LIGHT_COLOR / PI * (wrap + through * thin);
}
