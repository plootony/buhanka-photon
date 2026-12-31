shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
// Ореол фонаря в сыром воздухе; издали не меньше нескольких точек экрана, чтобы цепочка огней читалась.
uniform vec3 tint : source_color = vec3(1.0, 0.60, 0.29);
uniform float on = 0.0;
varying float fade;

void vertex() {
	vec3 c = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float size = max(0.9, -c.z * 0.011);
	VERTEX = c + vec3(VERTEX.xy * size, 0.0);
	fade = exp(-length(c) / 420.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float g = max(1.0 - d, 0.0);
	ALBEDO = tint * (pow(g, 3.0) * 0.16 + pow(g, 14.0) * 1.6) * on * fade;
}
