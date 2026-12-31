shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, skip_vertex_transform;
// Провод — лента, повёрнутая к глазу. Непрозрачный: пишет глубину, поэтому туман (mood/fog.glsl) берёт дальность самого провода, а не того,
// что за ним, и пролёт уходит в дымку вместе со столбами. Не тоньше точки экрана — линия не рвётся; край сглаживает TAA.
// NORMAL — направление провода, UV.x — край ленты ±1, UV.y — провис 0..1, UV2.x — сдвиг качания.

uniform float radius = 0.014;
uniform vec3 tint : source_color = vec3(0.045, 0.043, 0.05);
global uniform vec3 wind;

void vertex() {
	float gust = 0.6 + 0.4 * sin(TIME * 0.37 + UV2.x * 0.3);
	float swing = sin(TIME * 1.15 + UV2.x) * 0.10 + sin(TIME * 2.3 + UV2.x * 2.1) * 0.03 + 0.06;
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + vec3(wind.x, 0.0, wind.z) * swing * gust * wind.y * UV.y;
	vec3 eye = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	vec3 along = mat3(VIEW_MATRIX) * NORMAL;
	float px = 2.0 * max(-eye.z, 0.05) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y); // Точка экрана на этой дальности, м. Знак проекции зависит от видеосистемы
	VERTEX = eye + normalize(cross(along, eye)) * max(radius, px * 0.55) * UV.x;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	ALBEDO = tint;
}
