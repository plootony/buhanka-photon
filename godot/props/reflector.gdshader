shader_type spatial;
render_mode cull_disabled;
// Световозвращатель: свет фар уходит туда, откуда пришёл, — вспыхивает, если глаз рядом с фарой.

uniform vec3 tint : source_color = vec3(0.8, 0.09, 0.02);
uniform float gain = 5.0;
uniform float narrow = 160.0;
uniform float own = 0.012; // Чуть видна и без фар

void fragment() {
	// Соты уголковых отражателей видны только вблизи
	vec2 g = fract(UV * vec2(5.0, 5.0) + vec2(0.5 * step(1.0, mod(UV.y * 5.0, 2.0)), 0.0)) - 0.5;
	float cell = mix(1.0, 0.72 + 0.4 * smoothstep(0.5, 0.2, length(g)), clamp(1.0 - fwidth(UV.x) * 4.0, 0.0, 1.0));
	ALBEDO = tint * cell;
	ROUGHNESS = 0.22;
	EMISSION = tint * own * cell;
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	DIFFUSE_LIGHT += max(nl, 0.0) * ATTENUATION * LIGHT_COLOR / PI;
	if (!LIGHT_IS_DIRECTIONAL && nl > 0.1) {
		float back = pow(max(dot(LIGHT, VIEW), 0.0), narrow);
		SPECULAR_LIGHT += ALBEDO * back * ATTENUATION * min(LIGHT_COLOR, vec3(4.0)) * gain;
	}
}
