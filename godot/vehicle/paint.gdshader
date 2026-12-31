shader_type spatial;
// Краска кузова без износа: старая тёмно-вишнёвая эмаль (paint.gdshaderinc).
render_mode cull_disabled;
#include "res://vehicle/paint.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.325, 0.075, 0.125);
uniform float shine = 1.0;     // 0 — внутренние панели: без капель и грязи
instance uniform vec3 at : instance_index(0) = vec3(0.0);  // начало координат детали в осях машины, ставит PartLook

varying vec3 pos;
varying vec3 face;
varying float outer;

void vertex() {
	pos = VERTEX + at;
	face = NORMAL;
	outer = is_outer(pos, NORMAL);
}

void fragment() {
	float fine = length(fwidth(side_uv(pos, abs(face))));
	Enamel e = enamel(paint * COLOR.rgb, 0.0, pos, face, normalize(face) * (FRONT_FACING ? 1.0 : -1.0), outer, shine, length(VERTEX), fine);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(e.bump, 0.0)).xyz);
	enamel_shine(e, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL), dot(NORMAL, VIEW));
	ALBEDO = e.albedo;
	EMISSION = e.glow;
	SPECULAR = e.spec;
	ROUGHNESS = e.rough;
}
