shader_type spatial;
// Стёкла: слабая тонировка, капли и подсохшие разводы. Там, где ходят дворники, чище. Своего преломления нет: дорого и почти не видно.
render_mode cull_disabled, depth_draw_never, shadows_disabled, specular_disabled; // тени и блики ламп на стекле не видны, а стоят как второй экран

#include "res://vehicle/reflect.gdshaderinc"
#include "res://vehicle/noise.gdshaderinc"
uniform vec4 tint : source_color = vec4(0.09, 0.105, 0.105, 0.20);
global uniform float wetness;
global uniform float mood_day; // от 1 до 2 — ясный день: капли высохли
instance uniform vec3 at : instance_index(0) = vec3(0.0);

varying vec3 pos;
varying vec3 face;
varying flat float outside; // смотрим снаружи: стекло отражает небо

void vertex() {
	pos = VERTEX + at;
	face = NORMAL;
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz + at;
	outside = 1.0 - step(abs(eye.x), 0.95) * step(0.6, eye.y) * step(eye.y, 1.95) * step(abs(eye.z), 2.1);
}

vec3 drops(vec2 p, float share) {
	vec2 i = floor(p);
	vec2 c = 0.3 + 0.4 * vec2(hash(i), hash(i + 17.0));
	vec2 d = fract(p) - c;
	float r = 0.08 + 0.17 * hash(i + 5.0);
	return vec3(d / r, 1.0) * step(hash(i + 41.0), share) * smoothstep(r, r * 0.7, length(d));
}

void fragment() {
	bool front = pos.z > 1.35 && abs(pos.x) < 0.8;
	vec2 uv = abs(face.x) > abs(face.z) ? pos.zy : pos.xy;
	// Две дуги дворников
	vec2 w = vec2(abs(pos.x) - 0.48, pos.y - 1.35);
	float r = length(w);
	float wiped = front ? smoothstep(0.50, 0.485, r) * smoothstep(0.10, 0.13, r) : 0.0;
	vec3 d = (drops(uv * 85.0, mix(0.30, 0.05, wiped)) + drops(uv * 38.0 + 3.0, mix(0.22, 0.0, wiped))) * wetness * (1.0 - max(mood_day - 1.0, 0.0));
	d *= 1.0 - smoothstep(0.3, 0.9, length(fwidth(uv)) * 85.0);
	float smear = smoothstep(0.45, 0.9, noise(vec2(uv.x * 9.0, uv.y * 3.0)) * 0.7 + noise(uv * 31.0) * 0.3) * 0.05;
	float arc = wiped * smoothstep(0.55, 1.0, noise(vec2(r * 140.0, 0.5))) * 0.035 + smoothstep(0.012, 0.0, abs(r - 0.492)) * (front ? 0.07 : 0.0);
	// Капля — перевёрнутая линза: низ светлый от неба, верх тёмный
	float bead = clamp(d.z, 0.0, 1.0);
	ALBEDO = mix(tint.rgb, mix(vec3(0.02), vec3(0.75, 0.78, 0.82), smoothstep(0.5, -0.7, d.y)), bead);
	ALPHA = clamp(tint.a + smear + arc + bead * 0.42, 0.0, 1.0);
	float glance = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	float sky = outside * (0.30 + 0.5 * glance) * (1.0 - bead);
	ALBEDO = mix(ALBEDO, vec3(0.42), sky);
	METALLIC = sky;
	ALPHA = max(ALPHA, sky * 0.9);
	ROUGHNESS = mix(0.04, 0.12, bead);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(d.x, d.y, 0.0, 0.0)).xyz * 0.45);
	if (outside * car_shine.w > 0.0) { // вместо ровного неба — то, что вокруг; отражение ложится поверх видимого сквозь стекло
		float on = min(car_shine.w * 2.0, 1.0);
		float weight = min((0.26 + 0.74 * glance) * (0.4 + 0.6 * car_shine.w), 1.0) * (1.0 - 0.7 * bead);
		float cover = 1.0 - (1.0 - weight) * (1.0 - clamp(tint.a + smear + arc + bead * 0.42, 0.0, 1.0));
		vec3 r = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		vec3 seen = around_crisp((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, r, 0.0) * 1.25;
		EMISSION = seen * weight / cover * on;
		METALLIC *= 1.0 - on;
		ALBEDO = mix(ALBEDO, mix(tint.rgb, vec3(0.3), bead) * (1.0 - weight), on);
		ALPHA = mix(ALPHA, cover, on);
	}
}
