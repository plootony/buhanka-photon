shader_type spatial;
// Шкала и магнитола: цифры светятся тёплым зеленовато-жёлтым, циферблат чуть подсвечен изнутри.
render_mode cull_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform float light = 0.6;

void fragment() {
	vec4 t = texture(tex, UV);
	float dial = step(UV.x, 0.75) * step(UV.y, 0.59);
	vec3 ink = mix(t.rgb, vec3(1.0, 0.88, 0.52) * t.g, dial);
	ALBEDO = ink * COLOR.rgb;
	ROUGHNESS = 0.3;
	vec2 d = (UV - vec2(0.374, 0.30)) / vec2(0.30, 0.30);
	vec3 back = vec3(0.040, 0.037, 0.014) * exp(-dot(d, d) * 0.7) * dial;
	EMISSION = (ink * mix(0.35, 1.5, dial) + back) * light;
}
