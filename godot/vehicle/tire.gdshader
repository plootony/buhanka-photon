shader_type spatial;
render_mode cull_disabled;
// Повреждённое колесо: те же текстуры, что у целого, плюс tire.gdshaderinc.
#include "res://vehicle/tire.gdshaderinc"
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic;
uniform bool full = false; // есть карты нормалей и блеска
varying float radius;

void vertex() {
	radius = length(VERTEX.yz);
	VERTEX = squash(VERTEX);
}

void fragment() {
	if (radius > cut) discard;
	ALBEDO = texture(albedo_map, UV).rgb;
	ROUGHNESS = 0.8;
	if (full) {
		vec3 orm = texture(orm_map, UV).rgb;
		ROUGHNESS = orm.g;
		METALLIC = orm.b;
		NORMAL_MAP = texture(normal_map, UV).rgb;
	}
}
