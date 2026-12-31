#[compute]
#version 450
// Круговая картинка вокруг машины (по x — азимут, по y — высота). Грани сняты в разное время из разных мест:
// по расстоянию до каждой точки они сдвигаются туда, где машина сейчас, поэтому отражение едет плавно.
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2DArray faces;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D result;
layout(set = 0, binding = 2, std140) uniform Params {
	mat4 eye[5]; // оси грани, четвёртый столбец — откуда снята
	vec4 at; // xyz — машина, w — тангенс половины угла грани
	vec4 road; // xyz — точка на оси дороги, w — половина ширины
	vec4 across; // xyz — вправо от дороги
	vec4 was; // xyz — где машина была кадр назад, w — доля нового кадра
} p;
layout(set = 0, binding = 3) uniform sampler2D before; // прошлая картинка

const float PI = 3.14159265;

vec4 look(int f, vec3 v) {
	return textureLod(faces, vec3(0.5 + 0.5 * vec2(v.x, -v.y) / (max(-v.z, 1e-3) * p.at.w), f), 0.0);
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy), size = imageSize(result);
	if (any(greaterThanEqual(at, size))) return;
	vec2 uv = (vec2(at) + 0.5) / vec2(size);
	float az = (uv.x - 0.5) * 2.0 * PI, el = (0.5 - uv.y) * PI;
	vec3 d = vec3(sin(az) * cos(el), sin(el), -cos(az) * cos(el));
	// Под машину никто не смотрит: ниже 35° тянется край
	float low = max(el, -0.60);
	vec3 s = vec3(sin(az) * cos(low), sin(low), -cos(az) * cos(low));

	vec4 sum = vec4(0.0);
	float all = 0.0;
	for (int f = 0; f < 5; f++) {
		mat3 to = transpose(mat3(p.eye[f]));
		vec3 v = to * s;
		if (v.z > -0.2) continue;
		vec2 a = abs(v.xy) / -v.z;
		float w = smoothstep(1.12, 0.92, max(a.x, a.y));
		if (w <= 0.0) continue;
		vec3 from = p.at.xyz - p.eye[f][3].xyz;
		vec4 c = look(f, v);
		float t = c.a;
		for (int i = 0; i < 3; i++) { // где луч из нынешнего места встречает снятое
			vec3 q = from + s * t;
			c = look(f, to * q);
			t = max(t + c.a - length(q), 1.0);
		}
		sum += vec4(c.rgb, t) * w;
		all += w;
	}
	sum /= max(all, 1e-4);

	if (d.y < -0.01) { // дороги в снимке нет (слой Mirror.HIDDEN): полотно и тень под машиной
		float t = (p.at.y - p.road.y) / -d.y;
		vec3 hit = p.at.xyz + d * t;
		float on = smoothstep(p.road.w + 0.4 + t * 0.03, p.road.w, abs(dot(hit - p.road.xyz, p.across.xyz))) * smoothstep(45.0, 20.0, t);
		sum.rgb = mix(sum.rgb, dot(sum.rgb, vec3(0.3, 0.6, 0.1)) * vec3(0.90, 0.95, 1.0) * 0.8, on);
		sum.rgb *= mix(0.35, 1.0, smoothstep(1.0, 3.5, length(hit.xz - p.at.xz)));
		sum.a = min(sum.a, t);
	}
	// Копим по кадрам: прежнее берём там, где эта точка была видна кадр назад. Без этого зерно съёмки мельтешит в стёклах
	if (p.was.w < 1.0) {
		vec3 q = normalize(d * max(sum.a, 1.0) + p.at.xyz - p.was.xyz);
		vec4 old = textureLod(before, vec2(atan(q.x, -q.z) / (2.0 * PI) + 0.5, acos(clamp(q.y, -1.0, 1.0)) / PI), 0.0);
		if (!any(isnan(old))) sum = mix(old, sum, p.was.w);
	}
	imageStore(result, at, sum);
}
