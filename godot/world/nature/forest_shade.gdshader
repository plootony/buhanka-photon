shader_type spatial;
render_mode world_vertex_coords, cull_disabled, unshaded;
// Тень дерева (только ultra): невидимая картинка дерева, повёрнутая к солнцу. Два треугольника вместо семисот, поэтому тени видны
// далеко и нигде не меняют вид. Пачка та же, что у forest_far: INSTANCE_CUSTOM.g — столбец / 8, b — сторона картинки в метрах / 64.
uniform sampler2D far_map : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 cells = vec2(8.0, 4.0);
uniform float sink = 0.35;
uniform vec3 sun = vec3(0.0, 0.4, 1.0); // куда смотреть, чтобы увидеть солнце

varying flat vec2 cell;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 toward = normalize(vec3(sun.x, 0.0, sun.z));
	vec3 across = vec3(toward.z, 0.0, -toward.x);
	vec2 local = vec2(dot(toward, MODEL_MATRIX[0].xyz), dot(toward, MODEL_MATRIX[2].xyz));
	cell = vec2(floor(INSTANCE_CUSTOM.g * cells.x + 0.5), mod(floor((atan(local.x, local.y) / TAU + 1.0) * cells.y + 0.5), cells.y));
	float size = INSTANCE_CUSTOM.b * 64.0;
	VERTEX = root + (across * (UV.x - 0.5) * size * 0.5 + vec3(0.0, (1.0 - UV.y) * size - sink, 0.0)) * length(MODEL_MATRIX[1].xyz);
}

void fragment() {
	vec2 uv = (cell + clamp(UV, 0.004, 0.996)) / cells;
	if (textureGrad(far_map, uv, dFdx(UV) / cells, dFdy(UV) / cells).a < 0.4) discard;
}
