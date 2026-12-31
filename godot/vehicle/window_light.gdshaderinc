// Небо в окнах кабины: рассеянный свет лобового и боковых стёкол на панели, стойки и потолок.
// Считается от места и наклона поверхности, отдельных ламп не нужно. p, n — в осях кабины.
float window_part(vec3 p, vec3 n, vec3 at, vec3 facing, float area) {
	vec3 l = at - p;
	float d2 = dot(l, l) + 0.10;
	l *= inversesqrt(d2);
	return max(dot(n, l) + 0.12, 0.0) * max(dot(l, facing) + 0.15, 0.0) * area / d2;
}

vec3 window_light(vec3 p, vec3 n, float night, float day) {
	float e = window_part(p, n, vec3(0.0, 1.62, 1.72), vec3(0.0, 0.0, 1.0), 0.30);
	e += window_part(p, n, vec3(0.92, 1.58, 0.95), vec3(1.0, 0.0, 0.0), 0.13);
	e += window_part(p, n, vec3(-0.92, 1.58, 0.95), vec3(-1.0, 0.0, 0.0), 0.13);
	return mix(vec3(0.150, 0.160, 0.178), vec3(0.0150, 0.0165, 0.0205), night) * min(e, 1.6) * (1.0 + 1.6 * day + 1.6 * max(day - 1.0, 0.0)); // day от 1 до 2 — ясный день
}
