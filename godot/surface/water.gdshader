shader_type spatial;
// Озеро: непрозрачное, дно у берега посчитано по карте высот, поэтому урез мягкий без сортировки прозрачного.
#include "mirror.gdshaderinc"

global uniform vec3 wind;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform vec4 map_rect;
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D waves : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float dist = length(VERTEX);
	vec2 p = at.xz;
	vec2 px = vec2(textureSize(height_map, 0));
	float depth = -texture(height_map, ((p - map_rect.xy) / map_rect.zw * (px - 1.0) + 0.5) / px).r;

	// Рябь: два слоя по ветру; полосы штиля и ряби
	vec2 w = normalize(wind.xz + 0.001);
	mat2 turn = mat2(vec2(w.x, -w.y), vec2(w.y, w.x));
	vec2 q = turn * p;
	float t = TIME;
	vec2 a = texture(waves, q / 3.7 - vec2(t * 0.085, 0.0)).rg - 0.5;
	vec2 b = texture(waves, q / 11.0 - vec2(t * 0.045, t * 0.006)).rg - 0.5;
	vec2 slope = (a * 0.7 + b) * turn;
	float streak = texture(noise, vec2(q.x / 210.0, q.y / 900.0) + t * 0.0006).r * 0.6 + texture(noise, q / 330.0).b * 0.4;
	float ripple = mix(0.10, 0.9, smoothstep(0.35, 0.72, streak)) * mix(0.35, 1.0, wind.y) * smoothstep(-0.1, 0.9, depth);
	slope *= ripple * 0.17;
	vec3 n = normalize(vec3(-slope.x, 1.0, -slope.y));

	// Дно и толща
	vec3 mud = vec3(0.030, 0.022, 0.012);
	vec3 deep = vec3(0.008, 0.011, 0.013);
	ALBEDO = mix(mud, deep, 1.0 - exp(-max(depth, 0.0) * 2.2));
	float cover = smoothstep(-0.02, 0.16, depth);

	// Дальняя рябь мельче пикселя: вместо неё размыть отражение
	float far = smoothstep(25.0, 260.0, dist);
	ROUGHNESS = mix(0.55, mix(0.12, 0.26, far) + 0.08 * ripple, cover);
	SPECULAR = 0.35; // F0 = 0,02
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	vec3 eye = (INV_VIEW_MATRIX * vec4(-VIEW, 0.0)).xyz;
	vec3 ray = reflect(eye, n);
	ray.y = abs(ray.y);
	RADIANCE = mirror(at, ray, 160.0, (0.35 + 1.1 * far) * ripple + 0.2 * far);
	RADIANCE.rgb = mix(RADIANCE.rgb, dot(RADIANCE.rgb, vec3(0.25, 0.6, 0.15)) * vec3(0.90, 1.0, 1.10), 0.45 - 0.42 * max(mood_day - 1.0, 0.0)); // свинцовая муть глушит цвет заката; ясным днём (mood_day больше 1) озеро голубое
}

// Блик солнца уже есть в отражении; свой от лампы выжигал на воде столб
void light() {
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI;
}
