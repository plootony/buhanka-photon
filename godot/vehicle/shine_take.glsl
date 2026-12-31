#[compute]
#version 450
// Грань снимка вокруг машины: вдвое мельче, цвет и расстояние до точки.
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2DArray faces;
layout(push_constant) uniform Push {
	vec4 proj; // 1/P00, 1/P11, Z.z, W.z
	ivec4 face; // x — номер
} p;

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy), size = imageSize(faces).xy;
	if (any(greaterThanEqual(at, size))) return;
	vec3 sum = vec3(0.0);
	float dist = 4000.0;
	for (int i = 0; i < 4; i++) {
		ivec2 q = at * 2 + ivec2(i & 1, i >> 1);
		vec3 c = texelFetch(color_tex, q, 0).rgb;
		sum += any(isnan(c)) ? vec3(0.0) : clamp(c, 0.0, 12.0);
		vec2 ndc = (vec2(q) + 0.5) / vec2(size * 2) * 2.0 - 1.0;
		dist = min(dist, p.proj.w / max(texelFetch(depth_tex, q, 0).r + p.proj.z, 1e-7) * length(vec3(ndc * p.proj.xy, 1.0)));
	}
	imageStore(faces, ivec3(at, p.face.x), vec4(sum * 0.25, dist));
}
