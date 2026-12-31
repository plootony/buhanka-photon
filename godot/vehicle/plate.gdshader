shader_type spatial;
// Номер: краска с лёгкой грязью, ночью подсвечен лампой сверху.
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float light = 0.0;

void fragment() {
	vec3 c = texture(tex, UV).rgb;
	float grime = 0.82 + 0.18 * sin(UV.x * 23.0 + sin(UV.y * 9.0) * 2.0) * (UV.y - 0.2);
	ALBEDO = c * 0.8 * grime;
	ROUGHNESS = 0.42;
	SPECULAR = 0.4;
	vec2 d = (UV - vec2(0.5, -0.12)) * vec2(1.7, 0.9);
	EMISSION = c * c * vec3(1.0, 0.80, 0.52) * light * exp(-dot(d, d) * 1.6);
}
