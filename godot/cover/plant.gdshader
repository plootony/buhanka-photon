shader_type spatial;
render_mode cull_disabled, skip_vertex_transform, specular_disabled;
// Кусты, камыш, осока: настоящие ветки и листья. Дальше от камеры листьев меньше, а оставшиеся крупнее (номер листа — COLOR.a).
#include "common.gdshaderinc"

uniform vec3 leaf_a : source_color = vec3(0.45, 0.27, 0.12);
uniform vec3 leaf_b : source_color = vec3(0.30, 0.17, 0.09);
uniform vec3 plume : source_color = vec3(0.42, 0.33, 0.25);
uniform vec3 wood : source_color = vec3(0.16, 0.12, 0.10);
uniform float bend = 0.35; // насколько поддаётся ветру
uniform bool ranked = false; // камыш, осока: стебли пропадают целиком, а не съёживаются к точке крепления
uniform vec4 thin = vec4(1.0, 0.28, 0.075, 0.075); // какую долю листьев держат сетки (scatter.gd: STEPS)
uniform float least = 0.0; // считать, что куст не ближе (для тени берётся сетка попроще)

varying vec3 tone;
varying float shade;
varying float leaf;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	float d = max(distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, at), least);
	float h = hash(at.xz * 3.7);
	leaf = step(0.5, UV.x);
	// Доля листьев плавно падает к порогам 15, 50 и 110 м
	float part = mix(thin.x, thin.y, smoothstep(6.0, 14.5, d));
	part = mix(part, thin.z, smoothstep(26.0, 49.0, d));
	part = mix(part, thin.w, smoothstep(75.0, 109.0, d));
	float size = leaf > 0.5 ? smoothstep(-0.02, 0.02, part - COLOR.a + 0.02) / sqrt(max(part, 0.05)) : 1.0;
	vec3 local = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * mix(max(1.0, d / 28.0), size, leaf);
	if (ranked) {
		local = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * max(1.0, d / 16.0);
	}
	vec3 p = (MODEL_MATRIX * vec4(local, 1.0)).xyz;
	vec2 s = sway(at.xz + local.xz * 0.5, h + COLOR.g * leaf * 0.4, TIME) * bend * UV.y * UV.y;
	p.xz += s;
	p.y -= dot(s, s) * 0.5;
	VERTEX = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * NORMAL, 0.0)).xyz);
	shade = COLOR.r;
	vec3 c = mix(leaf_b, leaf_a, clamp(COLOR.g * 0.7 + h * 0.6 - 0.15, 0.0, 1.0)) * mix(0.6, 1.3, fract(COLOR.g * 7.0));
	c = mix(c, plume, step(1.5, UV.x));
	tone = mix(wood, c, leaf) * mix(0.8, 1.15, hash(at.zx));
}

void fragment() {
	ALBEDO = tone * mix(0.45, 1.0, shade);
	AO = mix(0.45, 1.0, shade);
	ROUGHNESS = 1.0;
	if (leaf < 0.5 && !FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}

void light() {
	float n = dot(NORMAL, LIGHT);
	float body = mix(max(n, 0.0), clamp(n * 0.7 + 0.3, 0.0, 1.0), leaf);
	float through = leaf * pow(max(dot(VIEW, -LIGHT), 0.0), 4.0) * 1.6;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * (body + through) * mix(0.35, 1.0, shade);
}
