shader_type spatial;
// Ореол вокруг лампы: добавляет свет поверх картинки, сбоку сходит на нет.
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.03, 0.03);
uniform float power = 0.1;

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float soft = max(1.0 - r, 0.0);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = color * power * (soft * soft * 0.35 + 0.65 * pow(soft, 6.0) * 4.0) * facing * facing;
}
