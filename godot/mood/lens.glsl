#[compute]
#version 450
// Смаз по скорости пикселей и виньетка. Машина остаётся резкой.
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2) uniform sampler2D velocity_tex;
layout(rgba16f, set = 0, binding = 3) uniform restrict writeonly image2D result;
layout(push_constant, std430) uniform Params {
	mat4 car; // экран -> машина: её короб — куб ±1
	float shutter; // сколько смещений за кадр накрывает выдержка
	float limit; // предел смаза у краёв, доля ширины; в середине вдвое меньше
	float vignette;
	float frame;
} p;

const int TAPS = 12;

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(result);
	if (any(greaterThanEqual(px, size))) return;
	vec2 uv = (vec2(px) + 0.5) / vec2(size);
	vec2 aspect = vec2(1.0, float(size.y) / float(size.x));
	vec3 mid = texelFetch(color_tex, px, 0).rgb;
	float depth = texelFetch(depth_tex, px, 0).r;
	vec2 v = depth > 0.0 ? texelFetch(velocity_tex, px, 0).xy * p.shutter : vec2(0.0);
	if (depth > 0.0) {
		// Камера едет вместе с машиной: её не мажем, даже когда качается
		vec4 q = p.car * vec4(uv * 2.0 - 1.0, depth, 1.0);
		vec3 a = abs(q.xyz / q.w);
		v *= smoothstep(1.0, 1.06, max(a.x, max(a.y, a.z)));
	}
	vec2 e = (uv - 0.5) * vec2(1.0, 0.85) * 2.0;
	float limit = p.limit * mix(0.48, 1.0, smoothstep(0.35, 1.1, dot(e, e)));
	float len = length(v * aspect);
	v *= min(1.0, limit / max(len, 1e-6));
	len = min(len, limit);
	vec3 c = mid;
	if (len * size.x > 1.5) {
		float j = fract(52.9829189 * fract(dot(vec2(px) + 5.588238 * mod(p.frame, 64.0), vec2(0.06711056, 0.00583715)))) - 0.5;
		vec3 sum = mid;
		float n = 1.0;
		for (int i = 0; i < TAPS; i++) {
			float k = (float(i) + 0.5 + j) / float(TAPS) - 0.5;
			vec2 at = uv + v * k;
			if (any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) continue;
			// Резкое и более близкое (машина) в чужой смаз не подмешиваем
			float dn = textureLod(depth_tex, at, 0.0).r;
			vec2 vn = textureLod(velocity_tex, at, 0.0).xy * p.shutter;
			float own = dn > depth * 1.15 ? smoothstep(0.15, 0.7, length(vn * aspect) / len) : 1.0;
			sum += min(textureLod(color_tex, at, 0.0).rgb, vec3(4.0)) * own;
			n += own;
		}
		c = sum / n;
	}
	c *= 1.0 - p.vignette * smoothstep(0.35, 1.9, dot(e, e));
	imageStore(result, px, vec4(c, 1.0));
}
