shader_type spatial;
// Бетонные ступени полигона: тот же старый бетон, что на прямой, только коробкой.
#include "res://world/nature/forest_noise.gdshaderinc"
uniform float gain = 1.6; // как у земли
varying vec3 world;
varying vec3 up;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
}

void fragment() {
	vec2 p = abs(up.y) > 0.5 ? world.xz : vec2(world.x + world.z, world.y);
	float near = 1.0 - smoothstep(10.0, 40.0, length(VERTEX));
	vec3 c = old_concrete(p, near) * mix(1.0, 0.72 + 0.56 * noise(p * 17.0), near);
	ALBEDO = c * gain * mix(0.7, 1.0, smoothstep(0.0, 0.08, world.y)); // у земли сырее
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
