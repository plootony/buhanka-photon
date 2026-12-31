// Общее для травы, кустов, камыша и листьев: ветер и вихрь от машины.
global uniform vec3 wind;
global uniform float wetness;
global uniform vec4 car_at; // xyz — где машина, w — скорость, м/с
global uniform vec2 car_dir; // куда едет

uniform sampler2D noise : filter_linear_mipmap, repeat_enable; // та же, что у земли: пятна совпадают

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Насколько метров сносит верхушку высотой 1 м: порывы волнами, дрожь, вихрь за машиной
vec2 sway(vec2 p, float phase, float time) {
	vec2 dir = normalize(wind.xz + vec2(0.001, 0.0));
	float gust = textureLod(noise, (p - dir * time * 5.0) / 70.0, 0.0).r;
	float wave = sin(time * 1.7 + dot(p, dir) * 0.35 + phase * 6.0) * 0.5 + 0.5;
	vec2 s = dir * wind.y * (0.10 + 0.55 * gust * gust + 0.12 * wave);
	s += vec2(sin(time * 5.3 + phase * 40.0), cos(time * 4.1 + phase * 70.0)) * 0.05 * (0.3 + wind.y);
	vec2 r = p - car_at.xz;
	float along = dot(r, car_dir);
	float side = dot(r, vec2(-car_dir.y, car_dir.x));
	float push = smoothstep(4.0, -1.0, along) * exp(min(along + 1.0, 0.0) / 9.0) * exp(-max(abs(side) - 1.5, 0.0) / 2.6) * min(car_at.w / 16.0, 1.4);
	if (push > 0.01) {
		s += push * (car_dir * 0.45 * sin(time * 11.0 + phase * 9.0 + along) + vec2(-car_dir.y, car_dir.x) * sign(side) * 0.55);
	}
	return s;
}
