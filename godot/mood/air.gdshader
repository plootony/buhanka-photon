shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// Листья и капли у камеры: белёсые, без резкого края. Морось — тонкие штрихи.

uniform bool rain = false;
uniform vec3 light = vec3(0.3);
varying float seed;
varying float far;

void vertex() {
	seed = fract(float(INSTANCE_ID) * 0.61803);
	// к камере; лист ещё и вертится
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), 1.0);
	vec3 v = VERTEX;
	if (rain) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0, 1, 0), INV_VIEW_MATRIX[2].xyz)), 0.0) * s.x, vec4(0.12, -1.0, 0.0, 0.0) * s.y, INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	} else {
		float a = TIME * (1.5 + 3.0 * seed) + seed * 40.0;
		v.x *= 0.35 + 0.65 * abs(cos(a * 1.3));
		v.xy = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * v.xy;
		v.xy *= s.xy;
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	}
	VERTEX = v;
	far = -(MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).z;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a;
	if (rain) {
		a = (1.0 - p.x * p.x) * (1.0 - abs(p.y)) * 0.16;
	} else {
		// полумесяц листа
		p.y += p.x * p.x * 0.5 - 0.15;
		a = smoothstep(1.0, 0.0, length(p * vec2(1.0, 1.7))) * 0.62;
	}
	a *= smoothstep(2.0, 6.5, far) * smoothstep(34.0, 16.0, far);
	ALBEDO = light * mix(vec3(1.0), vec3(0.85, 0.62, 0.42), rain ? 0.0 : step(0.55, seed) * 0.8);
	ALPHA = a;
}
