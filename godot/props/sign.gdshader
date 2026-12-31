shader_type spatial;
// Лицо дорожного знака: плёнка чуть возвращает свет фар, снизу грязь, по краям потёки.

uniform sampler2D color_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D wear_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float gain = 0.5;
uniform float narrow = 60.0;
global uniform float wetness;

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec3 w = texture(wear_map, local.xy * vec2(0.45, 0.3)).rgb;
	vec3 c = texture(color_map, UV, -0.5).rgb;
	c = mix(c, vec3(dot(c, vec3(0.33))), 0.12) * (0.86 + 0.28 * w.r); // выгорела
	c = mix(c, vec3(0.10, 0.075, 0.05), smoothstep(0.52, 0.95, w.b) * 0.55);
	ALBEDO = c;
	ROUGHNESS = mix(0.5, 0.3, wetness) + 0.2 * w.g;
	SPECULAR = 0.4;
}

void light() {
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	vec3 lamp = ATTENUATION * LIGHT_COLOR;
	if (!LIGHT_IS_DIRECTIONAL) { // дальний свет в упор не выжигает рисунок
		lamp *= min(1.0, 1.3 / max(max(lamp.r, max(lamp.g, lamp.b)), 0.001));
	}
	DIFFUSE_LIGHT += nl * lamp / PI;
	if (!LIGHT_IS_DIRECTIONAL && nl > 0.1) {
		SPECULAR_LIGHT += ALBEDO * pow(max(dot(LIGHT, VIEW), 0.0), narrow) * min(ATTENUATION * LIGHT_COLOR * gain, vec3(0.45)); // вблизи фары не выжигают знак
	}
}
