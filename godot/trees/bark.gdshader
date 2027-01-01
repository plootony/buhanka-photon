shader_type spatial;
render_mode world_vertex_coords, cull_disabled;
#include "res://trees/tree.gdshaderinc"
// Кора. Вершина: COLOR — фаза, гибкость, затенение; UV2 — слой, радиус ветки в метрах.
uniform sampler2DArray color_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable; // a — шероховатость
uniform sampler2DArray bump_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float pixel = 0.0011; // сколько метров закрывает точка экрана на расстоянии 1 м
uniform int bake = 0;

varying flat float layer;
varying float ao;
varying float radius;
varying float high;
varying float thin; // ветка тоньше точки экрана просвечивает, иначе вдали крона вся в чёрных прутьях

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float far = distance(root.xz, MAIN_CAM_INV_VIEW_MATRIX[3].xz);
	shown = stage(far);
	layer = UV2.x;
	ao = COLOR.b;
	radius = UV2.y;
	high = VERTEX.y - root.y;
	thin = 1.0;
	tone = vec3(mix(0.85, 1.12, fract(INSTANCE_CUSTOM.g * 7.3)));
	if (bake > 0) { tone = vec3(1.0); shown = 1.0; }
	if (shown <= 0.0 || shown >= 2.0) VERTEX = root;
	else if (bake == 0) {
		// Ветка тоньше точки экрана рассыпается и мерцает: рисуем её не уже точки
		float need = 0.7 * pixel * distance(VERTEX, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
		VERTEX += NORMAL * max(need - radius, 0.0);
		thin = mix(0.35, 1.0, min(radius / need, 1.0));
		VERTEX += blow(VERTEX, root, COLOR.g, COLOR.r, INSTANCE_CUSTOM.g, TIME);
	}
}

void fragment() {
	float d = dots(FRAGCOORD.xy, GRAIN);
	if (!IN_SHADOW_PASS && bake == 0 && (hidden(d) || fract(d + 0.37) > thin)) discard;
	vec4 c = texture(color_map, vec3(UV, layer));
	vec4 b = texture(bump_map, vec3(UV, layer));
	vec3 n = bumped(NORMAL, b.rg, 1.1, VERTEX, UV);
	vec3 col = c.rgb;
	if (layer < 0.5) { // берёза: тонкие ветки бурые, низ ствола тёмный и в трещинах
		col = mix(vec3(0.030, 0.021, 0.018), col, smoothstep(0.045, 0.075, radius)) * 1.25;
		col *= mix(0.42, 1.0, smoothstep(0.1, 1.6, high + 0.7 * c.r));
	} else if (layer > 2.5) { // сосна: верх рыжий
		col = mix(col, col * vec3(2.3, 1.3, 0.78), smoothstep(5.0, 9.0, high) * smoothstep(0.012, 0.035, radius));
	}
	col = mix(col, col * vec3(0.62, 0.72, 0.5), smoothstep(0.9, 0.0, high) * 0.7); // мох у корней
	ALBEDO = col * tone * mix(1.0, 0.72, wetness);
	NORMAL = n;
	ROUGHNESS = max(c.a, 0.85); // сырость видна по темноте, не по блеску
	SPECULAR = 0.1;
	AO = ao;
	AO_LIGHT_AFFECT = 0.4;
	if (bake == 1) { ALBEDO = vec3(0.0); EMISSION = col; }
	if (bake == 2) { ALBEDO = vec3(0.0); EMISSION = vec3(n.xy * 0.5 + 0.5, ao); }
	if (bake == 3) { ALBEDO = vec3(0.0); EMISSION = vec3(0.0); }
}
