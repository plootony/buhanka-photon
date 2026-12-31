shader_type spatial;
// Значки на кнопках и контрольные лампы щитка.
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D ink : source_color, filter_linear_mipmap_anisotropic;
uniform float light = 1.0;

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * 0.15 * COLOR.rgb;
	EMISSION = texture(ink, UV).rgb * light;
	ALPHA = t.a;
	ROUGHNESS = 0.3;
}
