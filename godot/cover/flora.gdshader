shader_type spatial;
render_mode cull_disabled, skip_vertex_transform, specular_disabled;
// Цветы, травы куртинами, папоротник, лопух, крапива (flora.gd, build/build_flora.gd).
// Вдали орган не тоньше пикселя, зато цвет его сходит в тон травы: цветок становится точкой и тает, а не мигает.
#include "common.gdshaderinc"

uniform float share = 1.0; // во сколько раз ближе всё пропадает (ручка «Трава и листья»)

varying vec3 tone;
varying float glow;
varying float head;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float d = distance(eye, at);
	float h = hash(at.xz * 5.3);
	float who = hash(at.xz * 3.1 + UV2.x * 7.7); // свой у каждого стебля
	float reach = INSTANCE_CUSTOM.w * share;
	float left = 1.0 - smoothstep(reach * 0.75, reach, d); // к своему пределу растение съёживается
	// У каждого куста не все стебли и все разной высоты
	float keep = step(UV2.x * 0.045, who) * left;
	vec3 mid = CUSTOM0.xyz * vec3(1.0, mix(0.78, 1.14, fract(who * 17.0)) * mix(0.55, 1.0, left), 1.0);
	float size = length(MODEL_MATRIX[1].xyz);
	float pixel = d / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y); // полпикселя на таком расстоянии, м
	head = step(0.5, UV.x) * step(UV.x, 1.5);
	float band = step(1.5, UV.x);
	float wide = max(1.0, pixel * mix(0.9, 2.2, head) / (CUSTOM0.w * size));
	vec3 root = (MODEL_MATRIX * vec4(mid, 1.0)).xyz;
	vec3 off = band > 0.5 ? normalize(cross(vec3(0.02, 1.0, 0.01), eye - root)) * UV2.y * CUSTOM0.w * size : mat3(MODEL_MATRIX) * (VERTEX - CUSTOM0.xyz);
	vec3 p = root + off * wide * sqrt(left);
	float t = max(root.y - at.y, 0.0);
	vec2 s = sway(at.xz, h + who * 0.3, TIME) * t * (0.30 + 0.75 * t);
	s *= inversesqrt(1.0 + dot(s, s) * 1.5 / max(t * t, 0.01));
	p.xz += s;
	p.y -= dot(s, s) * 0.5 / max(t, 0.05);
	VERTEX = keep > 0.0 ? (VIEW_MATRIX * vec4(p, 1.0)).xyz : vec3(0.0, 0.0, 10.0); // лишнее — за спиной, одной точкой

	vec3 n = mat3(MODEL_MATRIX) * NORMAL;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n) + vec3(0.0, 0.25, 0.0), 0.0)).xyz);
	vec3 c = COLOR.rgb * COLOR.rgb * mix(0.85, 1.12, h);
	float cover = pow(1.0 / wide, mix(0.55, 0.6, head)) * mix(1.0, 0.3, smoothstep(35.0, 95.0, d)); // иначе яркие головки торчат вдали на тумане
	tone = mix(vec3(0.072, 0.090, 0.034), c, cover);
	glow = UV.y * cover;
}

void fragment() {
	ALBEDO = tone;
	ROUGHNESS = 1.0;
}

void light() {
	float n = dot(NORMAL, LIGHT);
	float body = clamp(n * 0.62 + 0.38, 0.0, 1.0);
	float through = glow * pow(max(dot(VIEW, -LIGHT), 0.0), 4.0) * 1.1;
	float lamp = LIGHT_IS_DIRECTIONAL ? 1.0 : mix(0.7, 0.5, head); // белые головки в фарах не вспыхивают
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * (body + through) * lamp * 0.8;
}
