shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;
// Опавшие листья. carpet: место решает карта (плитки вокруг камеры); иначе лист лежит, где поставлен (на дороге).
#include "common.gdshaderinc"

uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool carpet = true;
uniform float reach = 34.0; // у ковра — carpet.gd: spread
// Карты нужны только ковру
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D mask_map : filter_linear, repeat_disable;
uniform vec4 map_rect;
uniform sampler2D town_mask : filter_linear, repeat_disable, hint_default_black; // B — в городке здесь ничего не растёт
uniform vec4 town_rect = vec4(1e6, 1e6, 1.0, 1.0);
uniform vec4 lot_rect; // стоянка: угол и размер, land.gd: LOT

varying vec3 tint;

vec2 map_uv(vec2 p) {
	vec2 px = vec2(textureSize(height_map, 0));
	return ((p - map_rect.xy) / map_rect.zw * (px - 1.0) + 0.5) / px;
}

float land(vec2 p) {
	return textureLod(height_map, map_uv(p), 0.0).r;
}

// 1 — растёт как обычно, 0 — двор, проезд, дом или стоянка
float yard(vec2 p) {
	float lot = smoothstep(0.0, 1.5, distance(p, clamp(p, lot_rect.xy, lot_rect.xy + lot_rect.zw)));
	if (lot < 1.0) {
		return lot;
	}
	vec2 uv = (p - town_rect.xy) / town_rect.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 1.0;
	}
	return 1.0 - smoothstep(0.25, 0.6, textureLod(town_mask, uv, 0.0).b);
}

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec4 r = INSTANCE_CUSTOM;
	float d = distance(eye.xz, at.xz);
	float show = 1.0 - smoothstep(reach * 0.55, reach, d + r.w * reach * 0.2);
	if (carpet) {
		vec4 m = textureLod(mask_map, map_uv(at.xz), 0.0);
		float road = m.g * 63.75;
		at.y = land(at.xz);
		float some = 0.06 + 0.94 * smoothstep(0.2, 0.6, m.r + (textureLod(noise, at.xz / 9.0, 0.0).g - 0.5) * 0.6);
		show *= step(r.x, some) * smoothstep(5.3, 5.9, road) * step(-0.05, at.y) * step(0.5, yard(at.xz));
	}
	// Клетка атласа, размер 4–9 см, изгиб
	float cell = floor(r.y * 13.99); // зелёных почти нет
	UV = (UV + vec2(mod(cell, 4.0), floor(cell / 4.0))) / 4.0;
	float size = mix(0.045, 0.095, r.z) * show * (1.0 + smoothstep(12.0, reach, d) * 0.8);
	vec3 v = VERTEX;
	float curl = mix(0.2, 1.3, fract(r.w * 13.0));
	v.y = curl * (v.x * v.x * 0.9 + v.z * v.z * 1.6) + (fract(r.w * 31.0) - 0.5) * 0.7 * v.z + 0.02;
	vec3 n = normalize(vec3(-1.8 * curl * v.x, 1.0, -3.2 * curl * v.z));
	mat3 b = mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz));
	if (carpet) { // на ребре между травинок
		float a = (fract(r.w * 57.0) - 0.5) * 1.6;
		v.yz = vec2(v.y * cos(a) - v.z * sin(a), v.y * sin(a) + v.z * cos(a));
		v.y += abs(sin(a)) * 0.22;
	}
	// Вихрь за машиной шевелит
	vec2 rel = at.xz - car_at.xz;
	float along = dot(rel, car_dir);
	float stir = smoothstep(3.0, -2.0, along) * exp(min(along, 0.0) / 6.0) * exp(-abs(dot(rel, vec2(-car_dir.y, car_dir.x))) / 3.0) * min(car_at.w / 14.0, 1.2);
	v.y += stir * (0.5 + 0.5 * sin(TIME * 19.0 + r.w * 60.0)) * (v.x + 0.5) * 0.8;
	VERTEX = show > 0.02 ? (VIEW_MATRIX * vec4(at + b * v * size, 1.0)).xyz : vec3(0.0, 0.0, 10.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(b * n, 0.0)).xyz);
	tint = mix(vec3(0.52, 0.42, 0.36), vec3(0.85, 0.68, 0.50), fract(r.w * 91.0));
}

void fragment() {
	vec4 c = texture(leaves, UV);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	float g = dot(c.rgb, vec3(0.3, 0.6, 0.1));
	ALBEDO = mix(vec3(g), c.rgb, 0.78) * tint * 0.75;
	ROUGHNESS = carpet ? 0.8 : mix(0.75, 0.42, wetness);
	SPECULAR = carpet ? 0.15 : 0.4;
	BACKLIGHT = ALBEDO * 0.35;
}
