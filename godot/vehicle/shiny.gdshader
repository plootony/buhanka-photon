shader_type spatial;
// Хром, латунь и чёрный глянец снаружи: обычный материал, но отражает настоящий мир (reflect.gdshaderinc), а не одно небо.
render_mode cull_disabled;
#include "res://vehicle/reflect.gdshaderinc"

uniform vec4 color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform float metal = 0.85;
uniform float rough = 0.22;

void fragment() {
	ALBEDO = color.rgb;
	METALLIC = metal;
	ROUGHNESS = rough;
	if (car_shine.w > 0.0) {
		RADIANCE = shiny_radiance((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL), rough, 1.0);
	}
}
