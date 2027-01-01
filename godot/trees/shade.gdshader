shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
// Тень кроны: одна дальняя картинка, повёрнутая к лампе, вместо сотен карточек. Стволы и ветви бросают тень сами.
uniform sampler2D leaf_map : filter_linear_mipmap, repeat_disable; // листва дальних картинок без коры
uniform vec2 size[16]; // сторона картинки и вылет кроны, м
const vec2 CELLS = vec2(16.0, 16.0);

varying flat vec2 cell;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 to = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : INV_VIEW_MATRIX[3].xyz - root;
	vec3 lamp = normalize(to);
	to = normalize(vec3(to.x, 0.0, to.z));
	int row = int(INSTANCE_CUSTOM.a * 32.0 + 0.5);
	float a = atan(dot(to, MODEL_MATRIX[0].xyz), dot(to, MODEL_MATRIX[2].xyz));
	cell = vec2(mod(round((a / TAU + 1.0) * CELLS.x), CELLS.x), float(row));
	vec2 at = vec2(UV.x - 0.5, 1.0 - UV.y) * size[row].x - vec2(0.0, 0.4);
	VERTEX = root + vec3(to.z, 0.0, -to.x) * at.x * length(MODEL_MATRIX[0].xyz) + MODEL_MATRIX[1].xyz * at.y;
	// Выгнута к лампе, как сама крона: тень на земле от этого та же, а в кроне темнеет то, что в глубине.
	// Ель узкая и сквозная, у неё темнеет только дальний бок
	float off = min(length(vec2(at.x / size[row].y, UV.y * 2.0 - 1.0)), 1.0);
	VERTEX += lamp * size[row].y * (row > 9 && row < 14 ? -0.2 * UV.y : 0.45 - 0.9 * off * off);
}

void fragment() {
	vec2 uv = (cell + clamp(UV, 0.006, 0.994)) / CELLS;
	if (texture(leaf_map, uv).r < 0.5) discard;
}
