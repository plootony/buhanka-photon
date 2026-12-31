shader_type spatial;
// Контрольная лампа щитка, рисунок считается: 0 — стрелка вправо, 1 — дальний свет.
render_mode unshaded;

uniform vec3 color : source_color = vec3(0.2, 1.0, 0.2);
uniform int kind = 0;
uniform float light = 1.4;

float bar(vec2 p, vec2 a, vec2 b) {
	vec2 w = fwidth(p) + 0.001;
	vec2 q = clamp((p - a) / w + 0.5, 0.0, 1.0) * clamp((b - p) / w + 0.5, 0.0, 1.0);
	return q.x * q.y;
}

void fragment() {
	vec2 p = vec2(UV.x, 1.0 - UV.y) * 2.0 - 1.0;
	float w = fwidth(p.x) + 0.001;
	float s;
	if (kind == 0) {
		s = max(bar(p, vec2(-0.85, -0.28), vec2(0.05, 0.28)), smoothstep(w, -w, max(abs(p.y) - (0.85 - p.x), -p.x)));
	} else {
		float lens = smoothstep(w, -w, max(length(p - vec2(0.05, 0.0)) - 0.62, 0.05 - p.x));
		s = lens;
		for (int k = 0; k < 4; k++) {
			float y = -0.48 + 0.32 * float(k);
			s = max(s, bar(p, vec2(-0.9, y - 0.07), vec2(-0.08, y + 0.07)));
		}
	}
	ALBEDO = color * light;
	ALPHA = s;
}
