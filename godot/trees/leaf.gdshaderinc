// Листва и хвоя карточками: общее тело leaf.gdshader (резкий край) и leaf_soft.gdshader (мягкий).
#include "res://trees/tree.gdshaderinc"
// Вершина: COLOR — фаза, гибкость, затенение внутри кроны; UV2.x — слой.
uniform sampler2DArray color_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray bump_map : filter_linear_mipmap_anisotropic, repeat_disable; // rg — нормаль, b — просвет
uniform int bake = 0; // съёмка дальних картинок: 1 — цвет, 2 — нормаль

varying flat float layer;
varying float ao;
varying vec3 thin;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	shown = stage(distance(root.xz, MAIN_CAM_INV_VIEW_MATRIX[3].xz));
	layer = UV2.x;
	ao = COLOR.b;
	bool broad = layer < 1.5;
	tone = broad ? mix(vec3(0.72, 0.62, 0.62), vec3(1.42, 1.50, 1.10), COLOR.a) : vec3(1.0); // ветка к ветке: бурые и жёлтые клочья
	if (bake > 0) shown = 1.0;
	else tone *= hue(broad, INSTANCE_CUSTOM.r) * INSTANCE_CUSTOM.b;
	if (shown <= 0.0 || shown >= 2.0) VERTEX = root;
	else if (bake == 0) VERTEX += blow(VERTEX, root, COLOR.g, COLOR.r, INSTANCE_CUSTOM.g, TIME);
}

void fragment() {
	vec4 c = texture(color_map, vec3(UV, layer));
	float d = dots(FRAGCOORD.xy, GRAIN);
	// Край режем чётко: доля закрытого сохранена в самих уменьшенных картинках (build/tex.py).
	// Карточка, повёрнутая ребром, выглядит щепкой: она тает от краёв к середине листа.
	vec3 flat_n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float side_on = IN_SHADOW_PASS || bake > 0 ? 1.0 : smoothstep(0.03, 0.26, abs(dot(flat_n, VIEW)));
	if (!IN_SHADOW_PASS && bake == 0 && hidden(d)) discard;
#ifdef SOFT
	float cover = smoothstep(mix(0.98, 0.22, side_on), mix(1.02, 0.74, side_on), c.a);
	if (cover < 0.02) discard;
	ALPHA = cover;
#else
	if (c.a < mix(1.01, 0.5, side_on)) discard;
#endif
	vec4 b = texture(bump_map, vec3(UV, layer));
	vec3 n = bumped(FRONT_FACING ? NORMAL : -NORMAL, b.rg, 0.75, VERTEX, UV); // нормаль смотрит из кроны наружу, изнанку не переворачивать
	vec3 col = calm(layer < 1.5, c.rgb * tone * (layer < 1.5 ? 1.9 : 1.5));
	ALBEDO = col * mix(1.0, 0.82, wetness);
	thin = vec3(b.b);
	NORMAL = n;
	ROUGHNESS = 0.92;
	SPECULAR = 0.06;
	AO = ao;
	AO_LIGHT_AFFECT = 0.45;
	if (bake == 1) { ALBEDO = vec3(0.0); EMISSION = c.rgb * tone; }
	if (bake == 2) { ALBEDO = vec3(0.0); EMISSION = vec3(n.xy * 0.5 + 0.5, ao); }
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp((ndl + 0.3) / 1.3, 0.0, 1.0);
	// Лист на просвет: против солнца крона светлеет, но не горит: свет слабый, лист бурый
	float through = clamp(0.45 - 0.55 * ndl, 0.0, 1.0) * (0.55 + 2.2 * pow(max(dot(-LIGHT, VIEW), 0.0), 5.0));
	// Карта теней считает крону сплошной, а солнце сквозь неё пробивается
	float lit = LIGHT_IS_DIRECTIONAL ? mix(ATTENUATION, 1.0, 0.30) : ATTENUATION;
	vec3 glow = layer < 0.5 ? vec3(2.0, 1.72, 1.2) : layer < 1.5 ? vec3(1.35, 1.15, 0.82) : vec3(0.8, 0.76, 0.66);
	vec3 lamp = LIGHT_IS_DIRECTIONAL ? vec3(1.0) : layer < 1.5 ? vec3(0.75) : vec3(0.62, 0.48, 0.56); // в фарах хвоя салатовой не бывает
	DIFFUSE_LIGHT += lamp * LIGHT_COLOR / PI * (wrap * ATTENUATION + lit * through * thin * glow);
}
