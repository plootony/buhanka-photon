shader_type spatial;
render_mode world_vertex_coords, cull_disabled, shadows_disabled;
#include "res://trees/tree.gdshaderinc"
// Дальние деревья: картинка, повёрнутая к камере. Лист: ряд — порода, столбец — с какой стороны смотрим.
uniform sampler2D color_map : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bump_map : filter_linear_mipmap, repeat_disable; // rg — нормаль в осях картинки, b — затенение
uniform float side[16]; // сторона картинки, м
const vec2 CELLS = vec2(8.0, 16.0);

varying flat float turn; // сторона дерева, дробная
varying flat float row;
varying flat vec3 across;
varying flat vec3 toward;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 to = MAIN_CAM_INV_VIEW_MATRIX[3].xyz - root;
	float far = length(to.xz);
	toward = vec3(to.x, 0.0, to.z) / max(far, 0.01);
	across = vec3(toward.z, 0.0, -toward.x);
	// Зеркало дороги моделей не рисует (Mirror.DETAIL): в нём картинки с любого расстояния
	shown = (CAMERA_VISIBLE_LAYERS & 8u) == 0u ? 1.0 : stage(far);
	row = floor(INSTANCE_CUSTOM.a * 32.0 + 0.5);
	tone = hue(row < 9.5, INSTANCE_CUSTOM.r) * INSTANCE_CUSTOM.b;
	float a = atan(dot(toward, MODEL_MATRIX[0].xyz), dot(toward, MODEL_MATRIX[2].xyz));
	turn = (a / TAU + 1.0) * CELLS.x;
	float size = side[int(row)];
	vec2 at = vec2((UV.x - 0.5) * size, (1.0 - UV.y) * size - 0.4);
	VERTEX = shown <= 0.0 ? root : root + across * at.x * length(MODEL_MATRIX[0].xyz) + MODEL_MATRIX[1].xyz * at.y;
	NORMAL = toward;
}

void fragment() {
	// Отражения машины (shine.gd, камера без слоя машины) снимают грань раз в пять кадров: новый узор там мельтешил бы в стёклах
	float d = dots(FRAGCOORD.xy, (CAMERA_VISIBLE_LAYERS & 4u) != 0u ? TIME : 0.0);
	if (hidden(d)) discard;
	float col = mod(floor(turn) + step(fract(d + 0.61), smoothstep(0.35, 0.65, fract(turn))), CELLS.x);
	vec2 uv = (vec2(col, row) + clamp(UV, 0.006, 0.994)) / CELLS;
	vec2 gx = dFdx(UV) / CELLS, gy = dFdy(UV) / CELLS;
	vec4 c = textureGrad(color_map, uv, gx * 0.8, gy * 0.8);
	// Просвечивающая крона: доля закрытого набирается точками
	if (clamp((c.a - 0.08) / 0.72, 0.0, 1.0) <= fract(d + 0.29)) discard;
	vec3 b = textureGrad(bump_map, uv, gx, gy).rgb;
	vec2 s = b.rg * 2.0 - 1.0;
	vec3 n = across * s.x + vec3(0.0, s.y, 0.0) + toward * sqrt(max(1.0 - dot(s, s), 0.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 color = calm(row < 9.5, c.rgb * tone * (row < 9.5 ? 1.8 : 1.45));
	ALBEDO = color * mix(1.0, 0.82, wetness);
	ROUGHNESS = 0.85;
	SPECULAR = 0.05;
	AO = b.b;
	AO_LIGHT_AFFECT = 0.55;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp((ndl + 0.3) / 1.3, 0.0, 1.0);
	float through = clamp(0.45 - 0.55 * ndl, 0.0, 1.0) * (0.2 + 0.9 * pow(max(dot(-LIGHT, VIEW), 0.0), 5.0));
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR / PI * (wrap + through * vec3(0.5, 0.4, 0.25));
}
