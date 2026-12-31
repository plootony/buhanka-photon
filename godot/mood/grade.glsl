#[compute]
#version 450
// Таблица цветокора 33³: кривая плёнки и ручки панели. Считается только когда что-то сдвинули, в кадре это одна выборка.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;

layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image3D result;
layout(push_constant, std430) uniform Params {
	vec4 shadow_tint; // a — глубина теней
	vec4 light_tint; // a — света
	float contrast;
	float saturation;
	float warmth;
	float tint;
	float old; // 1 — прежний мягкий вид, 0 — плёнка
	float on; // 0 — без цветокора
	float pad0, pad1;
} p;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

float luma(vec3 c) { return dot(c, LUMA); }

// Прежний вид «как на кадрах»
vec3 soft(vec3 c) {
	float l = luma(c);
	c = mix(c, c * c * (3.0 - 2.0 * c), 0.12);
	c += vec3(0.032, 0.029, 0.036) * pow(1.0 - l, 6.0);
	c = mix(vec3(l), c, mix(0.84, 1.0, smoothstep(0.3, 0.7, l)));
	return c + vec3(0.012, 0.0, -0.014) * smoothstep(0.35, 0.9, l);
}

// Плёнка: плотный низ без чёрных дыр, пологие света, чистые тона приглушены, яркое теряет цвет
vec3 film(vec3 c) {
	c = mix(c, c * c * (3.0 - 2.0 * c), 0.22);
	vec3 over = max(c - 0.62, 0.0);
	c = min(c, 0.62) + over / (1.0 + over * 0.9);
	float l = luma(c);
	float top = max(c.r, max(c.g, c.b));
	float s = (top - min(c.r, min(c.g, c.b))) / max(top, 1e-3);
	// Листва и краска блекнут, красные огни остаются: только они в кадре и цветные
	float lamp = smoothstep(0.08, 0.26, c.r) * smoothstep(0.55, 0.75, s) * smoothstep(0.24, 0.12, abs(c.g - c.b) / max(c.r, 1e-3));
	float keep = mix(mix(1.0, 0.70, smoothstep(0.25, 0.85, s)), 1.0, lamp) * mix(1.0, 0.72, smoothstep(0.45, 0.9, l));
	c = mix(vec3(l), c, keep);
	c *= 1.0 + 0.28 * exp(-l * l / 0.022); // форма в тенях читается
	return c + vec3(0.020, 0.022, 0.024) * pow(1.0 - l, 7.0);
}

vec3 bend(vec3 c, float k) {
	const float mid = 0.32;
	vec3 lo = mid * pow(max(c, 0.0) / mid, vec3(k));
	vec3 hi = 1.0 - (1.0 - mid) * pow(max(1.0 - c, 0.0) / (1.0 - mid), vec3(k));
	return mix(lo, hi, step(mid, c));
}

void main() {
	ivec3 at = ivec3(gl_GlobalInvocationID);
	ivec3 size = imageSize(result);
	if (any(greaterThanEqual(at, size))) return;
	vec3 c = vec3(at) / vec3(size - 1);
	if (p.on > 0.5) {
		c = mix(film(c), soft(c), p.old);
		// баланс белого — множителями в линейном цвете, без сдвига яркости
		vec3 gain = vec3(1.0 + 0.30 * p.warmth + 0.12 * p.tint, 1.0 - 0.16 * p.tint, 1.0 - 0.34 * p.warmth + 0.12 * p.tint);
		c = pow(pow(max(c, 0.0), vec3(2.2)) * gain / luma(gain), vec3(1.0 / 2.2));
		c = bend(clamp(c, 0.0, 1.0), p.contrast);
		float l = luma(c);
		c *= pow(min((l + 0.04) / 0.42, 1.0), p.shadow_tint.a);
		c *= 1.0 + p.light_tint.a * 0.45 * smoothstep(0.16, 0.60, l);
		l = luma(c);
		c = mix(vec3(l), c, p.saturation);
		c += p.shadow_tint.rgb * pow(1.0 - min(l, 1.0), 4.0) * smoothstep(-0.05, 0.12, l);
		c += p.light_tint.rgb * smoothstep(0.14, 0.55, l);
	}
	imageStore(result, at, vec4(clamp(c, 0.0, 1.0), 1.0));
}
