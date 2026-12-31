shader_type spatial;
render_mode unshaded, cull_disabled;
// Стекло натриевого фонаря.
uniform vec3 tint : source_color = vec3(1.0, 0.62, 0.30);
uniform float on = 0.0;

void fragment() {
	ALBEDO = mix(vec3(0.05), tint * 9.0, on);
}
