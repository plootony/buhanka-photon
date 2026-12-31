// Шум и старый бетон: земля, трава, ступени и грязь полигона.

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p) + 32768) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	return float(n >> 8u) / 16777215.0;
}
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// Серый, в пятнах и трещинах. near — видна ли мелочь: 1 вблизи, 0 вдали.
vec3 old_concrete(vec2 p, float near) {
	vec3 c = mix(vec3(0.150, 0.145, 0.130), vec3(0.215, 0.208, 0.190), noise(p * 0.25));
	c *= mix(0.82, 1.05, smoothstep(0.2, 0.65, noise(p * 0.8 + 40.0)));
	c = mix(c, vec3(0.105, 0.088, 0.062), 0.55 * smoothstep(0.60, 0.80, noise(p * 0.45 + 17.0))); // нанесло земли
	// Трещина — линия уровня шума. Делим на его наклон, чтобы ширина была одна, и рвём, чтобы не замыкалась в кольца
	vec2 w = p * 0.55 + 0.10 * vec2(noise(p * 4.0), noise(p * 4.0 + 9.0));
	float n = noise(w), slope = length(vec2(noise(w + vec2(0.05, 0.0)) - n, noise(w + vec2(0.0, 0.05)) - n)) / 0.05;
	float crack = (1.0 - smoothstep(0.004, 0.012, abs(n - 0.5) / max(slope, 0.25))) * smoothstep(0.45, 0.6, noise(p * 0.6 + 70.0));
	return c * (1.0 - 0.55 * crack * near);
}
