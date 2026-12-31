shader_type canvas_item;
// Размытие отражения, по вертикали сильнее: так рябь вытягивает картинку к камере.
uniform sampler2D image : filter_linear, repeat_disable;
uniform vec2 spread = vec2(0.004, 0.016); // сигма, доля кадра

vec3 clean(vec2 uv) {
	vec3 c = textureLod(image, clamp(uv, 0.001, 0.999), 0.0).rgb;
	return any(isnan(c)) ? vec3(0.0) : clamp(c, 0.0, 60.0);
}

void fragment() {
	vec4 sum = vec4(0.0);
	for (int j = -5; j <= 5; j++) {
		for (int i = -2; i <= 2; i++) {
			vec2 k = vec2(float(i) / 2.0, float(j) / 5.0) * 2.0;
			float w = exp(-dot(k, k) * 0.5);
			vec3 c = clean(UV + k * spread);
			sum += vec4(c, 1.0) * w;
		}
	}
	COLOR = vec4(sum.rgb / sum.a, 1.0);
}
