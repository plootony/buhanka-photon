shader_type spatial;
// Боковое зеркало: небо из окружения, а ниже горизонта — тёмная земля с кромкой леса (кубкарта неба земли не знает).
render_mode cull_disabled;

const float TILT = 0.17;

float hash(float p) {
	return fract(sin(p * 91.7) * 4371.3);
}

void fragment() {
	// Зеркало наклонено вверх под глаза водителя: горизонт приходится на середину стекла
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(0.0, TILT, 0.0, 0.0)).xyz);
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	float a = atan(r.x, r.z) * 26.0;
	float wood = mix(hash(floor(a)), hash(floor(a) + 1.0), smoothstep(0.0, 1.0, fract(a))) * 0.035;
	float sky = smoothstep(-0.008, 0.012, r.y - wood);
	float haze = smoothstep(-0.25, 0.0, r.y) * 0.25;
	ALBEDO = vec3(0.50, 0.52, 0.56) * mix(0.10 + haze, 0.8, sky);
	METALLIC = 1.0;
	ROUGHNESS = 0.12;
}

// Стекло только отражает: лампы салона и фонари на нём пятном не горят
void light() {
}
