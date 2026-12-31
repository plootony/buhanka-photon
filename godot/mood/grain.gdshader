shader_type canvas_item;
// Лёгкое зерно поверх кадра.

uniform float amount = 0.022;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	vec2 p = floor(FRAGCOORD.xy) + floor(fract(TIME * 0.37) * 24.0 * 60.0) * vec2(17.0, 59.0);
	float n = hash(p) + hash(p + 71.7) - 1.0;
	COLOR = vec4(vec3(step(0.0, n)), abs(n) * amount);
}
