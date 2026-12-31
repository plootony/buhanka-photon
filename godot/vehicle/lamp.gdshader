shader_type spatial;
// Стекло фонаря. Левый и правый борт горят отдельно: сторона берётся по x машины, пара ламп одной поверхности — по высоте.
render_mode cull_back, depth_draw_opaque;

#include "res://vehicle/reflect.gdshaderinc"
uniform sampler2D tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bumps : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float bump = 1.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float rough = 0.06;
uniform vec3 glow : source_color = vec3(1.0);     // цвет нити сквозь стекло
uniform vec3 center = vec3(0.85, 0.9, -2.2);      // где лампа, x — левый борт
uniform float radius = 0.05;                      // насколько собран горячий центр
uniform float base = 0.35;                        // как светится остальное стекло
uniform float core = 4.0;                         // во сколько раз он ярче краёв
uniform float white = 0.10;                        // белёсая сердцевина у нити
uniform float split = -10.0;                      // выше этого y — levels.xy, ниже — levels.zw
uniform float dead = 1.0;                         // цвет стекла ниже split: незажжённый фонарь под бампером почти чёрный
uniform vec4 levels = vec4(0.0);                  // левый, правый; ниже split — левый, правый

varying vec3 pos;

void vertex() {
	pos = VERTEX;
}

void fragment() {
	vec4 t = texture(tex, UV) * tint;
	vec2 pair = pos.y > split ? levels.xy : levels.zw;
	float level = pos.x > 0.0 ? pair.x : pair.y;
	vec2 d = (vec2(abs(pos.x), pos.y) - center.xy) / radius;
	float hot = exp(-dot(d, d));
	float grain = 0.55 + 0.9 * dot(t.rgb, vec3(0.5, 0.4, 0.1)) / max(max(t.r, t.g), 0.05);
	ALBEDO = t.rgb * (pos.y > split ? 1.0 : dead);
	EMISSION = (glow * (base + core * hot) + vec3(1.0, 0.75, 0.6) * glow.r * core * white * pow(hot, 3.0)) * grain * level;
	ALPHA = clamp(t.a + 0.55 * level, 0.0, 1.0);
	ROUGHNESS = rough;
	NORMAL_MAP = texture(bumps, UV).xyz;
	NORMAL_MAP_DEPTH = bump;
	if (car_shine.w > 0.0) {
		float graze = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
		vec3 r = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		EMISSION += around_crisp((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, r, 0.5) * mix(0.15, 0.8, graze) * car_shine.w / max(ALPHA, 0.2);
	}
}
