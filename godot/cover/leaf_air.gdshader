shader_type spatial;
render_mode cull_disabled;
// Лист в воздухе (частицы): кувыркается, в начале и конце жизни уменьшается.
global uniform float wetness;
uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;

void vertex() {
	float r = fract(float(INSTANCE_ID) * 0.618);
	float cell = floor(r * 13.99);
	UV = (UV + vec2(mod(cell, 4.0), floor(cell / 4.0))) / 4.0;
	float a = INSTANCE_CUSTOM.y * (18.0 + 14.0 * r) + r * 40.0;
	float b = INSTANCE_CUSTOM.y * (11.0 - 9.0 * r) + r * 70.0;
	vec3 v = VERTEX;
	v.y = v.x * v.x * 0.8 + v.z * v.z;
	v.yz = vec2(v.y * cos(a) - v.z * sin(a), v.y * sin(a) + v.z * cos(a));
	v.xz = vec2(v.x * cos(b) - v.z * sin(b), v.x * sin(b) + v.z * cos(b));
	NORMAL = vec3(0.0, cos(a), sin(a));
	VERTEX = v * mix(0.045, 0.085, r) * smoothstep(0.0, 0.05, INSTANCE_CUSTOM.y) * smoothstep(1.0, 0.85, INSTANCE_CUSTOM.y);
}

void fragment() {
	vec4 c = texture(leaves, UV);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALBEDO = c.rgb * vec3(0.5, 0.42, 0.36);
	ROUGHNESS = 0.7;
	BACKLIGHT = ALBEDO * 0.6;
}
