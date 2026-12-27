shader_type spatial;
render_mode cull_disabled;
#include "res://world/nature/forest_cover.gdshaderinc"
// Все растения леса вблизи: деревья, кусты, пни, брёвна, камни. Один материал на всю природу.
// Вершина: COLOR.rgb — оттенок (корень из четверти линейного), COLOR.a — слой текстуры, у хвои UV2.x — гибкость, UV2.y — фаза + 1; у коры UV2.x — радиус ветки, м.
// Пачка: INSTANCE_CUSTOM.r — оттенок дерева, g — фаза ветра, b — высота, м / 32.
uniform sampler2DArray color_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray bump_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool bumpy = false; // рельеф только в ultra
uniform float gain = 1.6; // без теней и SSAO темнее нужного; в ultra меньше
uniform float leaf_gain = 1.0; // в ultra хвою глушат тени и SSAO: добавляем
uniform vec3 eye; // место камеры игрока: в тенях и отражениях CAMERA_POSITION_WORLD чужая
uniform vec4 show = vec4(-2.0, -1.0, 1e6, 1e6); // появиться между x и y, исчезнуть между z и w, м
uniform float pixel = 0.0015; // сколько метров закрывает точка экрана на расстоянии 1 м
uniform float spread = 0.0; // мелочь исчезает не вся на одной черте, а вразнобой на стольких метрах
uniform float wind = 0.35;
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;

varying flat float layer;
varying flat float shown; // 0..1 — появляется, 1..2 — исчезает
varying vec3 tint;
varying float up;
varying flat float leaf;
varying flat float cut; // граница хвои: вдали ниже, иначе крона вся в дырках и небо в них мигает
varying float fine; // доля точки, которую закрывает тонкая ветка

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float far = distance(root.xz, eye.xz) + INSTANCE_CUSTOM.g * spread;
	float come = clamp((far - show.x) / (show.y - show.x), 0.0, 1.0);
	float gone = clamp((far - show.z) / (show.w - show.z), 0.0, 1.0);
	shown = gone > 0.0 ? 1.0 + gone : come;
	layer = floor(COLOR.a * 255.0 + 0.5);
	tint = 4.0 * COLOR.rgb * COLOR.rgb * mix(vec3(0.80, 0.82, 0.84), vec3(1.16, 1.12, 1.02), INSTANCE_CUSTOM.r);
	if (come <= 0.0 || gone >= 1.0) {
		VERTEX = vec3(0.0); // весь треугольник в точку: закрашивать нечего
	} else {
		float high = VERTEX.y / max(INSTANCE_CUSTOM.b * 32.0, 1.0);
		float t = TIME + INSTANCE_CUSTOM.g * 40.0;
		float near = 1.0 - smoothstep(25.0, 60.0, far);
		vec2 sway = vec2(sin(t * 0.9), cos(t * 0.7)) + 0.4 * vec2(sin(t * 2.3), sin(t * 1.9));
		float bend = high * high * INSTANCE_CUSTOM.b * 32.0 * 0.012;
		float flap = UV2.y < 0.99 ? 0.0 : UV2.x * 0.05 * sin(TIME * 3.1 + UV2.y * 6.28 + INSTANCE_CUSTOM.g * 20.0);
		VERTEX.xz += (sway * bend + flap) * wind * near;
		// Ветки тоньше точки экрана рассыпаются и мерцают: рисуем их шириной в точку, но настолько прозрачнее
		fine = 1.0;
		if (UV2.y < 0.99) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			const float WIDE = 0.35; // прозрачности нет, поэтому утолщаем меньше
#else
			const float WIDE = 0.55;
#endif
			float need = WIDE * pixel * distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, eye) / length(MODEL_MATRIX[1].xyz);
			VERTEX += NORMAL * max(need - UV2.x, 0.0);
			fine = clamp(UV2.x / need, 0.2, 1.0);
		}
	}
	leaf = step(0.99, UV2.y);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	cut = mix(0.36, 0.2, smoothstep(4.0, 25.0, far));
#else
	cut = mix(0.43, 0.24, smoothstep(6.0, 35.0, far));
#endif
	up = (MODEL_NORMAL_MATRIX * NORMAL).y;
}

void fragment() {
	vec4 c = texture(color_map, vec3(UV, layer), 0.7 * leaf); // хвою берём чуть размытее, чтобы не мерцала
	// Край хвои шириной в точку экрана: в ultra его сглаживает TAA
	float cover = clamp((c.a - cut) / max(fwidth(c.a), 0.02) + 0.5, 0.0, 1.0);
	// Сначала полностью проявляется новая модель, потом тает старая: просветов между ними нет
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	const float THIN = 1.0; // тонкую ветку делаем не прозрачнее, а светлее: чёрная на небе мерцает
	c.rgb = mix(vec3(0.17), c.rgb, fine);
#else
	float THIN = fine;
#endif
	COVER(cover, THIN * (shown > 1.0 ? clamp(4.0 - 2.0 * shown, 0.0, 1.0) : clamp(shown * 2.0, 0.0, 1.0)))
	// Хвоя светится насквозь: обе стороны освещаем одинаково и наклоняем к небу, иначе крона пёстрая и чёрная снизу
	vec3 n = FRONT_FACING || leaf < 0.5 ? NORMAL : -NORMAL; // изнанку Godot уже перевернул, хвое возвращаем
	if (leaf > 0.5) n = normalize(n + (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz * 0.9);
	float rough = 0.9;
	if (bumpy) {
		vec3 b = texture(bump_map, vec3(UV, layer)).rgb;
		rough = b.b;
		vec2 slope = b.rg * 2.0 - 1.0;
		// Касательные из производных: в сетке их не храним
		vec3 px = dFdx(VERTEX), py = dFdy(VERTEX);
		vec2 ux = dFdx(UV), uy = dFdy(UV);
		vec3 t = cross(py, n) * ux.x + cross(n, px) * uy.x;
		vec3 s = cross(py, n) * ux.y + cross(n, px) * uy.y;
		float k = inversesqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
		n = normalize(n + (t * k * slope.x + s * k * slope.y) * 0.8);
	}
	c.rgb *= tint * gain * mix(1.0, leaf_gain, leaf);
	c.rgb *= 1.0 - 0.35 * wet;
	float white = snow * smoothstep(0.15, 0.6, up);
	ALBEDO = mix(c.rgb, vec3(0.62, 0.65, 0.70), white);
	NORMAL = n;
	ROUGHNESS = mix(rough, 0.45, wet * 0.7);
	SPECULAR = 0.15;
}
