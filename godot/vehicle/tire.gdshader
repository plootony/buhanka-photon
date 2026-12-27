shader_type spatial;
render_mode cull_disabled;
// Покрышка повреждённого колеса: тот же рисунок, что у целой, плюс tire.gdshaderinc.
#include "res://vehicle/tire.gdshaderinc"
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough = 0.8;
uniform float shine = 0.5;
uniform bool full = false; // есть карта нормалей
varying float radius;

void vertex() {
	radius = length(VERTEX.yz);
	VERTEX = squash(VERTEX);
}

void fragment() {
	if (radius > cut) discard;
	ALBEDO = texture(albedo_map, UV).rgb;
	ROUGHNESS = rough;
	SPECULAR = shine;
	if (full) NORMAL_MAP = texture(normal_map, UV).rgb;
}
