shader_type spatial;
// Зеркало в салоне. Настоящее отражение — ещё один проход всей сцены, поэтому задние окна салона нарисованы: тёмный проём и небо в двух стёклах.
render_mode unshaded;

global uniform float mood_night;
global uniform float mood_day;

float window(vec2 p, vec2 c, vec2 half_size) {
	vec2 d = abs(p - c) - half_size + 0.05;
	float q = length(max(d, 0.0)) - 0.05;
	return smoothstep(0.03, -0.03, q);
}

void fragment() {
	vec2 e = abs(UV - 0.5) * vec2(0.272, 0.062) - vec2(0.136, 0.031) + 0.024;
	if (length(max(e, 0.0)) > 0.024) discard;
	vec2 p = vec2((UV.x - 0.5) * 4.3, 0.5 - UV.y) + vec2(0.15, 0.0);
	float w = max(window(p, vec2(-0.50, 0.05), vec2(0.42, 0.24)), window(p, vec2(0.50, 0.05), vec2(0.42, 0.24)));
	vec3 sky = mix(vec3(0.105, 0.112, 0.122), vec3(0.0075, 0.0080, 0.0092), mood_night) * (1.0 + 1.8 * mood_day);
	sky *= mix(vec3(1.0), vec3(0.70, 1.0, 1.45), max(mood_day - 1.0, 0.0)); // ясный день (mood_day от 1 до 2): голубое
	vec3 ground = sky * 0.18;
	vec3 seen = mix(ground, sky, smoothstep(-0.03, 0.05, p.y));
	ALBEDO = mix(vec3(0.0015), seen * 0.45, w);
}
