shader_type spatial;
// Ремень: UV.x — метры вдоль ремня, travel — сколько он уже пробежал.
uniform float travel = 0.0;
uniform float belt_length = 1.0441;

void fragment() {
	float at = fract((UV.x - travel) / belt_length) * belt_length;
	float tooth = step(0.5, fract(at / 0.02));
	float mark = step(at, 0.035);  // метка краской: по ней видно, что ремень бежит
	ALBEDO = mix(vec3(0.012 + 0.022 * tooth), vec3(0.45, 0.42, 0.30), mark);
	ROUGHNESS = 0.8;
}
