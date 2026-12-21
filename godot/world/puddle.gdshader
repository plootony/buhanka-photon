shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
// Вода в колеях: прозрачность растёт с глубиной, поэтому край лужи мягкий.
uniform sampler2D field : filter_linear, repeat_disable;

void fragment() {
	float depth = NODE_POSITION_WORLD.y - texture(field, UV).r;
	ALBEDO = vec3(0.055, 0.040, 0.026);
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
	ALPHA = smoothstep(0.0, 0.10, depth) * 0.85;
}
