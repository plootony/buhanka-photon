shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// Дальняя стая: тёмные силуэты, машут вразнобой.

void vertex() {
	float s = fract(float(INSTANCE_ID) * 0.618);
	VERTEX.y += abs(VERTEX.x) * (0.25 + 0.6 * sin(TIME * (6.0 + 3.0 * s) + s * 30.0));
}

void fragment() {
	ALBEDO = vec3(0.008);
}
