shader_type spatial;
render_mode cull_disabled;
// Дерево, бетон, оцинковка, краска. COLOR.r — ржавчина и грязь, COLOR.g — затенение (props/build/models.py).

uniform sampler2D color_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_map : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D wear_map : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D rust_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 stain : source_color = vec3(0.2, 0.12, 0.08);
uniform float stain_amount = 1.0;
uniform float wear = 0.0; // Насколько видны потёки и узор цинка
uniform float metal = 0.0;
uniform float rough = 1.0;
uniform float bump = 1.0;
uniform float porous = 1.0; // Темнеет ли намокнув
uniform float spread = 0.12; // Разброс яркости от штуки к штуке
global uniform float wetness;

varying flat vec2 seed;

void vertex() {
	seed = fract(MODEL_MATRIX[3].xz * vec2(0.137, 0.091));
}

void fragment() {
	vec2 uv = UV + seed;
	vec3 arm = texture(arm_map, uv).rgb;
	vec3 w = texture(wear_map, UV * vec2(1.6, 0.8) + seed).rgb;
	vec3 c = texture(color_map, uv).rgb * tint * (1.0 + (seed.x - 0.5) * 2.0 * spread);
	c *= mix(1.0, 0.45 + 1.1 * w.r, wear);
	float r = clamp(arm.g * rough * mix(1.0, 0.55 + 0.9 * w.g, wear), 0.0, 1.0);
	vec3 grain = texture(rust_map, UV * 1.7 + seed).rgb;
	// Мягкий налёт с крапинами, а не облезшая краска
	float s = smoothstep(-0.35, 0.55, COLOR.r * stain_amount - 1.0 + w.b * 0.75 + texture(wear_map, UV * 6.3 + seed.yx).b * 0.5);
	c = mix(c, stain * (0.35 + 2.6 * dot(grain, vec3(0.33))), s * 0.85);
	r = mix(r, 0.9, s);
	float wet = wetness * (1.0 - s * 0.3);
	ALBEDO = c * mix(1.0, 0.68, wet * porous) * mix(1.0, COLOR.g, 0.6);
	METALLIC = metal * (1.0 - s);
	ROUGHNESS = mix(r, r * 0.62, wet);
	NORMAL_MAP = texture(normal_map, uv).rgb;
	NORMAL_MAP_DEPTH = bump;
	AO = arm.r * COLOR.g;
	AO_LIGHT_AFFECT = 0.4;
}
