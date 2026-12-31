shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
// Ореолы ламп одной пачкой: INSTANCE_CUSTOM.r — размер, g — 1 у подъездов. Издали не меньше пары точек экрана.
global uniform float mood_night;
uniform vec3 street : source_color = vec3(1.0, 0.72, 0.45);
uniform vec3 porch : source_color = vec3(1.0, 0.68, 0.38);
varying float fade;
varying vec3 tint;

void vertex() {
	vec3 c = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	c += normalize(-c) * 0.3;
	float size = max(INSTANCE_CUSTOM.r * 0.9, -c.z * mix(0.009, 0.004, INSTANCE_CUSTOM.g));
	VERTEX = c + vec3(VERTEX.xy * size, 0.0);
	fade = exp(-length(c) / 1100.0) * smoothstep(0.10, 0.35, mood_night) * mix(1.0, 0.6, INSTANCE_CUSTOM.g);
	tint = mix(street, porch, INSTANCE_CUSTOM.g);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float g = max(1.0 - length(UV - 0.5) * 2.0, 0.0);
	ALBEDO = tint * (g * g * g * 0.14 + pow(g, 14.0) * 1.3) * fade;
}
