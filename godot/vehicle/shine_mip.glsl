#[compute]
#version 450
// Следующий уровень круговой картинки: вдвое меньше и мягче, для матовых мест.
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2D from;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D result;

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy), size = imageSize(result);
	if (any(greaterThanEqual(at, size))) return;
	vec2 px = 0.5 / vec2(size); // пиксель исходного уровня
	vec2 uv = (vec2(at) + 0.5) / vec2(size);
	vec4 sum = vec4(0.0);
	for (int i = 0; i < 9; i++) {
		vec2 k = vec2(i % 3 - 1, i / 3 - 1);
		vec2 q = uv + k * px * 1.6;
		q.y = clamp(q.y, px.y, 1.0 - px.y);
		sum += textureLod(from, q, 0.0) * (2.0 - abs(k.x)) * (2.0 - abs(k.y)) / 16.0;
	}
	imageStore(result, at, sum);
}
