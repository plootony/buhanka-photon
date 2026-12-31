shader_type spatial;
// Пластик и кожа салона: карты модели, свет неба из окон, пыль на полке, потёртости обода.
render_mode cull_disabled;
#include "res://vehicle/window_light.gdshaderinc"
#include "res://vehicle/noise.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_texture : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tone : source_color = vec3(1.0);
uniform float rough = 1.0;  // множитель карты; у кожи карты нет
uniform float metal = 0.0;
uniform float dust = 0.0;
global uniform float mood_night;
global uniform float mood_day;
instance uniform float wear = 0.0; // 1 — обод руля

varying vec3 pos;
varying vec3 face;

void vertex() {
	pos = VERTEX;
	face = NORMAL;
}

void fragment() {
	vec3 orm = texture(orm_texture, UV).rgb;
	vec3 base = texture(albedo_texture, UV).rgb * COLOR.rgb * tone;
	float r = orm.g * rough;
	vec3 n = normalize(face) * (FRONT_FACING ? 1.0 : -1.0);
	if (dust > 0.0) { // лежит на полках и ступеньках, стёрта пятнами
		float lie = smoothstep(0.45, 0.9, n.y) * dust;
		float patch_ = 0.35 + 0.65 * smoothstep(0.25, 0.7, noise(pos.xz * 11.0) * 0.65 + noise(pos.xz * 47.0) * 0.35);
		float specks = step(0.93, hash(floor(pos.xz * 900.0))) * 0.5;
		lie *= patch_ * (0.70 + specks);
		base = mix(base, vec3(0.105, 0.098, 0.088), lie);
		r = mix(r, 0.95, lie);
	}
	if (wear > 0.0) { // где держат руками: кожа залоснилась, на гребне вытерлась до основы
		vec3 q = pos - vec3(0.0, 0.005, 0.0075);
		float on_rim = smoothstep(0.165, 0.185, length(q));
		float grip = on_rim * smoothstep(0.55, 0.85, abs(q.x) / 0.2) * smoothstep(-0.10, 0.03, q.y);
		float spot = noise(vec2(atan(q.x, q.y) * 60.0, q.z * 500.0)) * 0.45 + noise(q.xy * 620.0 - q.z * 470.0) * 0.55;
		base *= 1.0 - 0.30 * grip;
		base = mix(base, vec3(0.085, 0.074, 0.064), (0.10 * on_rim + 0.45 * grip) * smoothstep(0.50, 0.85, spot));
		r = mix(r, 0.42, grip * 0.7);
	}
	ALBEDO = base;
	METALLIC = orm.b * metal;
	ROUGHNESS = r;
	SPECULAR = 0.4;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	if (wear < 0.5) {
		EMISSION = base * window_light(pos, n, mood_night, mood_day);
	}
}
